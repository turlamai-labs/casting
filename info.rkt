; Package information. keel is the family library that provides the
; operation table, the JSON codec and the command line adapter.

#lang info

(define collection "casting")
(define pkg-desc "Configuration tool for the chassis base software stack: validate an ECU configuration and generate C configuration files.")
(define pkg-authors '(ren.ji))
(define version "0.1.0")
(define license #f)
(define raco-commands
  '(("casting" casting/main "generate chassis configuration code" #f)))
(define deps '("base"
               "keel"))
(define build-stamps-clean? '("casting"))
