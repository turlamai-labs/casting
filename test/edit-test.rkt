; set and diff: editing a configuration in place, keeping comments and
; layout, refusing values the schema rejects, and comparing two files.

#lang racket/base

(require rackunit
         racket/file
         racket/runtime-path
         racket/string
         keel/error
         keel/operation
         "../casting/core.rkt")

(define-runtime-path example "../examples/lidar-demo.rkt")

;; Calls one operation; paths are passed as strings. Returns its result
;; when it succeeded, otherwise fails the test naming the error code.
(define (input-of entries)
  (let loop ([l entries])
    (if (null? l)
        '()
        (cons (cons (car l) (let ([v (cadr l)]) (if (path? v) (path->string v) v)))
              (loop (cddr l))))))

(define (request name . entries)
  (define result (call-operation casting-table name (make-immutable-hash (input-of entries))))
  (if (call-result-ok? result)
      (call-result-value result)
      (fail (format "~a failed: ~a" name (app-error-message (call-result-value result))))))

(define (refusal name . entries)
  (define result (call-operation casting-table name (make-immutable-hash (input-of entries))))
  (if (call-result-ok? result)
      (fail (format "~a succeeded unexpectedly" name))
      (call-result-value result)))

(define sample (file->string example))

;; Writes the example to a temporary file, runs the thunk and removes the
;; file afterwards; `path` is the file inside the thunk.
(define path #f)

(define (with-example thunk)
  (set! path (make-temporary-file "casting-edit~a.rkt"))
  (dynamic-wind
      (lambda () (display-to-file sample path #:exists 'replace))
      thunk
      (lambda () (delete-file path))))

;; ---- set: an existing parameter is replaced in place

(with-example
 (lambda ()
   (define result (request "set" "path" path "module" "CanTp"
                            "parameter" "CanTpPaddingByte" "value" "0x55"))
   (define text (file->string path))
   (check-true (string-contains? text "(CanTpPaddingByte #x55)"))
   (check-false (string-contains? text "#xAA"))
   (check-true (string-contains? text ";; One diagnostic connection"))
   (check-true (hash-ref result "changed"))
   (check-equal? (hash-ref result "line") 10)
   (check-equal? (hash-ref result "problems") '())))

;; ---- set: a missing parameter is added to its module section

(with-example
 (lambda ()
   (request "set" "path" path "module" "CanTp" "parameter" "CanTpMaxNPduLength" "value" "64")
   (define text (file->string path))
   (check-true (string-contains? text "(CanTpMaxNPduLength 64)"))
   (check-equal? (request "check" "path" path) '())))

;; ---- set: a field of an instance

(with-example
 (lambda ()
   (define result (request "set" "path" path "module" "CanTp" "table" "channel"
                           "instance" "diag" "field" "stmin" "value" "20"))
   (define text (file->string path))
   (check-true (string-contains? text "(stmin 20)"))
   (check-false (string-contains? text "(stmin 5)"))
   (check-equal? (hash-ref result "line") 18)
   (check-equal? (request "check" "path" path) '())))

;; ---- set: a rejected value is not written

(with-example
 (lambda ()
   (define error (refusal "set" "path" path "module" "CanTp"
                          "parameter" "CanTpPaddingByte" "value" "99999"))
   (check-equal? (app-error-code error) "invalid-value")
   (check-equal? (file->string path) sample)))

;; ---- set: a boolean accepts the usual spellings

(with-example
 (lambda ()
   (request "set" "path" path "module" "CanTp" "parameter" "CanTpDevErrorDetect" "value" "off")
   (check-true (string-contains? (file->string path) "(CanTpDevErrorDetect #f)"))))

;; ---- set: an unknown target

(with-example
 (lambda ()
   (check-equal? (app-error-code
                  (refusal "set" "path" path "module" "CanTp" "parameter" "Nope" "value" "1"))
                 "unknown-target")
   (check-equal? (app-error-code
                  (refusal "set" "path" path "module" "CanTp" "table" "channel"
                           "instance" "nope" "field" "stmin" "value" "1"))
                 "unknown-target")))

;; ---- diff: parameters and fields, defaults applied

(let ()
  (define a (make-temporary-file "casting-diff-a~a.rkt"))
  (define b (make-temporary-file "casting-diff-b~a.rkt"))
  (display-to-file sample a #:exists 'replace)
  (display-to-file
   (string-replace (string-replace sample "(wft-max 2)" "(wft-max 8)")
                   "(CanTpPaddingByte #xAA)" "(CanTpPaddingByte #x00)")
   b #:exists 'replace)
  (define changes (request "diff" "path" a "other" b))
  (check-equal? (map (lambda (c) (list (hash-ref c "kind") (hash-ref c "entry") (if (void? (hash-ref c "field")) (quote null) (hash-ref c "field"))))
                     changes)
                '(("changed" "CanTpPaddingByte" null) ("changed" "channel/diag" "wft-max")))
  (check-equal? (hash-ref (cadr changes) "before") "2")
  (check-equal? (hash-ref (cadr changes) "after") "8")
  (check-equal? (request "diff" "path" a "other" a) '())
  (delete-file a)
  (delete-file b))
