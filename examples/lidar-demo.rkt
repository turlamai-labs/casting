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
    (hrh diag (controller canc) (handle 0)))
  (module CanIf
    (CanIfDevErrorDetect #t)
    ;; Physical and functional requests have their own identifier on the
    ;; same receive object; every answer leaves on one transmit object.
    (controller canc)
    (tx-pdu diag-response (controller canc) (hth CAN_HTH_DIAG_RESPONSE) (can-id #x7E8))
    (rx-pdu diag-request-physical (controller canc) (hrh CAN_HRH_DIAG) (can-id #x7E1))
    (rx-pdu diag-request-functional (controller canc) (hrh CAN_HRH_DIAG) (can-id #x7DF)))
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
    (route answer-request (source dcm-tx) (src-pdu DCM_TX_SDU_DIAG_RESPONSE) (dest-pdu CANTP_TX_SDU_DIAG_RESPONSE) (dest-module cantp)))
  (module Dcm
    (DcmDslDiagReqTimeoutMs 50)
    (DcmDslDiagResTimeoutMs 100)
    ;; Requests the diagnostic manager receives and the answer it sends.
    (rx-pdu diag-request-physical)
    (rx-pdu diag-request-functional)
    (tx-pdu diag-response))
  (module Dem
    (DemMaxEventEntries 64)))
