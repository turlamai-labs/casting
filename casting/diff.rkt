; casting/diff.rkt
;
; Structural difference of two configurations: for every module, the
; parameters, the instances of every table and their fields, compared
; after defaults are applied, so that a parameter only written in one
; file but equal to the default is not a difference.

#lang racket/base

(require racket/list
         "config.rkt"
         "schema.rkt")

(provide diff-configs
         effective-parameters
         effective-fields)

;; One difference: kind added | removed | changed, the module, the entry
;; (parameter name or table/instance), the optional field and the two
;; values as text.
(struct change (kind module entry field before after) #:transparent)
(provide (struct-out change))

;; Values of all parameters of a module section, defaults included.
(define (effective-parameters m)
  (define s (schema-of (module-config-name m)))
  (for/list ([p (in-list (schema-parameters s))])
    (let ([entry (assq (parameter-name p) (module-config-values m))])
      (cons (parameter-name p) (if entry (cdr entry) (parameter-default p))))))

;; Values of all fields of an instance, defaults included.
(define (effective-fields s i)
  (define t (table-of s (instance-table i)))
  (for/list ([f (in-list (table-fields t))])
    (let ([entry (assq (field-name f) (instance-fields i))])
      (cons (field-name f) (if entry (cdr entry) (field-default f))))))

(define (module-of config name)
  (findf (lambda (m) (eq? (module-config-name m) name)) (ecu-modules config)))

(define (instance-names m table-name)
  (map instance-name (instances-of m table-name)))

;; The differences between two configurations, in schema order.
(define (diff-configs a b)
  (append-map
   (lambda (s)
     (define name (schema-module s))
     (define ma (module-of a name))
     (define mb (module-of b name))
     (append
      (parameter-changes name ma mb)
      (append-map (lambda (t) (table-changes s ma mb t)) (schema-tables s))))
   (map schema-of (module-names))))

(define (parameter-changes name ma mb)
  (for/list ([p (in-list (if (and ma mb) (effective-parameters ma) '()))]
            [q (in-list (if (and ma mb) (effective-parameters mb) '()))]
            #:unless (equal? (cdr p) (cdr q)))
    (change (quote changed) name (symbol->string (car p)) #f (cdr p) (cdr q))))

(define (table-changes s ma mb t)
  (define name (schema-module s))
  (define t-name (table-name t))
  (define in-a (if ma (instance-names ma t-name) '()))
  (define in-b (if mb (instance-names mb t-name) '()))
  (append
   (for/list ([n (in-list in-b)] #:unless (member n in-a))
     (change 'added name (format "~a/~a" t-name n) #f #f #f))
   (for/list ([n (in-list in-a)] #:unless (member n in-b))
     (change 'removed name (format "~a/~a" t-name n) #f #f #f))
   (append-map
    (lambda (n)
      (define ia (instance-named ma t-name n))
      (define ib (instance-named mb t-name n))
      (for/list ([f (in-list (if (and ia ib) (effective-fields s ia) '()))]
                [g (in-list (if (and ib ia) (effective-fields s ib) '()))]
                #:unless (equal? (cdr f) (cdr g)))
        (change 'changed name (format "~a/~a" t-name n) (car f) (cdr f) (cdr g))))
    (filter (lambda (n) (and (member n in-a) (member n in-b))) in-a))))
