; casting/main.rkt
;
; Command line entry point: a thin adapter over the operation table in
; core.rkt. Argument parsing, help and JSON output come from keel/cli.
;
;   casting-cli --help
;   casting-cli <operation> --help
;   casting-cli <operation> key=value ...
;
; Exit codes: 0 success, 1 the operation failed, 2 the command line was
; wrong.

#lang racket/base

(require keel/cli
         "core.rkt"
         "version.rkt")

(provide main)

;; Runs the command line against the operation table and returns the exit
;; code.
(define (main arguments)
  (operations-cli casting-table arguments
                  #:program "casting-cli"
                  #:version casting-version))
