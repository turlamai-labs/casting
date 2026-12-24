; casting/edit.rkt
;
; Changing one value of a configuration file in place. The text around the
; entry (comments, indentation, order) is kept: only the characters of the
; entry are replaced, or a new entry is inserted into its module section
; or instance. The resulting text is validated before it is written; a
; value the schema rejects is reported, not written.
;
; Targets:
;   (module <M> (<Parameter> <value>))
;   (module <M> (<table> <instance> ... (<Field> <value>) ...))

#lang racket/base

(require racket/format
         racket/port
         racket/list
         racket/match
         racket/string
         "config.rkt"
         "schema.rkt")

(provide set-parameter
         set-field
         value-text
         parse-value-string)

;; The text of one entry: `(<name> <value>)` with the value as written in
;; the configuration file language.
(define (entry-text name value)
  (format "(~a ~a)" name value))

;; Replaces the characters [start, end) of the text.
(define (replace-span text place replacement)
  (string-append (substring text 0 (place-start place))
                 replacement
                 (substring text (place-end place))))

;; Adds an entry to a list that has no entries yet: on its own line
;; before the closing parenthesis, which goes on a line of its own at the
;; column of the list.
(define (insert-before-close text place name value [indent "    "])
  (define closing (- (place-end place) 1))
  (string-append (substring text 0 closing)
                 indent (entry-text name value) "\n"
                 (make-string (place-column place) #\space)
                 (substring text closing)))

;; Adds an entry after the last entry of a list, on a line of its own with
;; the indentation of the existing entries. The closing parenthesis, which
;; usually shares the line of the last entry, moves to the new line.
(define (insert-after-last text last-place name value indent)
  (string-append (substring text 0 (place-end last-place))
                 "\n" indent (entry-text name value)
                 (substring text (place-end last-place))))

;; Adds an entry to a module section or an instance: after its last entry
;; when it has one, otherwise before its closing parenthesis.
(define (insert-entry config text owner entries name value)
  (define last-place (and (pair? entries) (place-of config (last entries))))
  (if last-place
      (insert-after-last text last-place name value
                        (make-string (place-column last-place) #\space))
      (insert-before-close text (place-of config owner) name value)))

;; Indentation of the entries of a module section: the column of its first
;; entry, or four spaces.
(define (section-indent config m)
  (define values-lst (module-config-values m))
  (define instances-lst (module-config-instances m))
  (define first-entry (and (or (pair? values-lst) (pair? instances-lst))
                          (if (pair? values-lst) (car values-lst) (car instances-lst))))
  (define place (and first-entry (place-of config first-entry)))
  (if place (make-string (place-column place) #\space) "    "))

;; ------------------------------------------------------------ value text

;; Converts the text of a value as given on the command line into the
;; spelling of the configuration file. Integers and identifiers are
;; written as given; booleans accept the usual spellings; strings get
;; their quotes when missing; everything else is written verbatim and
;; checked by the schema afterwards.
(define (value-text type raw)
  (match type
    [(list (quote integer) _ _)
     (if (regexp-match? #px"^0[xX][0-9a-fA-F]+$" raw) (string-append "#x" (substring raw 2)) raw)]
    [(list 'boolean)
     (match (string-downcase raw)
       [(or "#t" "true" "on" "yes" "1") "#t"]
       [(or "#f" "false" "off" "no" "0") "#f"]
       [other (error 'casting "~s is not a boolean; use #t or #f" raw)])]
    [(list 'string) (if (string-prefix? raw "\"") raw (format "\"~a\"" raw))]
    [_ raw]))

;; Parses the spelling of the configuration file into a Racket value, for
;; the check after the edit. Returns #f when the text is not a value.
(define (parse-value-string text)
  (with-handlers ([exn:fail? (lambda (_) #f)])
    (with-input-from-string text read)))

;; ------------------------------------------------------------ parameters

;; Returns the new text of the configuration with one parameter set. The
;; parameter is replaced in place when it exists and inserted into its
;; module section when it does not.
(define (set-parameter config text module-name parameter-name raw-value)
  (define m (or (findf (lambda (m) (eq? (module-config-name m) module-name)) (ecu-modules config))
                (error 'casting "module ~a is not in the configuration" module-name)))
  (define p (parameter-of (schema-of module-name) parameter-name))
  (define written (value-text (parameter-type p) raw-value))
  (define entry (assq parameter-name (module-config-values m)))
  (cond
    [entry (replace-span text (place-of config entry) (entry-text parameter-name written))]
    [else (insert-entry config text m (append (module-config-values m) (module-config-instances m))
                            parameter-name written)]))

;; ------------------------------------------------------------ fields

(define (set-field config text module-name table-name instance-name field-name raw-value)
  (define m (or (findf (lambda (m) (eq? (module-config-name m) module-name)) (ecu-modules config))
                (error 'casting "module ~a is not in the configuration" module-name)))
  (define t (table-of (schema-of module-name) table-name))
  (define f (field-of t field-name))
  (define i (or (instance-named m table-name instance-name)
               (error 'casting "there is no ~a named ~a" table-name instance-name)))
  (define written (value-text (field-type f) raw-value))
  (define entry (assq field-name (instance-fields i)))
  (cond
    [entry (replace-span text (place-of config entry) (entry-text field-name written))]
    [else (insert-entry config text i (instance-fields i) field-name written)]))
