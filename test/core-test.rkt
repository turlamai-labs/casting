; Operation table tests: every operation through the same table the
; command line uses, plus the command line adapter itself.

#lang racket/base

(require rackunit
         racket/file
         racket/runtime-path
         racket/string
         keel/error
         keel/operation
         "../casting/core.rkt"
         "../casting/main.rkt")

(define-runtime-path example "../examples/lidar-demo.rkt")

;; Calls one operation; returns its result when it succeeded, otherwise
;; fails the test naming the error code.
(define (request name . entries)
  (define result (call-operation casting-table name (make-immutable-hash entries)))
  (if (call-result-ok? result)
      (call-result-value result)
      (fail (format "~a failed: ~a" name (app-error-message (call-result-value result))))))

;; Calls one operation that must fail; returns its app-error.
(define (refusal name . entries)
  (define result (call-operation casting-table name (make-immutable-hash entries)))
  (if (call-result-ok? result)
      (fail (format "~a succeeded unexpectedly" name))
      (call-result-value result)))

(define (run-cli . arguments)
  (define out (open-output-string))
  (define code (parameterize ([current-output-port out]) (main arguments)))
  (values code (get-output-string out)))

;; version
(check-equal? (request "version") "0.14.1")

;; check: a valid configuration yields no problems
(check-equal? (request "check" (cons "path" (path->string example))) '())

;; check: an unreadable file is an error, problems are structured data
(check-equal? (app-error-code (refusal "check" (cons "path" "nowhere.rkt")))
              "config-unreadable")

(define bad-config (make-temporary-file "casting-bad~a.rkt"))
(with-output-to-file bad-config
  (lambda ()
    (displayln "(ecu test (module Can (CanDevErrorDetect 5) (Nope #t)) (module Dcm) (module Dem (event e (dtc #x123456))) (module Fls) (module Fee (block b (size 8))) (module NvM (block b (length 8))) (module Crypto) (module SecOC))))"))
  #:exists 'replace)
(define messages (map (lambda (p) (hash-ref p "message"))
                      (request "check" (cons "path" (path->string bad-config)))))
(check-not-false (member "expected #t or #f, got 5" messages))
(check-not-false (member "unknown parameter Nope" messages))
(check-not-false (member "module CanTp is missing from the configuration" messages))
(delete-file bad-config)

;; generate: a configuration with problems is refused
(check-equal? (app-error-code (refusal "generate" (cons "path" "nowhere.rkt")))
              "config-unreadable")

;; generate: writes one pair of files per module
(let ([dir (make-temporary-file "casting-out~a" 'directory)])
  (define written (request "generate" (cons "path" (path->string example))
                           (cons "out" (path->string dir))))
  (check-equal? (map (lambda (f) (hash-ref f "module")) written) (quote ("Can" "CanIf" "CanTp" "PduR" "Dcm" "Dem" "Fls" "Fee" "NvM" "Crypto" "SecOC" "IdsM")))
  (check-true (file-exists? (build-path dir "Can_Cfg.h")))
  (check-true (file-exists? (build-path dir "Dem_Cfg.c")))
  (delete-directory/files dir))

;; explain: one parameter, every module, unknown module and parameter
(define modules (request "explain" (cons "module" "Can") (cons "parameter" "CanMultiCore")))
(check-equal? (length modules) 1)
(define doc (car (hash-ref (car modules) "parameters")))
(check-equal? (hash-ref doc "macro") "CAN_MULTI_CORE")
(check-equal? (hash-ref doc "type") "one of NONE, MAIN_CORE, SECONDARY_CORE")
(check-equal? (hash-ref doc "default") "NONE")

(check-equal? (map (lambda (m) (hash-ref m "name")) (request "explain"))
              (quote ("Can" "CanIf" "PduR" "CanTp" "Dcm" "Dem" "Fls" "Fee" "NvM" "Crypto" "SecOC" "IdsM")))
(check-equal? (app-error-code (refusal "explain" (cons "module" "Nope")))
              "unknown-module")
(check-equal? (app-error-code (refusal "explain" (cons "module" "Can") (cons "parameter" "Nope")))
              "unknown-parameter")

;; command line: JSON on stdout and the documented exit codes
(let-values ([(code out) (run-cli "version")])
  (check-equal? code 0)
  (check-equal? (string-trim out) "\"0.14.1\""))

(let-values ([(code out) (run-cli "check" (format "path=~a" example))])
  (check-equal? code 0)
  (check-equal? (string-trim out) "[]"))

(let-values ([(code out) (run-cli "check" "path=nowhere.rkt")])
  (check-equal? code 1)
  (check-true (string-contains? out "\"config-unreadable\"")))

(let-values ([(code out) (run-cli "no-such-operation")])
  (check-equal? code 2)
  (check-true (string-contains? out "unknown operation")))

(let-values ([(code out) (run-cli "check")])
  (check-equal? code 1)
  (check-true (string-contains? out "invalid-args")))
