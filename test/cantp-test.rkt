; Configuration tables: the CanTp channels and N-SDUs from the example,
; the generated files and every rule that guards them.

#lang racket/base

(require rackunit
         racket/file
         racket/runtime-path
         racket/string
         "../casting/config.rkt"
         "../casting/generate.rkt")

(define-runtime-path example "../examples/lidar-demo.rkt")

;; Builds a configuration from CanTp entries by writing a file and reading
;; it back, so the parser is exercised as well. Returns the CanTp section
;; and the problems of the whole configuration.
(define (cantp entries)
  (define dir (make-temporary-file "casting~a" 'directory))
  (define path (build-path dir "config.rkt"))
  (with-output-to-file path
    (lambda ()
      (write `(ecu test
                  (module Can (controller c) (hth h (controller c) (handle 0) (can-id #x7E8)) (hrh r (controller c) (handle 0)))
                  (module CanIf (controller c) (tx-pdu t (controller c) (hth 0) (can-id #x7E8)) (rx-pdu r (controller c) (hrh 0) (can-id #x7E1)))
                  (module PduR (route x (source canif-rx) (src-pdu 0) (dest-pdu 0) (dest-module cantp)))
                  (module CanTp ,@entries)
                  (module Dcm (rx-pdu request) (tx-pdu response)
                    (protocol-row p (rx-pdu request) (tx-pdu response))
                    (session s (id 1))
                    (service t (sid #x3E) (handler Dcm_DspTesterPresent)))
                  (module Dem (event e (dtc #x123456))) (module Fls) (module Fee (block b (size 8))) (module NvM (block b (length 8))) (module Crypto) (module SecOC)
                  (module IdsM
                    (bus-off storm (controller CANIF_CONTROLLER_CANC) (max-count 3) (window 10))
                    (rate diag (pdu CANIF_RX_PDU_DIAG_REQUEST_PHYSICAL) (max-count 20) (window 50))
                    (security-access level-1 (level 1) (max-count 2) (window 20))))))



    #:exists 'replace)
  (define config (read-config path))
  (delete-directory/files dir)
  (values (findf (lambda (m) (eq? (module-config-name m) 'CanTp)) (ecu-modules config))
          (problems-of config)))

(define (messages-of entries)
  (define-values (_ problems) (cantp entries))
  (map problem->string problems))

(define (with-temp-directory thunk)
  (define dir (make-temporary-file "casting~a" 'directory))
  (dynamic-wind void
                (lambda () (parameterize ([current-directory dir]) (thunk)))
                (lambda () (delete-directory/files dir))))

;; One initialiser line: the value, then a comment naming the configured
;; field, whatever the alignment.
(define (initialiser text value name)
  (regexp-match? (pregexp (string-append (regexp-quote value) "\\s+/\\* " (regexp-quote name) " \\*/")) text))

(define diag-channel
  '(channel diag (flow-control answer) (wft-max 3)))

(define valid-entries
  (list '(channel diag (flow-control answer))
        '(rx-sdu request (channel diag) (frame 7))
        '(tx-sdu answer (channel diag) (frame CANIF_TX_DIAG_RESPONSE))))

;; Reading: instances keep their order and their fields.
(let-values ([(section _) (cantp valid-entries)])
  (define instances (module-config-instances section))
  (check-equal? (map instance-table instances) '(channel rx-sdu tx-sdu))
  (check-equal? (instance-name (cadr instances)) 'request)
  (check-equal? (assq 'frame (instance-fields (cadr instances))) '(frame . 7)))

;; A complete set of instances is valid; defaults fill the rest.
(check-equal? (messages-of valid-entries) '())

;; Unknown table, unknown field, required field, duplicate names.
(check-exn #px"unknown table conn" (lambda () (messages-of '((conn c (x 1))))))
(check-not-false (member "CanTp: unknown field speed" (messages-of (cons '(channel diag (speed 1)) valid-entries))))
(check-not-false (member "CanTp: field channel is required" (messages-of '((rx-sdu request (frame 1))))))
(check-not-false (member "CanTp: field frame is required" (messages-of '((rx-sdu request (channel diag))))))
(check-not-false (member "CanTp: the channel name diag is given more than once"
                        (messages-of (list diag-channel diag-channel))))
(check-not-false (member "CanTp: field stmin is given more than once"
                        (messages-of '((channel diag (stmin 1) (stmin 2))))))

;; Types and ranges of fields.
(check-not-false (member "CanTp: expected an integer in [0, 65535], got 70000"
                        (messages-of '((channel diag (n-as 70000))))))
(check-not-false (member "CanTp: expected one of (receive-only send-only send-receive), got both"
                        (messages-of '((channel diag (mode both))))))
(check-not-false (member "CanTp: expected a C identifier or a non-negative integer, got -1"
                        (messages-of '((rx-sdu request (channel diag) (frame -1))))))
(check-not-false (member "CanTp: expected the name of a channel, got 3"
                        (messages-of '((rx-sdu request (channel 3) (frame 1))))))

;; References must name an instance of the right table.
(check-not-false (member "CanTp: there is no channel named nowhere"
                        (messages-of '((rx-sdu request (channel nowhere) (frame 1))))))
(check-not-false (member "CanTp: there is no tx-sdu named answer"
                        (messages-of '((channel diag (flow-control answer))))))

;; Rules that span fields: flow control is required unless the channel
;; only sends, and a send-only channel has none.
(check-not-false (member "CanTp: field flow-control is required unless the mode is send-only" (messages-of '((channel diag)))))
(check-equal? (messages-of '((channel diag (mode send-only))
                              (tx-sdu answer (channel diag) (frame 1))
                              (rx-sdu request (channel diag) (frame 1))))
              '())
(check-not-false (member "CanTp: at least one channel is required" (messages-of '())))

;; Problems point at the entry in the file and name the closest known
;; name, so that an agent can fix the file without reading the schema.
(let-values ([(section problems) (cantp '((channel diag (flow-control answr))
                                          (tx-sdu answer (channel diag) (frame 1))))])
  (define dangling (findf (lambda (p) (string-contains? (problem-message p) "no tx-sdu")) problems))
  (check-equal? (place-line (problem-location dangling)) 1)
  (check-true (> (place-column (problem-location dangling)) 0))
  (check-not-false (string-contains? (problem-message dangling) "did you mean answer?")))
(let-values ([(section problems) (cantp '((channel diag (stmin 1) (stmin 2))))])
  (define duplicate (findf (lambda (p) (string-contains? (problem-message p) "more than once")) problems))
  (check-equal? (problem-parameter duplicate) 'stmin)
  (check-equal? (place-line (problem-location duplicate)) 1))
(check-not-false (member "CanTp: a send-only channel does not send flow control frames, so flow-control is not allowed"
                        (messages-of (list '(channel diag (mode send-only) (flow-control answer))
                                          '(tx-sdu answer (channel diag) (frame 1))))))

;; Generated files: sizes, identifiers, references and defaults.
(with-temp-directory
 (lambda ()
   (define-values (section _) (cantp valid-entries))
   (define m (make-module-config 'CanTp '((CanTpPaddingByte . #x55)) (module-config-instances section)))
   (generate-module m (current-directory))
   (define header (file->string (build-path "CanTp_Cfg.h")))
   (define source (file->string (build-path "CanTp_Cfg.c")))
   (check-true (string-contains? header "#include \"CanTp_Types.h\""))
   (check-true (string-contains? header "#define CANTP_PADDING_BYTE (85U)"))
   (check-true (string-contains? header "#define CANTP_DEV_ERROR_DETECT STD_ON"))
   (check-true (string-contains? header "#define CANTP_RX_SDU_COUNT (1U)"))
   (check-true (string-contains? header "#define CANTP_TX_SDU_COUNT (1U)"))
   (check-true (string-contains? header "#define CANTP_CHANNEL_DIAG (0U)"))
   (check-true (string-contains? header "#define CANTP_RX_SDU_REQUEST (0U)"))
   (check-true (string-contains? header "#define CANTP_TX_SDU_ANSWER (0U)"))
   (check-true (string-contains? header "extern const CanTp_ConfigType CanTp_Configuration;"))
   (check-true (string-contains? source "const CanTp_ChannelType CanTp_Channels[CANTP_CHANNEL_COUNT] ="))
   (check-true (initialiser source "CANTP_TX_SDU_ANSWER," "flow-control"))
   (check-true (initialiser source "CANTP_CHANNEL_DIAG," "channel"))
   (check-true (initialiser source "(7U)," "frame"))
   (check-true (initialiser source "CANIF_TX_DIAG_RESPONSE," "frame"))
   (check-true (initialiser source "CANTP_NORMAL_ADDRESSING," "addressing"))
   (check-true (initialiser source "(2U)," "wft-max"))
   (check-true (initialiser source "(5U)," "stmin"))
   (check-true (initialiser source "CANTP_RX_SDU_COUNT," "rx-sdu (count)"))
   (check-true (initialiser source "CanTp_TxSdus," "tx-sdu (array)"))))

;; A send-only channel has no flow control N-SDU: the member is zero.
(with-temp-directory
 (lambda ()
   (define-values (section _) (cantp '((channel out (mode send-only))
                                         (tx-sdu answer (channel out) (frame 1)))))
   (generate-module (make-module-config 'CanTp '() (module-config-instances section)) (current-directory))
   (define source (file->string (build-path "CanTp_Cfg.c")))
   (check-true (initialiser source "0U," "flow-control"))))

;; The example configuration generates the diagnostic connection.
(with-temp-directory
 (lambda ()
   (define m (findf (lambda (m) (eq? (module-config-name m) 'CanTp))
                    (ecu-modules (read-config example))))
   (generate-module m (current-directory))
   (define source (file->string (build-path "CanTp_Cfg.c")))
   (check-true (string-contains? source "const CanTp_RxNPduType CanTp_RxSdus[CANTP_RX_SDU_COUNT] ="))
   (check-true (string-contains? (file->string (build-path "CanTp_Cfg.h")) "#define CANTP_RX_SDU_COUNT (2U)")
                "two receive N-SDUs")
   (check-true (string-contains? source "        CANTP_FUNCTIONAL,"))
   (check-true (initialiser source "CANTP_SEND_RECEIVE," "mode"))))
