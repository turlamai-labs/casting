#!/usr/bin/env racket
#lang racket/base

; Runnable entry point of the configuration tool.

(require "blueprint/main.rkt")

(exit (apply main (vector->list (current-command-line-arguments))))
