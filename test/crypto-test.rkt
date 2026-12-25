; The cryptographic service: parameters only, their defaults and the
; generated header and source.

#lang racket/base

(require rackunit
         racket/file
         racket/list
         racket/string
         "../casting/config.rkt"
         "../casting/generate.rkt")

;; A configuration with every module; the Crypto section is replaced by
;; the given entries.
(define (crypto-config entries)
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
                  (module Crypto ,@entries))))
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

;; Defaults: the AES-128 reference configuration.
(let* ([config (crypto-config '())]
       [texts (generated-of config 'Crypto)])
  (check-equal? (problems-of-module config 'Crypto) '())
  (check-true (string-contains? (first texts) "#define CRYPTO_DEV_ERROR_DETECT STD_ON"))
  (check-true (string-contains? (first texts) "#define CRYPTO_KEY_SLOT_MAX (4U)"))
  (check-true (string-contains? (first texts) "#define CRYPTO_KEY_LENGTH_MAX (16U)"))
  (check-true (string-contains? (first texts) "#define CRYPTO_ENGINE_CONTEXT_SIZE (112U)"))
  ;; No table, no root structure: the source only includes the headers.
  (check-false (string-contains? (second texts) "Configuration")))

;; Configured values.
(let* ([config (crypto-config '((CryptoKeySlotMax 8) (CryptoKeyLengthMax 32) (CryptoEngineContextSize 256) (CryptoDevErrorDetect #f)))]
       [texts (generated-of config 'Crypto)])
  (check-equal? (problems-of-module config 'Crypto) '())
  (check-true (string-contains? (first texts) "#define CRYPTO_KEY_SLOT_MAX (8U)"))
  (check-true (string-contains? (first texts) "#define CRYPTO_KEY_LENGTH_MAX (32U)"))
  (check-true (string-contains? (first texts) "#define CRYPTO_ENGINE_CONTEXT_SIZE (256U)"))
  (check-true (string-contains? (first texts) "#define CRYPTO_DEV_ERROR_DETECT STD_OFF")))

;; Rules: the key length can not be shorter than an AES-128 key, zero slots
;; and a workspace that can not hold a hash context are refused.
(for ([entries (list '((CryptoKeyLengthMax 8)) '((CryptoKeySlotMax 0)) '((CryptoEngineContextSize 2)))]
      [message (list "CryptoKeyLengthMax" "CryptoKeySlotMax" "CryptoEngineContextSize")])
  (define config (crypto-config entries))
  (define problems (filter (lambda (p) (eq? (problem-module p) (quote Crypto))) (problems-of config)))
  (check-equal? (length problems) 1)
  (check-equal? (problem-parameter (first problems)) (string->symbol message)))
