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
  #:use-module (srfi srfi-1)
  #:use-module (srfi srfi-13)
  #:export (spec))

;; The server the suite reads.  `maak test-integration' starts one on this
;; address; a run against a server of your own names it in LUCIDPLAN_TEST_URL.
(define base-url
  (or (getenv "LUCIDPLAN_TEST_URL") "http://127.0.0.1:50026"))

;; The project the fixture seeds, named by its `human_id' -- which is what a
;; page addresses a project by.
(define fixture-project "integration-fixture")
;; The two quieter projects the fixture writes: one whose backlog is for the
;; people signed in, and one that is not listed at all.
(define fixture-backlog-project "backlog-fixture")
(define fixture-private-project "private-fixture")
;; The two quieter projects that are for particular people: one shared with the
;; team the reader is in, one owned by the hobby account.
(define fixture-shared-project "shared-fixture")
(define fixture-owned-project "owned-fixture")
(define fixture-owner-email "owner@example.org")
(define fixture-title "Integration Fixture")
(define fixture-ticket "A fixture ticket")

;; The reader the fixture writes, whose password is the one its row was hashed
;; with.  The name is what the page behind the sign-in should say.
(define fixture-reader-email "reader@example.org")
(define fixture-reader-password "hunter2")
(define fixture-reader-name "Fixture Reader")

;; The operator that may manage accounts, the account that changes its own
;; password, and the one an operator closes.  They are separate accounts on
;; purpose: a reading that changes an account must not change the account
;; another reading signs in as.
(define fixture-operator-email "operator@example.org")
(define fixture-hobby-email "hobby@example.org")
(define fixture-temp-email "temp@example.org")
(define fixture-temp-id "cccccccc-0000-4444-8888-000000000000")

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

;;; ====== Signing in ======

(define (session-cookie response)
  "The session token RESPONSE set as a cookie, or #f.

A sign-in answers with `Set-Cookie: x-bewaking-lucidplan=<token>; ...', and the
token in it is what a browser keeps and sends back.  That is the value read
here, and the one handed to the next request."
  (let* ((header (assq-ref (response-headers response) 'set-cookie))
         (lines (cond ((string? header) (list header))
                      ((list? header) header)
                      (else '())))
         (prefix "x-bewaking-lucidplan="))
    (any (lambda (line)
           (and (string-prefix? prefix line)
                (let ((rest (substring line (string-length prefix))))
                  (substring rest 0 (or (string-index rest #\;)
                                        (string-length rest))))))
         lines)))

(define* (sign-in #:key email password)
  "Sign in as EMAIL with PASSWORD, and answer `(values status location token)'."
  (receive (response body)
      (http-request (string->uri (string-append base-url "/login"))
                    #:method 'POST
                    #:body (string-append "email=" email "&password=" password)
                    #:headers '((content-type
                                 application/x-www-form-urlencoded))
                    #:streaming? #f)
    (values (response-code response)
            (redirect-target (assq-ref (response-headers response) 'location))
            (session-cookie response))))

(define* (post-form path token body)
  "Post BODY to PATH with the session TOKEN, and answer `(values status location)'."
  (receive (response body-out)
      (http-request (string->uri (string-append base-url path))
                    #:method 'POST
                    #:body body
                    #:headers `((content-type
                                 application/x-www-form-urlencoded)
                                (cookie
                                 . ,(string-append "x-bewaking-lucidplan="
                                                   (or token ""))))
                    #:streaming? #f)
    (values (response-code response)
            (redirect-target (assq-ref (response-headers response) 'location)))))

(define (page-with-cookie path token)
  "The page PATH as `(status type body)', asked with the session TOKEN."
  (receive (response body)
      (http-request (string->uri (string-append base-url path))
                    #:headers `((cookie
                                 . ,(string-append "x-bewaking-lucidplan="
                                                   (or token ""))))
                    #:streaming? #f)
    (list (response-code response)
          (car (response-content-type response))
          (if (string? body) body ""))))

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
         (test "a private project is not a project a stranger may find"
               #:shuffle? #f
               ;; An instance is public by being reachable, so a project that
               ;; wants to be quieter than the instance has to be quieter here:
               ;; it is left out of the list, out of the sitemap, and an
               ;; address that names it answers as though it were not there --
               ;; a locked door that says whose door it is names its owner to
               ;; anyone who guesses.
               (let ((listing (body-of "/projects"))
                     (sitemap (body-of "/sitemap.xml")))
                 (assert-contains #:name
                                  "a project anyone may read is listed"
                                  #:expect listing
                                  #:got fixture-project)
                 (assert-contains #:name
                                  "a project whose backlog is private is listed"
                                  #:expect listing
                                  #:got "Backlog Fixture")
                 (assert-false (string-contains listing "Private Fixture")
                               #:name "a private project is not listed")
                 (assert-false (string-contains sitemap fixture-private-project)
                               #:name "and the sitemap does not name it")
                 (assert-false (string-contains sitemap fixture-backlog-project)
                               #:name "nor does it name a private backlog")))
         (test "a private backlog is not read by a stranger"
               #:shuffle? #f
               (assert-equal #:name
                             "a private project answers as though it were not there"
                             #:expect 404
                             #:got (status-of (string-append "/tickets/"
                                                             fixture-private-project)))
               (call-with-values
                   (lambda ()
                     (fetch (string-append "/tickets/"
                                           fixture-backlog-project)))
                 (lambda (status type body location)
                   (assert-equal #:name
                                 "a private backlog asks the reader to sign in"
                                 #:expect 302
                                 #:got status)
                   (assert-equal #:name
                                 "and says where"
                                 #:expect "/login"
                                 #:got location)))
               (assert-equal #:name
                             "while a public backlog is still a page"
                             #:expect 200
                             #:got (status-of (string-append "/tickets/"
                                                             fixture-project))))
         (test "the same backlogs open for a reader who is signed in"
               #:shuffle? #f
               (let* ((session (call-with-values
                                   (lambda ()
                                     (sign-in #:email fixture-reader-email
                                              #:password fixture-reader-password))
                                 list))
                      (token (third session)))
                 (assert-equal #:name
                               "a project shared with the reader's team opens"
                               #:expect 200
                               #:got (car (page-with-cookie
                                           (string-append "/tickets/"
                                                          fixture-shared-project)
                                           token)))
                 (assert-equal #:name
                               "a private project that is no team of theirs does not"
                               #:expect 404
                               #:got (car (page-with-cookie
                                           (string-append "/tickets/"
                                                          fixture-private-project)
                                           token)))
                 (assert-equal #:name
                               "and so does the project that was listed anyway"
                               #:expect 200
                               #:got (car (page-with-cookie
                                           (string-append "/tickets/"
                                                          fixture-backlog-project)
                                           token)))
                 (assert-contains #:name
                                  "the list inside a session names the project its team shares"
                                  #:expect (caddr (page-with-cookie "/projects"
                                                                    token))
                                  #:got "Shared Fixture")
                 ;; A project that is private *and* for particular people is
                 ;; for those people: the reader is in the team it is shared
                 ;; with, and is not the account the other one names.
                 (assert-equal #:name
                               "a project shared with the reader's team opens"
                               #:expect 200
                               #:got (car (page-with-cookie
                                           (string-append "/tickets/"
                                                          fixture-shared-project)
                                           token)))
                 (assert-equal #:name
                               "a project somebody else owns does not"
                               #:expect 404
                               #:got (car (page-with-cookie
                                           (string-append "/tickets/"
                                                          fixture-owned-project)
                                           token)))))
         (test "a project is for the account it names, and the teams it names"
               #:shuffle? #f
               ;; The other side of the same rule: the owner account owns one
               ;; of these and is in no team, so it opens that one and not the
               ;; team's.
               (let* ((session (call-with-values
                                   (lambda ()
                                     (sign-in #:email fixture-owner-email
                                              #:password fixture-reader-password))
                                 list))
                      (token (third session)))
                 (assert-equal #:name
                               "the owner opens the project it owns"
                               #:expect 200
                               #:got (car (page-with-cookie
                                           (string-append "/tickets/"
                                                          fixture-owned-project)
                                           token)))
                 (assert-equal #:name
                               "and not one that is somebody else's team"
                               #:expect 404
                               #:got (car (page-with-cookie
                                           (string-append "/tickets/"
                                                          fixture-shared-project)
                                           token)))))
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
         (test "a reader changes their own password"
               #:shuffle? #f
               ;; The form asks for the password the reader has now, so the
               ;; two ways to be refused -- a password they do not hold, and a
               ;; confirmation that does not match -- are read first, and then
               ;; the change itself is read by signing in with what it wrote.
               (let* ((session (call-with-values
                                   (lambda ()
                                     (sign-in #:email fixture-hobby-email
                                              #:password fixture-reader-password))
                                 list))
                      (token (third session))
                      (new "a longer passphrase, 42")
                      (form (lambda (current password confirm)
                              (string-append "current-password=" current
                                             "&new-password=" password
                                             "&confirm-password=" confirm))))
                 (call-with-values
                     (lambda ()
                       (post-form "/me/password" token
                                  (form "not-my-password" new new)))
                   (lambda (status location)
                     (assert-contains #:name
                                      "a password the reader does not hold is refused"
                                      #:expect (or location "")
                                      #:got "error=current")))
                 (call-with-values
                     (lambda ()
                       (post-form "/me/password" token
                                  (form fixture-reader-password new "other")))
                   (lambda (status location)
                     (assert-contains #:name
                                      "a confirmation that does not match is refused"
                                      #:expect (or location "")
                                      #:got "error=mismatch")))
                 (call-with-values
                     (lambda ()
                       (post-form "/me/password" token
                                  (form fixture-reader-password new new)))
                   (lambda (status location)
                     (assert-contains #:name
                                      "the password the reader holds is accepted"
                                      #:expect (or location "")
                                      #:got "changed=true")))
                 (call-with-values
                     (lambda ()
                       (sign-in #:email fixture-hobby-email #:password new))
                   (lambda (status location token*)
                     (assert-equal #:name
                                   "the new password signs the reader in"
                                   #:expect "/projects?login_succeeded=true"
                                   #:got location)))
                 (call-with-values
                     (lambda ()
                       (sign-in #:email fixture-hobby-email
                                #:password fixture-reader-password))
                   (lambda (status location token*)
                     (assert-equal #:name
                                   "and the password it replaced no longer does"
                                   #:expect "/login?login_failed=true"
                                   #:got location)))))
         (test "an operator does not close or demote their own account"
               #:shuffle? #f
               ;; Both would take the operator's own way back into this page
               ;; away mid-action, so the page refuses them and says why; who
               ;; else may do it is another operator's decision.
               (let* ((session (call-with-values
                                   (lambda ()
                                     (sign-in #:email fixture-operator-email
                                              #:password fixture-reader-password))
                                 list))
                      (token (third session))
                      (cookie (string-append "x-bewaking-lucidplan=" token)))
                 (call-with-values
                     (lambda ()
                       (post-form "/users/delete" token
                                  "id=aaaaaaaa-0000-4444-8888-000000000000"))
                   (lambda (status location)
                     (assert-contains #:name
                                      "closing your own account is refused"
                                      #:expect (or location "")
                                      #:got "error=self")))
                 ;; Still signed in and still an operator, which is what the
                 ;; refusal is for.
                 (assert-equal #:name
                               "the account is still there, and still an operator"
                               #:expect 200
                               #:got (car (page-with-cookie "/users/manage"
                                                            token)))
                 (call-with-values
                     (lambda ()
                       (post-form "/users/edit/aaaaaaaa-0000-4444-8888-000000000000"
                                  token
                                  "username=Fixture+Operator&email=operator%40example.org"))
                   (lambda (status location)
                     (assert-contains #:name
                                      "taking the manage grant from yourself is refused"
                                      #:expect (or location "")
                                      #:got "error=locked-out")))))
         (test "a deleted account is signed out at once"
               #:shuffle? #f
               ;; The session is a token in the reader's jar, so closing an
               ;; account has to reach the token too: the guard answers from
               ;; the account's row, which is what makes a deletion a deletion
               ;; rather than a request that the reader sign out.
               (let* ((doomed (call-with-values
                                  (lambda ()
                                    (sign-in #:email fixture-temp-email
                                             #:password fixture-reader-password))
                                list))
                      (doomed-token (third doomed))
                      (session (call-with-values
                                  (lambda ()
                                    (sign-in #:email fixture-operator-email
                                             #:password fixture-reader-password))
                                list))
                      (operator-token (third session)))
                 (assert-equal #:name
                               "the account is signed in before it is closed"
                               #:expect 200
                               #:got (car (page-with-cookie "/me" doomed-token)))
                 (call-with-values
                     (lambda ()
                       (post-form "/users/delete" operator-token
                                  (string-append "id=" fixture-temp-id)))
                   (lambda (status location)
                     (assert-contains #:name
                                      "the operator closes it"
                                      #:expect (or location "")
                                      #:got "deleted=true")))
                 (assert-equal #:name
                               "and the session it was holding is refused"
                               #:expect 302
                               #:got (car (page-with-cookie "/me" doomed-token)))))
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
         (test "a refused sign-in answers with nobody's session"
               #:shuffle? #f
               ;; The framework builds one cookie record for a rule when the
               ;; rule is registered, and hands that same record to every
               ;; answer the rule gives.  So a route that wrote its session
               ;; with `:cookies-set!' was answering *every* later request
               ;; with the last visitor's live token -- including a stranger
               ;; whose password was wrong.  What is read here is that
               ;; record: a real sign-in sets a session, and a refused one
               ;; hands out no session at all.
               (let ((real (call-with-values
                               (lambda ()
                                 (sign-in #:email fixture-reader-email
                                          #:password fixture-reader-password))
                             list)))
                 (assert-true (and (third real) (string? (third real)))
                              #:name "a real sign-in does set a session")
                 (call-with-values
                     (lambda ()
                       (sign-in #:email "nobody@example.org" #:password "nope"))
                   (lambda (status location token)
                     (assert-equal #:name
                                   "a wrong password goes back to the form"
                                   #:expect "/login?login_failed=true"
                                   #:got location)
                     (assert-false token
                                   #:name "and answers with no session cookie")))))
         (test "a sign-in mints a session the same server reads back"
               #:shuffle? #f
               ;; The sign-in is the one place a session is written, and every
               ;; page behind a sign-in is where it is read.  A format the
               ;; writer emits and the reader refuses would look exactly like a
               ;; wrong password from the outside, so the cookie is read here,
               ;; recognised as the envelope it is, and sent back.
               (call-with-values
                   (lambda ()
                     (sign-in #:email fixture-reader-email
                              #:password fixture-reader-password))
                 (lambda (status location token)
                   (assert-equal #:name
                                 "the right password is answered with the dashboard"
                                 #:expect "/projects?login_succeeded=true"
                                 #:got location)
                   (assert-true (and token (string-prefix? "BWK5." token))
                                #:name "and the session it sets is a BWK5 envelope")
                   (assert-equal #:name
                                 "the page behind the sign-in opens with that session"
                                 #:expect 200
                                 #:got (car (page-with-cookie "/me" token)))
                   (assert-contains #:name
                                    "and it is the reader's own page"
                                    #:expect (caddr (page-with-cookie "/me" token))
                                    #:got fixture-reader-name))))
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
