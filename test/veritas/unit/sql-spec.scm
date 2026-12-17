;; lucidplan - free and open project management for everyone
;;
;; SPDX-License-Identifier: MIT
;; Copyright © Josep Bigorra <jjbigorra@gmail.com>

;;; Reading a row the driver answered.
;;;
;;; guile-dbi 2 answers a SQL NULL with #f, which every view here reads as an
;;; absent value; guile-dbi 3 -- the driver the container image builds --
;;; answers #<unspecified>, which a view then hands to uri-decode or a
;;; formatter as if it were text.  `db-read' normalises it once.

(define-module (veritas unit sql-spec)
  #:use-module (veritas veritas)
  #:use-module (lucidplan sqlite util)
  #:export (spec))

(define null-suite
  (suite "Reading an empty column"
    (test "a SQL NULL is #f whichever driver answered"
      (let ((row (dbi-row->scheme-alist `(("url" . ,(if #f #f))
                                          ("title" . "one")))))
        (assert-equal #:name "the NULL column is #f"
          #:expect #f
          #:got (assq-ref row 'url))
        (assert-equal #:name "and a value beside it is kept"
          #:expect "one"
          #:got (assq-ref row 'title))))))

(define (spec)
  (veritas-run null-suite))
