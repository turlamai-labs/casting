; Example ECU configuration used by the tests and as a starting point for
; projects. Every name and value is synthetic.

(ecu lidar-demo
  (module Can
    (CanDevErrorDetect #t)
    (CanVersionInfoApi #t))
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
      (frame CANIF_RX_DIAG_PHYS_REQUEST)
      (addressing physical))
    (rx-sdu diag-request-functional
      (channel diag)
      (frame CANIF_RX_DIAG_FUNC_REQUEST)
      (addressing functional))
    (tx-sdu diag-response
      (channel diag)
      (frame CANIF_TX_DIAG_RESPONSE)))
  (module Dcm
    (DcmDslDiagReqTimeoutMs 50)
    (DcmDslDiagResTimeoutMs 100))
  (module Dem
    (DemMaxEventEntries 64)))
