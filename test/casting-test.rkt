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

;; A configuration whose Can section carries the given parameters on
;; top of a valid set of controllers and objects, so that only the
;; problems of those parameters remain.
(define (config-with entries)
  (define objects
    (list (instance 'controller 'c '())
          (instance 'hth 'h '((controller . c) (handle . 0) (can-id . #x7E8)))
          (instance 'hrh 'r '((controller . c) (handle . 0)))))
  (define frames
    (list (instance 'controller 'c '())
          (instance 'tx-pdu 't '((controller . c) (hth . CAN_HTH_H) (can-id . #x7E8)))
          (instance 'rx-pdu 'r '((controller . c) (hrh . CAN_HRH_R) (can-id . #x7E1)))))
  (ecu 'test (list (make-module-config 'Can entries objects)
                   (make-module-config 'CanIf '() frames)
                   (make-module-config 'PduR '()
                                   (list (instance 'route 'x '((source . canif-rx) (src-pdu . 0)
                                                              (dest-pdu . 0) (dest-module . cantp)))))
                   (make-module-config 'CanTp '() '())
                   (make-module-config 'Dcm '()
                                   (list (instance 'rx-pdu 'request '()) (instance 'tx-pdu 'response '())
                                         (instance 'protocol-row 'p '((rx-pdu . request) (tx-pdu . response)))
                                         (instance 'session 's '((id . 1)))
                                         (instance 'service 't '((sid . #x3E) (handler . Dcm_DspTesterPresent)))))
                   (make-module-config 'Dem '() (list (instance 'event 'e '((dtc . #x123456)))))
                   (make-module-config 'Fls '() '())
                   (make-module-config 'Fee '() (list (instance 'block 'b '((size . 8)))))
                   (make-module-config 'NvM '() (list (instance 'block 'b '((length . 8)))))
                   (make-module-config (quote Crypto) (quote ()) (quote ()))
                   (make-module-config (quote SecOC) (quote ()) (quote ())) 
                   (make-module-config (quote IdsM) (quote ()) (quote ())))


                   (make-hash)))


;; Reading and validating the example configuration.
(check-equal? (ecu-name (read-config example)) 'lidar-demo)
(check-equal? (map module-config-name (ecu-modules (read-config example))) (quote (Can CanIf CanTp PduR Dcm Dem Fls Fee NvM Crypto SecOC IdsM)))
(check-equal? (validate (read-config example)) '())

;; Value checks of every type.
(check-equal? (check-value (parameter 'P "P" '(boolean) #f "doc") #t) '())
(check-not-equal? (check-value (parameter 'P "P" '(boolean) #f "doc") 1) '())
(check-equal? (check-value (parameter 'P "P" '(integer 1 10) 5 "doc") 10) '())
(check-not-equal? (check-value (parameter 'P "P" '(integer 1 10) 5 "doc") 11) '())
(check-equal? (check-value (parameter 'P "P" '(enum ("P_A" A) ("P_B" B)) 'A "doc") 'B) '())
(check-not-equal? (check-value (parameter 'P "P" '(enum ("P_A" A) ("P_B" B)) 'A "doc") 'C) '())

;; Configuration problems.
(check-not-false (member "Can: unknown parameter DoesNotExist" (validate (config-with (list (cons 'DoesNotExist #t))))))
(check-not-false (member "Can: expected #t or #f, got 5" (validate (config-with (list (cons 'CanDevErrorDetect 5))))))
(check-not-false (member "Can: expected one of (NONE MAIN_CORE SECONDARY_CORE), got NOWHERE" (validate (config-with (list (cons 'CanMultiCore 'NOWHERE))))))
;; CanTp is left empty here; its problems are left out of the comparison.
(define (non-cantp problems)
  (filter (lambda (p) (not (eq? (problem-module p) (quote CanTp)))) problems))

(check-equal? (non-cantp (problems-of (config-with (quote ())))) (quote ()) "omitted parameters take their defaults")

;; Invalid configuration files are rejected when read.
(with-temp-directory
 (lambda ()
   (define bad (build-path "bad.rkt"))
   (with-output-to-file bad (lambda () (displayln "(ecu x (module Can))")))
   (check-not-equal? (validate (read-config bad)) '())))

;; Generated header: configured value, default value and enum macro.
(with-temp-directory
 (lambda ()
   (define m (make-module-config 'Can (list (cons 'CanDevErrorDetect #t) (cons 'CanMultiCore 'MAIN_CORE)) '()))
   (define written (generate-module m (current-directory)))
   (check-equal? (length written) 2)
   (define header (file->string (build-path "Can_Cfg.h")))
   (check-true (string-contains? header "#define CAN_DEV_ERROR_DETECT STD_ON"))
   (check-true (string-contains? header "#define CAN_VERSION_INFO_API STD_OFF"))
   (check-true (string-contains? header "#define CAN_MULTI_CORE CAN_MULTI_CORE_MAIN_CORE"))))