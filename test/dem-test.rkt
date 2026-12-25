; Configuration table: the Dem events, the generated files and the rules
; that guard them.

#lang racket/base

(require racket/string
         rackunit
         racket/file
         "../casting/config.rkt"
         "../casting/generate.rkt")

;; The Dem section of a configuration built from the Dcm fixture, with
;; the Dem entries replaced.
(define (dem-section entries)
  (define dir (make-temporary-file "casting~a" 'directory))
  (define path (build-path dir "config.rkt"))
  (with-output-to-file path
    (lambda ()
      (write `(ecu test
                  (module Can (controller c) (hth h (controller c) (handle 0) (can-id #x7E8)) (hrh r (controller c) (handle 0)))
                  (module CanIf (controller c) (tx-pdu t (controller c) (hth 0) (can-id #x7E8)) (rx-pdu r (controller c) (hrh 0) (can-id #x7E1)))
                  (module CanTp (channel k) (rx-sdu q (channel k) (frame 1)) (tx-sdu a (channel k) (frame 2)))
                  (module PduR)
                  (module Dcm)
                  (module Dem ,@entries) (module Fls) (module Fee (block b (size 8))) (module NvM (block b (length 8))))))
    #:exists 'replace)
  (define config (read-config path))
  (delete-directory/files dir)
  (define problems (filter (lambda (p) (eq? (problem-module p) 'Dem)) (problems-of config)))
  (values (findf (lambda (m) (eq? (module-config-name m) 'Dem)) (ecu-modules config))
          problems))

(define (messages-of entries)
  (define-values (_ problems) (dem-section entries))
  (map problem->string problems))

;; Reading: the events keep their order and their DTCs.
(let-values ([(section _) (dem-section '((event under-voltage (dtc #x123456))
                                         (event sensor-open (dtc #x123457))))])
  (define instances (module-config-instances section))
  (check-equal? (map instance-name instances) '(under-voltage sensor-open))
  (check-equal? (map (lambda (i) (cdr (assq 'dtc (instance-fields i)))) instances)
                '(#x123456 #x123457)))

;; Rules: at least one event, the DTC is a required field and is given once.
(check-not-false (member "Dem: at least one event is required" (messages-of '())))
(check-not-false (member "Dem: DTC #x123456 is given more than once"
                         (messages-of '((event a (dtc #x123456)) (event b (dtc #x123456))))))
(check-not-false (member "Dem: field dtc is required"
                         (messages-of '((event c)))))

;; Generated files: the macros of the events, the array and the root.
(define generated
  (let-values ([(section _) (dem-section '((event under-voltage (dtc #x123456))
                                          (event sensor-short (dtc #x000001))))])
    (define dir (make-temporary-file "casting~a" 'directory))
    (define written (generate-module section dir))
    (define header (file->string (car written)))
    (define source (file->string (cadr written)))
    (delete-directory/files dir)
    (cons header source)))

(check-true (string-contains? (car generated) "#define DEM_DEV_ERROR_DETECT STD_ON"))
(check-true (string-contains? (car generated) "#define DEM_EVENT_COUNT (2U)"))
(check-true (string-contains? (car generated) "#define DEM_EVENT_UNDER_VOLTAGE (0U)"))
(check-true (string-contains? (car generated) "#define DEM_EVENT_SENSOR_SHORT (1U)"))
(check-true (string-contains? (car generated) "extern const Dem_ConfigType Dem_Configuration;"))
(check-true (string-contains? (cdr generated) "const Dem_EventType DemEvents[DEM_EVENT_COUNT] ="))
(check-true (string-contains? (cdr generated) "(0x123456U),"))
(check-true (string-contains? (cdr generated) "(0x1U),"))
(check-true (string-contains? (cdr generated) "DemEvents,"))
