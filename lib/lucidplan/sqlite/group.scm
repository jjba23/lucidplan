;; lucidplan - free and open project management for everyone
;;
;; SPDX-License-Identifier: MIT
;; Copyright © Josep Bigorra <jjbigorra@gmail.com>

(define-module (lucidplan sqlite group)
  #:declarative? #t
  #:use-module (srfi srfi-9)
  #:use-module (kracht prelude)
  #:use-module (artanis db)
  #:use-module (lucidplan sqlite util)
  #:use-module (lucidplan domain group)
  #:export (make-sqlite-group-repository))

;; --- SQLite implementation ---
(define (make-sqlite-group-repository rc)
  (define columns
    '(id name slug created-at updated-at deleted-at))

  ;; The columns of an account this layer reads: a list of people is a list of
  ;; names and addresses, and nothing here ever needs a password.
  (define user-columns
    '(id username email))

  (define conn
    (DB-open rc))

  (define execute-write
    (db-write conn))

  (define execute-read
    (db-read conn))

  (define (get-groups)
    (execute-read "get-groups"
                  (sql-select 'group
                              #:columns columns
                              #:where '((deleted-at is null))
                              #:order-by '((name asc)))))

  (define (get-group-by-id id)
    (let ((rows (execute-read "get-group-by-id"
                              (sql-select 'group
                                          #:columns columns
                                          #:where (list '(deleted-at is null)
                                                        (cons 'id id))
                                          #:limit 1))))
      (if (nil? rows) #f
          (car rows))))

  (define (get-group-by-slug slug)
    (let ((rows (execute-read "get-group-by-slug"
                              (sql-select 'group
                                          #:columns columns
                                          #:where (list '(deleted-at is null)
                                                        (cons 'slug slug))
                                          #:limit 1))))
      (if (nil? rows) #f
          (car rows))))

  (define (insert-group attrs)
    (execute-write "insert-group"
                   (sql-insert 'group attrs)))

  (define (update-group id attrs)
    (execute-write "update-group"
                   (sql-update 'group attrs #:where (list (cons 'id id)))))

  (define (soft-delete-group id)
    (execute-write "soft-delete-group"
                   (sql-update 'group
                               `((deleted-at unquote
                                             (current-time)))
                               #:where (list (cons 'id id)))))

  ;; The people in a team, joined to the accounts themselves so that a list of
  ;; a team reads as names and addresses rather than as ids nobody knows.
  (define (get-group-members group-id)
    (execute-read "get-group-members"
                  (sql-parameterize
                   (format #f
                           "SELECT ~a FROM \"user\" WHERE id IN (SELECT user_id FROM group_member WHERE group_id = ?) ORDER BY username ASC"
                           (quoted-sql-columns user-columns))
                   (list group-id))))

  (define (group-member group-id user-id)
    (let ((rows (execute-read "group-member?"
                              (sql-select 'group_member
                                          #:columns '(group-id user-id)
                                          #:where (list (cons 'group-id
                                                              group-id)
                                                        (cons 'user-id
                                                              user-id))
                                          #:limit 1))))
      (and (not (nil? rows)) #t)))

  (define (add-group-member group-id user-id)
    ;; `INSERT OR IGNORE' rather than a check and a write: the pair is the
    ;; primary key, so a second putting-in is the database's business and not a
    ;; race between two operators pressing the same button.
    (execute-write "add-group-member"
                   (sql-parameterize
                    "INSERT OR IGNORE INTO group_member (group_id, user_id) VALUES (?, ?)"
                    (list group-id user-id))))

  (define (remove-group-member group-id user-id)
    (execute-write "remove-group-member"
                   (sql-parameterize
                    "DELETE FROM group_member WHERE group_id = ? AND user_id = ?"
                    (list group-id user-id))))

  (mk-group-repository #:get-groups-proc get-groups
                       #:get-group-by-id-proc get-group-by-id
                       #:get-group-by-slug-proc get-group-by-slug
                       #:insert-group-proc insert-group
                       #:update-group-proc update-group
                       #:soft-delete-group-proc soft-delete-group
                       #:get-group-members-proc get-group-members
                       #:group-member-proc group-member
                       #:add-group-member-proc add-group-member
                       #:remove-group-member-proc remove-group-member))
