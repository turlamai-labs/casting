; casting/config.rkt
;
; Reading and validating an ECU configuration.
;
; A configuration file is a text file holding one s-expression:
;
;   (ecu <name>
;     (module <Module>
;       (<Parameter> <value>)          scalar parameter
;       (<table> <instance-name>       one instance of a table
;         (<Field> <value>)
;         ...)
;       ...))
;
; The file is read as data only; nothing in it is evaluated.

#lang racket/base

(require racket/contract
         racket/list
         racket/match
         racket/port
         racket/string
         racket/file
         "schema.rkt")

;; One problem of a configuration: the module, the location (the parameter
;; name, the table word or #f), the message and the place in the file.
(struct problem (module parameter message location) #:transparent)

;; One instance of a table: the table word, its name and its configured
;; fields as an association list.
(struct instance (table name fields) #:transparent)

;; One module section: the module name, the parameter values, the table
;; instances, in the order written, and the headers the generated source
;; includes (the declarations of the callbacks the configuration names).
(struct module-config (name values instances headers) #:transparent)

;; Constructor for sections written without headers.
(define (make-module-config name values instances [headers '()])
  (module-config name values instances headers))

;; Where an entry is in the file: 1-based line and 0-based column for
;; messages, and the character offsets [start, end) of the entry for
;; editing the text in place.
(struct place (line column start end) #:transparent)

;; The whole configuration: the ECU name, the module sections and the
;; places of the entries in the file, keyed by the parsed datum.
(struct ecu (name modules positions) #:transparent)

;; Where each parsed entry came from: an eq? hash from an entry pair, an
;; instance or a module section to its place. Filled while reading;
;; consulted while validating and editing.
(define current-positions (make-parameter (make-hash)))

;; The modules a check or a generation is limited to, or #f for every
;; module of the schema. Sections of other modules are then neither
;; checked nor reported as missing.
(define current-modules (make-parameter #f))

(provide (struct-out ecu)
         (struct-out place)
         (struct-out module-config)
         (struct-out instance)
         (struct-out problem)
         make-module-config
         read-config
         parse-text
         problems-of
         validate
         problem->string
         instances-of
         instance-named
         value-of-field
         place-of
         current-modules)

;; Parses the text of a configuration file. Every entry remembers where in
;; the text it is, so that problems can point at it and edits can replace
;; it without touching the rest of the file.
(define (parse-text text)
  (define positions (make-hash))
  (define datum
    (parameterize ([current-positions positions])
      (with-input-from-string text
        (lambda ()
          (port-count-lines! (current-input-port))
          (unwrap (read-syntax 'config (current-input-port)) positions)))))
  (with-handlers ([exn:fail? (lambda (e)
                               (raise (exn:fail:filesystem (exn-message e)
                                                           (current-continuation-marks))))])
    (parameterize ([current-positions positions]) (parse-datum datum))))

;; Converts syntax into plain data and records where every list started,
;; so that a problem can point at its place in the file.
(define (unwrap stx positions)
  (define e (syntax-e stx))
  (cond
    [(list? e)
     (define items (map (lambda (item) (unwrap item positions)) e))
     (hash-set! positions items (place (syntax-line stx) (syntax-column stx)
                                       (sub1 (syntax-position stx))
                                       (+ (sub1 (syntax-position stx)) (syntax-span stx))))
     items]
    [(syntax? e) (unwrap e positions)]
    [else e]))

;; The place of a parsed entry, or #f when it was not read from a file.
(define (place-of config datum)
  (hash-ref (or (ecu-positions config) (make-hash)) datum #f))

(define (parse-datum stx)
  (match stx
    [(list 'ecu name sections ...)
     (ecu (check-name name) (map parse-section sections) (current-positions))]
    [else (error 'casting "the configuration must start with (ecu <name> ...)")]))

(define (check-name name)
  (unless (and (symbol? name) (regexp-match? #px"^[A-Za-z][A-Za-z0-9_-]*$" (symbol->string name)))
    (error 'casting "the ECU name must be a symbol made of letters, digits, '-' or '_' and start with a letter, got ~s" name))
  name)

;; Entries of a module section are read into two lists. An entry whose first
;; word is a table word starts an instance of that table (the second element
;; is its name); every other entry is a parameter with its value. Table
;; words are lowercase words and never collide with parameter names.
(define (parse-section section)
  (match section
    [(list 'module name entries ...)
     (define-values (params instances headers)
       (for/fold ([params '()] [instances '()] [headers '()]) ([e (in-list (reverse entries))])
         (define t (and (pair? e) (symbol? (car e)) (schema-of name) (table-of (schema-of name) (car e))))
         (cond
           [(and (pair? e) (eq? (car e) 'header))
            (unless (and (= (length e) 2) (string? (cadr e)))
              (error 'casting "expected (header \"<file>.h\"), got ~s" e))
            (values params instances (cons (cadr e) headers))]
           [t (values params (cons (parse-instance t e) instances) headers)]
           [(and (pair? e) (symbol? (car e)) (> (length e) 2))
            (error 'casting "unknown table ~a in module ~a" (car e) name)]
           [else (values (cons (parse-parameter e) params) instances headers)])))
     (keep-place section (module-config name params instances headers))]
    [else (error 'casting "expected (module <Name> ...), got ~s" section)]))

;; A parsed entry keeps the place of the syntax it came from.
(define (keep-place source target)
  (define place (hash-ref (current-positions) source #f))
  (if place (hash-set! (current-positions) target place) (void))
  target)

(define (parse-parameter entry)
  (match entry
    [(list (? symbol? name) value) (keep-place entry (cons name value))]
    [else (error 'casting "expected (<Parameter> <value>), got ~s" entry)]))

(define (parse-instance t entry)
  (match entry
    [(list _ name fields ...)
     (unless (and (symbol? name) (regexp-match? #px"^[A-Za-z][A-Za-z0-9_-]*$" (symbol->string name)))
       (error 'casting "the name of a ~a must be a symbol made of letters, digits, '-' or '_' and start with a letter, got ~s" (table-name t) name))
     (keep-place entry (instance (table-name t) name (map parse-field fields)))]
    [else (error 'casting "malformed ~a instance ~s" (table-name t) entry)]))

(define (parse-field entry)
  (match entry
    [(list (? symbol? name) value) (keep-place entry (cons name value))]
    [else (error 'casting "expected (<Field> <value>), got ~s" entry)]))

;; Reads and parses a configuration file.
(define (read-config path)
  (with-handlers ([exn:fail:filesystem? (lambda (e)
                                          (raise (exn:fail:filesystem
                                                  (format "~a: ~a" path (exn-message e))
                                                  (current-continuation-marks))))])
    (parse-text (file->string path))))

;; The instances of one table of one module section.
(define (instances-of m name)
  (filter (lambda (i) (eq? (instance-table i) name)) (module-config-instances m)))

;; The instance of one table with one name, or #f.
(define (instance-named m table-name name)
  (findf (lambda (i) (eq? (instance-name i) name)) (instances-of m table-name)))

;; The configured value of one field or its default when it has one.
(define (value-of-field i f)
  (define entry (assq (field-name f) (instance-fields i)))
  (if entry (cdr entry) (field-default f)))

;; Returns a list of problems: unknown modules, parameters and tables,
;; duplicate or missing entries, type errors, dangling references and
;; rules between two modules. NvM block number N uses the Fee block with
;; the same number (the Nth Fee block): that block must exist and must be
;; at least as long as the NvM block, and a redundant block must be a
;; configured Fee block. A missing module is reported by problems-of.
(define (storage-problems config)
  (define modules (ecu-modules config))
  (define fee (findf (lambda (m) (eq? (module-config-name m) 'Fee)) modules))
  (define nvm (findf (lambda (m) (eq? (module-config-name m) 'NvM)) modules))
  (define fee-blocks (if fee (module-config-instances fee) '()))
  (define fee-macros
    (map (lambda (i)
           (format "FEE_BLOCK_~a"
                   (string-upcase (string-replace (symbol->string (instance-name i)) "-" "_"))))
         fee-blocks))
  (if nvm
      (apply append
       (for/list ([(i n) (in-indexed (module-config-instances nvm))])
         (let* ([fields (instance-fields i)]
                [wanted (cdr (assq 'length fields))]
                [redundant (assq 'redundant fields)]
                [partner (and (< n (length fee-blocks)) (list-ref fee-blocks n))])
           (append
            (cond
              [(not fee) '()]
              [(not partner)
               (list (report 'NvM #f i
                             (format "block ~a has number ~a but the Fee module configures only ~a block(s)"
                                     (instance-name i) (+ n 1) (length fee-blocks))))]
              [(and (assq 'size (instance-fields partner))
                    (< (cdr (assq 'size (instance-fields partner))) wanted))
               (list (report 'NvM #f i
                             (format "block ~a is ~a bytes long but Fee block ~a holds ~a bytes"
                                     (instance-name i) wanted (instance-name partner)
                                     (cdr (assq 'size (instance-fields partner))))))]
              [else '()])
            (if (and redundant (not (member (symbol->string (cdr redundant)) fee-macros)))
                (list (report 'NvM 'redundant (cdr redundant)
                              (format "redundant ~a names no Fee block" (cdr redundant))))
                '())))))
      '()))

;; Every problem points at its place in the file when the file was read
;; with positions. An empty list means the configuration is valid.
(define (problems-of config)
  (parameterize ([current-positions (or (ecu-positions config) (make-hash))])
    (define all (module-names))
    (define known (or (current-modules) all))
    (append
     (storage-problems config)
     (for/list ([m (in-list (ecu-modules config))]
                #:unless (member (module-config-name m) all))
       (report (module-config-name m) #f m
               (format "module ~a is not configurable; did you mean ~a?"
                       (module-config-name m) (suggest (module-config-name m) all))))
     (append-map module-problems (filter (lambda (m) (member (module-config-name m) known))
                                         (ecu-modules config)))
     (for/list ([name (in-list known)]
                #:unless (findf (lambda (m) (eq? (module-config-name m) name)) (ecu-modules config)))
       (problem name #f (format "module ~a is missing from the configuration" name) #f)))))

;; The same problems as strings, one line each.
(define (validate config)
  (map problem->string (problems-of config)))

;; One line per problem: "Module: message".
(define (problem->string p)
  (format "~a: ~a" (problem-module p) (problem-message p)))

;; One problem with the place in the file of the datum it is about.
(define (report module parameter datum message)
  (problem module parameter message (hash-ref (current-positions) datum #f)))

;; Problems of one module section.
(define (module-problems m)
  (define s (schema-of (module-config-name m)))
  (append (header-problems m) (parameter-problems s m) (instance-problems s m)))

;; A header must be a file name the C compiler finds: letters, digits,
;; '_', '-', '.', '/' and the ".h" ending; the same header is included once.
(define (header-problems m)
  (define name (module-config-name m))
  (define headers (module-config-headers m))
  (append
   (for/list ([h (in-list headers)]
              #:unless (regexp-match? #px"^[A-Za-z0-9_./-]+\\.h$" h))
     (report name 'header h (format "header ~s is not a C header file name" h)))
   (for/list ([h (in-list (remove-duplicates headers))]
              #:when (> (count (lambda (o) (string=? o h)) headers) 1))
     (report name 'header h (format "header ~a is given more than once" h)))))

(define (parameter-problems s m)
  (define name (module-config-name m))
  (define names (map car (module-config-values m)))
  (append
   (for/list ([entry (in-list (module-config-values m))]
              #:unless (parameter-of s (car entry)))
     (report name (car entry) entry
             (format "unknown parameter ~a~a"
                     (car entry)
                     (hint (car entry) (parameter-names s)))))
   (for/list ([n (in-list (remove-duplicates names))] #:when (> (count (lambda (x) (eq? x n)) names) 1))
     (report name n (assq n (module-config-values m))
             (format "parameter ~a is given more than once" n)))
   (append-map (lambda (entry)
                 (define p (parameter-of s (car entry)))
                 (if p
                     (for/list ([message (in-list (check-value p (cdr entry)))])
                       (report name (car entry) entry message))
                     '()))
               (module-config-values m))))

;; "; did you mean X?" for the closest known name, or "".
(define (hint name known)
  (define candidate (suggest name known))
  (if candidate (format "; did you mean ~a?" candidate) ""))

;; Problems of the table instances: the instance name is reported for
;; problems of the instance itself, the field name for problems of a field.
(define (instance-problems s m)
  (define module (module-config-name m))
  (define insts (module-config-instances m))
  (define instance-names
    (for/list ([i (in-list insts)]) (cons (instance-table i) (instance-name i))))
  (append
   (for/list ([i (in-list insts)]
              #:unless (table-of s (instance-table i)))
     (report module (instance-name i) i
             (format "unknown table ~a~a" (instance-table i)
                     (hint (instance-table i) (map table-name (schema-tables s))))))
   (for/list ([i (in-list insts)]
              #:when (> (count (lambda (o) (and (eq? (instance-table o) (instance-table i))
                                                 (eq? (instance-name o) (instance-name i))))
                                 insts)
                        1))
     (report module (instance-name i) i
             (format "the ~a name ~a is given more than once" (instance-table i) (instance-name i))))
   (append-map (lambda (i)
                 (define t (table-of s (instance-table i)))
                 (if t (fields-problems module t i instance-names
                                 (map instance-fields (filter (lambda (o) (eq? (instance-table o) (table-name t))) insts)))
                   '()))
               insts)
   ;; A table without instances would generate an empty C array.
   (for/list ([t (in-list (schema-tables s))]
              #:when (and (not (table-may-be-empty? t)) (null? (instances-of m (table-name t)))))
     (problem module (table-name t) (format "at least one ~a is required" (table-name t)) #f))))

(define (fields-problems module t i instance-names siblings)
  (define given (map car (instance-fields i)))
  (define (report-field field-name message)
    (define entry (assq field-name (instance-fields i)))
    (report module field-name (or entry i) message))
  (define (report-instance message)
    (report module (instance-name i) i message))
  (append
   (for/list ([entry (in-list (instance-fields i))] #:unless (field-of t (car entry)))
     (report module (car entry) entry
             (format "unknown field ~a~a" (car entry)
                     (hint (car entry) (map field-name (table-fields t))))))
   (for/list ([n (in-list (remove-duplicates given))] #:when (> (count (lambda (x) (eq? x n)) given) 1))
     (report-field n (format "field ~a is given more than once" n)))
   ;; A boolean field without a value is off; every other field without a
   ;; default is required.
   (for/list ([f (in-list (table-fields t))]
              #:unless (or (assq (field-name f) (instance-fields i))
                           (field-default f)
                           (equal? (field-type f) '(boolean))))
     (report-field (field-name f) (format "field ~a is required" (field-name f))))
   (append-map (lambda (entry)
                 (define f (field-of t (car entry)))
                 (if f
                     (for/list ([message (in-list (check-type (field-type f) (cdr entry)))])
                       (report module (car entry) entry message))
                     '()))
               (instance-fields i))
   (append-map (lambda (entry)
                 (define f (field-of t (car entry)))
                 (define target (and f (match (field-type f)
                                        [(list 'reference target) target]
                                        [_ #f])))
                 (if (and target (symbol? (cdr entry))
                          (not (member (cons target (cdr entry)) instance-names)))
                     (list (report module (car entry) entry
                                   (format "there is no ~a named ~a~a" target (cdr entry)
                                           (hint (cdr entry)
                                                 (map cdr (filter (lambda (pair) (eq? (car pair) target)) instance-names))))))
                     '()))
               (instance-fields i))
   (if (table-check t)
       (map report-instance ((table-check t) (instance-fields i) instance-names siblings))
       '())))
