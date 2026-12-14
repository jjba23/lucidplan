;; lucidplan - free and open project management for everyone
;;
;; SPDX-License-Identifier: MIT
;; Copyright © Josep Bigorra <jjbigorra@gmail.com>

;;; The pages an operator names teams on.
;;;
;;; A team is a name and the people in it, so the list of teams says what each
;;; one is called and how many are in it, and a team's own page is the roster:
;;; who is in, who could be, and a control for each.  Nobody is dragged in or
;;; out by typing an address -- both lists are made of the accounts this
;;; instance has, which is also what keeps a team from naming an account that
;;; does not exist.

(define-module (app views groups)
  #:use-module (lucidplan html)
  #:use-module (artanis artanis)
  #:use-module (artanis i18n)
  #:use-module (artanis i18n sxml)
  #:use-module (hygguile hygguile)
  #:use-module (kracht prelude)
  #:export (groups-page group-page))

(define (member-chip u)
  "One account, as the roster and the picker both draw it."
  `(div (@ (class ,(mk-class '(flex flex-row flex-wrap items-center gap-3
                                     px-3 py-2 rounded-xl
                                     bg-stone-100/75 dark:bg-onyx-700/50
                                     border-2 border-stone-500/25
                                     dark:border-onyx-100/25))))
        (span (@ (class ,(mk-class '(font-medium text-onyx-700
                                              dark:text-stone-300))))
              ,(assq-ref u 'username))
        (span (@ (class ,(mk-class '(text-sm text-onyx-500
                                            dark:text-stone-300/75))))
              ,(assq-ref u 'email))))

(define* (groups-page G_
                      #:key teams
                      (members '()))
  (html-template G_
                 #:title (G_ "teams")
                 #:canonical-path "/groups"
                 #:is-logged-in #t
                 #:body `(div (@ (class ,(mk-class '(px-4 py-8 mx-auto
                                                            max-w-3xl flex
                                                            flex-col gap-6))))
                              ,@(page-heading
                                 G_
                                 (G_ "teams")
                                 #:lead
                                 (G_
                                  "a team is a named set of accounts. Share a project with a team rather than with six addresses, and a private project is for the account it names as its owner and the teams it names here.")
                                 #:trailing
                                 `(a (@ (href "/users/manage"))
                                     ,(icon-button #:icon 'user-switch
                                                   #:content (G_
                                                              "user management"))))
                              ;; A team is created from a name; the address it
                              ;; is known by is that name made safe to type.
                              (form (@ (method POST)
                                       (action "/groups/new"))
                                    ,(field #:label (G_ "name the team")
                                            #:name "name"
                                            #:placeholder (G_ "for instance: platform")
                                            #:required #t)
                                    ,(submit-button (G_ "create the team")))
                              ,@(if (nil? teams)
                                    (list `(p (@ (class ,(mk-class '(text-onyx-500
                                                                     dark:text-stone-300/75))))
                                              ,(G_
                                                "no teams yet. A team is worth naming once two projects are shared with the same people.")))
                                    '())
                              (div (@ (class ,(mk-class '(flex flex-col gap-3))))
                                   ,@(map (lambda (team)
                                            (team-card G_ team
                                                       (or (assq-ref members
                                                                      (assq-ref team
                                                                                'id))
                                                           '())))
                                          teams)))))

(define (team-card G_ team in)
  "One team, as the list of teams draws it: its name, its size, its people."
  `(div (@ (class ,(mk-class '(flex flex-col gap-3 p-4 rounded-2xl border-2
                                     border-stone-500/25
                                     dark:border-onyx-100/25 shadow-sm))))
        (div (@ (class ,(mk-class '(flex flex-row flex-wrap items-center
                                          justify-between gap-3))))
             (a (@ (href ,(format #f "/groups/~a" (assq-ref team 'slug)))
                   (class ,(mk-class '(no-underline text-onyx-700
                                                  dark:text-stone-300))))
                ,(h3 (assq-ref team 'name)))
             (span (@ (class ,(mk-class '(rounded-full px-2 py-1 text-sm
                                                font-medium
                                                bg-stone-300/50
                                                dark:bg-onyx-700/50))))
                   ,(format #f "~a ~a" (length in) (G_ "members"))))
        (div (@ (class ,(mk-class '(flex flex-row flex-wrap gap-2))))
             ,@(map member-chip in))))

(define* (group-page G_
                     #:key team members others
                     (error #f)
                     (notice #f))
  (let ((slug (assq-ref team 'slug)))
    (html-template G_
                   #:title (assq-ref team 'name)
                   #:canonical-path "/groups"
                   #:is-logged-in #t
                   #:body `(div (@ (class ,(mk-class '(px-4 py-8 mx-auto
                                                              max-w-3xl flex
                                                              flex-col gap-6))))
                                ,@(page-heading
                                   G_
                                   (assq-ref team 'name)
                                   #:lead (format #f "~a /groups/~a"
                                                  (G_ "the team's address is")
                                                  slug)
                                   #:trailing
                                   `(a (@ (href "/groups"))
                                       ,(icon-button #:icon 'users-three
                                                     #:content (G_ "all teams"))))
                                ,@(if error
                                      (list `(div (@ (class ,(mk-class '(px-4 py-2 rounded-xl border-2 border-redwood-700/50 text-onyx-700 dark:text-stone-300))))
                                                  (role "alert")
                                                  ,error))
                                      '())
                                ,@(if notice
                                      (list `(div (@ (class ,(mk-class '(px-4 py-2 rounded-xl border-2 border-jeans-blue-500/50 text-onyx-700 dark:text-stone-300))))
                                                  (role "status")
                                                  ,notice))
                                      '())
                                (section (@ (class ,(mk-class '(flex flex-col gap-3))))
                                         (h3 (@ (class ,(mk-class '(text-sm font-semibold uppercase tracking-wide text-onyx-500 dark:text-stone-300))))
                                             ,(G_ "who is in it"))
                                         ,@(if (nil? members)
                                               (list `(p (@ (class ,(mk-class '(text-onyx-500 dark:text-stone-300/75))))
                                                         ,(G_
                                                           "nobody yet. A team with nobody in it is a name waiting for its people.")))
                                               '())
                                         (div (@ (class ,(mk-class '(flex flex-col gap-2))))
                                              ,@(map (lambda (u)
                                                       `(div (@ (class ,(mk-class '(flex flex-row flex-wrap items-center justify-between gap-3))))
                                                             ,(member-chip u)
                                                             (form (@ (method POST)
                                                                      (action ,(format #f "/groups/~a/member/remove" slug)))
                                                                   (input (@ (name "user-id")
                                                                             (value ,(assq-ref u 'id))
                                                                             (hidden "")))
                                                                   ,(button (G_ "take out")
                                                                            #:type 'submit
                                                                            #:background '(bg-redwood-700)
                                                                            #:color '(text-stone-300)
                                                                            #:hover-background '(hover:bg-redwood-900)))))
                                                     members)))
                                (section (@ (class ,(mk-class '(flex flex-col gap-3))))
                                         (h3 (@ (class ,(mk-class '(text-sm font-semibold uppercase tracking-wide text-onyx-500 dark:text-stone-300))))
                                             ,(G_ "add somebody"))
                                         ,@(if (nil? others)
                                               (list `(p (@ (class ,(mk-class '(text-onyx-500 dark:text-stone-300/75))))
                                                         ,(G_
                                                           "every account on this instance is already in this team.")))
                                               (list `(form (@ (method POST)
                                                               (action ,(format #f "/groups/~a/member/add" slug)))
                                                            ,(field-select
                                                              #:label (G_ "account")
                                                              #:name "user-id"
                                                              #:options (map (lambda (u)
                                                                               (option #:value
                                                                                       (assq-ref u 'id)
                                                                                       #:content
                                                                                       (format #f
                                                                                               "~a <~a>"
                                                                                               (assq-ref u 'username)
                                                                                               (assq-ref u 'email))))
                                                                             others))
                                                            ,(submit-button (G_ "add to the team")))))
                                ;; Closing a team keeps its rows and its links:
                                ;; the projects it was shared with are not
                                ;; touched, so a team that comes back comes
                                ;; back with them.
                                (form (@ (method POST)
                                         (action ,(format #f "/groups/~a/delete" slug)))
                                      ,(button (G_ "close this team")
                                               #:on-click (G_ "return confirm('are you sure you want to close this team?')")
                                               #:type 'submit
                                               #:background '(bg-redwood-700)
                                               #:color '(text-stone-300)
                                               #:hover-background '(hover:bg-redwood-900))))))))
