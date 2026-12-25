; Package information. keel is the family library that provides the
; operation table, the JSON codec and the command line adapter;
; mcp-stdio serves the same table as MCP tools.

#lang info

(define collection "casting")
(define pkg-desc "Configuration tool for the chassis base software stack: validate an ECU configuration and generate C configuration files.")
(define pkg-authors '(ren.ji))
(define version "0.13.0")
(define license #f)
(define raco-commands
  '(("casting" casting/main "generate chassis configuration code" #f)))
(define deps '("base"
               "keel"
               "mcp-stdio"))
(define build-stamps-clean? '("casting"))
