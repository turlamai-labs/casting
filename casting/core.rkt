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
;
; Every handler takes a canonical map and returns an app-value or an
; app-error with a kebab-case code:
;   config-unreadable   the file cannot be read
;   config-invalid       the file is not a configuration
;   invalid-config      the configuration has problems (data: problems)
;   unknown-module       explain: no such module
;   unknown-parameter   explain: no such parameter
;   write-failed        a generated file could not be written

#lang racket/base

(require racket/format
         racket/list
         racket/match
         racket/file
         keel/error
         keel/operation
         keel/schema
         keel/value
         "config.rkt"
         "generate.rkt"
         "schema.rkt"
         "version.rkt")

(provide casting-schema
         casting-table)

;; ------------------------------------------------------------ schema

(define ConfigProblem
  (schema-record "ConfigProblem"
                 (list (schema-field "module" String)
                       (schema-field "parameter" (optional-type String))
                       (schema-field "message" String))))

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
                       (schema-field "parameters" (list-type (reference-type "ParameterDoc"))))))

(define GeneratedFile
  (schema-record "GeneratedFile"
                 (list (schema-field "module" String)
                       (schema-field "header" String)
                       (schema-field "source" String))))

(define casting-schema
  (make-app-schema "casting" 1
                   #:records (list ConfigProblem ParameterDoc ModuleDoc GeneratedFile)))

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
  (hash "module" (symbol->string (problem-module p))
        "parameter" (and parameter (symbol->string parameter))
        "message" (problem-message p)))

;; The configuration document value or an app-error: unreadable, invalid
;; or with problems.
(define (checked-config input)
  (define config (load-config input))
  (cond
    [(app-error? config) config]
    [else
     (define found (problems-of config))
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
                  (list (schema-parameter "path" String))
                  (list-type (reference-type "ConfigProblem"))
                  '("config-unreadable" "config-invalid")
                  #:description "Validate one ECU configuration file. Returns the problems; an empty list means the configuration is valid."
                  #:handler
                  (lambda (input)
                    (define config (load-config input))
                    (if (app-error? config)
                        config
                        (map problem->value (problems-of config))))))

(define generate-op
  (make-operation "generate"
                  (list (schema-parameter "path" String)
                        (schema-parameter "out" (optional-type String)))
                  (list-type (reference-type "GeneratedFile"))
                  '("config-unreadable" "config-invalid" "invalid-config" "write-failed")
                  #:description "Write <Module>_Cfg.h and <Module>_Cfg.c of a valid configuration into the output directory (default config/generated)."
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
                         (for/list ([m (in-list (ecu-modules config))])
                           (define written (generate-module m out))
                           (hash "module" (symbol->string (module-config-name m))
                                 "header" (path->string (first written))
                                 "source" (path->string (second written)))))]))))

;; The configuration file spelling of a default value.
(define (default->string p)
  (match (parameter-default p)
    [(? boolean? b) (if b "#t" "#f")]
    [(? symbol? s) (symbol->string s)]
    [(? string? s) s]
    [other (format "~a" other)]))

(define (parameter->doc p)
  (hash "name" (symbol->string (parameter-name p))
        "macro" (macro-name p)
        "type" (type->string p)
        "default" (default->string p)
        "doc" (parameter-doc p)))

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
                                             (parameter->doc p))))]))))

(define (filtered-schemas module-name)
  (filter (lambda (s) (or (not module-name)
                         (string=? module-name (symbol->string (schema-module s)))))
          (map schema-of (module-names))))

(define (filtered-parameters s wanted)
  (filter (lambda (p) (or (not wanted)
                         (string=? wanted (symbol->string (parameter-name p)))))
          (schema-parameters s)))

;; ------------------------------------------------------------ table

(define casting-table
  (make-operation-table (list version-op check-op generate-op explain-op)
                        casting-schema))
