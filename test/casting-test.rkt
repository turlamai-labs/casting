#lang racket/base

(require rackunit
         racket/string
         racket/file
         racket/runtime-path
         "../casting/config.rkt"
         "../casting/generate.rkt"
         "../casting/schema.rkt")

(define-runtime-path example "../examples/lidar-demo.rkt")

(define (with-temp-directory thunk)
  (define dir (make-temporary-file "casting~a" 'directory))
  (dynamic-wind void
                (lambda () (parameterize ([current-directory dir]) (thunk)))
                (lambda () (delete-directory/files dir))))

(define (config-with entries)
  (ecu 'test (list (module-config 'Can entries)
                   (module-config 'Dcm '())
                   (module-config 'Dem '()))))

;; Reading and validating the example configuration.
(check-equal? (ecu-name (read-config example)) 'lidar-demo)
(check-equal? (map module-config-name (ecu-modules (read-config example))) '(Can Dcm Dem))
(check-equal? (validate (read-config example)) '())

;; Value checks of every type.
(check-equal? (check-value (parameter 'P "P" '(boolean) #f "doc") #t) '())
(check-not-equal? (check-value (parameter 'P "P" '(boolean) #f "doc") 1) '())
(check-equal? (check-value (parameter 'P "P" '(integer 1 10) 5 "doc") 10) '())
(check-not-equal? (check-value (parameter 'P "P" '(integer 1 10) 5 "doc") 11) '())
(check-equal? (check-value (parameter 'P "P" '(enum ("P_A" A) ("P_B" B)) 'A "doc") 'B) '())
(check-not-equal? (check-value (parameter 'P "P" '(enum ("P_A" A) ("P_B" B)) 'A "doc") 'C) '())

;; Configuration problems.
(check-not-equal? (validate (config-with (list (cons 'DoesNotExist #t)))) '())
(check-not-equal? (validate (config-with (list (cons 'CanDevErrorDetect 5)))) '())
(check-not-equal? (validate (config-with (list (cons 'CanMultiCore 'NOWHERE)))) '())
(check-equal? (validate (config-with '())) '() "omitted parameters take their defaults")

;; Invalid configuration files are rejected when read.
(with-temp-directory
 (lambda ()
   (define bad (build-path "bad.rkt"))
   (with-output-to-file bad (lambda () (displayln "(ecu x (module Can))")))
   (check-not-equal? (validate (read-config bad)) '())))

;; Generated header: configured value, default value and enum macro.
(with-temp-directory
 (lambda ()
   (define m (module-config 'Can (list (cons 'CanDevErrorDetect #t) (cons 'CanMultiCore 'MAIN_CORE))))
   (define written (generate-module m (current-directory)))
   (check-equal? (length written) 2)
   (define header (file->string (build-path "Can_Cfg.h")))
   (check-true (string-contains? header "#define CAN_DEV_ERROR_DETECT STD_ON"))
   (check-true (string-contains? header "#define CAN_VERSION_INFO_API STD_OFF"))
   (check-true (string-contains? header "#define CAN_MULTI_CORE CAN_MULTI_CORE_MAIN_CORE"))))
