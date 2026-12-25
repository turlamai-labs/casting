; Example ECU configuration used by the tests and as a starting point for
; projects. Every name and value is synthetic.

(ecu lidar-demo
  (module Can
    (CanDevErrorDetect #t)
    (CanVersionInfoApi #t)
    ;; One controller at 500 kbit/s; the transmit object of the diagnostic
    ;; answer and the receive object of the requests are the only objects.
    (controller canc (baudrate 500000) (tx-queue-size 8))
    (hth diag-response (controller canc) (handle 0) (can-id #x7E8))
    (hth secured (controller canc) (handle 1) (can-id #x321))
    (hrh diag (controller canc) (handle 0)))
  (module CanIf
    (CanIfDevErrorDetect #t)
    ;; Physical and functional requests have their own identifier on the
    ;; same receive object; every answer leaves on one transmit object.
    (controller canc)
    (tx-pdu diag-response (controller canc) (hth CAN_HTH_DIAG_RESPONSE) (can-id #x7E8))
    (rx-pdu diag-request-physical (controller canc) (hrh CAN_HRH_DIAG) (can-id #x7E1))
    (rx-pdu diag-request-functional (controller canc) (hrh CAN_HRH_DIAG) (can-id #x7DF))
    ;; Secured frames of the SecOC example PDU share the receive object.
    (tx-pdu secured (controller canc) (hth CAN_HTH_SECURED) (can-id #x321))
    (rx-pdu secured (controller canc) (hrh CAN_HRH_DIAG) (can-id #x321)))
  (module CanTp
    (CanTpDevErrorDetect #t)
    (CanTpPaddingByte #xAA)
    ;; One diagnostic connection: physical and functional requests arrive
    ;; on their own frames, every answer leaves on the physical frame.
    (channel diag
      (mode send-receive)
      (addressing normal)
      (flow-control diag-response)
      (wft-max 2)
      (stmin 5)
      (block-size 2)
      (n-as 100)
      (n-ar 100)
      (n-bs 1000)
      (n-cr 1000))
    (rx-sdu diag-request-physical
      (channel diag)
      (frame CANIF_RX_PDU_DIAG_REQUEST_PHYSICAL)
      (addressing physical))
    (rx-sdu diag-request-functional
      (channel diag)
      (frame CANIF_RX_PDU_DIAG_REQUEST_FUNCTIONAL)
      (addressing functional))
    (tx-sdu diag-response
      (channel diag)
      (frame CANIF_TX_PDU_DIAG_RESPONSE)))
  ;; Requests travel from the frames to the transport layer and on to the
  ;; diagnostic manager; the answer goes the other way. The confirmation of
  ;; the answer frame closes the chain.
  (module PduR
    (PduRDevErrorDetect #t)
    (route request-physical (source canif-rx) (src-pdu CANIF_RX_PDU_DIAG_REQUEST_PHYSICAL) (dest-pdu CANTP_RX_SDU_DIAG_REQUEST_PHYSICAL) (dest-module cantp))
    (route request-functional (source canif-rx) (src-pdu CANIF_RX_PDU_DIAG_REQUEST_FUNCTIONAL) (dest-pdu CANTP_RX_SDU_DIAG_REQUEST_FUNCTIONAL) (dest-module cantp))
    (route answer-frame-confirmed (source canif-tx) (src-pdu CANIF_TX_PDU_DIAG_RESPONSE) (dest-pdu CANTP_TX_SDU_DIAG_RESPONSE) (dest-module cantp))
    (route request-received-physical (source cantp-rx) (src-pdu CANTP_RX_SDU_DIAG_REQUEST_PHYSICAL) (dest-pdu DCM_RX_SDU_DIAG_REQUEST_PHYSICAL) (dest-module dcm))
    (route request-received-functional (source cantp-rx) (src-pdu CANTP_RX_SDU_DIAG_REQUEST_FUNCTIONAL) (dest-pdu DCM_RX_SDU_DIAG_REQUEST_FUNCTIONAL) (dest-module dcm))
    (route answer-sent (source cantp-tx) (src-pdu CANTP_TX_SDU_DIAG_RESPONSE) (dest-pdu DCM_TX_SDU_DIAG_RESPONSE) (dest-module dcm))
        (route answer-request (source dcm-tx) (src-pdu DCM_TX_SDU_DIAG_RESPONSE) (dest-pdu CANTP_TX_SDU_DIAG_RESPONSE) (dest-module cantp))
    ;; Secured frames: the secured I-PDU of SecOC leaves on the bus, a
    ;; received secured frame goes to SecOC.
    (route secured-frame (source secoc-tx) (src-pdu SECOC_TX_PDU_SENSOR) (dest-pdu CANIF_TX_PDU_SECURED) (dest-module canif))
    (route secured-received (source canif-rx) (src-pdu CANIF_RX_PDU_SECURED) (dest-pdu SECOC_RX_PDU_SENSOR) (dest-module secoc)))
  (module Dcm
    ;; Declarations of the diagnostic callbacks named below.
    (header "Diag_Cbk.h")
    (DcmMainFunctionPeriodMs 10)
    (DcmS3ServerMs 5000)
    (DcmSecurityAttemptsMax 3)
    (DcmTxBufferSize 32)
    ;; Requests the diagnostic manager receives and the answer it sends.
    (rx-pdu diag-request-physical)
    (rx-pdu diag-request-functional)
    (tx-pdu diag-response)
    ;; Physical requests take long messages, functional ones single frames.
    (protocol-row physical (rx-pdu diag-request-physical) (tx-pdu diag-response) (rx-buffer-size 32))
    (protocol-row functional (rx-pdu diag-request-functional) (tx-pdu diag-response) (functional #t) (rx-buffer-size 8))
    (session default (id #x01))
    (session programming (id #x02))
    (session extended (id #x03))
    (security level-1 (level #x01) (get-seed Diag_GetSeed) (compare-key Diag_CompareKey))
    (did version-info (number #xF190) (read Diag_ReadVersionInfo))
    (did system-supplier-id (number #xF18A) (sessions (extended)) (security (level-1)) (read Diag_ReadSystemSupplierId))
    (did throttle-offset (number #x0203) (read Diag_ReadThrottleOffset) (write-sessions (extended)) (write-security (level-1)) (write Diag_WriteThrottleOffset))
    (service session-control (sid #x10) (min-length 2) (suppression #t) (handler Dcm_DspSessionControl))
    (service ecu-reset (sid #x11) (min-length 2) (handler Dcm_DspEcuReset))
    (service clear-dtc (sid #x14) (min-length 4) (handler Dcm_DspClearDiagnosticInformation))
    (service read-data-by-id (sid #x22) (min-length 3) (handler Dcm_DspReadDataByIdentifier))
    (service security-access (sid #x27) (sessions (default extended)) (min-length 2) (handler Dcm_DspSecurityAccess))
    (service tester-present (sid #x3E) (min-length 2) (suppression #t) (handler Dcm_DspTesterPresent)))
  (module Dem
    (event under-voltage (dtc #x123456))
    (event sensor-open (dtc #x123457))
    (event sensor-short (dtc #x000001)))
  (module Fls
    (FlsTotalSize 262144)
    (FlsSectorSize 2048)
    (FlsPageSize 8))
  (module Fee
    (FeeBaseAddress #x30000)
    (FeeRegionSize 8192)
    (FeeSectorCount 4)
    (block calibration (size 64))
    (block counters (size 8))
    (block settings (size 256))
    (block counters-copy (size 8)))
  (module NvM
    (NvMJobEndNotification NvM_JobEnd)
    (NvMJobErrorNotification NvM_JobError)
    (block calibration (length 64) (data Calibration) (writable #t))
    (block counters (length 8) (data Counters) (init InitialCounters) (writable #t) (redundant FEE_BLOCK_COUNTERS_COPY))
    (block settings (length 256) (data Settings)))
  (module Crypto
    (CryptoKeySlotMax 6)
    (CryptoEngineContextSize 128))
  ;; One secured PDU in both directions: two freshness bytes and an eight
  ;; byte authenticator with the key of crypto slot 0.
  (module SecOC
    (SecOCDevErrorDetect #t)
    (tx-pdu sensor (data-id #x0102) (key 0) (freshness-length 2) (auth-length 8) (max-length 8))
    (rx-pdu sensor (data-id #x0102) (key 0) (freshness-length 2) (auth-length 8) (max-length 8)))
  (module IdsM
    (header "Demo_Cbk.h")
    (IdsMReaction Demo_IdsMReaction)
    (bus-off storm (controller CANIF_CONTROLLER_CANC) (max-count 3) (window 10))
    (unexpected-frame stray (controller CANIF_CONTROLLER_CANC) (max-count 2) (window 5))
    (rate sensor (pdu CANIF_RX_PDU_SECURED) (max-count 20) (window 50))
    (security-access level-1 (level 1) (max-count 2) (window 20))
    (secoc sensor (pdu SECOC_RX_PDU_SENSOR) (max-count 3) (window 10))))
