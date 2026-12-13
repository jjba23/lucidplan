;; lucidplan - free and open project management for everyone
;;
;; SPDX-License-Identifier: MIT
;; Copyright © Josep Bigorra <jjbigorra@gmail.com>

(define-artanis-controller groups)

;;; A team, and the people in it.
;;;
;;; Everything here answers `lucidplan:modify-permissions': a team decides who
;;; a private project is for, so naming one is the same kind of act as granting
;;; a permission, and the pages that read a team are the pages an operator
;;; reads.  Belonging to a team is not a grant -- see `(lucidplan domain
;;; group)' -- so nothing here writes to an account's permissions.

(import (lucidplan html)
        (lucidplan auth)
        (kracht prelude)
        (web uri)
        (uuid generate)
        (lucidplan sqlite group)
        (lucidplan domain group)
        (lucidplan sqlite user)
        (lucidplan domain user)
        (app views groups))

(get "/groups"
     #:mime 'xml
     #:i18n '(cookie "lang")
     #:cookies #t
     (lambda (rc)
       (define (show)
         (let* ((group-repo (make-sqlite-group-repository rc))
                (teams (get-groups group-repo))
                (members (map (lambda (team)
                                (cons (assq-ref team 'id)
                                      (get-group-members
                                       group-repo
                                       (assq-ref team 'id))))
                              teams)))
           (response-emit (:mime rc
                                 (groups-page (:i18n rc)
                                              #:teams teams
                                              #:members members)))))
       (bewaking-endpoint #:token-name session-cookie-name
                          #:needed-permissions '(lucidplan:modify-permissions)
                          #:rc rc
                          #:happy-flow show
                          #:unhappy-flow back-to-login)))

;; A team is created from a name: its address is that name made safe to type,
;; and two teams cannot share one, which the table says with a unique slug and
;; this answers with a notice.
(post "/groups/new"
      #:mime 'xml
      #:cookies #t
      (lambda (rc)
        (define (create)
          (let* ((body (alist-from-url-encoded-body (rc-body rc)))
                 (name (string-trim (or (assoc-ref body "name") "")
                                    #\space))
                 (slug (group-slug name))
                 (group-repo (make-sqlite-group-repository rc)))
            (cond
              ((or (string-null? name) (string-null? slug))
               (redirect-to rc
                            (string->uri (format #f
                                          "~a/groups?error=missing"
                                          (current-myhost)))
                            #:status 302))
              ((get-group-by-slug group-repo slug)
               (redirect-to rc
                            (string->uri (format #f
                                          "~a/groups?error=taken"
                                          (current-myhost)))
                            #:status 302))
              (else
               (insert-group group-repo
                             `((id unquote (generate-string-uuid))
                               (name unquote name)
                               (slug unquote slug)
                               (created-at unquote (current-time))))
               (redirect-to rc
                            (string->uri (format #f
                                          "~a/groups/~a"
                                          (current-myhost) slug))
                            #:status 302)))))
        (bewaking-endpoint #:token-name session-cookie-name
                           #:needed-permissions
                           '(lucidplan:modify-permissions)
                           #:rc rc
                           #:happy-flow create
                           #:unhappy-flow back-to-login)))

(get "/groups/:slug"
     #:mime 'xml
     #:i18n '(cookie "lang")
     #:cookies #t
     (lambda (rc)
       (define (show)
         (let* ((group-repo (make-sqlite-group-repository rc))
                (user-repo (make-sqlite-user-repository rc))
                (team (get-group-by-slug group-repo (params rc "slug"))))
           (if (not team)
               (redirect-to rc
                            (string->uri (format #f
                                          "~a/groups?error=unknown"
                                          (current-myhost)))
                            #:status 302)
               (let* ((members (get-group-members group-repo
                                                  (assq-ref team 'id)))
                      (member-ids (map (lambda (m)
                                         (assq-ref m 'id))
                                       members))
                      ;; The accounts that are not in the team yet: an
                      ;; operator adds a colleague by name from the list,
                      ;; rather than by typing an address from memory.
                      (others (filter (lambda (u)
                                        (not (member (assq-ref u 'id)
                                                     member-ids)))
                                      (get-users user-repo))))
                 (response-emit
                  (:mime rc
                         (group-page (:i18n rc)
                                     #:team team
                                     #:members members
                                     #:others others
                                     #:error (group-page-error
                                              (:i18n rc)
                                              (get-from-qstr rc "error"))
                                     #:notice (if (equal? "true"
                                                          (get-from-qstr
                                                           rc "changed"))
                                                  ((:i18n rc)
                                                   "the team was changed")
                                                  #f))))))))
       (bewaking-endpoint #:token-name session-cookie-name
                          #:needed-permissions '(lucidplan:modify-permissions)
                          #:rc rc
                          #:happy-flow show
                          #:unhappy-flow back-to-login)))

;;; What a refusal on a team's page says, above the page.
(define (group-page-error G_ code)
  (cond
    ((equal? "missing" code)
     (G_ "a team needs a name"))
    ((equal? "taken" code)
     (G_ "a team with that name already exists"))
    ((equal? "unknown" code)
     (G_ "there is no team with that name"))
    ((equal? "nobody" code)
     (G_ "that account is not one this instance knows"))
    (else #f)))

(post "/groups/:slug/member/add"
      #:mime 'xml
      #:cookies #t
      (lambda (rc)
        (define (add)
          (let* ((body (alist-from-url-encoded-body (rc-body rc)))
                 (user-id (or (assoc-ref body "user-id") ""))
                 (group-repo (make-sqlite-group-repository rc))
                 (user-repo (make-sqlite-user-repository rc))
                 (team (get-group-by-slug group-repo (params rc "slug"))))
            (if (and team (get-user-by-id user-repo user-id))
                (begin
                  (add-group-member group-repo (assq-ref team 'id) user-id)
                  (redirect-to rc
                               (string->uri (format #f
                                             "~a/groups/~a?changed=true"
                                             (current-myhost)
                                             (assq-ref team 'slug)))
                               #:status 302))
                (redirect-to rc
                             (string->uri (format #f
                                           "~a/groups/~a?error=nobody"
                                           (current-myhost)
                                           (params rc "slug")))
                             #:status 302))))
        (bewaking-endpoint #:token-name session-cookie-name
                           #:needed-permissions
                           '(lucidplan:modify-permissions)
                           #:rc rc
                           #:happy-flow add
                           #:unhappy-flow back-to-login)))

(post "/groups/:slug/member/remove"
      #:mime 'xml
      #:cookies #t
      (lambda (rc)
        (define (remove)
          (let* ((body (alist-from-url-encoded-body (rc-body rc)))
                 (group-repo (make-sqlite-group-repository rc))
                 (team (get-group-by-slug group-repo (params rc "slug"))))
            (when team
              (remove-group-member group-repo
                                   (assq-ref team 'id)
                                   (or (assoc-ref body "user-id") "")))
            (redirect-to rc
                         (string->uri (format #f
                                       "~a/groups/~a?changed=true"
                                       (current-myhost)
                                       (params rc "slug")))
                         #:status 302)))
        (bewaking-endpoint #:token-name session-cookie-name
                           #:needed-permissions
                           '(lucidplan:modify-permissions)
                           #:rc rc
                           #:happy-flow remove
                           #:unhappy-flow back-to-login)))

(post "/groups/:slug/delete"
      #:mime 'xml
      #:cookies #t
      (lambda (rc)
        (define (close)
          (let* ((group-repo (make-sqlite-group-repository rc))
                 (team (get-group-by-slug group-repo (params rc "slug"))))
            (when team
              (soft-delete-group group-repo (assq-ref team 'id)))
            (redirect-to rc
                         (string->uri (format #f "~a/groups"
                                              (current-myhost)))
                         #:status 302)))
        (bewaking-endpoint #:token-name session-cookie-name
                           #:needed-permissions
                           '(lucidplan:modify-permissions)
                           #:rc rc
                           #:happy-flow close
                           #:unhappy-flow back-to-login)))
