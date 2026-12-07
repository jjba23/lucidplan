;; lucidplan - free and open project management for everyone
;;
;; SPDX-License-Identifier: MIT
;; Copyright © Josep Bigorra <jjbigorra@gmail.com>

(define-module (lucidplan auth)
  #:use-module (web uri)
  #:use-module (artanis artanis)
  #:use-module (artanis route)
  #:use-module (artanis security nss)
  #:use-module (bewaking bewaking)
  #:use-module (lucidplan env)
  #:export (back-to-login unauthorized-api-message
                          bewaking-endpoint
                          bewaking-api-endpoint
                          password-matches?
                          session-has-permission?
                          session-permissions
                          session-owner-id))

(define* (bewaking-endpoint #:key token-name
                            needed-permissions
                            happy-flow
                            unhappy-flow
                            rc)
  "Protect an HTTP endpoint with bewaking, preventing unauthorized access and
executing either happy-flow-thunk or unhappy-flow-thunk."
  (cond
    ((not (equal? #f
                  (:cookies-value rc
                                  (symbol->string token-name))))
     (let* ((t (decrypt-token #:token (:cookies-value rc
                                                      (symbol->string
                                                       token-name))
                              #:encryption-key encryption-key
                              #:signing-key signing-key))
            (has-needed-permissions (and t
                                         (has-needed-permissions? #:needed
                                          needed-permissions
                                          #:present (assoc-ref t
                                                               'owner-permissions)))))
       ;; `token-valid?' (bewaking >= 0.4.0) is the payload check and the
       ;; lifetime check in one place, so a token that is well-formed but has
       ;; aged out takes the unhappy path here.
       (cond
         ((and has-needed-permissions
               (token-valid? #:token t))
          (happy-flow))
         (else (unhappy-flow rc)))))
    (else (unhappy-flow rc))))

(define* (bewaking-api-endpoint #:key token-name
                                needed-permissions
                                happy-flow
                                unhappy-flow
                                rc)
  "Protect an HTTP REST endpoint with bewaking, preventing unauthorized access and
executing either happy-flow-thunk or unhappy-flow-thunk."
  (cond
    ((not (equal? #f
                  (get-header rc token-name)))
     (let* ((t (decrypt-token #:token (get-header rc token-name)
                              #:encryption-key encryption-key
                              #:signing-key signing-key))
            (has-needed-permissions (and t
                                         (has-needed-permissions? #:needed
                                          needed-permissions
                                          #:present (assoc-ref t
                                                               'owner-permissions)))))
       (cond
         ((and has-needed-permissions
               (token-valid? #:token t))
          (happy-flow))
         (else (unhappy-flow rc)))))
    (else (unhappy-flow rc))))

;; A page and the guards on it must agree about who may do what.  The guard a
;; writing endpoint is wrapped in refuses a request that does not hold the
;; permission the write needs, but a page that *offers* the write -- a form,
;; or the small inline control on a ticket -- is rendered before any request
;; is made, so it has to ask the same question itself: whose permissions the
;; session carries.  These two answer that, from the same cookie and the same
;; token the guard would read, so a control is shown exactly when the endpoint
;; behind it would accept it.

(define* (session-permissions #:key rc token-name)
  "Answer the permissions of the request's session, or the empty list when
it carries no valid session.

@var{token-name} is the cookie name the token travels in, as the guards name
it.  A missing, malformed or expired token is not an error here -- it is a
reader who is simply signed out -- so it answers the empty list."
  (let ((raw (:cookies-value rc
                             (symbol->string token-name))))
    (if (or (not (string? raw))
            (string-null? raw))
        '()
        (catch #t
               (lambda ()
                 (let ((t (decrypt-token #:token raw
                                         #:encryption-key encryption-key
                                         #:signing-key signing-key)))
                   (if (and t
                            (token-valid? #:token t))
                       (or (assoc-ref t
                                      'owner-permissions)
                           '())
                       '())))
               (lambda _
                 '())))))

(define* (session-has-permission? #:key rc token-name permission)
  "Answer @code{#t} when the request's session holds @var{permission}.

The question is asked of @code{session-permissions}, so it is the same
subset test the guards perform, and a page can decide whether to offer a
control by the same rule that decides whether the endpoint would honour it."
  (has-needed-permissions? #:needed (list permission)
                           #:present (session-permissions #:rc rc
                                                          #:token-name
                                                          token-name)))

(define* (session-owner-id #:key rc token-name)
  "Answer the id of the user the request's session belongs to, or @code{#f}.

A signed-in request already carries the account it was granted to -- the
id is part of the token the guard below reads -- so a page or an endpoint
that has to name the reader in a row it writes (as the author of a thing,
say) can ask here instead of decrypting the cookie a second time.  A
missing, malformed or expired token answers @code{#f}, exactly as it does
for @code{session-permissions}: a reader who is simply signed out is not an
error."
  (let ((raw (:cookies-value rc
                             (symbol->string token-name))))
    (if (or (not (string? raw))
            (string-null? raw)) #f
        (catch #t
               (lambda ()
                 (let ((t (decrypt-token #:token raw
                                         #:encryption-key encryption-key
                                         #:signing-key signing-key)))
                   (and t
                        (token-valid? #:token t)
                        (assq-ref t
                                  'owner-id))))
               (lambda _
                 #f)))))

(define (unauthorized-api-message rc)
  (response-emit '((error . "You must be authenticated to use this API endpoint"))
                 #:status 401))

(define (password-matches? password user)
  "Answer @code{#t} when @var{password} is the one @var{user}'s row was
written with.

A row keeps a salt and the SHA-256 of the password with that salt, so
signing in is a comparison and not a lookup.  @var{user} is the row the
address answered -- @code{#f} when nobody signed up with it -- and a
request that carried no password has none to compare, so both answer
@code{#f} rather than raise where they are read: an address that exists
and one that does not are refused the same way, which is also all a
reader is told."
  (and (string? password)
       user
       (equal? (string->sha-256 (string-append password (assq-ref user 'salt)))
               (assq-ref user 'password))))

(define (back-to-login rc)
  (redirect-to rc
               (string->uri (format #f "~a/login"
                                    (current-myhost)))
               #:status 302))
