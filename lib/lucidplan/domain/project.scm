;; lucidplan - free and open project management for everyone
;;
;; SPDX-License-Identifier: MIT
;; Copyright © Josep Bigorra <jjbigorra@gmail.com>

(define-module (lucidplan domain project)
  #:declarative? #t
  #:use-module (srfi srfi-9)
  #:use-module (lucidplan domain repo)
  #:export (get-projects search-projects get-project-by-human-id
                         get-project-avatar
                         update-project-by-human-id insert-project
                         project-id-from-human-id
                         project-visibilities project-visibility
                         project-listed? project-backlog-public?
                         get-project-groups get-project-group-links
                         set-project-groups! project-for-user project-owner-id))

;; -- Who a project is for ---
;;
;; A project is written for one of three audiences, and every page that reads
;; one has to know which before it answers:
;;
;;   public          anyone who can reach the instance
;;   backlog-private the project itself is listed, and what is inside it -- the
;;                   backlog, the board, the sprints, the epics, the tables --
;;                   is for the people signed in to this instance
;;   private         the project is not listed at all, and an address that
;;                   names it answers as though it were not there
;;
;; These are the only two questions the rest of the application asks about
;; that: may this be listed, and is what is inside it public.  A row written
;; before the column existed answers `public', which is what it was.

(define project-visibilities
  '("public" "backlog-private" "private"))

(define (project-owner-id p)
  "The account PROJECT answers to, or #f when nobody was named.

An owner is one person: the one who answers for the project.  What it buys is
less a permission than a noun -- a project with a name on it is a project
somebody looks after -- and a private project is readable by the account it
names, which is the one case where the noun also decides something."
  (let ((who (and p (assq-ref p 'owner-id))))
    (and (string? who) (not (string-null? who)) who)))

(define (project-visibility p)
  "The audience PROJECT is written for, as one of `project-visibilities'."
  (let ((written (and p (assq-ref p 'visibility))))
    (if (and (string? written) (member written project-visibilities))
        written
        "public")))

(define (project-listed? p)
  "Answer #t when PROJECT may appear in a list, a count or a sitemap.

A private project is not a project a stranger may know exists, so it is left
out of every one of them rather than shown with a lock on it."
  (not (equal? "private" (project-visibility p))))

(define (project-backlog-public? p)
  "Answer #t when what is inside PROJECT is for anyone who asks."
  (equal? "public" (project-visibility p)))

;; -- Record definition ---

(define-record-with-kw (<project-repository> %make-project-repository
                                             project-repository?)
                       mk-project-repository
                       (get-projects-proc repo-get-projects)
                       (search-projects-proc repo-search-projects)
                       (get-project-by-human-id-proc
                        repo-get-project-by-human-id)
                       (get-project-avatar-proc repo-get-project-avatar)
                       (update-project-by-human-id-proc
                        repo-update-project-by-human-id)
                       (insert-project-proc repo-insert-project)
                       (get-project-groups-proc repo-get-project-groups)
                       (get-project-group-links-proc
                        repo-get-project-group-links)
                       (set-project-groups-proc repo-set-project-groups)
                       (project-for-user-proc repo-project-for-user))

;; --- eDSL: Embedded Domain Specific Language ---

(define-repo-method get-projects repo-get-projects
 "Retrieves a list of all active projects from the given REPO.")

(define-repo-method search-projects repo-search-projects
 "Searches for active projects matching query Q from the given REPO.")

(define-repo-method get-project-by-human-id repo-get-project-by-human-id
 "Retrieves a specific active project matching HUMAN-ID from the REPO.")

(define-repo-method get-project-groups repo-get-project-groups
 "Retrieves the teams PROJECT-ID is shared with, by name.")

(define-repo-method get-project-group-links repo-get-project-group-links
 "Retrieves every (project, team) link of this instance, for a page that draws a
list of projects: one statement rather than one per row.")

(define-repo-method set-project-groups repo-set-project-groups
 "Makes the teams of PROJECT-ID exactly GROUP-IDS.")

(define-repo-method project-for-user repo-project-for-user
 "Answer #t when PROJECT-ID is for USER-ID -- it is theirs, or it is shared with
a team they belong to.")

(define-repo-method get-project-avatar repo-get-project-avatar
 "Retrieves the picture a specific active project matching HUMAN-ID wears from
the REPO: the bytes of one version of it and the type they are served as.")

(define-repo-method update-project-by-human-id repo-update-project-by-human-id
 "Updates a project identified by HUMAN-ID with ATTRS in the given REPO.")

(define-repo-method insert-project repo-insert-project
                    "Inserts a new project using ATTRS into the given REPO.")

(define (project-id-from-human-id repo human-id)
  "Resolves the internal project ID from a given HUMAN-ID in the REPO."
  (let ((p (get-project-by-human-id repo human-id)))
    (assq-ref p
              'id)))
