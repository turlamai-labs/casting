; casting/config.rkt
;
; Reading and validating an ECU configuration.
;
; A configuration file is a text file holding one s-expression:
;
;   (ecu <name>
;     (module <Module>
;       (<Parameter> <value>)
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

;; One problem of a configuration: the module (or #f for the file), the
;; parameter (or #f when the module itself is the problem) and a message.
(struct problem (module parameter message) #:transparent)

(provide (struct-out ecu)
         (struct-out module-config)
         (struct-out problem)
         read-config
         problems-of
         validate
         problem->string)

;; One module section: the module name and its parameter values.
(struct module-config (name values) #:transparent)

;; The whole configuration: the ECU name and the module sections.
(struct ecu (name modules) #:transparent)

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

(define (parse-section section)
  (match section
    [(list 'module name entries ...)
     (module-config name (map parse-entry entries))]
    [else (error 'casting "expected (module <Name> ...), got ~s" section)]))

(define (parse-entry entry)
  (match entry
    [(list name value) (cons name value)]
    [else (error 'casting "expected (<Parameter> <value>), got ~s" entry)]))

;; Reads and parses a configuration file.
(define (read-config path)
  (parse (read-syntax-of path)))

;; Returns a list of problems: unknown modules, unknown parameters,
;; missing modules, type errors and range errors. An empty list means the
;; configuration is valid.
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
  (define names (map car (module-config-values m)))
  (append
   (for/list ([n (in-list names)] #:unless (parameter-of s n))
     (problem name n (format "unknown parameter ~a" n)))
   (for/list ([n (in-list names)] #:when (> (count (lambda (x) (eq? x n)) names) 1))
     (problem name n (format "parameter ~a is given more than once" n)))
   (append-map (lambda (entry)
                 (define p (parameter-of s (car entry)))
                 (if p
                     (for/list ([message (in-list (check-value p (cdr entry)))])
                       (problem name (car entry) message))
                     '()))
               (module-config-values m))))
