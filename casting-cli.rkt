#!/usr/bin/env racket
#lang racket/base

; The casting-cli executable: the programmatic entry of the configuration
; tool, independent of any interface.

(require "casting/main.rkt")

(exit (main (vector->list (current-command-line-arguments))))
