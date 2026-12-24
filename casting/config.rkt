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
         "schema.rkt")

;; One problem of a configuration: the module, the location (the parameter
;; name, the table word or #f) and a message.
(struct problem (module parameter message) #:transparent)

;; One instance of a table: the table word, its name and its configured
;; fields as an association list.
(struct instance (table name fields) #:transparent)

;; One module section: the module name, the parameter values and the
;; table instances, in the order written.
(struct module-config (name values instances) #:transparent)

;; The whole configuration: the ECU name and the module sections.
(struct ecu (name modules) #:transparent)

(provide (struct-out ecu)
         (struct-out module-config)
         (struct-out instance)
         (struct-out problem)
         read-config
         problems-of
         validate
         problem->string
         instances-of
         instance-named
         value-of-field)

;; Reads a configuration file and returns its syntax. Errors are raised as
;; exn:fail with the file name in the message.
(define (read-syntax-of path)
  (with-handlers ([exn:fail? (lambda (e)
                               (raise (exn:fail:filesystem
                                       (format "~a: ~a" path (exn-message e))
                                       (current-continuation-marks))))])
    (with-input-from-file path
      (lambda ()
        (port-count-lines! (current-input-port))
        (read)))))

;; Converts the syntax read from a file into an ecu value.
(define (parse stx)
  (match stx
    [(list 'ecu name sections ...)
     (ecu (check-name name) (map parse-section sections))]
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
     (define-values (params instances)
       (for/fold ([params '()] [instances '()]) ([e (in-list (reverse entries))])
         (define t (and (pair? e) (symbol? (car e)) (schema-of name) (table-of (schema-of name) (car e))))
         (cond
           [t (values params (cons (parse-instance t e) instances))]
           [(and (pair? e) (symbol? (car e)) (> (length e) 2))
            (error 'casting "unknown table ~a in module ~a" (car e) name)]
           [else (values (cons (parse-parameter e) params) instances)])))
     (module-config name params instances)]
    [else (error 'casting "expected (module <Name> ...), got ~s" section)]))

(define (parse-parameter entry)
  (match entry
    [(list (? symbol? name) value) (cons name value)]
    [else (error 'casting "expected (<Parameter> <value>), got ~s" entry)]))

(define (parse-instance t entry)
  (match entry
    [(list _ name fields ...)
     (unless (and (symbol? name) (regexp-match? #px"^[A-Za-z][A-Za-z0-9_-]*$" (symbol->string name)))
       (error 'casting "the name of a ~a must be a symbol made of letters, digits, '-' or '_' and start with a letter, got ~s" (table-name t) name))
     (instance (table-name t) name (map parse-field fields))]
    [else (error 'casting "malformed ~a instance ~s" (table-name t) entry)]))

(define (parse-field entry)
  (match entry
    [(list (? symbol? name) value) (cons name value)]
    [else (error 'casting "expected (<Field> <value>), got ~s" entry)]))

;; Reads and parses a configuration file.
(define (read-config path)
  (parse (read-syntax-of path)))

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

;; Returns a list of problems: unknown modules, unknown parameters and
;; tables, duplicate or missing entries, type errors, dangling references
;; and rules that span several fields. An empty list means the configuration
;; is valid.
(define (problems-of config)
  (define known (module-names))
  (append
   (for/list ([m (in-list (ecu-modules config))]
              #:unless (member (module-config-name m) known))
     (problem (module-config-name m) #f
              (format "module ~a is not configurable" (module-config-name m))))
   (append-map module-problems (filter (lambda (m) (member (module-config-name m) known))
                                       (ecu-modules config)))
   (for/list ([name (in-list known)]
              #:unless (findf (lambda (m) (eq? (module-config-name m) name)) (ecu-modules config)))
     (problem name #f (format "module ~a is missing from the configuration" name)))))

;; The same problems as strings, one line each.
(define (validate config)
  (map problem->string (problems-of config)))

;; One line per problem: "Module: message".
(define (problem->string p)
  (format "~a: ~a" (problem-module p) (problem-message p)))

;; Problems of one module section.
(define (module-problems m)
  (define name (module-config-name m))
  (define s (schema-of name))
  (append (parameter-problems s m) (instance-problems s m)))

(define (parameter-problems s m)
  (define name (module-config-name m))
  (define names (map car (module-config-values m)))
  (append
   (for/list ([n (in-list names)] #:unless (parameter-of s n))
     (problem name n (format "unknown parameter ~a" n)))
   (for/list ([n (in-list (remove-duplicates names))] #:when (> (count (lambda (x) (eq? x n)) names) 1))
     (problem name n (format "parameter ~a is given more than once" n)))
   (append-map (lambda (entry)
                 (define p (parameter-of s (car entry)))
                 (if p
                     (for/list ([message (in-list (check-value p (cdr entry)))])
                       (problem name (car entry) message))
                     '()))
               (module-config-values m))))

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
     (problem module (instance-name i)
              (format "unknown table ~a" (instance-table i))))
   (for/list ([i (in-list insts)]
              #:when (> (count (lambda (o) (and (eq? (instance-table o) (instance-table i))
                                                 (eq? (instance-name o) (instance-name i))))
                                 insts)
                        1))
     (problem module (instance-name i)
              (format "the ~a name ~a is given more than once" (instance-table i) (instance-name i))))
   (append-map (lambda (i)
                 (define t (table-of s (instance-table i)))
                 (if t (fields-problems module t i instance-names) '()))
               insts)
   ;; A table without instances would generate an empty C array.
   (for/list ([t (in-list (schema-tables s))]
              #:when (null? (instances-of m (table-name t))))
     (problem module (table-name t) (format "at least one ~a is required" (table-name t))))))

(define (fields-problems module t i instance-names)
  (define given (map car (instance-fields i)))
  (define (report field-name message) (problem module field-name message))
  (append
   (for/list ([n (in-list given)] #:unless (field-of t n))
     (report n (format "unknown field ~a" n)))
   (for/list ([n (in-list (remove-duplicates given))] #:when (> (count (lambda (x) (eq? x n)) given) 1))
     (report n (format "field ~a is given more than once" n)))
   (for/list ([f (in-list (table-fields t))]
              #:unless (or (assq (field-name f) (instance-fields i)) (field-default f)))
     (report (field-name f) (format "field ~a is required" (field-name f))))
   (append-map (lambda (entry)
                 (define f (field-of t (car entry)))
                 (if f
                     (for/list ([message (in-list (check-type (field-type f) (cdr entry)))])
                       (report (car entry) message))
                     '()))
               (instance-fields i))
   (append-map (lambda (entry)
                 (define f (field-of t (car entry)))
                 (define target (and f (match (field-type f)
                                        [(list 'reference target) target]
                                        [_ #f])))
                 (if (and target (symbol? (cdr entry))
                          (not (member (cons target (cdr entry)) instance-names)))
                     (list (report (car entry)
                                   (format "there is no ~a named ~a" target (cdr entry))))
                     '()))
               (instance-fields i))
   (if (table-check t)
       (map (lambda (message) (report (instance-name i) message))
            ((table-check t) (instance-fields i) instance-names))
       '())))
