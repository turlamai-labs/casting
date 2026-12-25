; The secure onboard communication: the two tables, the derived buffer
; sizes, the identifier macros and the rules of the fields.

#lang racket/base

(require rackunit
         racket/file
         racket/list
         racket/string
         "../casting/config.rkt"
         "../casting/generate.rkt")

;; A configuration with every module; the SecOC section is replaced by the
;; given entries.
(define (secoc-config entries)
  (define dir (make-temporary-file "casting~a" 'directory))
  (define path (build-path dir "config.rkt"))
  (with-output-to-file path
    (lambda ()
      (write `(ecu test
                  (module Can (controller c) (hth h (controller c) (handle 0) (can-id #x7E8)) (hrh r (controller c) (handle 0)))
                  (module CanIf (controller c) (tx-pdu t (controller c) (hth 0) (can-id #x7E8)) (rx-pdu r (controller c) (hrh 0) (can-id #x7E1)))
                  (module CanTp (channel k) (rx-sdu q (channel k) (frame 1)) (tx-sdu a (channel k) (frame 2)))
                  (module PduR
                    (route secured (source secoc-tx) (src-pdu SECOC_TX_PDU_SENSOR) (dest-pdu CANIF_TX_PDU_T) (dest-module canif))
                    (route received (source canif-rx) (src-pdu CANIF_RX_PDU_R) (dest-pdu SECOC_RX_PDU_SENSOR) (dest-module secoc)))
                  (module Dcm)
                  (module Dem (event e (dtc #x123456)))
                  (module Fls)
                  (module Fee (block b (size 8)))
                  (module NvM)
                  (module Crypto)
                  (module SecOC ,@entries))))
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

(define sensor-tx
  '(tx-pdu sensor (data-id #x0102) (key 0) (freshness-length 2) (auth-length 8) (max-length 8)))

(define sensor-rx
  '(rx-pdu sensor (data-id #x0102) (key 0) (freshness-length 2) (auth-length 8) (max-length 8)))

;; One secured PDU in both directions: the identifier macros, the tables and
;; the buffer sizes derived from the longest PDU.
(let* ([config (secoc-config (list sensor-tx sensor-rx))]
       [texts (generated-of config 'SecOC)]
       [header (first texts)]
       [source (second texts)])
  (check-equal? (problems-of-module config 'SecOC) '())
  (check-true (string-contains? header "#define SECOC_TX_PDU_COUNT (1U)"))
  (check-true (string-contains? header "#define SECOC_RX_PDU_COUNT (1U)"))
  (check-true (string-contains? header "#define SECOC_TX_PDU_SENSOR (0U)"))
  (check-true (string-contains? header "#define SECOC_RX_PDU_SENSOR (0U)"))
  ;; Longest PDU plus data identifier, freshness value and authenticator.
  (check-true (string-contains? header "#define SECOC_TX_BUFFER_SIZE (28U)"))
  ;; Longest PDU plus data identifier and freshness value.
  (check-true (string-contains? header "#define SECOC_RX_BUFFER_SIZE (14U)"))
  (check-true (string-contains? header "#include \"SecOC_Types.h\""))
  (check-true (string-contains? source "const SecOC_TxPduConfigType SecOCTxPdus[SECOC_TX_PDU_COUNT] ="))
  (check-true (string-contains? source "const SecOC_RxPduConfigType SecOCRxPdus[SECOC_RX_PDU_COUNT] ="))
  ;; The data identifier is written in hexadecimal, the key slot in decimal.
  (check-true (string-contains? source "(0x102U)"))
  (check-true (string-contains? source "(0U),"))
  (check-true (string-contains? source "(8U)")))

;; Two transmit PDUs: the identifiers follow the positions, the buffer covers
;; the longer one.
(let* ([config (secoc-config (list sensor-tx
                                   '(tx-pdu long (data-id #x0103) (key 1) (freshness-length 4) (auth-length 16) (max-length 32))
                                   sensor-rx))]
       [header (first (generated-of config 'SecOC))])
  (check-equal? (problems-of-module config 'SecOC) '())
  (check-true (string-contains? header "#define SECOC_TX_PDU_SENSOR (0U)"))
  (check-true (string-contains? header "#define SECOC_TX_PDU_LONG (1U)"))
  (check-true (string-contains? header "#define SECOC_TX_PDU_COUNT (2U)"))
  (check-true (string-contains? header "#define SECOC_TX_BUFFER_SIZE (52U)")))

;; No receive PDU: the receive buffer keeps the size of its prefix and the
;; router receives a null pointer.
(let* ([config (secoc-config (list sensor-tx))]
       [texts (generated-of config 'SecOC)])
  (check-equal? (problems-of-module config 'SecOC) '())
  (check-true (string-contains? (first texts) "#define SECOC_RX_BUFFER_SIZE (6U)"))
  (check-true (string-contains? (second texts) "0,"))
  (check-true (string-contains? (second texts) "/* rx-pdu (array) */")))

;; Rules: a required field, the ranges of the lengths and the even
;; authenticator length.
(for ([entries (list '(tx-pdu missing-key (data-id 1))
                     '(tx-pdu bad-freshness (data-id 1) (key 0) (freshness-length 5) (auth-length 8) (max-length 8))
                     '(tx-pdu bad-auth (data-id 1) (key 0) (freshness-length 2) (auth-length 5) (max-length 8)))]
      [message (list "field key is required" "expected an integer in [1, 4]" "auth-length must be an even number of bytes")])
  (define config (secoc-config (list entries)))
  (define problems (problems-of-module config 'SecOC))
  (check-equal? (length problems) 1)
  (check-true (string-contains? (first problems) message)))
