; blueprint/schema.rkt
;
; Parameter schema of the configured modules. A parameter definition fixes
; the C macro name, the type, the default value and the range of one
; configuration parameter of a module of the chassis stack. The
; definitions here are the single source of truth for both validation and
; code generation.
;
; Types:
;   (boolean <default>)                   #t or #f
;   (integer <default> <min> <max>)       exact integer within the range
;   (enum <default> (macro value) ...)    one of the listed symbols
;   (string <default>)                    non-empty string
;
; For an enum each variant is a pair of the C macro name and the symbol
; used in the configuration file. The default value is used when the
; configuration file omits the parameter.

#lang racket/base

(require racket/contract
         racket/format
         racket/list
         racket/match)

(provide (struct-out parameter)
         (struct-out schema)
         module-names
         schema-of
         check-value
         default-of
         parameter-names
         parameter-of
         enum-macro
         macro-name)

;; name: the symbol used in configuration files
;; macro: the C macro name written into <Module>_Cfg.h
;; type: see the header comment
;; default: the value used when the parameter is omitted
(struct parameter (name macro type default) #:transparent)
(struct schema (module parameters) #:transparent)

(define (boolean-parameter name macro default)
  (parameter name macro '(boolean) default))

(define (integer-parameter name macro default lo hi)
  (parameter name macro `(integer ,lo ,hi) default))

(define (enum-parameter name macro default . variants)
  (parameter name macro `(enum ,@variants) default))

(define (string-parameter name macro default)
  (parameter name macro '(string) default))

(define (variant-symbol v) (second v))
(define (variant-macro v) (first v))

;; Module Can: driver configuration shared by all controllers. Controller
;; and channel tables follow in a later stage.
(define can-schema
  (schema 'Can
          (list
           (boolean-parameter 'CanDevErrorDetect "CAN_DEV_ERROR_DETECT" #f)
           (boolean-parameter 'CanVersionInfoApi "CAN_VERSION_INFO_API" #f)
           (enum-parameter 'CanMultiCore "CAN_MULTI_CORE" 'NONE
                            '("CAN_MULTI_CORE_NONE" NONE)
                            '("CAN_MULTI_CORE_MAIN_CORE" MAIN_CORE)
                            '("CAN_MULTI_CORE_SECONDARY_CORE" SECONDARY_CORE))
           (boolean-parameter 'CanStatusControlMode "CAN_STATUS_CONTROL_MODE" #f))))

;; Module Dcm: diagnostic communication manager.
(define dcm-schema
  (schema 'Dcm
          (list
           (boolean-parameter 'DcmDevErrorDetect "DCM_DEV_ERROR_DETECT" #t)
           (integer-parameter 'DcmDslDiagReqTimeoutMs "DCM_DSL_DIAG_REQ_TIMEOUT_MS" 50 1 65535)
           (integer-parameter 'DcmDslDiagResTimeoutMs "DCM_DSL_DIAG_RES_TIMEOUT_MS" 50 1 65535)
           (boolean-parameter 'DcmVersionInfoApi "DCM_VERSION_INFO_API" #f))))

;; Module Dem: diagnostic event manager.
(define dem-schema
  (schema 'Dem
          (list
           (boolean-parameter 'DemDevErrorDetect "DEM_DEV_ERROR_DETECT" #t)
           (integer-parameter 'DemMaxEventEntries "DEM_MAX_EVENT_ENTRIES" 32 1 255)
           (enum-parameter 'DemClearBehavior "DEM_CLEAR_BEHAVIOR" 'CLEAR_ALL_EVENTS
                            '("DEM_CLEAR_ALL_EVENTS" CLEAR_ALL_EVENTS)
                            '("DEM_CLEAR_SINGLE_EVENT" CLEAR_SINGLE_EVENT)))))

(define schemas (list can-schema dcm-schema dem-schema))

;; Names of all modules that can be configured.
(define (module-names)
  (map schema-module schemas))

;; Returns the schema of one module or #f.
(define (schema-of module)
  (findf (lambda (s) (eq? (schema-module s) module)) schemas))

;; Returns the definition of one parameter or #f.
(define (parameter-of s name)
  (findf (lambda (p) (eq? (parameter-name p) name)) (schema-parameters s)))

;; Returns the C macro name of one parameter.
(define (macro-name p)
  (parameter-macro p))

;; Returns the default value of one parameter.
(define (default-of s name)
  (parameter-default (or (parameter-of s name)
                         (error 'blueprint "unknown parameter ~a in module ~a" name (schema-module s)))))

;; Names of all parameters of a schema.
(define (parameter-names s)
  (map parameter-name (schema-parameters s)))

;; Returns the C macro of an enum variant.
(define (enum-macro p value)
  (variant-macro (or (findf (lambda (v) (eq? (variant-symbol v) value)) (cdr (parameter-type p)))
                     (error 'blueprint "~a is not a variant of ~a" value (parameter-name p)))))

;; Returns a list of problem strings for one value of one parameter.
(define (check-value p value)
  (define name (parameter-name p))
  (match (parameter-type p)
    [(list 'boolean)
     (if (boolean? value) '() (list (format "~a: expected #t or #f, got ~s" name value)))]
    [(list 'integer lo hi)
     (if (and (exact-integer? value) (<= lo value hi))
         '()
         (list (format "~a: expected an integer in [~a, ~a], got ~s" name lo hi value)))]
    [(list-rest 'enum variants)
     (if (findf (lambda (v) (eq? (variant-symbol v) value)) variants)
         '()
         (list (format "~a: expected one of ~a, got ~s" name (map variant-symbol variants) value)))]
    [(list 'string)
     (if (and (string? value) (> (string-length value) 0))
         '()
         (list (format "~a: expected a non-empty string, got ~s" name value)))]
    [else (list (format "~a: unknown type ~s" name (parameter-type p)))]))
