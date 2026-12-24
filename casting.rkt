#!/usr/bin/env racket
#lang racket/base

; Runnable entry point of the configuration tool.

(require "casting/main.rkt")

(exit (apply main (vector->list (current-command-line-arguments))))
