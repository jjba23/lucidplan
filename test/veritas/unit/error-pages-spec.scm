;; lucidplan - free and open project management for everyone
;;
;; SPDX-License-Identifier: MIT
;; Copyright © Josep Bigorra <jjbigorra@gmail.com>

;;; The pages for the refusals no view ever sees.
;;;
;;; Artanis answers a 400, 401, 404, 408 and 500 itself, with whatever handler
;;; the deployment registered for the status -- and with an empty body when
;;; there is none.  `register-error-pages!' is what hands LucidPlan's own page
;;; to the framework, so it is read here the way the framework reads it: a
;;; handler looked up by status, answering with the string it writes as the
;;; body of a response whose code is already decided.
;;;
;;; The readings below are the two things a refusal page must do: be there at
;;; all, and say what happened in the reader's own terms rather than by its
;;; code alone.

(define-module (veritas unit error-pages-spec)
  #:use-module (veritas veritas)
  #:use-module (app views error)
  #:use-module (artanis env)
  #:export (spec))

;; The statuses the server raises on its own, in the order `app/views/error.scm'
;; registers them.
(define registered-statuses '(400 401 404 408 500))

;; A status the table has no line for: the fallback reading, rendered the same
;; way as the ones above.
(define unnamed-status-page (error-page-html 418))

(define (page status)
  "The page a request refused with STATUS is answered with."
  (error-page-html status))

(define (unanswered-statuses)
  "The statuses Artanis was left without a page for.

A status is answered with a page when a handler is registered for it and that
handler answers with a string, which is what the framework writes as the body.
Anything else -- no handler, or one answering with something that is not a
string -- is the blank refusal this module exists to replace."
  (register-error-pages!)
  (let loop ((statuses registered-statuses)
             (missing '()))
    (cond
      ((null? statuses) (reverse missing))
      ((let ((handler (get-syspage-handler (car statuses))))
         (and handler (string? (handler))
              (positive? (string-length (handler)))))
       (loop (cdr statuses) missing))
      (else (loop (cdr statuses) (cons (car statuses) missing))))))

(define error-pages-suite
  (suite "the pages a refusal is read on"
         (test "Artanis is handed a page for every status this server raises"
               #:shuffle? #f
               (assert-empty #:name
                             "no status is left with a blank refusal"
                             #:got (unanswered-statuses)))
         (test "a refusal page says what happened in the reader's terms"
               #:shuffle? #f
               (assert-contains #:name
                                "the 404 page carries its code"
                                #:expect (page 404)
                                #:got "404")
               (assert-contains #:name
                                "and says there is nothing at this address"
                                #:expect (page 404)
                                #:got "there is nothing at this address")
               (assert-contains #:name
                                "a missing sign-in is offered the way in"
                                #:expect (page 401)
                                #:got "/login")
               (assert-contains #:name
                                "a timeout is named as one"
                                #:expect (page 408)
                                #:got "that request took too long to arrive"))
         (test "a status with no line of its own is still a page"
               #:shuffle? #f
               (assert-true (and (string? unnamed-status-page)
                                 (positive? (string-length unnamed-status-page)))
                            #:name "an unnamed 4xx status still gets a body")
               (assert-contains #:name
                                "and is read as the class of refusal it belongs to"
                                #:expect unnamed-status-page
                                #:got "418"))))

(define (spec)
  (veritas-run error-pages-suite))
