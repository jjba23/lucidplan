;; lucidplan - free and open project management for everyone
;;
;; SPDX-License-Identifier: MIT
;; Copyright © Josep Bigorra <jjbigorra@gmail.com>

;;; What a running server answers.
;;;
;;; The unit specs read the application the way a caller does -- a function is
;;; handed its arguments and answers.  A page is not reached that way: the
;;; route, the framework's request pipeline, the database pool, the templates
;;; and the writer all sit between the address a reader types and the bytes
;;; that come back, and a break in any of them is invisible from inside.  This
;;; spec reads the other end: a server started by `maak test-integration' on a
;;; migrated database with the fixture a project and a ticket, asked the
;;; addresses a reader and a crawler ask.
;;;
;;; The reading a page gets is (status, content type, body).  What is asserted
;;; is what a reader would notice: the page arrives, a project's backlog is the
;;; project's, a path that answers nothing is this application's own refusal,
;;; and the files a page links are served as what they are.

(define-module (veritas integration http-surface-spec)
  #:use-module (veritas veritas)
  #:use-module (web client)
  #:use-module (web response)
  #:use-module (web uri)
  #:use-module (ice-9 receive)
  #:export (spec))

;; The server the suite reads.  `maak test-integration' starts one on this
;; address; a run against a server of your own names it in LUCIDPLAN_TEST_URL.
(define base-url
  (or (getenv "LUCIDPLAN_TEST_URL") "http://127.0.0.1:50026"))

;; The project the fixture seeds, named by its `human_id' -- which is what a
;; page addresses a project by.
(define fixture-project "integration-fixture")
(define fixture-title "Integration Fixture")
(define fixture-ticket "A fixture ticket")

;;; ====== Asking the server ======

(define (redirect-target location)
  "The address a redirect points at: its path, and its query when it has one.

The host is dropped rather than read: what a test asserts about a redirect is
where it sends the reader, and the host is the one it already asked."
  (and location
       (let ((query (uri-query location)))
         (if query
             (string-append (uri-path location) "?" query)
             (uri-path location)))))

(define* (fetch path #:key (method 'GET) (body #f) (headers '()))
  "Answer the page PATH as @code{(values status type body location)}.

TYPE is the symbol of the content type the response was written with, LOCATION
the address a redirect points at, and BODY the text.  A redirect is not followed:
the test that reads one is reading the redirect itself."
  (receive (response body)
      (http-request (string->uri (string-append base-url path))
                    #:method method
                    #:body body
                    #:headers headers
                    #:streaming? #f)
    (let ((location (assq-ref (response-headers response) 'location)))
      (values (response-code response)
              (car (response-content-type response))
              (if (string? body) body "")
              (redirect-target location)))))

(define (page path)
  "The page PATH as @code{(status type body)}."
  (call-with-values (lambda () (fetch path))
                    (lambda (status type body location)
                      (list status type body))))

(define (status-of path)
  (car (page path)))

(define (body-of path)
  (caddr (page path)))

;;; ====== The suite ======

(define http-surface-suite
  (suite "a running server answers"
         (test "the pages a reader can open are served"
               #:shuffle? #f
               (assert-equal #:name
                             "the front page is a page"
                             #:expect 200
                             #:got (status-of "/"))
               (assert-contains #:name
                                "and it is dressed in this instance's stylesheet"
                                #:expect (body-of "/")
                                #:got "lucidplan.olive.min.css")
               (assert-equal #:name
                             "the about page is a page"
                             #:expect 200
                             #:got (status-of "/about"))
               (assert-equal #:name
                             "the dashboard is a page"
                             #:expect 200
                             #:got (status-of "/projects"))
               (assert-equal #:name
                             "signing in is a page"
                             #:expect 200
                             #:got (status-of "/login")))
         (test "a project's backlog is read out of the database"
               #:shuffle? #f
               (let ((path (string-append "/tickets/" fixture-project)))
                 (assert-equal #:name
                               "the backlog is a page"
                               #:expect 200
                               #:got (status-of path))
                 (assert-contains #:name
                                  "it names the project it belongs to"
                                  #:expect (body-of path)
                                  #:got fixture-title)
                 (assert-contains #:name
                                  "and carries the ticket the fixture wrote"
                                  #:expect (body-of path)
                                  #:got fixture-ticket)
                 (assert-contains #:name
                                  "the dashboard lists the same project"
                                  #:expect (body-of "/projects")
                                  #:got fixture-title)))
         (test "a refusal is this application's own page"
               #:shuffle? #f
               (assert-equal #:name
                             "a path that matches no route is a 404"
                             #:expect 404
                             #:got (status-of "/no-route-answers-this"))
               (assert-contains #:name
                                "and is read on LucidPlan's own page"
                                #:expect (body-of "/no-route-answers-this")
                                #:got "there is nothing at this address"))
         (test "a page behind a sign-in sends the reader to it"
               #:shuffle? #f
               (call-with-values
                   (lambda () (fetch "/me"))
                 (lambda (status type body location)
                   (assert-equal #:name
                                 "a signed-out request is not the page it asked for"
                                 #:expect 302
                                 #:got status)
                   (assert-equal #:name
                                 "it is sent to sign in"
                                 #:expect "/login"
                                 #:got location))))
         (test "a sign-in that cannot match is refused, not an error"
               #:shuffle? #f
               ;; The address is one nobody signed up with, which is the pair a
               ;; reader gets wrong most often: a typo in the address, or a
               ;; password for another account.  It is answered with the same
               ;; redirect a wrong password is, so the page is asked again
               ;; rather than answered with a server error.
               (call-with-values
                   (lambda ()
                     (fetch "/login"
                            #:method 'POST
                            #:body "email=nobody@example.org&password=hunter2"
                            #:headers '((content-type
                                         application/x-www-form-urlencoded))))
                 (lambda (status type body location)
                   (assert-equal #:name
                                 "the attempt is answered with a redirect"
                                 #:expect 302
                                 #:got status)
                   (assert-contains #:name
                                    "back to the sign-in page, saying it did not match"
                                    #:expect (or location "")
                                    #:got "login_failed=true"))))
         (test "the files a page and a crawler read are served as what they are"
               #:shuffle? #f
               (assert-equal #:name
                             "the stylesheet is served"
                             #:expect 200
                             #:got (status-of "/css/lucidplan.olive.min.css"))
               (assert-equal #:name
                             "as CSS"
                             #:expect 'text/css
                             #:got (cadr (page "/css/lucidplan.olive.min.css")))
               (assert-equal #:name
                             "the sitemap is served"
                             #:expect 200
                             #:got (status-of "/sitemap.xml"))
               (assert-contains #:name
                                "and points at the project's backlog"
                                #:expect (body-of "/sitemap.xml")
                                #:got (string-append "/tickets/"
                                                     fixture-project))
               (assert-contains #:name
                                "the robots file points at the sitemap"
                                #:expect (body-of "/robots.txt")
                                #:got "Sitemap: "))))

(define (spec)
  (veritas-run http-surface-suite))
