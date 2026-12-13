;; lucidplan - free and open project management for everyone
;;
;; SPDX-License-Identifier: MIT
;; Copyright © Josep Bigorra <jjbigorra@gmail.com>

;;; The session token, and the envelope it is written in.
;;;
;;; A sign-in mints one token and every page and API call reads it back, so the
;;; envelope bewaking writes it in is the whole of LucidPlan's session state: a
;;; format the writer stopped emitting, or a reader that stopped accepting the
;;; writer's, is every reader signed out at once.  These readings pin the pair
;;; at the one place both halves are visible -- a token is minted with the
;;; deployment's keys, opened with the same ones, and read for the owner it was
;;; minted for -- and they say what happens to a token minted before the move:
;;; the old format opens nothing, and a reader meets the sign-in page rather
;;; than an error.
;;;
;;; The keys are `(lucidplan env)'s, which is the module the suite runs with:
;;; a deployment keeps its own in its `env.scm', and the two are read the same
;;; way.

(define-module (veritas unit session-token-spec)
  #:use-module (veritas veritas)
  #:use-module (bewaking bewaking)
  #:use-module (lucidplan env)
  #:use-module (srfi srfi-13)
  #:export (spec))

;; The owner a token is minted for: the fields a sign-in hands bewaking, in the
;; shape `app/controllers/login.scm' builds them.
(define (owner-details)
  `((id . "9d3f0f7a-0000-4000-8000-000000000000")
    (email . "lena@example.org")
    (name . "Lena")
    (permissions lucidplan:ticket-create lucidplan:project-create)))

(define (a-session)
  "A session token, minted the way a sign-in mints one."
  (generate-token #:encryption-key encryption-key
                  #:signing-key signing-key
                  #:get-owner-details owner-details))

(define (without-the-wrapper-s-complaint thunk)
  "Call THUNK with the error port discarded.

The safe wrappers answer #f *and* print the reason, which is right for a
deployment and noise in a reading that is asking for the failure.  What is read
here is the value, so the line is not kept."
  (with-error-to-port (%make-void-port "w") thunk))

(define session-token-suite
  (suite "a session is a BWK5 envelope"
         (test "a sign-in mints the post-quantum envelope"
               (let* ((token (a-session))
                      (metadata (envelope-metadata #:sealed token)))
                 (assert-true (string-prefix? "BWK5." token)
                              #:name "the token opens with the BWK5 version tag")
                 (assert-equal #:name
                               "and the envelope says so without a key"
                               #:expect "BWK5"
                               #:got (assoc-ref metadata 'version))))
         (test "the same keys open it, and it carries the owner"
               (let* ((token (a-session))
                      (payload (decrypt-token #:token token
                                              #:encryption-key encryption-key
                                              #:signing-key signing-key)))
                 (assert-true (token-valid? #:token payload)
                              #:name "the token is well formed and has not expired")
                 (assert-equal #:name
                               "it names the account it was minted for"
                               #:expect "lena@example.org"
                               #:got (assoc-ref payload 'owner-email))
                 (assert-true (has-needed-permissions?
                               #:needed '(lucidplan:ticket-create)
                               #:present (assoc-ref payload
                                                    'owner-permissions))
                              #:name "and the permissions the guard is asked about")))
         (test "another deployment's keys open nothing"
               (let ((token (a-session)))
                 (assert-false
                  (without-the-wrapper-s-complaint
                   (lambda ()
                     (decrypt-token #:token token
                                    #:encryption-key
                                    "ffffffff-ffff-4fff-8fff-ffffffffffff"
                                    #:signing-key
                                    "eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee")))
                  #:name "a token sealed to other keys is no session")))
         (test "a session sealed in the old format signs the reader out"
               ;; The body is what a BWK3 cookie carried: the header of the
               ;; format, and a hexadecimal body in the place the body goes.
               ;; What is read is that the reader refuses it as a value rather
               ;; than raising where a page would have to catch it.
               (assert-false
                (without-the-wrapper-s-complaint
                 (lambda ()
                   (decrypt-token #:token
                                  "BWK3.default.1700000000.1700003600.00"
                                  #:encryption-key encryption-key
                                  #:signing-key signing-key)))
                #:name "an envelope of the format this writer stopped emitting is refused"))))

(define (spec)
  (veritas-run session-token-suite))
