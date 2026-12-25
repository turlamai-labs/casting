; Configuration tables: the Dcm protocol rows, sessions, security levels,
; data identifiers and services from the example, the generated files and
; every rule that guards them.

#lang racket/base

(require rackunit
         racket/file
         racket/path
         racket/pretty
         racket/runtime-path
         racket/string
         "../casting/config.rkt"
         "../casting/generate.rkt")

(define-runtime-path example "../examples/lidar-demo.rkt")

;; Builds a configuration from Dcm entries by writing a file and reading
;; it back, so the parser is exercised as well. Returns the Dcm section and
;; the problems of the Dcm module only.
(define (dcm entries)
  (define dir (make-temporary-file "casting~a" 'directory))
  (define path (build-path dir "config.rkt"))
  (with-output-to-file path
    (lambda ()
      (write `(ecu test
                  (module Can (controller c) (hth h (controller c) (handle 0) (can-id #x7E8)) (hrh r (controller c) (handle 0)))
                  (module CanIf (controller c) (tx-pdu t (controller c) (hth 0) (can-id #x7E8)) (rx-pdu r (controller c) (hrh 0) (can-id #x7E1)))
                  (module CanTp (channel k) (rx-sdu q (channel k) (frame 1)) (tx-sdu a (channel k) (frame 2)))
                  (module PduR)
                  (module Dcm ,@entries)
                  (module Dem (event e (dtc #x123456))) (module Fls) (module Fee (block b (size 8))) (module NvM (block b (length 8))))))
    #:exists 'replace)
  (define config (read-config path))
  (delete-directory/files dir)
  (define problems (filter (lambda (p) (eq? (problem-module p) 'Dcm)) (problems-of config)))
  (values (findf (lambda (m) (eq? (module-config-name m) 'Dcm)) (ecu-modules config))
          problems))

(define (messages-of entries)
  (define-values (_ problems) (dcm entries))
  (map problem->string problems))

(define valid-entries
  (list '(rx-pdu request)
        '(tx-pdu response)
        '(protocol-row p (rx-pdu request) (tx-pdu response) (rx-buffer-size 32))
        '(session default (id 1))
        '(session extended (id 3) (p2 20))
        '(security level-1 (level 1) (get-seed Seed) (compare-key Key))
        '(did version (number #xF190) (read Read))
        '(did secret (number #x0203) (sessions (extended)) (security (level-1)) (read ReadSecret) (write-security (level-1)) (write WriteSecret))
        '(service tester-present (sid #x3E) (min-length 2) (suppression #t) (handler Dcm_DspTesterPresent))))

;; Reading: instances keep their order, masks stay lists, booleans default.
(let-values ([(section _) (dcm valid-entries)])
  (define instances (module-config-instances section))
  (check-equal? (map instance-table instances)
                '(rx-pdu tx-pdu protocol-row session session security did did service))
  (define secret (list-ref instances 7))
  (check-equal? (assq 'sessions (instance-fields secret)) '(sessions extended))
  (check-equal? (assq 'security (instance-fields secret)) '(security level-1))
  (define row (list-ref instances 2))
  (check-false (assq 'functional (instance-fields row))))

;; A complete set of instances is valid; security and did tables may be empty.
;; The download protection parameters: the enum becomes its macro, the
;; lengths stay integers, a CMAC length outside 1..16 is a problem.
(let-values ([(section problems) (dcm (append valid-entries '((DcmDownloadProtection cmac) (DcmDownloadMacLength 12) (DcmDownloadKeyId 3) (DcmAuthCaKeyId 1) (DcmAuthTesterKeyId 5) (DcmAuthLevel 1))))])
  (check-equal? problems '())
  (define values (module-config-values section))
  (check-equal? (cdr (assq 'DcmDownloadProtection values)) 'cmac)
  (check-equal? (cdr (assq 'DcmDownloadMacLength values)) 12)
  (check-equal? (cdr (assq 'DcmDownloadKeyId values)) 3)
  (check-equal? (cdr (assq 'DcmAuthTesterKeyId values)) 5)
  (check-equal? (cdr (assq 'DcmAuthLevel values)) 1))
(check-not-false (member "Dcm: expected an integer in [1, 16], got 0" (messages-of (append valid-entries '((DcmDownloadMacLength 0))))))
(check-not-false (member "Dcm: expected an integer in [0, 7], got 9" (messages-of (append valid-entries '((DcmAuthLevel 9))))))
(check-not-false (member "Dcm: expected one of (none cmac signature), got fog" (messages-of (append valid-entries '((DcmDownloadProtection fog))))))
(check-equal? (messages-of valid-entries) '())
(check-equal? (messages-of (filter (lambda (e) (not (memq (car e) '(security did)))) valid-entries)) '())
(check-not-false (member "Dcm: at least one protocol-row is required"
                        (messages-of (filter (lambda (e) (not (eq? (car e) 'protocol-row))) valid-entries))))

;; Required fields, duplicates and references.
(check-not-false (member "Dcm: field rx-pdu is required" (messages-of '((rx-pdu r) (tx-pdu t) (protocol-row p)))))
(check-not-false (member "Dcm: field id is required" (messages-of '((session s)))))
(check-not-false (member "Dcm: field handler is required" (messages-of '((service s (sid 1))))))
(check-not-false (member "Dcm: service identifier 62 is given more than once"
                        (messages-of (list '(service a (sid #x3E) (handler H)) '(service b (sid #x3E) (handler H))))))
(check-not-false (member "Dcm: there is no rx-pdu named nowhere"
                        (messages-of '((rx-pdu r) (tx-pdu t) (protocol-row p (rx-pdu nowhere) (tx-pdu t))))))

;; Masks name sessions or security levels.
(check-not-false (member "Dcm: expected a list of default, programming, extended, all, got (flying)"
                        (messages-of '((session s (id 1)) (service x (sid 1) (handler H) (sessions (flying)))))))
(check-not-false (member "Dcm: expected a list of locked, all or level-<n>, got (level-9)"
                        (messages-of '((did d (number 1) (read R) (security (level-9)))))))
(check-equal? (messages-of (list '(rx-pdu r) '(tx-pdu t) '(protocol-row p (rx-pdu r) (tx-pdu t))
                                 '(session s (id 1)) '(service v (sid #x22) (handler H))
                                 '(did d (number 1) (read R) (security (locked level-1)))))
              '())

;; Generated files: buffers in front of the protocol rows, masks as bit
;; macros, the root structure with counts, scalars and arrays.
(define generated
  (let-values ([(section _) (dcm valid-entries)])
    (define dir (make-temporary-file "casting~a" 'directory))
    (define written (generate-module section dir))
    (define header (file->string (car written)))
    (define source (file->string (cadr written)))
    (delete-directory/files dir)
    (cons header source)))

(check-true (string-contains? (car generated) "#define DCM_MAIN_FUNCTION_PERIOD_MS (10U)"))
(check-true (string-contains? (car generated) "#define DCM_S3_SERVER_MS (5000U)"))
(check-true (string-contains? (car generated) "extern const Dcm_ConfigType Dcm_Configuration;"))
(check-true (string-contains? (cdr generated) "static uint8 DcmProtocolRows_P[32U];"))
(check-true (string-contains? (cdr generated) "static uint8 DcmTxBufferStorage[DCM_TX_BUFFER_SIZE];"))
(check-true (string-contains? (cdr generated) "DCM_SESSION_MASK_ALL,"))
(check-true (string-contains? (cdr generated) "DCM_SESSION_BIT(DCM_SESSION_EXTENDED),"))
(check-true (string-contains? (cdr generated) "DCM_SECURITY_MASK_LOCKED,"))
(check-true (string-contains? (cdr generated) "DCM_SECURITY_BIT(1U),"))
(check-true (string-contains? (cdr generated) "Dcm_DspTesterPresent,"))
(check-true (string-contains? (cdr generated) "NULL_PTR,                           /* write */"))
(let ([at (caar (regexp-match-positions "WriteSecret," (cdr generated)))])
  (check-true (string-contains? (substring (cdr generated) (- at 40) at) "DCM_SECURITY_BIT(1U)")))

;; A Dcm section without security levels and DIDs has no arrays for them
;; and null pointers in the root structure.
(define without-optional
  (let-values ([(section _) (dcm (filter (lambda (e) (not (memq (car e) '(security did)))) valid-entries))])
    (define dir (make-temporary-file "casting~a" 'directory))
    (define written (generate-module section dir))
    (define source (file->string (cadr written)))
    (delete-directory/files dir)
    source))
(check-false (string-contains? without-optional "DcmSecurityLevels["))
(check-false (string-contains? without-optional "DcmDids["))
(check-true (regexp-match? #px"0,\\s+/\\* security \\(array\\) \\*/" without-optional))

;; A section may name headers the generated source includes, for the
;; declarations of the callbacks; each one is written once, after the
;; configuration header.
(let-values ([(section problems) (dcm (append (list '(header "Diag_Cbk.h") '(header "Diag_Services.h")) valid-entries))])
  (check-equal? problems '())
  (check-equal? (module-config-headers section) '("Diag_Cbk.h" "Diag_Services.h"))
  (define dir (make-temporary-file "casting~a" 'directory))
  (define written (generate-module section dir))
  (define source (file->string (cadr written)))
  (delete-directory/files dir)
  (check-true (string-contains? source "#include \"Dcm_Cfg.h\"\n#include \"Diag_Cbk.h\"\n#include \"Diag_Services.h\"\n")))
(check-not-false (member "Dcm: header \"Diag.c\" is not a C header file name"
                        (messages-of (append (list '(header "Diag.c")) valid-entries))))
(check-not-false (member "Dcm: header Diag_Cbk.h is given more than once"
                        (messages-of (append (list '(header "Diag_Cbk.h") '(header "Diag_Cbk.h")) valid-entries))))

;; A check or a generation limited to some modules: the other sections are
;; neither checked nor reported as missing, and only the wanted files are
;; written.
(let ()
  (define dir (make-temporary-file "casting~a" 'directory))
  (define path (build-path dir "only-dcm.rkt"))
  (with-output-to-file path #:exists 'replace
    (lambda () (pretty-write `(ecu only-dcm (module Dcm ,@valid-entries)))))
  (define config (read-config path))
  (check-not-false (member "Can: module Can is missing from the configuration" (validate config)))
  (check-equal? (parameterize ([current-modules '(Dcm)]) (validate config)) '())
  (define written (parameterize ([current-modules '(Dcm)]) (generate-module (car (ecu-modules config)) dir)))
  (check-equal? (map (lambda (p) (string-append (path->string (file-name-from-path p)))) written) (list "Dcm_Cfg.h" "Dcm_Cfg.c")))

;; The "modules" input of the operations: a comma-separated list, empty
;; items ignored.
(require "../casting/core.rkt")
(check-equal? (selected-modules (hash "modules" "Dcm, Can")) '(Dcm Can))
(check-equal? (selected-modules (hash "modules" "Dcm,")) '(Dcm))
(check-false (selected-modules (hash)))

;; The fields of a row come in the order of the C structure: the buffer
;; pointer before its size.
(check-true (regexp-match? #px"DcmProtocolRows_P,[^\n]*\n[^\n]*\\(32U\\)," (cdr generated)))
