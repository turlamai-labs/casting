; Example ECU configuration used by the tests and as a starting point for
; projects. The values are synthetic.

(ecu lidar-demo
  (module Can
    (CanDevErrorDetect #t)
    (CanVersionInfoApi #t))
  (module Dcm
    (DcmDslDiagReqTimeoutMs 50)
    (DcmDslDiagResTimeoutMs 100))
  (module Dem
    (DemMaxEventEntries 64)))
