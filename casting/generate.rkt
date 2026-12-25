; casting/generate.rkt
;
; Generates the C configuration files consumed by the chassis stack.
;
;   <Module>_Cfg.h    macros with the configured values, the sizes of the
;                     configuration tables, the identifiers of the table
;                     instances and the extern declaration of the root
;                     structure
;   <Module>_Cfg.c    the table arrays and the root structure, written so
;                     that they read like the configuration file
;
; The header includes Std_Types.h so that boolean values become STD_ON and
; STD_OFF.

#lang racket/base

(require racket/format
         racket/list
         racket/match
         racket/string
         "config.rkt"
         "schema.rkt")

(provide generate-module
         render-value
         render-header
         render-source)

;; ------------------------------------------------------------ values

;; The C expression for one configured value of one type.
(define (render-type type value)
  (match type
    [(list 'boolean) (if value "STD_ON" "STD_OFF")]
    [(list 'integer lo hi) (format "(~aU)" value)]
    [(list 'hex lo hi) (format "(0x~aU)" (string-upcase (number->string value 16)))]
    [(list-rest 'enum variants) (enum-macro variants value)]
    [(list 'string) (format "\"~a\"" value)]
    [(list 'expression) value]
    [(list 'identifier)
     (if (symbol? value) (symbol->string value) (format "(~aU)" value))]
    [other (format "/* unsupported value ~s */" other)]))

(define (render-value p value)
  (render-type (parameter-type p) value))

;; The C expression of a session or security mask: every name becomes
;; the bit macro of the stack, `all` the complete mask.
(define (render-mask kind value)
  (define all (if (eq? kind 'session) "DCM_SESSION_MASK_ALL" "DCM_SECURITY_MASK_ALL"))
  (define (bit v)
    (define name (symbol->string v))
    (if (eq? kind 'session)
        (format "DCM_SESSION_BIT(DCM_SESSION_~a)" (string-upcase name))
        (cond
          [(eq? v 'locked) "DCM_SECURITY_MASK_LOCKED"]
          [(string-prefix? name "level-")
           (format "DCM_SECURITY_BIT(~aU)" (substring name 6))]
          [else (error 'casting "unknown security level ~a" v)])))
  (if (memq 'all value) all (string-join (map bit value) " | ")))

;; The name of the byte array of one buffer field of one instance.
(define (buffer-name t i f)
  (format "~a_~a" (table-c-array t)
          (string-upcase (string-replace (symbol->string (instance-name i)) "-" "_"))))

;; The size of the byte array of one buffer field: the configured value of
;; the integer field it refers to.
(define (buffer-size i f)
  (define size-field (second (field-type f)))
  (define entry (assq size-field (instance-fields i)))
  (if entry (cdr entry) 1))

;; The value of one parameter: the configured one or the default.
(define (value-of s m p)
  (define entry (findf (lambda (e) (eq? (car e) (parameter-name p))) (module-config-values m)))
  (if entry (cdr entry) (parameter-default p)))

;; ------------------------------------------------------------ identifiers

;; The macro that names one instance towards the upper layer.
(define (instance-macro t i)
  (format "~a_~a" (table-id-prefix t)
          (string-upcase (string-replace (symbol->string (instance-name i)) "-" "_"))))

;; The C expression of one field of one instance. A reference becomes the
;; macro of the referenced instance; a reference without a value (a
;; send-only channel has no flow control N-SDU) is zero; an index is the
;; position of the instance in its table.
(define (render-field m s i f)
  (define value (value-of-field i f))
  (match (field-type f)
    [(list 'index offset)
     (define position (index-of (instances-of m (instance-table i)) i))
     (format "(~aU)" (+ offset (or position 0)))]
    [(list 'reference target)
     (define referenced (and value (instance-named m target value)))
     (cond
       [(not value) "0U"]
       [referenced (instance-macro (table-of s target) referenced)]
       [else "0U"])]
    [(list 'buffer _) (buffer-name (table-of s (instance-table i)) i f)]
    [(list 'mask kind) (render-mask kind value)]
    [else (render-type (field-type f) value)]))

;; ------------------------------------------------------------ header

;; The value of a derived macro: the longest configured value of a field of
;; a table plus an offset, or the offset when the table is empty.
(define (derived-value m spec)
  (match spec
    [(list (quote max) table-name field add)
     (define values
       (for/list ([i (in-list (instances-of m table-name))])
         (define entry (assq field (instance-fields i)))
         (if entry (cdr entry) 0)))
     (+ add (if (null? values) 0 (apply max values)))]
    [(list (quote sum) tables ...)
     (apply + (for/list ([t (in-list tables)])
                (length (instances-of m t))))]
    [other (error (quote casting) "unknown derived macro specification ~s" other)]))

(define (count-macro-lines s m)
  (for/list ([t (in-list (schema-tables s))])
    (format "#define ~a (~aU)" (table-count-macro t) (length (instances-of m (table-name t))))))

(define (identifier-macro-lines s m)
  (for*/list ([t (in-list (schema-tables s))]
              [i+index (in-list (enumerate (instances-of m (table-name t))))])
    (format "#define ~a (~aU)" (instance-macro t (car i+index))
            (+ (table-index-offset t) (cdr i+index)))))

;; Each element paired with its position.
(define (enumerate items)
  (map cons items (range (length items))))

;; One initialiser line with the configuration name in an aligned comment.
;; All comments of a file line up at the same column.
(define (commented expr name [indent "    "])
  (define value (format "~a~a," indent (string-trim expr)))
  (define column (* 2 (string-length indent)))
  (format "~a~a/* ~a */" value (make-string (max 1 (- (+ column 28) (string-length value))) #\space) name))

;; The text of <Module>_Cfg.h for one module section.
(define (render-header m)
  (define s (schema-of (module-config-name m)))
  (define base (symbol->string (module-config-name m)))
  (define guard (string-append (string-upcase base) "_CFG_H"))
  (define lines
    (append
     (list "/* Generated by casting. Do not edit. */"
           (format "#ifndef ~a" guard)
           (format "#define ~a" guard)
           ""
           "#include \"Std_Types.h\"")
     (for/list ([include (in-list (schema-includes s))])
       (format "#include \"~a\"" include))
     (list "")
     (for/list ([p (in-list (schema-parameters s))])
       (format "#define ~a ~a" (macro-name p) (render-value p (value-of s m p))))
     (for/list ([d (in-list (schema-derived s))])
       (format "#define ~a (~aU)" (first d) (derived-value m (second d))))
     (if (null? (schema-tables s))
         '()
         (append (list "")
                 (list "/* Sizes of the configuration tables. */")
                 (count-macro-lines s m)
                 (list "")
                 (list "/* Identifiers of the configured instances towards the upper layer. */")
                 (identifier-macro-lines s m)))
     (if (schema-root s)
         (list ""
               (format "extern const ~a ~a;" (root-c-type (schema-root s)) (root-c-name (schema-root s))))
         '())
     (list ""
           (format "#endif /* ~a */" guard))))
  (string-append (string-join (map string-trim lines) "\n") "\n"))

;; ------------------------------------------------------------ source

;; The array of one table. The first instance carries a comment per field
;; so that the order of the members is readable; the others are compact.
(define (render-table m t)
  (define s (schema-of (module-config-name m)))
  (define entries (instances-of m (table-name t)))
  (define buffers (filter (lambda (f) (eq? (first (field-type f)) 'buffer)) (table-fields t)))
  (append
   (if (null? buffers)
       '()
       (append
        (list "/* Byte arrays of the instances, one per buffer field. */")
        (for*/list ([i (in-list entries)] [f (in-list buffers)])
          (format "static uint8 ~a[~aU];" (buffer-name t i f) (buffer-size i f)))
        (list "")))
   (list (format "/* ~a */" (table-doc t))
         (format "const ~a ~a[~a] =" (table-c-type t) (table-c-array t) (table-count-macro t))
         "{")
   (append-map (lambda (i first?)
                 (append
                  (list "    {")
                  (for/list ([f (in-list (table-fields t))])
                    (if first?
                        (commented (render-field m s i f) (field-name f) "        ")
                        (format "        ~a," (render-field m s i f))))
                  (list "    },")))
               entries
               (build-list (length entries) (lambda (k) (= k 0))))
   (list "};")))

(define (render-root m)
  (define s (schema-of (module-config-name m)))
  (define r (schema-root s))
  (if (not r) '()
      (append
       (for/list ([f (in-list (root-fields r))]
                 #:when (eq? (first (root-field-spec f)) 'buffer))
         (define p (second (root-field-spec f)))
         (format "static uint8 ~a[~a];" (format "~aStorage" (root-field-c f)) (macro-name (parameter-of s p))))
       (list "/* Top level configuration. */"
             (format "const ~a ~a =" (root-c-type r) (root-c-name r))
             "{")
       (for/list ([f (in-list (root-fields r))])
         (define spec (root-field-spec f))
         (commented (match spec
                      [(list 'scalar p) (render-value (parameter-of s p) (value-of s m (parameter-of s p)))]
                      [(list 'count t) (table-count-macro (table-of s t))]
                      [(list 'table t)
                       (if (null? (instances-of m (table-name (table-of s t))))
                           "0"
                           (table-c-array (table-of s t)))]
                      [(list 'buffer p) (format "~aStorage" (root-field-c f))])
                    (match (car spec)
                      ['scalar (cadr spec)]
                      ['count (format "~a (count)" (cadr spec))]
                      ['table (format "~a (array)" (cadr spec))]
                      ['buffer (format "~a (array)" (cadr spec))])))
       (list "};"))))

;; The text of <Module>_Cfg.c for one module section.
(define (render-source m)
  (define s (schema-of (module-config-name m)))
  (define base (symbol->string (module-config-name m)))
  (define lines
    (append
     (list "/* Generated by casting. Do not edit. */"
           (format "#include \"~a.h\"" base)
           (format "#include \"~a_Cfg.h\"" base))
     (for/list ([h (in-list (module-config-headers m))])
       (format "#include \"~a\"" h))
     (list "")
     (append-map (lambda (t) (append (render-table m t) (list "")))
                  (filter (lambda (t) (and (table-c-array t)
                                            (not (null? (instances-of m (table-name t))))))
                          (schema-tables s)))
     (render-root m)))
  (string-append (string-join lines "\n") "\n"))

;; Writes the two files of one module section into a directory. Returns the
;; list of written paths.
(define (generate-module m directory)
  (define base (symbol->string (module-config-name m)))
  (define header (build-path directory (format "~a_Cfg.h" base)))
  (define source (build-path directory (format "~a_Cfg.c" base)))
  (with-output-to-file header (lambda () (display (render-header m))) #:exists 'replace)
  (with-output-to-file source (lambda () (display (render-source m))) #:exists 'replace)
  (list header source))
