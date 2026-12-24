#lang info

(define collection "blueprint")
(define pkg-desc "Configuration tool for the chassis base software stack: validate an ECU configuration and generate C configuration files.")
(define pkg-authors '(ren.ji))
(define version "0.1.0")
(define license #f)
(define raco-commands
  '(("blueprint" blueprint/main "generate chassis configuration code" #f)))
(define deps '("base"))
(define build-stamps-clean? '("blueprint"))
