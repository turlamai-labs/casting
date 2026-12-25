; Configuration tables: the flash driver, the EEPROM emulation and the
; NVRAM manager, their generated files and the rules that guard them.

#lang racket/base

(require racket/string
         rackunit
         racket/file
         "../casting/config.rkt"
         "../casting/generate.rkt")

;; A configuration with every module; the three storage sections are
;; replaced by the given entries.
(define (storage-config fls fee nvm)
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
                  (module Fls ,@fls)
                  (module Fee ,@fee)
                  (module NvM ,@nvm))))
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

(define fls-section '((FlsBaseAddress #x20000) (FlsTotalSize 262144) (FlsSectorSize 4096) (FlsPageSize 8) (FlsMaxWriteLength 128)))

(define fee-section '((FeeBaseAddress #x30000) (FeeRegionSize 8192) (FeeSectorCount 4) (FeeVirtualPageSize 8)
                      (block calibration (size 64))
                      (block counters (size 8))
                      (block settings (size 256))
                      (block counters-copy (size 8))))

(define nvm-section '((NvMJobEndNotification NvM_JobEnd) (NvMJobErrorNotification NvM_JobError)
                      (block calibration (length 64) (data Calibration) (writable #t))
                      (block counters (length 8) (data Counters) (init InitialCounters) (writable #t) (redundant FEE_BLOCK_COUNTERS_COPY))
                      (block settings (length 256) (data Settings))))

;; Reading: parameters, blocks and the order of the blocks.
(let ([config (storage-config fls-section fee-section nvm-section)])
  (define fee (module-of config 'Fee))
  (define nvm (module-of config 'NvM))
  (check-equal? (map instance-name (module-config-instances fee)) '(calibration counters settings counters-copy))
  (check-equal? (cdr (assq 'size (instance-fields (car (module-config-instances fee))))) 64)
  (check-equal? (map instance-name (module-config-instances nvm)) '(calibration counters settings))
  (check-equal? (cdr (assq 'redundant (instance-fields (cadr (module-config-instances nvm))))) 'FEE_BLOCK_COUNTERS_COPY)
  (check-false (assq (quote writable) (instance-fields (caddr (module-config-instances nvm))))))

;; Rules: a block needs its size, and a size is checked against its range.
(check-not-false (member "Fee: field size is required"
                         (problems-of-module (storage-config fls-section '((block bad)) nvm-section) 'Fee)))
(check-not-false (member "Fls: expected an integer in [1, 1048576], got 0"
                         (problems-of-module (storage-config '((FlsSectorSize 0)) fee-section nvm-section) 'Fls)))

;; Generated files: the macros, the arrays and the roots.
(define fls-files (generated-of (storage-config fls-section fee-section nvm-section) 'Fls))
(check-true (string-contains? (car fls-files) "#define FLS_TOTAL_SIZE (262144U)"))
(check-true (string-contains? (car fls-files) "#define FLS_BASE_ADDRESS (0x20000U)"))
(check-true (string-contains? (cadr fls-files) "const Fls_ConfigType Fls_Configuration ="))

(define fee-files (generated-of (storage-config fls-section fee-section nvm-section) 'Fee))
(check-true (string-contains? (car fee-files) "#define FEE_BLOCK_COUNT (4U)"))
(check-true (string-contains? (car fee-files) "#define FEE_BLOCK_COUNTERS_COPY (4U)"))
(check-true (string-contains? (car fee-files) "#define FEE_VIRTUAL_PAGE_SIZE (8U)"))
(check-true (string-contains? (cadr fee-files) "const Fee_BlockConfigType FeeBlocks[FEE_BLOCK_COUNT] ="))
(check-true (string-contains? (cadr fee-files) "FeeBlocks,"))

(define nvm-files (generated-of (storage-config fls-section fee-section nvm-section) 'NvM))
(check-true (string-contains? (car nvm-files) "#define NVM_BLOCK_COUNT (3U)"))
(check-true (string-contains? (car nvm-files) "#define NVM_BLOCK_SETTINGS (3U)"))
(check-true (string-contains? (car nvm-files) "#define NVM_JOB_END_NOTIFICATION NvM_JobEnd"))
(check-true (string-contains? (cadr nvm-files) "const NvM_BlockDescriptorType NvMBlocks[NVM_BLOCK_COUNT] ="))
(check-true (string-contains? (cadr nvm-files) "(2U),"))
(check-true (string-contains? (cadr nvm-files) "FEE_BLOCK_COUNTERS_COPY"))
(check-true (string-contains? (cadr nvm-files) "NvM_JobEnd"))

(define too-long-nvm
  '((block calibration (length 64) (data Calibration))
    (block counters (length 32) (data Counters))))
(define two-fee-blocks
  '((block calibration (size 64))
    (block counters (size 8))))
(define three-nvm-blocks
  '((block calibration (length 64) (data Calibration))
    (block counters (length 8) (data Counters))
    (block settings (length 8) (data Settings))))
(define dangling-redundant
  '((block calibration (length 64) (data Calibration) (redundant FEE_BLOCK_NO_SUCH_BLOCK))
    (block counters (length 8) (data Counters))
    (block settings (length 8) (data Settings))))

;; Rules between NvM and Fee: same numbers, sizes and the redundant block.
(check-not-false (member "NvM: block counters is 32 bytes long but Fee block counters holds 8 bytes"
                         (problems-of-module (storage-config fls-section fee-section too-long-nvm) 'NvM)))
(check-not-false (member "NvM: block settings has number 3 but the Fee module configures only 2 block(s)"
                         (problems-of-module (storage-config fls-section two-fee-blocks three-nvm-blocks) 'NvM)))
(check-not-false (member "NvM: redundant FEE_BLOCK_NO_SUCH_BLOCK names no Fee block"
                         (problems-of-module (storage-config fls-section fee-section dangling-redundant) 'NvM)))
(check-equal? (problems-of-module (storage-config fls-section fee-section nvm-section) 'NvM) '())
