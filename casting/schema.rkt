; casting/schema.rkt
;
; Configuration schema of the modules of the chassis stack. Everything the
; tool knows about a module is declared here once: the scalar parameters,
; the tables of configurable instances (channels, N-SDUs, ...) and the
; root configuration structure that ties them together. Validation, code
; generation and the `explain` operation all read these definitions.
;
; Scalar parameter types:
;   (boolean <default>)                   #t or #f
;   (integer <default> <min> <max>)       exact integer within the range
;   (enum <default> (macro value) ...)    one of the listed symbols
;   (string <default>)                    non-empty string
;   (expression <default>)                C text written verbatim
;
; Table field types:
;   (integer <min> <max>)                 exact integer within the range
;   (enum (macro value) ...)              one of the listed symbols
;   (identifier)                          C identifier or non-negative integer
;   (reference <table>)                   name of an instance of that table
;
; A field with a default may be omitted in a configuration file; a field
; whose default is #f is required; a field whose default is (void) may be
; omitted and has no value of its own (rendered as zero). The C side of a table is the struct type of the
; module, the array that holds the instances and the macro prefix of the
; identifiers towards the upper layer.

#lang racket/base

(require racket/contract
         racket/format
         racket/list
         racket/match
         racket/string)

(provide (struct-out parameter)
         (struct-out field)
         (struct-out table)
         (struct-out root-field)
         (struct-out root)
         (struct-out schema)
         make-schema
         module-names
         schema-of
         table-of
         field-of
         check-type
         check-value
         default-of
         parameter-names
         parameter-of
         enum-macro
         macro-name
         type->string
         parameter-type->string
         c-identifier?
         suggest)

;; name: the symbol used in configuration files
;; macro: the C macro name written into <Module>_Cfg.h
;; type: see the header comment
;; default: the value used when the parameter is omitted
;; doc: one sentence explaining the parameter to the person configuring
(struct parameter (name macro type default doc) #:transparent)

;; One column of a table: the configuration name, the C struct member, the
;; type (see the header comment), the default (#f when required) and the
;; meaning.
(struct field (name c type default doc) #:transparent)

;; name: the word that starts an instance in a configuration file
;; c-type: the C struct type of one instance
;; c-array: the C array holding the instances
;; id-prefix: macro prefix of the identifier of one instance (CANTP_CHANNEL)
;; count-macro: macro with the number of instances (CANTP_CHANNEL_COUNT)
;; check: optional (fields instance-names -> list of messages) for rules
;;        that span several fields or instances; fields is the association
;;        list of the configured values, instance-names the pairs of table
;;        and name of every instance of the module
;; doc: one sentence explaining the table
(struct table (name c-type c-array id-prefix count-macro fields check doc)
  #:transparent)

;; One member of the root structure: the C member name and where its value
;; comes from: (scalar <Parameter>), (count <table>) or (table <table>).
(struct root-field (c spec) #:transparent)

;; The structure the module is initialised with.
(struct root (c-type c-name fields) #:transparent)

;; module: the module name
;; parameters: list of parameter
;; tables: list of table
;; root: root or #f
;; includes: headers the generated header includes besides Std_Types.h
(struct schema (module parameters tables root includes) #:transparent)

(define (make-schema module parameters
                     #:tables [tables '()]
                     #:root [root #f]
                     #:includes [includes '()])
  (schema module parameters tables root includes))

;; ------------------------------------------------------------ constructors

(define (boolean-parameter name macro default doc)
  (parameter name macro '(boolean) default doc))

(define (integer-parameter name macro default lo hi doc)
  (parameter name macro `(integer ,lo ,hi) default doc))

(define (enum-parameter name macro default doc . variants)
  (parameter name macro `(enum ,@variants) default doc))

(define (string-parameter name macro default doc)
  (parameter name macro '(string) default doc))

(define (expression-parameter name macro default doc)
  (parameter name macro '(expression) default doc))

(define (boolean-field name c default doc)
  (field name c '(boolean) default doc))

(define (integer-field name c default lo hi doc)
  (field name c `(integer ,lo ,hi) default doc))

(define (enum-field name c default doc . variants)
  (field name c `(enum ,@variants) default doc))

(define (identifier-field name c default doc)
  (field name c '(identifier) default doc))

(define (reference-field name c table default doc)
  (field name c `(reference ,table) default doc))

(define (variant-symbol v) (second v))
(define (variant-macro v) (first v))

;; ------------------------------------------------------------ modules

;; Module Can: driver configuration shared by all controllers. Controller
;; and channel tables follow in a later stage.
(define can-schema
  (make-schema
   'Can
   (list
    (boolean-parameter 'CanDevErrorDetect "CAN_DEV_ERROR_DETECT" #f
                      "Report development errors of the CAN driver.")
    (boolean-parameter 'CanVersionInfoApi "CAN_VERSION_INFO_API" #f
                       "Provide Can_GetVersionInfo.")
    (enum-parameter 'CanMultiCore "CAN_MULTI_CORE" 'NONE
                    "Core that runs the CAN driver."
                    '("CAN_MULTI_CORE_NONE" NONE)
                    '("CAN_MULTI_CORE_MAIN_CORE" MAIN_CORE)
                    '("CAN_MULTI_CORE_SECONDARY_CORE" SECONDARY_CORE))
    (boolean-parameter 'CanStatusControlMode "CAN_STATUS_CONTROL_MODE" #f
                       "Switch controllers between started, stopped and sleep with Can_SetControllerMode."))))

;; Module CanTp: transport layer (ISO 15765-2). One channel carries the
;; N-SDUs that point to it; the receive and transmit lists are ordered as
;; written, which fixes the identifiers towards PduR.
(define (channel-problems fields instance-names)
  (define mode (assq 'mode fields))
  (define flow-control (assq 'flow-control fields))
  (define send-only? (and mode (eq? (cdr mode) 'send-only)))
  (cond
    [(and flow-control send-only?)
     (list "a send-only channel does not send flow control frames, so flow-control is not allowed")]
    [(and (not flow-control) (not send-only?))
     (list "field flow-control is required unless the mode is send-only")]
    [else '()]))

(define cantp-schema
  (make-schema
   'CanTp
   (list
    (boolean-parameter 'CanTpDevErrorDetect "CANTP_DEV_ERROR_DETECT" #t
                       "Report development errors of the transport layer.")
    (integer-parameter 'CanTpMaxNPduLength "CANTP_MAX_NPDU_LENGTH" 8 8 4095
                       "Longest N-SDU (user data plus protocol information) the buffers hold, in bytes.")
    (integer-parameter 'CanTpMainFunctionPeriod "CANTP_MAIN_FUNCTION_PERIOD" 10 1 255
                       "Call period of CanTp_MainFunction in milliseconds.")
    (integer-parameter 'CanTpPaddingByte "CANTP_PADDING_BYTE" #xAA 0 255
                       "Fill byte of padded frames.")
    (expression-parameter 'CanTpEnterExclusiveArea "CANTP_ENTER_EXCLUSIVE_AREA()" ""
                          "C statement(s) that enter the exclusive area protecting the channels.")
    (expression-parameter 'CanTpExitExclusiveArea "CANTP_EXIT_EXCLUSIVE_AREA()" ""
                           "C statement(s) that leave the exclusive area protecting the channels."))
   #:tables
   (list
    (table 'channel "CanTp_ChannelType" "CanTp_Channels"
           "CANTP_CHANNEL" "CANTP_CHANNEL_COUNT"
           (list
            (enum-field 'mode "CanTpChannelMode" 'send-receive
                        "Direction of the channel."
                        '("CANTP_RECEIVE_ONLY" receive-only)
                        '("CANTP_SEND_ONLY" send-only)
                        '("CANTP_SEND_RECEIVE" send-receive))
            (enum-field 'addressing "CanTpAddressFormat" 'normal
                        "Position of the protocol control information in a frame."
                        '("CANTP_NORMAL_ADDRESSING" normal)
                        '("CANTP_EXTENDED_ADDRESSING" extended)
                        '("CANTP_MIXED_ADDRESSING" mixed))
            (reference-field 'flow-control "CanTpTxFcSduId" 'tx-sdu (void)
                             "Transmit N-SDU used for flow control frames; required unless the mode is send-only.")
            (integer-field 'wft-max "CanTpWftMaxCounter" 2 0 255
                           "Flow control WAIT frames accepted while sending or sent while receiving before the transfer is aborted.")
            (integer-field 'stmin "CanTpRxSTmin" 5 0 255
                           "Minimum gap between consecutive frames this channel asks for, in milliseconds.")
            (integer-field 'block-size "CanTpRxBlockSize" 8 0 255
                           "Consecutive frames this channel accepts before sending a flow control frame; zero means no further flow control.")
            (integer-field 'n-as "CanTpNas" 100 0 65535
                            "N_As: time to confirm a sent frame, in milliseconds; zero disables the check.")
            (integer-field 'n-ar "CanTpNar" 100 0 65535
                            "N_Ar: time to confirm a sent flow control frame, in milliseconds; zero disables the check.")
            (integer-field 'n-bs "CanTpNbs" 1000 0 65535
                            "N_Bs: time to wait for a flow control frame, in milliseconds; zero disables the check.")
            (integer-field 'n-cr "CanTpNcr" 1000 0 65535
                            "N_Cr: time to wait for a consecutive frame, in milliseconds; zero disables the check."))
           channel-problems
           "Transport channel: one buffer and the timers of one connection.")
    (table 'rx-sdu "CanTp_RxNPduType" "CanTp_RxSdus"
           "CANTP_RX_SDU" "CANTP_RX_SDU_COUNT"
           (list
            (reference-field 'channel "CanTpChannel" 'channel #f
                             "Channel that processes this N-SDU.")
            (identifier-field 'frame "CanIfRxPduId" #f
                              "Receive PDU identifier of the CAN interface: a number or the macro the CanIf configuration defines for the frame.")
            (enum-field 'addressing "CanTpRxTaType" 'physical
                        "Addressing of the N-SDU."
                        '("CANTP_PHYSICAL" physical)
                        '("CANTP_FUNCTIONAL" functional))
            (integer-field 'address "CanTpRxAddress" 0 0 255
                           "Address byte expected in the frame; ignored by normal addressing.")
            (integer-field 'dlc "CanTpRxNPduDlc" 8 0 64
                            "Data length of a complete frame; zero when the bus does not pad."))
           #f
           "N-SDU the ECU receives.")
    (table 'tx-sdu "CanTp_TxNPduType" "CanTp_TxSdus"
           "CANTP_TX_SDU" "CANTP_TX_SDU_COUNT"
           (list
            (reference-field 'channel "CanTpChannel" 'channel #f
                             "Channel that processes this N-SDU.")
            (identifier-field 'frame "CanIfTxPduId" #f
                              "Transmit PDU identifier of the CAN interface: a number or the macro the CanIf configuration defines for the frame.")
            (enum-field 'addressing "CanTpTxTaType" 'physical
                        "Addressing of the N-SDU."
                        '("CANTP_PHYSICAL" physical)
                        '("CANTP_FUNCTIONAL" functional))
            (integer-field 'address "CanTpTxAddress" 0 0 255
                           "Address byte written into the frame; ignored by normal addressing.")
            (integer-field 'dlc "CanTpTxNPduDlc" 8 0 64
                            "Data length of a complete frame; zero when the bus does not pad."))
           #f
           "N-SDU the ECU sends."))
   #:root
   (root "CanTp_ConfigType" "CanTp_Configuration"
         (list (root-field "CanTpMainFunctionPeriod" '(scalar CanTpMainFunctionPeriod))
               (root-field "CanTpPaddingByte" '(scalar CanTpPaddingByte))
               (root-field "CanTpChannelCount" '(count channel))
               (root-field "CanTpRxSduCount" '(count rx-sdu))
               (root-field "CanTpTxSduCount" '(count tx-sdu))
               (root-field "CanTpChannels" '(table channel))
               (root-field "CanTpRxSdus" '(table rx-sdu))
               (root-field "CanTpTxSdus" '(table tx-sdu))))
   #:includes (list "CanTp_Types.h")))

;; Module Dcm: diagnostic communication manager.
(define dcm-schema
  (make-schema
   'Dcm
   (list
    (boolean-parameter 'DcmDevErrorDetect "DCM_DEV_ERROR_DETECT" #t
                       "Report development errors of the diagnostic stack.")
    (integer-parameter 'DcmDslDiagReqTimeoutMs "DCM_DSL_DIAG_REQ_TIMEOUT_MS" 50 1 65535
                       "Time the tester has to keep sending a multi-frame request, in milliseconds.")
    (integer-parameter 'DcmDslDiagResTimeoutMs "DCM_DSL_DIAG_RES_TIMEOUT_MS" 50 1 65535
                       "Time an application needs to provide the response of an executed service, in milliseconds.")
    (boolean-parameter 'DcmVersionInfoApi "DCM_VERSION_INFO_API" #f
                       "Provide Dcm_GetVersionInfo."))))

;; Module Dem: diagnostic event manager.
(define dem-schema
  (make-schema
   'Dem
   (list
    (boolean-parameter 'DemDevErrorDetect "DEM_DEV_ERROR_DETECT" #t
                       "Report development errors of the event manager.")
    (integer-parameter 'DemMaxEventEntries "DEM_MAX_EVENT_ENTRIES" 32 1 255
                       "Number of event status records kept at the same time.")
    (enum-parameter 'DemClearBehavior "DEM_CLEAR_BEHAVIOR" 'CLEAR_ALL_EVENTS
                    "What ClearDiagnosticInformation clears."
                    '("DEM_CLEAR_ALL_EVENTS" CLEAR_ALL_EVENTS)
                    '("DEM_CLEAR_SINGLE_EVENT" CLEAR_SINGLE_EVENT)))))

(define schemas (list can-schema cantp-schema dcm-schema dem-schema))

;; ------------------------------------------------------------ queries

;; Names of all modules that can be configured.
(define (module-names)
  (map schema-module schemas))

;; Returns the schema of one module or #f.
(define (schema-of module)
  (findf (lambda (s) (eq? (schema-module s) module)) schemas))

;; Returns the table of one module that starts with a word or #f.
(define (table-of s name)
  (findf (lambda (t) (eq? (table-name t) name)) (schema-tables s)))

;; Returns the definition of one parameter or #f.
(define (parameter-of s name)
  (findf (lambda (p) (eq? (parameter-name p) name)) (schema-parameters s)))

;; Returns one field of a table or #f.
(define (field-of t name)
  (findf (lambda (f) (eq? (field-name f) name)) (table-fields t)))

;; Returns the C macro name of one parameter.
(define (macro-name p)
  (parameter-macro p))

;; Returns the default value of one parameter.
(define (default-of s name)
  (parameter-default (or (parameter-of s name)
                         (error 'casting "unknown parameter ~a in module ~a" name (schema-module s)))))

;; Names of all parameters of a schema.
(define (parameter-names s)
  (map parameter-name (schema-parameters s)))

;; Returns the C macro of an enum variant.
(define (enum-macro variants value)
  (variant-macro (or (findf (lambda (v) (eq? (variant-symbol v) value)) variants)
                     (error 'casting "~a is not one of ~a" value (map variant-symbol variants)))))

;; A C identifier: a letter or underscore first, then letters, digits and
;; underscores.
(define (c-identifier? v)
  (and (symbol? v)
       (regexp-match? #px"^[A-Za-z_][A-Za-z0-9_]*$" (symbol->string v))
       #t))

;; The name among the known ones that the person most likely meant: the
;; one with the smallest edit distance, when that distance is at most two
;; and the name is not itself known. Used to turn "unknown parameter" into
;; "unknown parameter X; did you mean Y?".
(define (suggest name known)
  (define text (and (symbol? name) (string-downcase (symbol->string name))))
  (define candidates
    (for/list ([k (in-list known)]
               #:when (symbol? k)
               [d (in-value (edit-distance text (string-downcase (symbol->string k))))]
               #:when (<= d 2))
      (cons d k)))  (define best (foldl (lambda (a b) (if (or (not b) (< (car a) (car b))) a b)) #f candidates))
  (and best (cdr best)))

;; Number of single-character insertions, deletions and substitutions that
;; turn one string into the other.
(define (edit-distance a b)
  (define m (string-length a))
  (define n (string-length b))
  (define previous (list->vector (build-list (+ n 1) values)))
  (define last-row
    (for/fold ([prev previous]) ([i (in-range 1 (+ m 1))])
      (define row (make-vector (+ n 1) 0))
      (vector-set! row 0 i)
      (for ([j (in-range 1 (+ n 1))])
        (vector-set! row j
                     (min (+ (vector-ref row (- j 1)) 1)
                          (+ (vector-ref prev j) 1)
                          (+ (vector-ref prev (- j 1)) (if (char=? (string-ref a (- i 1)) (string-ref b (- j 1))) 0 1)))))
      row))
  (vector-ref last-row n))

;; A short human readable description of a type, used by the `explain`
;; operation.
(define (type->string type)
  (match type
    [(list 'boolean) "boolean"]
    [(list 'integer lo hi) (format "integer in [~a, ~a]" lo hi)]
    [(list-rest 'enum variants)
     (format "one of ~a" (string-join (map (lambda (v) (symbol->string (variant-symbol v))) variants) ", "))]
    [(list 'string) "string"]
    [(list 'expression) "C statements"]
    [(list 'identifier) "C identifier or non-negative integer"]
    [(list 'reference t) (format "name of a ~a" t)]
    [other (format "~s" other)]))

(define (parameter-type->string p)
  (type->string (parameter-type p)))

;; Returns a list of problem messages for one value of one type. The
;; message names no field; the caller adds the module and the location.
(define (check-type type value)
  (match type
    [(list 'boolean)
     (if (boolean? value) '() (list (format "expected #t or #f, got ~s" value)))]
    [(list 'integer lo hi)
     (if (and (exact-integer? value) (<= lo value hi))
         '()
         (list (format "expected an integer in [~a, ~a], got ~s" lo hi value)))]
    [(list-rest 'enum variants)
     (if (findf (lambda (v) (eq? (variant-symbol v) value)) variants)
         '()
         (list (format "expected one of ~a, got ~s" (map variant-symbol variants) value)))]
    [(list 'string)
     (if (and (string? value) (> (string-length value) 0))
         '()
         (list (format "expected a non-empty string, got ~s" value)))]
    [(list 'expression)
     (if (string? value) '() (list (format "expected a string with C statements, got ~s" value)))]
    [(list 'identifier)
     (if (or (c-identifier? value) (and (exact-nonnegative-integer? value)))
         '()
         (list (format "expected a C identifier or a non-negative integer, got ~s" value)))]
    [(list 'reference t)
     (if (symbol? value) '() (list (format "expected the name of a ~a, got ~s" t value)))]
    [else (list (format "unknown type ~s" type))]))

(define (check-value p value)
  (check-type (parameter-type p) value))
