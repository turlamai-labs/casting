; casting/core.rkt
;
; The operation table: every use case of the configuration tool, once.
; The command line (casting/main.rkt) and later the desktop interface and
; the MCP server are thin adapters over this table and hold no logic of
; their own.
;
; Operations:
;   version                                  the tool version
;   check      path                          validate one configuration
;   generate   path [out]                    write <Module>_Cfg.h/.c files
;   explain    [module] [parameter]         describe configurable parameters
;   set        path module parameter|table/instance/field value
;                                             change one value in place
;   diff       path other                   structural differences of two files
;
; Every handler takes a canonical map and returns an app-value or an
; app-error with a kebab-case code:
;   config-unreadable   the file cannot be read
;   config-invalid       the file is not a configuration
;   invalid-config      the configuration has problems (data: problems)
;   unknown-module       explain: no such module
;   unknown-parameter   explain: no such parameter
;   unknown-target      set: no such module, parameter, table, instance or field
;   invalid-value        set: the new value fails validation (data: problems)
;   write-failed        a file could not be written

#lang racket/base

(require racket/format
         racket/list
         racket/match
         racket/string
         racket/file
         keel/error
         keel/operation
         keel/schema
         keel/value
         "config.rkt"
         "diff.rkt"
         "edit.rkt"
         "generate.rkt"
         "schema.rkt"
         "version.rkt")

(provide casting-schema
         casting-table
         selected-modules)

;; ------------------------------------------------------------ schema

;; One problem. `line` and `column` (1-based) point at the entry in the
;; configuration file; they are absent when the problem is a module the
;; file does not contain at all.
(define ConfigProblem
  (schema-record "ConfigProblem"
                 (list (schema-field "module" String)
                       (schema-field "parameter" (optional-type String))
                       (schema-field "message" String)
                       (schema-field "line" (optional-type Int64))
                       (schema-field "column" (optional-type Int64)))))

(define ParameterDoc
  (schema-record "ParameterDoc"
                  (list (schema-field "name" String)
                        (schema-field "macro" String)
                        (schema-field "type" String)
                        (schema-field "default" String)
                        (schema-field "doc" String))))

(define ModuleDoc
  (schema-record "ModuleDoc"
                 (list (schema-field "name" String)
                       (schema-field "parameters" (list-type (reference-type "ParameterDoc")))
                       (schema-field "tables" (list-type (reference-type "TableDoc"))))))

;; One field of a table: the default is absent when the field is required.
(define FieldDoc
  (schema-record "FieldDoc"
                 (list (schema-field "name" String)
                       (schema-field "macro" String)
                       (schema-field "type" String)
                       (schema-field "default" (optional-type String))
                       (schema-field "doc" String))))

;; One table of instances: its word in the configuration file, the C array
;; it becomes and its fields.
(define TableDoc
  (schema-record "TableDoc"
                 (list (schema-field "name" String)
                       (schema-field "macro" String)
                       (schema-field "doc" String)
                       (schema-field "fields" (list-type (reference-type "FieldDoc"))))))

(define GeneratedFile
  (schema-record "GeneratedFile"
                 (list (schema-field "module" String)
                       (schema-field "header" String)
                       (schema-field "source" String))))

;; One changed entry of a configuration file: where it is after the edit
;; and the problems of the whole file afterwards.
(define EditResult
  (schema-record "EditResult"
                 (list (schema-field "path" String)
                       (schema-field "line" Int64)
                       (schema-field "column" Int64)
                       (schema-field "changed" Bool)
                       (schema-field "problems" (list-type (reference-type "ConfigProblem"))))))

;; One difference between two configurations. `field`, `before` and
;; `after` are absent where they do not apply (an added or removed instance).
(define ConfigChange
  (schema-record "ConfigChange"
                 (list (schema-field "kind" String)
                       (schema-field "module" String)
                       (schema-field "entry" String)
                       (schema-field "field" (optional-type String))
                       (schema-field "before" (optional-type String))
                       (schema-field "after" (optional-type String)))))

(define casting-schema
  (make-app-schema "casting" 1
                   #:records (list ConfigProblem ParameterDoc ModuleDoc FieldDoc TableDoc
                                    GeneratedFile EditResult ConfigChange)))

;; ------------------------------------------------------------ helpers

;; Reads a configuration or returns an app-error.
(define (load-config input)
  (with-handlers ([exn:fail:filesystem? (lambda (e)
                                          (make-app-error "config-unreadable" (exn-message e)))]
                  [exn:fail? (lambda (e)
                               (make-app-error "config-invalid" (exn-message e)))])
    (read-config (hash-ref input "path"))))

(define (problem->value p)
  (define parameter (problem-parameter p))
  (define place (problem-location p))
  (hash "module" (symbol->string (problem-module p))
        "parameter" (if parameter (symbol->string parameter) app-null)
        "message" (problem-message p)
        "line" (if place (place-line place) app-null)
        "column" (if place (+ 1 (place-column place)) app-null)))

;; The configuration document value or an app-error: unreadable, invalid
;; or with problems.
;; The modules an operation is limited to, from the \"modules\" input
;; (a comma-separated list), or #f for every module.
(define (selected-modules input)
  (define text (hash-ref input "modules" #f))
  (and text (map (lambda (s) (string->symbol (string-trim s)))
                  (filter (lambda (s) (> (string-length (string-trim s)) 0)) (string-split text ",")))))

(define (checked-config input)
  (define config (load-config input))
  (cond
    [(app-error? config) config]
    [else
     (define found (parameterize ([current-modules (selected-modules input)])
                     (problems-of config)))
     (if (null? found)
         config
         (make-app-error "invalid-config" "the configuration has problems"
                         (map problem->value found)))]))

;; ------------------------------------------------------------ operations

(define version-op
  (make-operation "version" '() String
                  #:description "Version of the configuration tool."
                  #:handler (lambda (_) casting-version)))

(define check-op
  (make-operation "check"
                  (list (schema-parameter "path" String)
                        (schema-parameter "modules" (optional-type String)))
                  (list-type (reference-type "ConfigProblem"))
                  '("config-unreadable" "config-invalid")
                  #:description "Validate one ECU configuration file. Returns the problems; an empty list means the configuration is valid. \"modules\" limits the check to a comma-separated list of modules."
                  #:handler
                  (lambda (input)
                    (define config (load-config input))
                    (if (app-error? config)
                        config
                        (parameterize ([current-modules (selected-modules input)])
                          (map problem->value (problems-of config)))))))

(define generate-op
  (make-operation "generate"
                  (list (schema-parameter "path" String)
                        (schema-parameter "out" (optional-type String))
                        (schema-parameter "modules" (optional-type String)))
                  (list-type (reference-type "GeneratedFile"))
                  '("config-unreadable" "config-invalid" "invalid-config" "write-failed")
                  #:description "Write <Module>_Cfg.h and <Module>_Cfg.c of a valid configuration into the output directory (default config/generated). \"modules\" limits the check and the generation to a comma-separated list of modules."
                  #:permission 'write
                  #:handler
                  (lambda (input)
                    (define config (checked-config input))
                    (define out (hash-ref input "out" "config/generated"))
                    (cond
                      [(app-error? config) config]
                      [else
                       (with-handlers ([exn:fail? (lambda (e)
                                                    (make-app-error "write-failed" (exn-message e)))])
                         (make-directory* out)
                         (define wanted (selected-modules input))
                         (for/list ([m (in-list (ecu-modules config))]
                                    #:when (or (not wanted) (member (module-config-name m) wanted)))
                           (define written (generate-module m out))
                           (hash "module" (symbol->string (module-config-name m))
                                 "header" (path->string (first written))
                                 "source" (path->string (second written)))))]))))

;; The configuration file spelling of a default value; #f when there is none.
(define (default->string d)
  (match d
    [(? boolean? b) (if b "#t" "#f")]
    [(? symbol? s) (symbol->string s)]
    [(? string? s) s]
    [(? exact-integer? n) (number->string n)]
    [_ #f]))

(define (parameter->doc p)
  (hash "name" (symbol->string (parameter-name p))
        "macro" (macro-name p)
        "type" (parameter-type->string p)
        "default" (or (default->string (parameter-default p)) app-null)
        "doc" (parameter-doc p)))

(define (field->doc f)
  (hash "name" (symbol->string (field-name f))
        "macro" (field-c f)
        "type" (type->string (field-type f))
        "default" (or (default->string (field-default f)) app-null)
        "doc" (field-doc f)))

(define (table->doc t)
  (hash "name" (symbol->string (table-name t))
        "macro" (table-id-prefix t)
        "doc" (table-doc t)
        "fields" (map field->doc (table-fields t))))

(define explain-op
  (make-operation "explain"
                  (list (schema-parameter "module" (optional-type String))
                        (schema-parameter "parameter" (optional-type String)))
                  (list-type (reference-type "ModuleDoc"))
                  '("unknown-module" "unknown-parameter")
                  #:description "Describe the configurable parameters of one module (default: every module) with their C macro, type, default and meaning."
                  #:handler
                  (lambda (input)
                    (define module-name (hash-ref input "module" #f))
                    (define parameter-name (hash-ref input "parameter" #f))
                    (cond
                      [(and module-name (not (schema-of (string->symbol module-name))))
                       (make-app-error "unknown-module" "no such module"
                                       (hash "module" module-name
                                             "known" (map symbol->string (module-names))))]
                      [(and module-name parameter-name
                            (not (parameter-of (schema-of (string->symbol module-name))
                                               (string->symbol parameter-name))))
                       (make-app-error "unknown-parameter" "no such parameter"
                                       (hash "module" module-name "parameter" parameter-name))]
                      [else
                       (for/list ([s (in-list (filtered-schemas module-name))])
                         (hash "name" (symbol->string (schema-module s))
                               "parameters" (for/list ([p (in-list (filtered-parameters s parameter-name))])
                                               (parameter->doc p))
                               "tables" (for/list ([t (in-list (schema-tables s))])
                                           (table->doc t))))]))))

(define (filtered-schemas module-name)
  (filter (lambda (s) (or (not module-name)
                         (string=? module-name (symbol->string (schema-module s)))))
          (map schema-of (module-names))))

(define (filtered-parameters s wanted)
  (filter (lambda (p) (or (not wanted)
                         (string=? wanted (symbol->string (parameter-name p)))))
          (schema-parameters s)))

;; ------------------------------------------------------------ editing

;; The value of an optional input, #f when absent or null.
(define (opt input key)
  (define v (hash-ref input key #f))
  (if (or (not v) (void? v)) #f v))

(define (symbol-opt input key)
  (define v (opt input key))
  (and v (string->symbol v)))

(define set-op
  (make-operation "set"
                  (list (schema-parameter "path" String)
                        (schema-parameter "module" String)
                        (schema-parameter "parameter" (optional-type String))
                        (schema-parameter "table" (optional-type String))
                        (schema-parameter "instance" (optional-type String))
                        (schema-parameter "field" (optional-type String))
                        (schema-parameter "value" String))
                  (reference-type "EditResult")
                  '("config-unreadable" "config-invalid" "unknown-target" "invalid-value" "write-failed")
                  #:description "Change one value of a configuration file in place, keeping comments and layout: module + parameter, or module + table + instance + field. The new text is validated before it is written; nothing is written when the value is rejected."
                  #:permission 'write
                  #:handler
                  (lambda (input)
                    (define path (hash-ref input "path"))
                    (define module-name (string->symbol (hash-ref input "module")))
                    (define parameter-name (symbol-opt input "parameter"))
                    (define table-name (symbol-opt input "table"))
                    (define instance-name (symbol-opt input "instance"))
                    (define field-name (symbol-opt input "field"))
                    (define raw (hash-ref input "value"))
                    (define config (load-config input))
                    (define text
                      (with-handlers ([exn:fail? (lambda (e)
                                                   (make-app-error "config-unreadable" (exn-message e)))])
                        (file->string path)))
                    (cond
                      [(app-error? config) config]
                      [(app-error? text) text]
                      [(not (or (and parameter-name (not table-name))
                                (and table-name instance-name field-name (not parameter-name))))
                       (make-app-error "unknown-target"
                                       "give module + parameter, or module + table + instance + field")]
                      [else
                       (apply-edit path config text module-name parameter-name
                                   table-name instance-name field-name raw)]))))

;; Builds the new text, validates it and writes it back when the edited
;; entry has no problem.
(define (apply-edit path config text module-name parameter-name table-name instance-name field-name raw)
  (define new-text
    (with-handlers ([exn:fail? (lambda (e)
                                 (make-app-error "unknown-target" (exn-message e)))])
      (if parameter-name
          (set-parameter config text module-name parameter-name raw)
          (set-field config text module-name table-name instance-name field-name raw))))
  (cond
    [(app-error? new-text) new-text]
    [else
     (define new-config
       (with-handlers ([exn:fail? (lambda (e)
                                   (make-app-error "config-invalid" (exn-message e)))])
         (parse-text new-text)))
     (cond
       [(app-error? new-config) new-config]
       [else
        (define found (problems-of new-config))
        (define target (or field-name parameter-name))
        (define at-target
          (filter (lambda (p)
                    (and (eq? (problem-module p) module-name)
                         (eq? (problem-parameter p) target)))
                  found))
        (cond
          [(pair? at-target)
           (make-app-error "invalid-value" "the value is not valid for this entry"
                           (map problem->value at-target))]
          [else
           (with-handlers ([exn:fail? (lambda (e)
                                        (make-app-error "write-failed" (exn-message e)))])
             (with-output-to-file path (lambda () (display new-text)) #:exists 'replace))
           (define entry (target-entry new-config module-name parameter-name
                                       table-name instance-name field-name))
           (define place (and entry (place-of new-config entry)))
           (hash "path" path
                 "line" (if place (place-line place) 1)
                 "column" (if place (+ 1 (place-column place)) 1)
                 "changed" (not (string=? text new-text))
                 "problems" (map problem->value found))])])]))

;; The edited entry of the new configuration, for its line and column.
(define (target-entry config module-name parameter-name table-name instance-name field-name)
  (define m (findf (lambda (m) (eq? (module-config-name m) module-name)) (ecu-modules config)))
  (and m
       (if parameter-name
           (assq parameter-name (module-config-values m))
           (let ([i (instance-named m table-name instance-name)])
             (and i (assq field-name (instance-fields i)))))))

(define diff-op
  (make-operation "diff"
                  (list (schema-parameter "path" String)
                        (schema-parameter "other" String))
                  (list-type (reference-type "ConfigChange"))
                  '("config-unreadable" "config-invalid" "invalid-config")
                  #:description "Structural differences between two configuration files: parameters, instances and fields, compared with their defaults applied."
                  #:handler
                  (lambda (input)
                    (define a (checked-config input))
                    (define b (checked-config (hash "path" (hash-ref input "other"))))
                    (cond
                      [(app-error? a) a]
                      [(app-error? b) b]
                      [else
                       (for/list ([c (in-list (diff-configs a b))])
                         (hash "kind" (symbol->string (change-kind c))
                               "module" (symbol->string (change-module c))
                               "entry" (change-entry c)
                               "field" (opt-string (change-field c))
                               "before" (value->text (change-before c))
                               "after" (value->text (change-after c))))]))))

(define (opt-string v)
  (if v (symbol->string v) app-null))

;; The configuration file spelling of a value; null when there is none.
(define (value->text v)
  (cond
    [(boolean? v) (if v "#t" "#f")]
    [(or (symbol? v) (string? v)) (format "~a" v)]
    [(exact-integer? v) (number->string v)]
    [else app-null]))

;; ------------------------------------------------------------ table

(define casting-table
  (make-operation-table (list version-op check-op generate-op explain-op set-op diff-op)
                        casting-schema))
