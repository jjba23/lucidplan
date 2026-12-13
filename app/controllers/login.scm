;; lucidplan - free and open project management for everyone
;;
;; SPDX-License-Identifier: MIT
;; Copyright © Josep Bigorra <jjbigorra@gmail.com>

(define-artanis-controller login)

(import (lucidplan html)
        (lucidplan auth)
        (web uri)
        (ice-9 string-fun)
        (bewaking bewaking)
        (artanis security nss)
        (lucidplan env)
        (kracht prelude)
        (lucidplan sqlite user)
        (lucidplan domain user)
        (app views login))

;; The sign-in page is also where the outcome of an attempt is read: a wrong
;; password, a reset that went through, a reset link that had aged out, or a
;; request that may or may not have matched an account.  Each is written as a
;; short notice above the forms rather than as a redirect to a bare page, so
;; the reader is told what happened and can try again without losing the page.
(get "/login"
     #:mime 'xml
     #:i18n '(cookie "lang")
     (lambda (rc)
       (let* ((G_ (:i18n rc))
              (flag? (lambda (key)
                       (equal? "true"
                               (get-from-qstr rc key))))
              (notices (filter (lambda (notice)
                                 notice)
                               (list (if (flag? "login_failed")
                                         (G_
                                          "that email and password did not match, please try again")
                                         #f)
                                     (if (flag? "has-reset-password")
                                         (G_
                                          "your password was reset, please sign in with the new one")
                                         #f)
                                     (if (flag? "invalid-reset-token")
                                         (G_
                                          "that password reset link is no longer valid, please request a new one")
                                         #f)
                                     (if (flag? "sent-password-reset")
                                         (G_
                                          "if that account exists, a reset link is on its way to its email address")
                                         #f)))))
         (response-emit (:mime rc
                               (login-page G_
                                           #:notices notices))))))

(post "/login"
      #:cookies #t
      (lambda (rc)
        (let* ((body (alist-from-url-encoded-body (rc-body rc)))
               (email (assoc-ref body "email"))
               (password (assoc-ref body "password"))
               (user-repo (make-sqlite-user-repository rc))
               (u (get-user-by-email user-repo email)))
          ;; The password is checked before anything is minted.  A refused
          ;; sign-in used to seal a token for a row it had not found yet, and
          ;; the answer it sent back was somebody else's session; now there is
          ;; nothing to answer with until the reader has proved the password.
          (if (not (password-matches? password u))
              (redirect-to rc
                           (string->uri (format #f
                                         "~a/login?login_failed=true"
                                         (current-myhost)))
                           #:status 302)
              (let* (;; A hash written the old way is replaced with a derived
                     ;; one on the sign-in that proves the password, which is
                     ;; the only time this process holds the plaintext.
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
                ;; The session is written on this answer and no other: see
                ;; `remember-cookie!'.
                (remember-cookie! rc session-cookie-name t)
                (redirect-to rc
                             (string->uri (format #f
                                           "~a/projects?login_succeeded=true"
                                           (current-myhost)))
                             #:status 302))))))

(get "/logout"
     #:mime 'xml
     #:i18n '(cookie "lang")
     #:cookies #t
     (lambda (rc)
       (begin
         (forget-cookie! rc session-cookie-name)

         (redirect-to rc
                      (string->uri (format #f "~a/"
                                           (current-myhost)))
                      #:status 302))))
