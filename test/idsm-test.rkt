; The intrusion detection system manager: the five rule tables, the
; derived rule count, the reaction callback and the rules of the fields.

#lang racket/base

(require rackunit
         racket/file
         racket/list
         racket/string
         "../casting/config.rkt"
         "../casting/generate.rkt")

;; A configuration with every module; the IdsM section is replaced by the
;; given entries.
(define (idsm-config entries)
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
                  (module Dem (event e (dtc #x123456)))
                  (module Fls)
                  (module Fee (block b (size 8)))
                  (module NvM)
                  (module Crypto)
                  (module SecOC (rx-pdu sensor (data-id #x0102) (key 0)))
                  (module IdsM ,@entries))))
    #:exists 'replace)
  (define config (read-config path))
  (delete-directory/files dir)
  config)

(define (module-of config name)
  (findf (lambda (m) (eq? (module-config-name m) name)) (ecu-modules config)))

(define (problems-of-module config name)
  (map problem->string (filter (lambda (p) (eq? (problem-module p) name)) (problems-of config))))

(define (generated-of config name)
  (define dir (make-temporary-file "casting~a" 'directory))
  (define written (generate-module (module-of config name) dir))
  (define texts (map file->string written))
  (delete-directory/files dir)
  texts)

;; Every table with one rule and a reaction function of the project.
(define full-config
  (idsm-config (list '(IdsMReaction Demo_IdsMReaction)
                    '(header "Demo_Cbk.h")
                    '(bus-off storm (controller CANIF_CONTROLLER_CANC) (max-count 3) (window 10))
                    '(unexpected-frame stray (controller CANIF_CONTROLLER_CANC) (max-count 2) (window 5))
                    '(rate diag (pdu CANIF_RX_PDU_DIAG_REQUEST_PHYSICAL) (max-count 20) (window 50))
                    '(security-access level-1 (level 1) (max-count 2) (window 20))
                    '(secoc sensor (pdu SECOC_RX_PDU_SENSOR) (max-count 3) (window 10)))))

(let* ([header (first (generated-of full-config (quote IdsM)))]
       [source (second (generated-of full-config 'IdsM))])
  (check-equal? (problems-of-module full-config 'IdsM) '())
  (check-true (string-contains? header "#define IDSM_BUS_OFF_RULE_STORM (0U)"))
  (check-true (string-contains? header "#define IDSM_RATE_RULE_DIAG (0U)"))
  (check-true (string-contains? header "#define IDSM_SECOC_RULE_SENSOR (0U)"))
  (check-true (string-contains? header "#define IDSM_RULE_COUNT (5U)"))
  (check-true (string-contains? header "#include \"IdsM_Types.h\""))
  (check-true (string-contains? source "const IdsM_ControllerRuleType IdsM_BusOffRules[IDSM_BUS_OFF_RULE_COUNT] ="))
  (check-true (string-contains? source "const IdsM_PduRuleType IdsM_RateRules[IDSM_RATE_RULE_COUNT] ="))
  (check-true (string-contains? source "const IdsM_SecurityRuleType IdsM_SecurityAccessRules[IDSM_SECURITY_ACCESS_RULE_COUNT] ="))
  (check-true (string-contains? source "const IdsM_PduRuleType IdsM_SecOCRules[IDSM_SECOC_RULE_COUNT] ="))
  ;; The reaction of the project is declared in the header the section names.
  (check-true (string-contains? source "#include \"Demo_Cbk.h\""))
  (check-true (string-contains? source "Demo_IdsMReaction"))
  ;; The identifiers of the watched objects are the macros of the other modules.
  (check-true (string-contains? source "CANIF_CONTROLLER_CANC,"))
  (check-true (string-contains? source "CANIF_RX_PDU_DIAG_REQUEST_PHYSICAL,"))
  (check-true (string-contains? source "SECOC_RX_PDU_SENSOR,")))

;; No rule at all: every count is zero, the rule count is zero, the
;; arrays are null pointers and the reaction is not written.
(let* ([config (idsm-config '())]
       [header (first (generated-of config 'IdsM))]
       [source (second (generated-of config 'IdsM))])
  (check-equal? (problems-of-module config 'IdsM) '())
  (check-true (string-contains? header "#define IDSM_RULE_COUNT (0U)"))
  (check-true (string-contains? header "#define IDSM_BUS_OFF_RULE_COUNT (0U)"))
  (check-true (string-contains? source "NULL_PTR"))
  (check-false (string-contains? source "IdsM_Test_Reaction")))

;; Rules: a required field, the ranges of the values and duplicates.
(for ([entries (list (list '(bus-off storm (max-count 3)))
                     (list '(bus-off storm (controller CANIF_CONTROLLER_CANC) (max-count 0)))
                     (list '(bus-off storm (controller CANIF_CONTROLLER_CANC) (window 0)))
                     (list '(security-access a (level 0)))
                     (list '(bus-off a (controller CANIF_CONTROLLER_CANC))
                           '(bus-off b (controller CANIF_CONTROLLER_CANC)))
                     (list '(rate a (pdu CANIF_RX_PDU_R))
                           '(rate b (pdu CANIF_RX_PDU_R))))]
      [message (list "field controller is required"
                     "expected an integer in [1, 65535]"
                     "expected an integer in [1, 65535]"
                     "expected an integer in [1, 255]"
                     "two bus-off rules watch the same controller"
                     "two rate rules watch the same PDU")])
  (define config (idsm-config entries))
  (define problems (problems-of-module config 'IdsM))
  (check-false (null? problems))
  (check-true (string-contains? (first problems) message)))
