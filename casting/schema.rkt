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
;   (integer <min> <max>)                 exact integer within the range, written in decimal
;   (hex <min> <max>)                     exact integer within the range, written in hexadecimal (identifiers, masks)
;   (enum (macro value) ...)              one of the listed symbols
;   (identifier)                          C identifier or non-negative integer
;   (reference <table>)                   name of an instance of that table
;   (index)                               not configured: the position of the instance in its table
;   (mask session|security)               list of session or security level names, or all
;   (buffer <field>)                      a byte array of the size of that field of the same instance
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
         max-macro
         module-names
         schema-of
         table-of
         table-may-be-empty?
         table-index-offset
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
;; c-type: the C struct type of one instance, or #f when the module has
;;         no C table for the instances yet
;; c-array: the C array holding the instances, or #f together with c-type
;;          (an identifier-only table: the configuration fixes the names and
;;          the identifiers, the module reads them through its macros)
;; id-prefix: macro prefix of the identifier of one instance (CANTP_CHANNEL)
;; count-macro: macro with the number of instances (CANTP_CHANNEL_COUNT)
;; check: optional (fields instance-names -> list of messages) for rules
;;        that span several fields or instances; fields is the association
;;        list of the configured values, instance-names the pairs of table
;;        and name of every instance of the module
;; doc: one sentence explaining the table
(struct table (name c-type c-array id-prefix count-macro fields check doc)
  #:transparent)

;; Tables a configuration may leave empty: the generator writes no array
;; for them and a null pointer into the root structure. Every other table
;; needs at least one instance.
(define (table-may-be-empty? t)
  (member (table-name t) '(security did tx-pdu rx-pdu bus-off unexpected-frame rate security-access secoc)))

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
;; derived: list of (macro spec doc); the generator writes one macro per
;; entry with a value computed from the tables, so that a buffer size never
;; disagrees with the longest instance. spec is (max <table> <field> <add>):
;; the configured value of the field of the longest instance plus add, or add
;; when the table is empty.
(struct schema (module parameters tables root includes derived) #:transparent)

(define (make-schema module parameters
                     #:tables [tables '()]
                     #:root [root #f]
                     #:includes [includes '()]
                     #:derived [derived '()])
  (schema module parameters tables root includes derived))

;; A derived macro: the longest value of a field of a table plus an offset,
;; or the number of instances of several tables (sum) when the tables may
;; all be empty and the C code needs a positive size.
(define (max-macro macro table-name field add doc)
  (list macro (list 'max table-name field add) doc))

(define (sum-macro macro table-names doc)
  (list macro (cons 'sum table-names) doc))

;; ------------------------------------------------------------ constructors

(define (boolean-parameter name macro default doc)
  (parameter name macro '(boolean) default doc))

(define (integer-parameter name macro default lo hi doc)
  (parameter name macro `(integer ,lo ,hi) default doc))

(define (enum-parameter name macro default doc . variants)
  (parameter name macro `(enum ,@variants) default doc))

(define (hex-parameter name macro default lo hi doc)
  (parameter name macro (list 'hex lo hi) default doc))

(define (identifier-parameter name macro default doc)
  (parameter name macro '(identifier) default doc))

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

(define (hex-field name c default lo hi doc)
  (field name c `(hex ,lo ,hi) default doc))

;; A mask of the diagnostic sessions (default, programming, extended, all)
;; or of the security levels (locked, level-<n>, all); the value is a list.
(define (mask-field name c kind default doc)
  (field name c (list 'mask kind) default doc))

;; A byte array the generator places in front of the table; its size is the
;; integer field of the same instance named in the type.
(define (buffer-field name c size-field doc)
  (field name c (list 'buffer size-field) (void) doc))

;; An index field with an offset: the identifier of the first instance is
;; the offset (1 for Fee and NvM blocks, whose numbers start at one).
(define (index-field name c doc [offset 0])
  (field name c (list 'index offset) (void) doc))

;; The number the identifiers of the instances of a table start with.
(define (table-index-offset t)
  (define f (findf (lambda (f) (eq? (first (field-type f)) 'index)) (table-fields t)))
  (if f (second (field-type f)) 0))

(define (reference-field name c table default doc)
  (field name c `(reference ,table) default doc))

(define (variant-symbol v) (second v))
(define (variant-macro v) (first v))

;; ------------------------------------------------------------ modules

;; Module Can: driver configuration. The controllers are listed in the
;; order of their identifiers; every hardware object names its controller,
;; so the driver finds the queue of a handle without a search.
;; A table rule: the values of the named fields together must be unique in
;; the table. The message receives the list of values of one duplicate key.
(define (duplicate-key-problems key-fields message)
  ;; A field that is not written has the default of the table, which is the
  ;; same for every instance, so a missing field compares as "default".
  (define (value-of fields n)
    (define entry (assq n fields))
    (if entry (cdr entry) 'default))
  (lambda (fields instance-names all)
    (define key (map (lambda (n) (value-of fields n)) key-fields))
    (if (> (count (lambda (other) (equal? key (map (lambda (n) (value-of other n)) key-fields))) all) 1)
        (list (message key))
        '())))


;; Messages of the duplicate key rule of the tables below.
(define (handle-problems key)
  (format "handle ~a is given more than once on controller ~a" (cadr key) (car key)))

(define (receive-id-problems key)
  (format "receive identifier ~a with mask ~a is given to more than one PDU on controller ~a"
          (cadr key) (caddr key) (car key)))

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
                       "Switch controllers between started, stopped and sleep with Can_SetControllerMode."))
   #:tables
   (list
    (table 'controller "Can_ControllerConfigType" "CanControllers"
           "CAN_CONTROLLER" "CAN_CONTROLLER_COUNT"
           (list
            (index-field 'id "CanControllerId"
                         "Identifier of the controller: the position in this list.")
            (integer-field 'baudrate "CanControllerDefaultBaudrate" 500000 1000 10000000
                           "Baud rate in bits per second, for example 500000 or 2000000 for CAN FD data phase.")
            (integer-field 'tx-queue-size "CanTxQueueSize" 8 1 255
                           "Frames the software transmit queue of this controller holds."))
           #f
           "CAN controller of the ECU.")
    (table 'hth "Can_HwObjectType" "CanHths"
           "CAN_HTH" "CAN_HTH_COUNT"
           (list
            (reference-field 'controller "CanControllerRef" 'controller #f
                             "Controller the transmit object belongs to.")
            (identifier-field 'handle "CanHandle" #f
                              "Hardware transmit handle (HTH) of the object, as the chip port numbers it.")
            (hex-field 'can-id "CanId" #f 0 #x1FFFFFFF
                       "Identifier the object sends with; bit 31 set selects an extended identifier (CAN_FD_BRS and CAN_FD_EOF flag bits of Can_IdType may be added)."))
           (duplicate-key-problems '(controller handle) handle-problems)
           "Hardware transmit object of a controller.")
    (table 'hrh "Can_HwObjectType" "CanHrhs"
           "CAN_HRH" "CAN_HRH_COUNT"
           (list
            (reference-field 'controller "CanControllerRef" 'controller #f
                             "Controller the receive object belongs to.")
            (identifier-field 'handle "CanHandle" #f
                              "Hardware receive handle (HRH) of the object, as the chip port numbers it.")
            (hex-field 'can-id "CanId" 0 0 #x1FFFFFFF
                       "Identifier the object accepts; 0 accepts every identifier the controller receives."))
           (duplicate-key-problems '(controller handle) handle-problems)
           "Hardware receive object of a controller."))
   #:root
   (root "Can_ConfigType" "Can_Configuration"
         (list (root-field "CanControllerCount" '(count controller))
               (root-field "CanHthCount" '(count hth))
               (root-field "CanHrhCount" '(count hrh))
               (root-field "CanControllers" '(table controller))
               (root-field "CanHths" '(table hth))
               (root-field "CanHrhs" '(table hrh))))
   #:includes (list "Can_Types.h")))

;; Module CanIf: the interface between the PDU router and the CAN driver.
;; The identifiers towards PduR are the positions in the transmit and
;; receive lists; the handles name the hardware objects of the Can
;; configuration, written as the macros it defines (CAN_HTH_..., CAN_HRH_...).
(define canif-schema
  (make-schema
   'CanIf
   (list
    (boolean-parameter 'CanIfDevErrorDetect "CANIF_DEV_ERROR_DETECT" #t
                       "Report development errors of the CAN interface.")
    (boolean-parameter 'CanIfVersionInfoApi "CANIF_VERSION_INFO_API" #f
                       "Provide CanIf_GetVersionInfo."))
   #:tables
   (list
    (table 'controller "CanIf_ControllerConfigType" "CanIfControllers"
           "CANIF_CONTROLLER" "CANIF_CONTROLLER_COUNT"
           (list
            (index-field 'id "CanIfControllerId"
                         "Identifier of the controller, the same one the Can driver uses: the position in this list."))
           #f
           "CAN controller the interface manages.")
    (table 'tx-pdu "CanIf_TxPduConfigType" "CanIfTxPdus"
           "CANIF_TX_PDU" "CANIF_TX_PDU_COUNT"
           (list
            (index-field 'id "CanIfTxPduId"
                         "Identifier towards PduR: the position in this list.")
            (reference-field 'controller "CanIfTxPduControllerRef" 'controller #f
                             "Controller the frame leaves on.")
            (identifier-field 'hth "CanIfTxPduHthRef" #f
                              "Transmit handle of the frame: a CAN_HTH_... macro of the Can configuration or a number.")
            (hex-field 'can-id "CanIfTxPduCanId" #f 0 #x1FFFFFFF
                       "Identifier written into the frame; the transmit object of the driver must send with the same one."))
           (duplicate-key-problems '(hth) handle-problems)
           "Frame the ECU sends.")
    (table 'rx-pdu "CanIf_RxPduConfigType" "CanIfRxPdus"
           "CANIF_RX_PDU" "CANIF_RX_PDU_COUNT"
           (list
            (index-field 'id "CanIfRxPduId"
                         "Identifier towards PduR: the position in this list.")
            (reference-field 'controller "CanIfRxPduControllerRef" 'controller #f
                             "Controller the frame arrives on.")
            (identifier-field 'hrh "CanIfRxPduHrhRef" #f
                              "Receive handle the frame arrives on: a CAN_HRH_... macro of the Can configuration or a number.")
            (hex-field 'can-id "CanIfRxPduCanId" #f 0 #x1FFFFFFF
                       "Identifier the frame is received with.")
            (hex-field 'mask "CanIfRxPduCanIdMask" #x1FFFFFFF 0 #x1FFFFFFF
                       "Bits of can-id that must match; 0x1FFFFFFF accepts one identifier, a shorter mask accepts a range."))
           (duplicate-key-problems '(controller can-id mask) receive-id-problems)
           "Frame the ECU receives."))
   #:root
   (root "CanIf_ConfigType" "CanIf_Configuration"
         (list (root-field "CanIfControllerCount" '(count controller))
               (root-field "CanIfTxPduCount" '(count tx-pdu))
               (root-field "CanIfRxPduCount" '(count rx-pdu))
               (root-field "CanIfControllers" '(table controller))
               (root-field "CanIfTxPdus" '(table tx-pdu))
               (root-field "CanIfRxPdus" '(table rx-pdu))))
   #:includes (list "CanIf_Types.h" "Can_Cfg.h")))

;; Module PduR: one routing table. The source and destination identifiers
;; are written as the macros the other modules' configurations define
;; (CANIF_RX_..., CANTP_RX_SDU_..., DCM_RX_SDU_...) or as numbers.
(define (route-problems key)
  (format "~a ~a is routed more than once" (car key) (cadr key)))

(define pdur-schema
  (make-schema
   'PduR
   (list
    (boolean-parameter 'PduRDevErrorDetect "PDUR_DEV_ERROR_DETECT" #t
                       "Report development errors of the PDU router."))
   #:tables
   (list
    (table 'route "PduR_RouteType" "PduRRoutes"
           "PDUR_ROUTE" "PDUR_ROUTE_COUNT"
           (list
            (enum-field 'source "Source" 'canif-rx
                        "Module and direction the PDU comes from."
                        '("PDUR_SOURCE_CANIF_RX" canif-rx)
                        '("PDUR_SOURCE_CANIF_TX" canif-tx)
                        '("PDUR_SOURCE_CANTP_RX" cantp-rx)
                        '("PDUR_SOURCE_CANTP_TX" cantp-tx)
                        '("PDUR_SOURCE_DOIP_RX" doip-rx)
                        '("PDUR_SOURCE_DOIP_TX" doip-tx)
                        '("PDUR_SOURCE_DCM_TX" dcm-tx)
                        '("PDUR_SOURCE_SECOC_TX" secoc-tx)
                        '("PDUR_SOURCE_SECOC_RX" secoc-rx))
            (identifier-field 'src-pdu "SrcPduId" #f
                              "Identifier the source module uses: a macro of that module's configuration or a number.")
            (identifier-field 'dest-pdu "DestPduId" #f
                              "Identifier the destination module uses: a macro of that module's configuration or a number.")
            (enum-field 'dest-module "DestModule" 'cantp
                        "Module the PDU is handed to."
                        '("PDUR_DEST_CANIF" canif)
                        '("PDUR_DEST_CANTP" cantp)
                        '("PDUR_DEST_DCM" dcm)
                        '("PDUR_DEST_DOIP" doip)
                        '("PDUR_DEST_SECOC" secoc)))
           (duplicate-key-problems '(source src-pdu) route-problems)
           "Route of one PDU from one module to another."))
   #:root
   (root "PduR_ConfigType" "PduR_Configuration"
         (list (root-field "PduRRouteCount" '(count route))
               (root-field "PduRRoutes" '(table route))))
   ;; The identifiers of the other modules are written as they are
   ;; generated, so the router configuration includes their headers.
   #:includes (list "PduR_Types.h" "CanIf_Cfg.h" "CanTp_Cfg.h" "Dcm_Cfg.h" "SecOC_Cfg.h")))

;; Module CanTp: transport layer (ISO 15765-2). One channel carries the
;; N-SDUs that point to it; the receive and transmit lists are ordered as
;; written, which fixes the identifiers towards PduR.
(define (channel-problems fields instance-names all)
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
            (index-field 'id "CanTpRxSduId"
                       "Identifier towards PduR: the position in this list.")
            (identifier-field 'frame "CanIfRxPduId" #f
                              "Receive PDU identifier of the CAN interface: a number or the macro the CanIf configuration defines for the frame.")
            (reference-field 'channel "CanTpChannel" 'channel #f
                             "Channel that processes this N-SDU.")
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
            (index-field 'id "CanTpTxSduId"
                       "Identifier towards PduR: the position in this list.")
            (identifier-field 'frame "CanIfTxPduId" #f
                              "Transmit PDU identifier of the CAN interface: a number or the macro the CanIf configuration defines for the frame.")
            (reference-field 'channel "CanTpChannel" 'channel #f
                             "Channel that processes this N-SDU.")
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
   #:includes (list "CanTp_Types.h" "CanIf_Cfg.h")))

;; Module Dcm: diagnostic communication manager. The protocol rows tie the
;; receive and transmit PDUs to buffers; sessions, security levels, data
;; identifiers and services are the tables of the service layer. Handlers
;; and callbacks are C function names the project provides (the handlers of
;; the stack are declared in Dcm_Services.h, the callbacks in Dcm_Cbk.h).
(define dcm-schema
  (make-schema
   'Dcm
   (list
    (boolean-parameter 'DcmDevErrorDetect "DCM_DEV_ERROR_DETECT" #t
                       "Report development errors of the diagnostic stack.")
    (integer-parameter 'DcmMainFunctionPeriodMs "DCM_MAIN_FUNCTION_PERIOD_MS" 10 1 1000
                       "Period of Dcm_MainFunction in milliseconds.")
    (integer-parameter 'DcmS3ServerMs "DCM_S3_SERVER_MS" 5000 100 65535
                       "Time without a request before the default session returns, in milliseconds.")
    (integer-parameter 'DcmSecurityAttemptsMax "DCM_SECURITY_ATTEMPTS_MAX" 3 1 255
                       "Wrong keys before a security level is locked.")
    (integer-parameter 'DcmTxBufferSize "DCM_TX_BUFFER_SIZE" 32 3 4095
                       "Capacity of the buffer for one response in bytes.")
    (boolean-parameter 'DcmVersionInfoApi "DCM_VERSION_INFO_API" #f
                       "Provide Dcm_GetVersionInfo.")
    (enum-parameter 'DcmDownloadProtection "DCM_DOWNLOAD_PROTECTION" 'none
                    "Protection of every block of a download (0x36): none, a truncated AES-CMAC or an ECDSA signature, checked with the key DcmDownloadKeyId."
                    '("DCM_DOWNLOAD_PROTECTION_NONE" none)
                    '("DCM_DOWNLOAD_PROTECTION_CMAC" cmac)
                    '("DCM_DOWNLOAD_PROTECTION_SIGNATURE" signature))
    (integer-parameter 'DcmDownloadMacLength "DCM_DOWNLOAD_MAC_LENGTH" 8 1 16
                       "Bytes of the AES-CMAC compared with every block, when the protection is cmac.")
    (integer-parameter 'DcmAuthCaKeyId "DCM_AUTH_CA_KEY_ID" 0 0 255
                       "Crypto key slot with the trust anchor that signs tester certificates for 0x29.")
    (integer-parameter 'DcmAuthTesterKeyId "DCM_AUTH_TESTER_KEY_ID" 0 0 255
                       "Crypto key slot the certified tester key of 0x29 is imported into; must differ from DcmAuthCaKeyId.")
    (integer-parameter 'DcmAuthLevel "DCM_AUTH_LEVEL" 0 0 7
                       "Security level a proof of ownership (0x29) grants; 0 disables the service.")
    (integer-parameter 'DcmDownloadKeyId "DCM_DOWNLOAD_KEY_ID" 0 0 255
                       "Crypto key slot that verifies the blocks of a download."))
   #:tables
   (list
    (table 'rx-pdu #f #f "DCM_RX_SDU" "DCM_RX_SDU_COUNT" '() #f
           "PDU the diagnostic manager receives, named by a protocol row.")
    (table 'tx-pdu #f #f "DCM_TX_SDU" "DCM_TX_SDU_COUNT" '() #f
           "PDU the diagnostic manager sends, named by a protocol row.")
    (table 'protocol-row "Dcm_ProtocolRowType" "DcmProtocolRows"
           "DCM_PROTOCOL_ROW" "DCM_PROTOCOL_ROW_COUNT"
           (list
            (reference-field 'rx-pdu "DcmRxPduId" 'rx-pdu #f
                             "PDU the requests of this row arrive on.")
            (reference-field 'tx-pdu "DcmTxPduId" 'tx-pdu #f
                             "PDU the answers of this row leave on.")
            (boolean-field 'functional "DcmFunctional" #f
                           "Requests are functionally addressed: only services that answer them do.")
            (buffer-field 'rx-buffer "DcmRxBuffer" 'rx-buffer-size
                          "Buffer for one request.")
            (integer-field 'rx-buffer-size "DcmRxBufferSize" 8 1 255
                           "Capacity of the buffer for one request in bytes."))
           #f
           "One connection to the tester: a receive PDU, a transmit PDU and a request buffer.")
    (table 'session "Dcm_SessionRowType" "DcmSessions"
           "DCM_SESSION_ROW" "DCM_SESSION_ROW_COUNT"
           (list
            (hex-field 'id "DcmSessionId" #f 1 255
                       "Session identifier of ISO 14229: 1 default, 2 programming, 3 extended.")
            (integer-field 'p2 "DcmP2ServerMaxMs" 50 1 65535
                           "P2 server maximum: time for the first answer, in milliseconds.")
            (integer-field 'p2-star "DcmP2StarServerMaxMs" 5000 1 65535
                           "P2* server maximum: time between answer pending answers, in milliseconds."))
           (duplicate-key-problems '(id)
                        (lambda (key) (format "session identifier ~a is given more than once" (car key))))
           "Diagnostic session with its server times.")
    (table 'security "Dcm_SecurityRowType" "DcmSecurityLevels"
           "DCM_SECURITY_LEVEL" "DCM_SECURITY_LEVEL_COUNT"
           (list
            (hex-field 'level "DcmLevel" #f 1 7
                       "Security level; 0 is locked and needs no row.")
            (integer-field 'seed-length "DcmSeedLength" 4 1 16
                           "Length of the seed in bytes.")
            (identifier-field 'get-seed "DcmGetSeed" #f
                              "C function that produces the seed.")
            (identifier-field 'compare-key "DcmCompareKey" #f
                              "C function that compares the key."))
           (duplicate-key-problems '(level)
                        (lambda (key) (format "security level ~a is given more than once" (car key))))
           "Security level with the functions that produce and check its secret.")
    (table 'did "Dcm_DidRowType" "DcmDids"
           "DCM_DID" "DCM_DID_COUNT"
           (list
            (hex-field 'number "DcmDid" #f 0 65535
                       "Data identifier.")
            (mask-field 'sessions "DcmSessionMask" 'session '(all)
                        "Sessions the identifier is readable in.")
            (mask-field 'security "DcmSecurityMask" 'security '(locked)
                        "Security levels the identifier is readable at.")
            (identifier-field 'read "DcmRead" #f
                              "C function that reads the data.")
            (mask-field 'write-sessions "DcmWriteSessionMask" 'session '(all)
                        "Sessions the identifier is writable in.")
            (mask-field 'write-security "DcmWriteSecurityMask" 'security '(locked)
                        "Security levels the identifier is writable at.")
            (identifier-field 'write "DcmWrite" 'NULL_PTR
                              "C function that writes the data; NULL_PTR for read-only data."))
           (duplicate-key-problems '(number)
                        (lambda (key) (format "data identifier ~a is given more than once" (car key))))
           "Data identifier read by service 0x22.")
    (table 'service "Dcm_ServiceRowType" "DcmServices"
           "DCM_SERVICE" "DCM_SERVICE_COUNT"
           (list
            (hex-field 'sid "DcmServiceId" #f 0 255
                       "Service identifier of ISO 14229.")
            (mask-field 'sessions "DcmSessionMask" 'session '(all)
                        "Sessions the service is enabled in.")
            (mask-field 'security "DcmSecurityMask" 'security '(all)
                        "Security levels the service are enabled at.")
            (integer-field 'min-length "DcmMinRequestLength" 1 1 255
                           "Shortest request the service accepts, including the identifier.")
            (boolean-field 'suppression "DcmSubFunctionSuppression" #f
                           "Bit 7 of the sub-function may suppress a positive response.")
            (identifier-field 'handler "DcmHandler" #f
                              "C function that handles the request."))
           (duplicate-key-problems '(sid)
                        (lambda (key) (format "service identifier ~a is given more than once" (car key))))
           "Diagnostic service enabled by the configuration."))
   #:root
   (root "Dcm_ConfigType" "Dcm_Configuration"
         (list (root-field "DcmProtocolRowCount" '(count protocol-row))
               (root-field "DcmSessionRowCount" '(count session))
               (root-field "DcmSecurityRowCount" '(count security))
               (root-field "DcmDidRowCount" '(count did))
               (root-field "DcmServiceRowCount" '(count service))
               (root-field "DcmSecurityAttemptsMax" '(scalar DcmSecurityAttemptsMax))
               (root-field "DcmS3ServerMs" '(scalar DcmS3ServerMs))
               (root-field "DcmTxBuffer" '(buffer DcmTxBufferSize))
               (root-field "DcmTxBufferSize" '(scalar DcmTxBufferSize))
               (root-field "DcmDownloadProtection" '(scalar DcmDownloadProtection))
               (root-field "DcmDownloadMacLength" '(scalar DcmDownloadMacLength))
               (root-field "DcmDownloadKeyId" '(scalar DcmDownloadKeyId))
               (root-field "DcmAuthCaKeyId" '(scalar DcmAuthCaKeyId))
               (root-field "DcmAuthTesterKeyId" '(scalar DcmAuthTesterKeyId))
               (root-field "DcmAuthLevel" '(scalar DcmAuthLevel))
               (root-field "DcmProtocolRows" '(table protocol-row))
               (root-field "DcmSessionRows" '(table session))
               (root-field "DcmSecurityRows" '(table security))
               (root-field "DcmDidRows" '(table did))
               (root-field "DcmServiceRows" '(table service))))
   #:includes (list "Dcm_Types.h" "Dcm_Services.h" "Dcm_Cbk.h")))

;; Module Dem: diagnostic event manager. One event is one DTC; the
;; identifier towards the application and the diagnostic manager is the
;; position in the event list, written as the macro DEM_EVENT_<NAME>.
(define (dtc-problems key)
  (format "DTC #x~a is given more than once" (number->string (car key) 16)))

(define dem-schema
  (make-schema
   'Dem
   (list
    (boolean-parameter 'DemDevErrorDetect "DEM_DEV_ERROR_DETECT" #t
                       "Report development errors of the event manager."))
   #:tables
   (list
    (table 'event "Dem_EventType" "DemEvents"
           "DEM_EVENT" "DEM_EVENT_COUNT"
           (list
            (hex-field 'dtc "DemDtc" #f 0 #xFFFFFF
                       "Diagnostic trouble code of the event (three bytes)."))
           (duplicate-key-problems '(dtc) dtc-problems)
           "Event with its diagnostic trouble code."))
   #:root
   (root "Dem_ConfigType" "Dem_Configuration"
         (list (root-field "DemEvents" '(table event))))
   #:includes (list "Dem_Types.h")))


;; Module Fls: the flash driver geometry. The chip port reads it at
;; Fls_Init; nothing else in the configuration refers to it.
(define fls-schema
  (make-schema
   'Fls
   (list
    (boolean-parameter 'FlsDevErrorDetect "FLS_DEV_ERROR_DETECT" #f
                       "Report development errors of the flash driver.")
    (hex-parameter 'FlsBaseAddress "FLS_BASE_ADDRESS" 0 0 #xFFFFFFFF
                   "First byte of the flash area, as the chip port numbers addresses.")
    (integer-parameter 'FlsTotalSize "FLS_TOTAL_SIZE" 65536 1 4294967295
                        "Size of the flash area in bytes; a multiple of the sector size.")
    (integer-parameter 'FlsSectorSize "FLS_SECTOR_SIZE" 1024 1 1048576
                       "Size of one erase unit in bytes.")
    (integer-parameter 'FlsPageSize "FLS_PAGE_SIZE" 8 1 4096
                       "Size of one programming unit in bytes.")
    (integer-parameter 'FlsMaxWriteLength "FLS_MAX_WRITE_LENGTH" 64 1 65536
                       "Maximum bytes of one Fls_Write."))
   #:root
   (root "Fls_ConfigType" "Fls_Configuration"
         (list (root-field "FlsBaseAddress" '(scalar FlsBaseAddress))
               (root-field "FlsTotalSize" '(scalar FlsTotalSize))
               (root-field "FlsSectorSize" '(scalar FlsSectorSize))
               (root-field "FlsPageSize" '(scalar FlsPageSize))
               (root-field "FlsMaxWriteLength" '(scalar FlsMaxWriteLength))))
   #:includes (list "Fls_Types.h")))

;; Module Fee: the EEPROM emulation. One block is one FeeBlockNumber;
;; the numbers are the positions in the list plus one (FEE_BLOCK_<NAME>).
(define fee-schema
  (make-schema
   'Fee
   (list
    (boolean-parameter 'FeeDevErrorDetect "FEE_DEV_ERROR_DETECT" #t
                       "Report development errors of the EEPROM emulation.")
    (hex-parameter 'FeeBaseAddress "FEE_BASE_ADDRESS" 0 0 #xFFFFFFFF
                   "First byte of the EEPROM region inside the flash area, as an Fls offset.")
    (integer-parameter 'FeeRegionSize "FEE_REGION_SIZE" 4096 1 4294967295
                        "Size of the EEPROM region in bytes; a multiple of the sector count.")
    (integer-parameter 'FeeSectorCount "FEE_SECTOR_COUNT" 4 2 255
                        "Sectors the region is divided into; the wear spreads over them.")
    (integer-parameter 'FeeVirtualPageSize "FEE_VIRTUAL_PAGE_SIZE" 8 8 255
                        "Unit of every write in bytes; at least 8."))
   #:tables
   (list
    (table 'block "Fee_BlockConfigType" "FeeBlocks"
           "FEE_BLOCK" "FEE_BLOCK_COUNT"
           (list
            (index-field 'number "FeeBlockNumber"
                         "Number of the block: the position in the list plus one." 1)
            (integer-field 'size "FeeBlockSize" #f 1 65532
                           "Capacity of the block in bytes."))
           #f
           "Block of the EEPROM emulation."))
   #:root
   (root "Fee_ConfigType" "Fee_Configuration"
         (list (root-field "FeeBaseAddress" '(scalar FeeBaseAddress))
               (root-field "FeeRegionSize" '(scalar FeeRegionSize))
               (root-field "FeeSectorCount" '(scalar FeeSectorCount))
               (root-field "FeeVirtualPageSize" '(scalar FeeVirtualPageSize))
               (root-field "FeeBlockCount" '(count block))
               (root-field "FeeBlocks" '(table block))))
   #:includes (list "Fee_Types.h")))

;; Module NvM: the NVRAM manager. A block is one descriptor; its Fee
;; block has the same number, so FEE_BLOCK_COUNT must cover every NvM
;; block. The RAM block, the initial values and the callbacks are C
;; identifiers the project defines.
(define nvm-schema
  (make-schema
   'NvM
   (list
    (boolean-parameter 'NvMDevErrorDetect "NVM_DEV_ERROR_DETECT" #t
                       "Report development errors of the NVRAM manager.")
    (identifier-parameter 'NvMJobEndNotification "NVM_JOB_END_NOTIFICATION" 'NULL_PTR
                          "C function called after every job that ended with NVM_REQ_OK.")
    (identifier-parameter 'NvMJobErrorNotification "NVM_JOB_ERROR_NOTIFICATION" 'NULL_PTR
                          "C function called after every job that ended with another result."))
   #:tables
   (list
    (table 'block "NvM_BlockDescriptorType" "NvMBlocks"
           "NVM_BLOCK" "NVM_BLOCK_COUNT"
           (list
            (index-field 'id "NvMNvramBlockIdentifier"
                         "Identifier of the block: the position in the list plus one." 1)
            (integer-field 'length "NvMBlockLength" #f 1 65535
                           "Bytes of the block.")
            (identifier-field 'data "NvMNvramBlockDataAddress" 'NULL_PTR
                              "C array that is the RAM block of the application; NULL_PTR when every request gives its buffer.")
            (identifier-field 'init "NvMInitData" 'NULL_PTR
                              "C array with the initial values copied at the first start; NULL_PTR for none.")
            (boolean-field 'writable "NvMWriteBlock" #f
                           "NvM_WriteBlock accepts the block.")
            (identifier-field 'redundant "NvMRedundantBlock" 0
                              "Fee block that holds the second copy: a FEE_BLOCK_... macro; 0 for none."))
           #f
           "Block of the NVRAM manager."))
   #:root
   (root "NvM_ConfigType" "NvM_Configuration"
         (list (root-field "NvMBlockCount" '(count block))
               (root-field "NvMBlocks" '(table block))
               (root-field "NvMJobEndNotification" '(scalar NvMJobEndNotification))
               (root-field "NvMJobErrorNotification" '(scalar NvMJobErrorNotification))))
   #:includes (list "NvM_Types.h" "Fee_Cfg.h")))

;; Module Crypto: the cryptographic service. The service keeps the key
;; slots and the rules, the engine (a chip security module or a software
;; library bound by the project) keeps the algorithms, so the configuration
;; is a set of parameters and no table.
(define crypto-schema
  (make-schema
   'Crypto
   (list
    (boolean-parameter 'CryptoDevErrorDetect "CRYPTO_DEV_ERROR_DETECT" #t
                       "Report development errors of the cryptographic service.")
    (integer-parameter 'CryptoKeySlotMax "CRYPTO_KEY_SLOT_MAX" 4 1 255
                        "Number of key slots of the service.")
    (integer-parameter 'CryptoKeyLengthMax "CRYPTO_KEY_LENGTH_MAX" 16 16 64
                        "Longest key a slot holds in bytes; at least the AES-128 key length.")
    (integer-parameter 'CryptoEngineContextSize "CRYPTO_ENGINE_CONTEXT_SIZE" 112 4 4096
                        "Bytes reserved for the workspace of the engine; a Crypto_Init with a larger engine fails."))))

;; The authenticator length must be even; the freshness length is bounded by
;; its range. A message names the PDU.
(define (secoc-length-problems fields instance-names all)
  (define (value n) (define e (assq n fields)) (if e (cdr e) 'default))
  (define auth (value 'auth-length))
  (if (and (number? auth) (odd? auth))
      (list "auth-length must be an even number of bytes")
      '()))

;; Module SecOC: the secure onboard communication of interface PDUs. A
;; secured I-PDU is the authentic I-PDU followed by the low bytes of a
;; freshness counter and a truncated AES-CMAC over the data identifier, the
;; full counter and the authentic I-PDU. The buffer sizes are derived from
;; the longest PDU, so they never disagree with the tables.
(define secoc-schema
  (make-schema
   'SecOC
   (list
    (boolean-parameter 'SecOCDevErrorDetect "SECOC_DEV_ERROR_DETECT" #t
                       "Report development errors of the secure onboard communication."))
   #:tables
   (list
    (table 'tx-pdu "SecOC_TxPduConfigType" "SecOCTxPdus" "SECOC_TX_PDU" "SECOC_TX_PDU_COUNT"
           (list
            (index-field 'id "SecOCTxPduId"
                         "Identifier of the transmit PDU towards the upper layer and the router: the position in the list." 0)
            (hex-field 'data-id "SecOCDataId" #f 0 65535
                       "Data identifier that enters the authenticator; the receiver must hold the same value.")
            (integer-field 'key "SecOCKeyId" #f 0 255
                           "Key slot of the crypto service that holds the authenticator key.")
            (integer-field 'freshness-length "SecOCFreshnessValueLength" 2 1 4
                           "Low bytes of the freshness counter carried in the secured I-PDU.")
            (integer-field 'auth-length "SecOCAuthInfoLength" 8 4 16
                           "First bytes of the CMAC carried as the authenticator; an even number.")
            (integer-field 'max-length "SecOCAuthPduMaxLength" 8 0 65535
                           "Longest authentic I-PDU accepted from the upper layer, in bytes."))
           secoc-length-problems
           "Secured transmit PDU of the secure onboard communication.")
    (table 'rx-pdu "SecOC_RxPduConfigType" "SecOCRxPdus" "SECOC_RX_PDU" "SECOC_RX_PDU_COUNT"
           (list
            (index-field 'id "SecOCRxPduId"
                         "Identifier of the receive PDU towards the router: the position in the list." 0)
            (hex-field 'data-id "SecOCDataId" #f 0 65535
                       "Data identifier that enters the authenticator; must match the transmitter.")
            (integer-field 'key "SecOCKeyId" #f 0 255
                           "Key slot of the crypto service that holds the authenticator key.")
            (integer-field 'freshness-length "SecOCFreshnessValueLength" 2 1 4
                           "Low bytes of the freshness counter expected in the secured I-PDU.")
            (integer-field 'auth-length "SecOCAuthInfoLength" 8 4 16
                           "First bytes of the CMAC compared; an even number.")
            (integer-field 'max-length "SecOCAuthPduMaxLength" 8 0 65535
                           "Longest authentic I-PDU accepted, in bytes."))
           secoc-length-problems
           "Secured receive PDU of the secure onboard communication."))
   #:root
   (root "SecOC_ConfigType" "SecOC_Configuration"
         (list (root-field "SecOCTxPduCount" '(count tx-pdu))
               (root-field "SecOCTxPdus" '(table tx-pdu))
               (root-field "SecOCRxPduCount" '(count rx-pdu))
               (root-field "SecOCRxPdus" '(table rx-pdu))))
   ;; The transmit buffer holds the longest authentic I-PDU plus the data
   ;; identifier, the freshness value and the truncated authenticator; a
   ;; receive buffer holds it plus the data identifier and freshness value.
   #:derived (list (max-macro "SECOC_TX_BUFFER_SIZE" 'tx-pdu 'max-length 20
                              "Longest transmit PDU plus data identifier, freshness value and authenticator.")
                   (max-macro "SECOC_RX_BUFFER_SIZE" 'rx-pdu 'max-length 6
                              "Longest receive PDU plus data identifier and freshness value."))
   #:includes (list "SecOC_Types.h")))

;; Module IdsM: the intrusion detection system manager. Every rule watches
;; one object (a controller, a receive PDU of the CAN interface, a security
;; level or a receive PDU of SecOC), allows a number of incidents in a
;; window and names the window in calls of IdsM_MainFunction. The five
;; tables may all be empty; the state of the rules is one array whose size
;; is the sum of the tables.
(define (idsm-controller-rule-fields c-prefix doc)
  (list
   (identifier-field 'controller (string-append c-prefix "ControllerId") #f
                    (string-append "Macro of the CAN interface controller the rule watches, e.g. CANIF_CONTROLLER_CANC. " doc))
   (integer-field 'max-count (string-append c-prefix "MaxCount") 3 1 65535
                  "Incidents allowed in one window; the limit raises an event.")
   (integer-field 'window (string-append c-prefix "Window") 10 1 65535
                  "Calls of IdsM_MainFunction per window; a quiet window clears the counter.")))

(define (idsm-pdu-rule-fields doc)
  (list
   (identifier-field 'pdu "IdsMPduId" #f
                    (string-append "Macro of the receive PDU the rule watches, e.g. CANIF_RX_PDU_DIAG_REQUEST_PHYSICAL. " doc))
   (integer-field 'max-count "IdsMMaxCount" 3 1 65535
                  "Incidents allowed in one window; the limit raises an event.")
   (integer-field 'window "IdsMWindow" 10 1 65535
                  "Calls of IdsM_MainFunction per window; a quiet window clears the counter.")))

(define idsm-schema
  (make-schema
   'IdsM
   (list
    (boolean-parameter 'IdsMDevErrorDetect "IDSM_DEV_ERROR_DETECT" #t
                       "Report development errors of the intrusion detection system manager.")
    (identifier-parameter 'IdsMReaction "IDSM_REACTION" 'NULL_PTR
                          "C function called with every event; the project decides the reaction (Dem event, bus off, log)."))
   #:tables
   (list
    (table 'bus-off "IdsM_ControllerRuleType" "IdsM_BusOffRules" "IDSM_BUS_OFF_RULE" "IDSM_BUS_OFF_RULE_COUNT"
           (idsm-controller-rule-fields "IdsM" "The event kind is IDSM_EVENT_BUS_OFF.")
           (duplicate-key-problems '(controller) (lambda (key) "two bus-off rules watch the same controller"))
           "Bus-off rule of the intrusion detection system manager.")
    (table 'unexpected-frame "IdsM_ControllerRuleType" "IdsM_UnexpectedFrameRules" "IDSM_UNEXPECTED_FRAME_RULE" "IDSM_UNEXPECTED_FRAME_RULE_COUNT"
           (idsm-controller-rule-fields "IdsM" "The event kind is IDSM_EVENT_UNEXPECTED_FRAME.")
           (duplicate-key-problems '(controller) (lambda (key) "two unexpected-frame rules watch the same controller"))
           "Unexpected-frame rule of the intrusion detection system manager.")
    (table 'rate "IdsM_PduRuleType" "IdsM_RateRules" "IDSM_RATE_RULE" "IDSM_RATE_RULE_COUNT"
           (idsm-pdu-rule-fields "The event kind is IDSM_EVENT_RATE_EXCEEDED.")
           (duplicate-key-problems '(pdu) (lambda (key) "two rate rules watch the same PDU"))
           "Rate rule of the intrusion detection system manager.")
    (table 'security-access "IdsM_SecurityRuleType" "IdsM_SecurityAccessRules" "IDSM_SECURITY_ACCESS_RULE" "IDSM_SECURITY_ACCESS_RULE_COUNT"
           (list
            (integer-field 'level "IdsMSecurityLevel" #f 1 255
                           "Security level of the diagnostic manager whose rejected keys are counted.")
            (integer-field 'max-count "IdsMMaxCount" 3 1 65535
                           "Rejected keys allowed in one window; the limit raises IDSM_EVENT_SECURITY_ACCESS.")
            (integer-field 'window "IdsMWindow" 10 1 65535
                           "Calls of IdsM_MainFunction per window; a quiet window clears the counter."))
           (duplicate-key-problems '(level) (lambda (key) "two security-access rules watch the same level"))
           "Security-access rule of the intrusion detection system manager.")
    (table 'secoc "IdsM_PduRuleType" "IdsM_SecOCRules" "IDSM_SECOC_RULE" "IDSM_SECOC_RULE_COUNT"
           (idsm-pdu-rule-fields "A SecOC receive PDU macro (SECOC_RX_PDU_...); the event kind is IDSM_EVENT_SECOC_FAILURE.")
           (duplicate-key-problems '(pdu) (lambda (key) "two SecOC rules watch the same PDU"))
           "SecOC rule of the intrusion detection system manager."))
   #:root
   (root "IdsM_ConfigType" "IdsM_Configuration"
         (list (root-field "IdsMBusOffRuleCount" '(count bus-off))
               (root-field "IdsMUnexpectedFrameRuleCount" '(count unexpected-frame))
               (root-field "IdsMRateRuleCount" '(count rate))
               (root-field "IdsMSecurityAccessRuleCount" '(count security-access))
               (root-field "IdsMSecOCRuleCount" '(count secoc))
               (root-field "IdsMBusOffRules" '(table bus-off))
               (root-field "IdsMUnexpectedFrameRules" '(table unexpected-frame))
               (root-field "IdsMRateRules" '(table rate))
               (root-field "IdsMSecurityAccessRules" '(table security-access))
               (root-field "IdsMSecOCRules" '(table secoc))
               (root-field "IdsMReaction" '(scalar IdsMReaction))))
   ;; One state array covers every table; the sum is the size of the array.
   #:derived (list (sum-macro "IDSM_RULE_COUNT"
                             '(bus-off unexpected-frame rate security-access secoc)
                             "Number of rules of all five tables."))
   #:includes (list "IdsM_Types.h")))


(define schemas (list can-schema canif-schema pdur-schema cantp-schema dcm-schema dem-schema fls-schema fee-schema nvm-schema crypto-schema secoc-schema idsm-schema))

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
    [(list 'hex lo hi) (format "integer in [~a, ~a], written in hexadecimal" lo hi)]
    [(list-rest 'enum variants)
     (format "one of ~a" (string-join (map (lambda (v) (symbol->string (variant-symbol v))) variants) ", "))]
    [(list 'string) "string"]
    [(list 'expression) "C statements"]
    [(list 'identifier) "C identifier or non-negative integer"]
    [(list 'index) "position in the table; not configured"]
    [(list 'mask 'session) "sessions: default, programming, extended or all, several allowed"]
    [(list 'mask 'security) "security levels: locked, level-<n> or all, several allowed"]
    [(list 'buffer f) (format "byte array of the size of ~a; not configured" f)]
    [(list 'reference t) (format "name of a ~a" t)]
    [other (format "~s" other)]))

(define (parameter-type->string p)
  (type->string (parameter-type p)))

;; Whether a mask element names a session or a security level (locked,
;; all or level-<n> with n from 1 to 7).
(define (mask-name-ok? kind v names)
  (and (symbol? v)
       (or (member v names)
           (and (eq? kind 'security)
                (regexp-match? #px"^level-[1-7]$" (symbol->string v))))))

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
    [(list 'hex lo hi)
     (if (and (exact-integer? value) (<= lo value hi))
         '()
         (list (format "expected an integer in [~a, ~a], got ~s" lo hi value)))]
    [(list 'index)
     (if (void? value) '() (list "the index is not configured; it is the position in the table"))]
    [(list 'mask kind)
     (define names (if (eq? kind 'session) '(default programming extended all) '(locked all)))
     (if (and (list? value) (not (null? value)) (andmap (lambda (v) (mask-name-ok? kind v names)) value))
         '()
         (list (format "expected a list of ~a~a, got ~s" (string-join (map symbol->string names) ", ")
                       (if (eq? kind 'security) " or level-<n>" "") value)))]
    [(list 'buffer f)
     (if (void? value) '() (list "the buffer is not configured; the generator places it"))]
    [(list 'identifier)
     (if (or (c-identifier? value) (and (exact-nonnegative-integer? value)))
         '()
         (list (format "expected a C identifier or a non-negative integer, got ~s" value)))]
    [(list 'reference t)
     (if (symbol? value) '() (list (format "expected the name of a ~a, got ~s" t value)))]
    [else (list (format "unknown type ~s" type))]))

(define (check-value p value)
  (check-type (parameter-type p) value))