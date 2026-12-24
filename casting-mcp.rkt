; casting-mcp.rkt
;
; MCP server over standard input and output: every operation of the
; casting table becomes one tool, so an agent can discover the tool and
; call it without the command line. Runs with:
;
;   racket casting-mcp.rkt
;
; The server writes only protocol frames to stdout; tool attempts are
; logged to stderr.

#lang racket/base

(require mcp-stdio
         mcp-stdio/operations
         "casting/core.rkt"
         "casting/version.rkt")

(module+ main
  (serve #:name "casting"
         #:version casting-version
         #:tools (tools-from-operations casting-table)
         #:on-tool-attempt
         (lambda (name args)
           (eprintf "casting-mcp: ~a ~a\n" name args))))
