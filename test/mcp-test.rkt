; The MCP server exposes the same operation table as the command line:
; one tool per operation, typed inputs, JSON results and app-errors.

#lang racket/base

(require rackunit
         json
         mcp-stdio
         mcp-stdio/operations
         "../casting/core.rkt")

(define tools (tools-from-operations casting-table))
(define names (map tool-name tools))

;; Every operation is a tool, sorted and named as in the table.
(check-equal? names '("check" "diff" "explain" "generate" "set" "version"))

;; Tool descriptions and input schemas come from the table.
(define check (findf (lambda (t) (string=? (tool-name t) "check")) tools))
(check-true (string? (tool-description check)))
(check-equal? (hash-ref (hash-ref (tool-schema check) 'properties) 'path) (hasheq 'type "string"))
(check-equal? (hash-ref (tool-schema check) 'required) '("path"))

;; Calling a tool goes through the table and returns JSON text.
(define version (findf (lambda (t) (string=? (tool-name t) "version")) tools))
(define result ((tool-handler version) (hasheq)))
(check-false (hash-ref result 'isError))
(check-equal? (string->jsexpr (hash-ref (car (hash-ref result 'content)) 'text)) "0.14.1")

;; A failing tool returns the app-error as JSON.
(define refused ((tool-handler check) (hasheq 'path "nowhere.rkt")))
(check-true (hash-ref refused 'isError))
(check-equal? (hash-ref (string->jsexpr (hash-ref (car (hash-ref refused 'content)) 'text)) 'code)
              "config-unreadable")
