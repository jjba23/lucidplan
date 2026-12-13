;; lucidplan - free and open project management for everyone
;;
;; SPDX-License-Identifier: MIT
;; Copyright © Josep Bigorra <jjbigorra@gmail.com>

;;; Who a project is for, read from the project's own row.
;;;
;;; An instance is public by being reachable, so a project that wants to be
;;; quieter than the instance has to say so: one of three audiences, and every
;;; page that lists a project or opens its backlog asks the same two questions
;;; of it -- may this be listed, and is what is inside it public.  These
;;; readings pin the answers, including the one a row written before the column
;;; existed gives.

(define-module (veritas unit visibility-spec)
  #:use-module (veritas veritas)
  #:use-module (lucidplan domain project)
  #:use-module (lucidplan domain group)
  #:export (spec))

(define (a-project visibility)
  `((human-id . "a-project")
    (title . "A project")
    ,@(if visibility
          `((visibility . ,visibility))
          '())))

(define visibility-suite
  (suite "a project says who it is for"
         (test "a public project is listed and its backlog is for anyone"
               (let ((p (a-project "public")))
                 (assert-true (project-listed? p) #:name "it is listed")
                 (assert-true (project-backlog-public? p)
                              #:name "and what is inside it is public")))
         (test "a private backlog is listed, and nothing inside it is"
               (let ((p (a-project "backlog-private")))
                 (assert-true (project-listed? p) #:name "the project is listed")
                 (assert-false (project-backlog-public? p)
                               #:name "its backlog is not for anyone")))
         (test "a private project is not listed at all"
               (let ((p (a-project "private")))
                 (assert-false (project-listed? p) #:name "it is not listed")
                 (assert-false (project-backlog-public? p)
                               #:name "and nothing inside it is public")))
         (test "a row written before the column existed is public"
               ;; Every project an instance already had was for anyone: the
               ;; migration says so with its default, and this says a row that
               ;; somehow carries no value is read the same way.
               (let ((p (a-project #f)))
                 (assert-equal #:name
                               "no value reads as the default"
                               #:expect "public"
                               #:got (project-visibility p))
                 (assert-true (project-backlog-public? p)
                              #:name "so its backlog is public")))
         (test "a value nobody recognises is not a quieter project"
               ;; The column decides who may read a backlog, so a spelling
               ;; this build does not know must not mean "private" (which
               ;; would hide a project) nor widen one: it reads as public,
               ;; which is what the migration wrote for every row.
               (assert-equal #:name
                             "an unknown value reads as public"
                             #:expect "public"
                             #:got (project-visibility (a-project "everyone"))))))

;;; A team is addressed by a name made safe to type: the same words always give
;;; the same address, and nothing in it has to be escaped anywhere.
(define slug-suite
  (suite "a team is addressed by its name"
         (test "the address is the name, lower case and hyphenated"
               (assert-equal #:name
                             "spaces and case are folded away"
                             #:expect "platform-team"
                             #:got (group-slug "Platform Team")))
         (test "nothing an address cannot carry survives"
               (assert-equal #:name
                             "punctuation becomes a gap, and no gap is doubled"
                             #:expect "ops-sre"
                             #:got (group-slug "  Ops & SRE! ")))
         (test "the same words always give the same address"
               (assert-equal #:name
                             "one answer, whatever the spacing"
                             #:expect (group-slug "Platform  Team")
                             #:got (group-slug " platform team ")))
         (test "a name with nothing addressable in it is no address"
               (assert-equal #:name
                             "punctuation alone is empty"
                             #:expect ""
                             #:got (group-slug "!!!")))))

(define (spec)
  (veritas-run visibility-suite)
  (veritas-run slug-suite))
