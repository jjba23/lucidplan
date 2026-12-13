;; lucidplan - free and open project management for everyone
;;
;; SPDX-License-Identifier: MIT
;; Copyright © Josep Bigorra <jjbigorra@gmail.com>

(define-restful-api v1)

(import (lucidplan auth)
        (kracht prelude)
        (bewaking bewaking)
        (ice-9 textual-ports)
        (artanis security nss)
        (lucidplan env)
        (lucidplan domain project)
        (lucidplan domain ticket)
        (lucidplan domain user)
        (lucidplan sqlite project)
        (lucidplan sqlite ticket)
        (lucidplan sqlite user))

(get "/api/v1/tickets/:project"
     #:mime 'json
     #:auth '(table user "username" "password")
     #:session #t
     (lambda (rc)
       (define (do-get)
         (let* ((project-repo (make-sqlite-project-repository rc))
                (ticket-repo (make-sqlite-ticket-repository rc))
                (tickets (get-tickets ticket-repo
                                      (params rc "project")
                                      '((human-id asc)))))
           (:mime rc
                  `((data unquote
                          (list->vector tickets))))))
       (bewaking-api-endpoint #:token-name 'x-bewaking-lucidplan
                              #:needed-permissions '()
                              #:rc rc
                              #:happy-flow do-get
                              #:unhappy-flow unauthorized-api-message)))

(get "/api/v1/projects"
     #:mime 'json
     #:auth '(table user "username" "password")
     #:session #t
     (lambda (rc)
       (define (do-get)
         (let* ((project-repo (make-sqlite-project-repository rc))
                (projects (get-projects project-repo)))
           (:mime rc
                  `((data unquote
                          (list->vector projects))))))
       (bewaking-api-endpoint #:token-name 'x-bewaking-lucidplan
                              #:needed-permissions '()
                              #:rc rc
                              #:happy-flow do-get
                              #:unhappy-flow unauthorized-api-message)))

(post "/api/v1/login"
      #:mime 'json
      (lambda (rc)
        (let* ((body (alist-from-url-encoded-body (rc-body rc)))
               (email (assoc-ref body "email"))
               (password (assoc-ref body "password"))
               (user-repo (make-sqlite-user-repository rc))
               (u (get-user-by-email user-repo email)))
          ;; A token exists only for a password that matched: the answer *is*
          ;; the session, so there is nothing to seal before the check and
          ;; nothing to hand back when it fails.
          (if (not (password-matches? password u))
              (response-emit '((error . "invalid credentials, could not make token"))
                             #:status 401
                             #:headers '())
              (let* (;; The same upgrade the sign-in form makes, on the same
                     ;; proof of the password.
                     (_ (upgrade-password-hash! #:rc rc #:user u
                                                #:password password))
                     (t (mint-session-token
                         #:owner `((id unquote
                                       (assq-ref u
                                                 'id))
                                   (email unquote
                                          (assq-ref u
                                                    'email))
                                   (name unquote
                                         (assq-ref u
                                                   'username))
                                   (permissions unquote
                                                (permissions-from-column
                                                 (assq-ref u
                                                           'permissions)))))))
                (response-emit ""
                               #:status 204
                               #:headers `((x-bewaking-lucidplan unquote t))))))))
