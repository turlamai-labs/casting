; blueprint/main.rkt
;
; Command line entry point.
;
;   blueprint version
;   blueprint check <config>
;   blueprint generate <config> [--out <directory>]
;
; The exit code is 0 on success, 1 on an invalid configuration and 2 on a
; usage error.

#lang racket/base

(require racket/file
         racket/list
         racket/match
         "config.rkt"
         "generate.rkt"
         "version.rkt")

(provide main)

(define usage
  "usage: blueprint version
       blueprint check <config>
       blueprint generate <config> [--out <directory>]")

;; Prints every problem and returns the exit code.
(define (report problems)
  (for ([p (in-list problems)])
    (displayln p))
  (if (null? problems) 0 1))

;; Checks a configuration file and prints the result.
(define (check-command path)
  (define config (read-config path))
  (define problems (validate config))
  (if (null? problems)
      (begin
        (printf "~a: configuration is valid\n" (ecu-name config))
        0)
      (report problems)))

;; Generates the configuration files of a valid configuration.
(define (generate-command path out)
  (define config (read-config path))
  (define problems (validate config))
  (if (null? problems)
      (begin
        (make-directory* out)
        (for ([m (in-list (ecu-modules config))])
          (generate-module m out)
          (printf "generated ~a_Cfg.h\n" (module-config-name m)))
        0)
      (report problems)))

;; Parses the argument list after the command name for generate.
(define (generate-arguments args)
  (match args
    [(list path) (values path "config/generated")]
    [(list path "--out" out) (values path out)]
    [(list "-o" out path) (values path out)]
    [(list path "-o" out) (values path out)]
    [_ (error 'blueprint usage)]))

;; Entry point. `argv` defaults to the command line of the process.
(define (main . argv)
  (define args (if (null? argv) (vector->list (current-command-line-arguments)) argv))
  (with-handlers ([exn:fail? (lambda (e) (eprintf "~a\n" (exn-message e)) 2)])
    (match args
      [(list "version") (printf "blueprint ~a\n" blueprint-version) 0]
      [(list "check" path) (check-command path)]
      [(list "generate" rest ...) (generate-entry rest)]
      [else (eprintf "~a\n" usage) 2])))

(define (generate-entry rest)
  (define-values (path out) (generate-arguments rest))
  (generate-command path out))
