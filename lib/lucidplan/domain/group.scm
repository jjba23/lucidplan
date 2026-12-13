;; lucidplan - free and open project management for everyone
;;
;; SPDX-License-Identifier: MIT
;; Copyright © Josep Bigorra <jjbigorra@gmail.com>

;;; A team, named once.
;;;
;;; A project is shared with people, and a project shared with six addresses is
;;; a project edited six times whenever the team changes.  A group is that list
;;; of people given a name: the team is written down here, and a project points
;;; at the team.
;;;
;;; What a group does *not* do is grant anything.  The permissions this
;;; application checks -- `lucidplan:ticket-create' and the rest -- are still
;;; held by an account and still checked by the guards; belonging to a team is
;;; how a reader is *included*, in a private project and in a list of projects,
;;; not what a reader may write.  That distinction is the whole design: a team
;;; is about who a thing is for, a grant is about what a person may do.
;;;
;;; A project's own link to a group lives with the project (see
;;; `(lucidplan domain project)'), because the question "is this project for
;;; me" is asked of the project.

(define-module (lucidplan domain group)
  #:declarative? #t
  #:use-module (srfi srfi-9)
  #:use-module (lucidplan domain repo)
  #:export (get-groups get-group-by-id get-group-by-slug
                        insert-group update-group soft-delete-group
                        get-group-members group-member? add-group-member
                        remove-group-member group-slug))

;; -- Record definition ---

(define-record-with-kw (<group-repository> %make-group-repository
                                          group-repository?)
                       mk-group-repository
                       (get-groups-proc repo-get-groups)
                       (get-group-by-id-proc repo-get-group-by-id)
                       (get-group-by-slug-proc repo-get-group-by-slug)
                       (insert-group-proc repo-insert-group)
                       (update-group-proc repo-update-group)
                       (soft-delete-group-proc repo-soft-delete-group)
                       (get-group-members-proc repo-get-group-members)
                       (group-member-proc repo-group-member)
                       (add-group-member-proc repo-add-group-member)
                       (remove-group-member-proc repo-remove-group-member))

;; --- eDSL: Embedded Domain Specific Language ---

(define-repo-method get-groups repo-get-groups
 "Retrieves every team of this instance, by name.")

(define-repo-method get-group-by-id repo-get-group-by-id
 "Retrieves the team matching ID, or #f.")

(define-repo-method get-group-by-slug repo-get-group-by-slug
 "Retrieves the team matching SLUG -- the name it is addressed by -- or #f.")

(define-repo-method insert-group repo-insert-group
 "Writes a team, as an alist of its columns.")

(define-repo-method update-group repo-update-group
 "Writes ATTRS into the team matching ID.")

(define-repo-method soft-delete-group repo-soft-delete-group
 "Takes the team matching ID out of every list, without deleting its rows.")

(define-repo-method get-group-members repo-get-group-members
 "Retrieves the accounts belonging to GROUP-ID, as rows of the account table.")

(define-repo-method group-member repo-group-member
 "Answer #t when USER-ID belongs to GROUP-ID.")

(define-repo-method add-group-member repo-add-group-member
 "Puts USER-ID into GROUP-ID.  A second putting-in is not an error, and not a
second membership.")

(define-repo-method remove-group-member repo-remove-group-member
 "Takes USER-ID out of GROUP-ID, if it was in it.")

;; --- The name a team is addressed by ---

(define (group-slug text)
  "Answer TEXT as the address of a team: lower case, hyphens for spaces.

A team is named once and then pointed at, so its address has to survive being
typed, copied and pasted: it carries no spaces, and the same words always give
the same slug."
  (let* ((down (string-downcase (if (string? text) text "")))
         (dashed (string-map (lambda (c)
                               (if (or (char-alphabetic? c)
                                       (char-numeric? c))
                                   c #\-))
                             down))
         (squeezed (let loop ((chars (string->list dashed))
                              (out '())
                              (last-hyphen? #t))
                     (cond
                       ((null? chars) (list->string (reverse out)))
                       ((char=? (car chars) #\-)
                        (if last-hyphen?
                            (loop (cdr chars) out #t)
                            (loop (cdr chars) (cons #\- out) #t)))
                       (else (loop (cdr chars)
                                   (cons (car chars) out)
                                   #f))))))
    (string-trim-both squeezed #\-)))
