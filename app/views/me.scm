;; lucidplan - free and open project management for everyone
;;
;; SPDX-License-Identifier: MIT
;; Copyright © Josep Bigorra <jjbigorra@gmail.com>

(define-module (app views me)
  #:use-module (lucidplan html)
  #:use-module (lucidplan auth)
  #:use-module (lucidplan config)
  #:use-module (artanis artanis)
  #:use-module (artanis i18n)
  #:use-module (artanis i18n sxml)
  #:use-module (artanis i18n locale)
  #:use-module (hygguile hygguile)
  #:use-module (bewaking bewaking)
  #:use-module (ice-9 i18n)
  #:use-module (ice-9 textual-ports)
  #:use-module (ice-9 string-fun)
  #:export (me-page users-page reset-password-page new-user-page
                    edit-user-page))

(define (humanise-seconds secs)
  "Say how long SECS lasts in the largest comfortable unit."
  (let ((days (quotient secs 86400))
        (hours (quotient (remainder secs 86400) 3600))
        (minutes (quotient (remainder secs 3600) 60)))
    (cond
      ((>= days 1)
       (format #f "~a day~a" days
               (if (= days 1) "" "s")))
      ((>= hours 1)
       (format #f "~a hour~a" hours
               (if (= hours 1) "" "s")))
      (else (format #f "~a minute~a" minutes
                    (if (= minutes 1) "" "s"))))))

(define* (notice-node text #:key (alert? #f))
  "A line above a form: what just happened, or what was refused."
  `(div (@ (class ,(mk-class (append '(my-2 px-4 py-2 max-w-prose rounded-xl
                                            border-2 text-onyx-700
                                            dark:text-stone-300)
                                      (if alert?
                                          '(border-redwood-700/50)
                                          '(border-jeans-blue-500/50)))))
         (role ,(if alert? "alert" "status")))
        ,text))

(define (permission-chip p)
  "One grant, as a pill rather than as the list it is stored in."
  `(span (@ (class ,(mk-class (append chip-tint-classes
                                          '(rounded-full px-2 py-1 text-xs
                                                           font-medium)))))
         ,(symbol->string p)))

(define (permission-chips G_ permissions)
  (if (null? permissions)
      `(em (G_ "this account may read, and nothing else"))
      `(div (@ (class ,(mk-class '(flex flex-row flex-wrap gap-2)))
               (aria-label ,(G_ "permissions")))
            ,@(map permission-chip permissions))))

(define (account-state-chip G_ u)
  "What an account is: claimed by its owner, or still waiting for one."
  (let* ((password (assq-ref u 'password))
         (invited? (string-null? (if (string? password) password "")))
         (tint (if invited?
                   '(bg-olive-100/25 text-olive-900
                                     dark:bg-olive-900/25 dark:text-olive-100)
                   '(bg-asparagus-100/25 text-asparagus-900
                                         dark:bg-asparagus-900/25
                                         dark:text-asparagus-100))))
    `(span (@ (class ,(mk-class (append '(rounded-full px-2 py-1 text-xs
                                                   font-medium)
                                         tint))))
           ,(if invited?
                (G_ "invited")
                (G_ "active")))))

(define (pane-heading G_ text)
  "The name of a pane: small, spaced, and quieter than the page's own title."
  `(h3 (@ (class ,(mk-class '(text-sm font-semibold uppercase tracking-wide
                                    text-onyx-500 dark:text-stone-300))))
       ,text))

(define* (me-page G_
                  #:key is-logged-in
                  token
                  user
                  projects
                  (changed? #f)
                  (error #f))
  (let* ((permissions (permissions-from-column (assq-ref user 'permissions)))
         (expiry (and token (assq-ref token 'token-expires-at)))
         (can-manage? (and (memq 'lucidplan:modify-permissions permissions) #t)))
    (html-template G_
                   #:title (G_ "me")
                   #:canonical-path "/me"
                   #:proj projects
                   #:is-logged-in is-logged-in
                   #:body `(div (@ (class ,(mk-class '(px-4 py-8 mx-auto
                                                              max-w-3xl flex
                                                              flex-col gap-6))))
                                ;; What just happened, above everything: a
                                ;; password that was changed or a change that
                                ;; was refused is the reason this page is here.
                                ,@(if changed?
                                      (list (notice-node
                                             (G_ "your password was changed, and this session was renewed with it")))
                                      '())
                                ,@(if error
                                      (list (notice-node error #:alert? #t))
                                      '())
                                ,@(page-heading
                                   G_
                                   (assq-ref user 'username)
                                   #:trailing (account-state-chip G_ user))
                                ;; -- the account, in one glance --
                                (section (@ (class ,(mk-class (append
                                                               (list 'flex
                                                                     'flex-col
                                                                     'gap-4
                                                                     'p-6
                                                                     'rounded-2xl
                                                                     'border-2
                                                                     'border-stone-500/25
                                                                     'dark:border-onyx-100/25
                                                                     'shadow-sm)
                                                               frosted-tint-classes))))
                                         (div (@ (class ,(mk-class '(flex flex-col
                                                                          gap-1))))
                                              ,(em (G_ "email")
                                                   #:size '(text-sm))
                                              ,(mono (assq-ref user 'email)
                                                     #:size '(text-md)))
                                         (div (@ (class ,(mk-class '(flex flex-col
                                                                          gap-1))))
                                              ,(em (G_ "account id")
                                                   #:size '(text-sm))
                                              ,(mono (assq-ref user 'id)
                                                     #:size '(text-sm)))
                                         ,@(if expiry
                                               (list `(div (@ (class ,(mk-class
                                                                       '(flex
                                                                         flex-row
                                                                         flex-wrap
                                                                         items-baseline
                                                                         gap-2))))
                                                           ,(em (G_ "signed in until")
                                                                #:size '(text-sm))
                                                           ,(p (format #f
                                                                       "~a (~a ~a)"
                                                                       (strftime
                                                                        "%c"
                                                                        (localtime
                                                                         expiry))
                                                                       (humanise-seconds
                                                                        (token-remaining-seconds
                                                                         #:token
                                                                         token))
                                                                       (G_ "left"))
                                                               #:size '(text-sm))))
                                               '()))
                                ;; -- what this account may do --
                                (section (@ (class ,(mk-class '(flex flex-col gap-3))))
                                         ,(pane-heading G_
                                                        (G_
                                                         "what this account may do"))
                                         ,(permission-chips G_ permissions)
                                         ,(p (G_
                                              "an administrator can change these on the user management page; the change reaches this session on your next request, so signing in again is not needed")
                                            #:size '(text-sm)))
                                ;; -- the password --
                                (section (@ (class ,(mk-class '(flex flex-col gap-3))))
                                         ,(pane-heading G_ (G_ "your password"))
                                         ,(p (G_
                                              "the form asks for the password you have now, because holding a session is not the same as knowing what protects it")
                                            #:size '(text-sm))
                                         (form (@ (method POST)
                                                  (action "/me/password"))
                                               ,(field #:label (G_
                                                                "current password")
                                                       #:name "current-password"
                                                       #:value ""
                                                       #:type 'password
                                                       #:autocomplete
                                                       "current-password"
                                                       #:required #t)
                                               ;; The meter reads the field it
                                               ;; wraps and says how strong the
                                               ;; new password is by the same
                                               ;; measure the server enforces.
                                               (div (@ (data-password-strength
                                                        "")
                                                       (data-min-score
                                                        ,(number->string
                                                          (config-ref
                                                           'password-min-score)))
                                                       (data-strength-label-0
                                                        ,(G_ "very weak"))
                                                       (data-strength-label-1
                                                        ,(G_ "weak"))
                                                       (data-strength-label-2
                                                        ,(G_ "fair"))
                                                       (data-strength-label-3
                                                        ,(G_ "strong"))
                                                       (data-strength-label-4
                                                        ,(G_ "very strong"))
                                                       (data-strength-hint
                                                        ,(G_
                                                          "aim for 12 or more characters, mixing words, upper and lower case, digits and symbols")))
                                                    ,(field #:label (G_
                                                                     "new password")
                                                            #:name "new-password"
                                                            #:value ""
                                                            #:type 'password
                                                            #:autocomplete
                                                            "new-password"
                                                            #:required #t)
                                                    ,(field #:label (G_
                                                                     "confirm password")
                                                            #:name
                                                            "confirm-password"
                                                            #:value ""
                                                            #:type 'password
                                                            #:autocomplete
                                                            "new-password"
                                                            #:required #t))
                                               ,(submit-button (G_
                                                                "change password"))))
                                ;; -- the ways out of here --
                                (div (@ (class ,(mk-class '(flex flex-row
                                                                     flex-wrap
                                                                     gap-3
                                                                     items-center
                                                                     pt-2))))
                                     ,@(if can-manage?
                                           (list `(a (@ (href "/users/manage"))
                                                     ,(icon-button
                                                       #:icon 'user-switch
                                                       #:content (G_
                                                                  "go to user management"))))
                                           '())
                                     (a (@ (href "/logout"))
                                        ,(icon-button #:icon 'sign-out
                                                      #:content (G_ "log out")))
                                     (form (@ (action "/password/reset")
                                              (method POST))
                                           ,(icon-button #:icon 'envelope
                                                         #:type 'submit
                                                         #:content (G_
                                                                    "email me a reset link instead"))))))))

(define* (render-user G_ u #:key (me #f))
  "One account, as the operator meets it: who it is, what it may do, and the
three things that can be done to it."
  (let* ((id (assq-ref u 'id))
         (invited? (string-null?
                    (let ((password (assq-ref u 'password)))
                      (if (string? password) password ""))))
         (permissions (permissions-from-column (assq-ref u 'permissions))))
    `(div (@ (class ,(mk-class '(flex flex-col gap-4 p-4 rounded-2xl border-2
                                      border-stone-500/25 dark:border-onyx-100/25
                                      bg-stone-100/50 dark:bg-onyx-900/50))))
          (div (@ (class ,(mk-class '(flex flex-row flex-wrap items-center
                                          gap-3))))
               ,(h3 (assq-ref u 'username))
               ,(account-state-chip G_ u)
               ,@(if (equal? id me)
                     (list `(span (@ (class ,(mk-class '(rounded-full px-2 py-1
                                                              text-xs font-medium
                                                              bg-jeans-blue-500/25
                                                              text-onyx-700
                                                              dark:text-stone-300))))
                                  ,(G_ "this is you")))
                     '()))
          (div (@ (class ,(mk-class '(flex flex-col gap-1))))
               ,(em (G_ "email"))
               ,(mono (assq-ref u 'email) #:size '(text-sm)))
          (div (@ (class ,(mk-class '(flex flex-col gap-2))))
               ,(em (G_ "permissions"))
               ,(permission-chips G_ permissions))
          (div (@ (class ,(mk-class '(flex flex-row flex-wrap gap-3 items-center))))
               (a (@ (href ,(format #f "/users/edit/~a" id)))
                  ,(icon-button #:icon 'pencil
                                #:content (G_ "edit")))
               ;; An account claimed by its owner is handed a reset link
               ;; rather than an invitation; one still waiting for its owner
               ;; is handed the invite again.  It is the same link either way.
               (form (@ (method POST)
                        (action "/users/resend-invite"))
                     (input (@ (name id) (value ,id) (hidden "")))
                     ,(icon-button #:icon 'envelope
                                   #:type 'submit
                                   #:content (if invited?
                                                 (G_ "resend invite")
                                                 (G_ "send a reset link"))))
               ;; Your own account is closed by somebody else, so nobody
               ;; locks themselves out mid-action.
               ,@(if (equal? id me)
                     '()
                     (list `(form (@ (method POST)
                                     (action "/users/delete"))
                                  (input (@ (name id) (value ,id) (hidden "")))
                                  ,(button (G_ "delete")
                                           #:on-click (format #f
                                                       "return confirm('~a: ~a')"
                                                       (assq-ref u 'email)
                                                       (G_
                                                        "are you sure you want to delete this user?"))
                                           #:type 'submit
                                           #:background '(bg-redwood-700)
                                           #:color '(text-stone-300)
                                           #:hover-background '(hover:bg-redwood-900)))))))))

(define* (users-page G_
                     #:key users projects
                     (notices '())
                     (error #f)
                     (me #f))
  (html-template G_
                 #:title (G_ "user management")
                 #:canonical-path "/users/manage"
                 #:proj projects
                 #:is-logged-in #t
                 #:body `(div (@ (class ,(mk-class '(px-4 py-8 mx-auto
                                                            max-w-3xl flex flex-col
                                                            gap-6))))
                              ,@(page-heading
                                 G_
                                 (G_ "User management")
                                 #:lead
                                 (G_
                                  "an account is created by an operator and claimed by its owner: the invite below is a link to set a password, and the same link is what a reader who forgot theirs asks for")
                                 #:trailing
                                 `(div (@ (class ,(mk-class '(flex flex-row
                                                                   flex-wrap gap-2
                                                                   items-center))))
                                       (a (@ (href "/groups"))
                                          ,(icon-button #:icon 'users-three
                                                        #:content (G_ "teams")))
                                       (a (@ (href "/users/new"))
                                          ,(icon-button #:icon 'user-plus
                                                        #:content (G_ "new user")))))
                              ,@(map (lambda (notice)
                                       (notice-node notice))
                                     notices)
                              ,@(if error
                                    (list (notice-node error #:alert? #t))
                                    '())
                              (div (@ (class ,(mk-class '(flex flex-col gap-4))))
                                   ,@(map (lambda (u)
                                            (render-user G_ u #:me me))
                                          users)))))

(define* (reset-password-page G_
                              #:key token email
                              (error #f))
  (html-template G_
                 #:title (G_ "reset password")
                 #:canonical-path "/password/reset"
                 #:proj '()
                 #:is-logged-in #f
                 #:body `((div (@ (class ,(mk-class '(px-4 py-8 mx-auto
                                                             max-w-3xl flex
                                                             flex-col gap-6))))
                               ,@(page-heading
                                  G_
                                  (G_ "Reset your password")
                                  #:lead
                                  (format #f "~a: ~a"
                                          (G_ "perform a password reset for")
                                          email))
                               ;; A refused reset -- a mistyped confirmation
                               ;; or a password that is too weak -- comes
                               ;; back here with the reason, above the form.
                               ,@(if error
                                     `((div (@ (class ,(mk-class '(my-2 px-4
                                                                   py-2
                                                                   max-w-prose
                                                                   rounded-xl
                                                                   border-2
                                                                   border-redwood-700/50
                                                                   text-onyx-700
                                                                   dark:text-stone-300)))
                                               (role "alert"))
                                            ,error))
                                     '())
                               (form (@ (method POST)
                                        (action "/password/do-reset"))
                                     (div (@ (class ,(mk-class '(rounded-xl
                                                                 my-6
                                                                 py-6
                                                                 px-4
                                                                 shadow-md
                                                                 max-w-prose
                                                                 bg-stone-300
                                                                 dark:bg-onyx-900))))
                                          (input (@ (hidden true)
                                                    (name email)
                                                    (value ,email)) "")
                                          (input (@ (hidden true)
                                                    (name reset-token)
                                                    (value ,token)) "")
                                          ;; The strength meter reads the
                                          ;; field it wraps and says how
                                          ;; strong the password being typed
                                          ;; is, by the same measure the
                                          ;; server enforces.  Its words are
                                          ;; handed to the script as data so
                                          ;; they can be translated.
                                          (div (@ (data-password-strength "")
                                                  (data-min-score ,(number->string
                                                                    (config-ref 'password-min-score)))
                                                  (data-strength-label-0 ,(G_
                                                                           "very weak"))
                                                  (data-strength-label-1 ,(G_
                                                                           "weak"))
                                                  (data-strength-label-2 ,(G_
                                                                           "fair"))
                                                  (data-strength-label-3 ,(G_
                                                                           "strong"))
                                                  (data-strength-label-4 ,(G_
                                                                           "very strong"))
                                                  (data-strength-hint ,(G_
                                                                        "aim for 12 or more characters, mixing words, upper and lower case, digits and symbols")))
                                               ,(field #:label (G_
                                                                "new password")
                                                       #:name "new-password"
                                                       #:value ""
                                                       #:type 'password
                                                       #:autocomplete
                                                       "new-password"
                                                       #:required #t)
                                               ,(field #:label (G_
                                                                "confirm password")
                                                       #:name
                                                       "confirm-password"
                                                       #:value ""
                                                       #:type 'password
                                                       #:autocomplete
                                                       "new-password"
                                                       #:required #t))
                                          (div ,(submit-button (G_ "reset")))))))))

(define (make-permission-checkbox p)
  `((div ,(input #:type 'checkbox
                 #:input-flex-css '(my-2 flex flex-row gap-1)
                 #:label (format #f "~a" p)
                 #:name (format #f "~a" p)))))

(define* (new-user-page G_
                        #:key (error #f))
  (html-template G_
                 #:title (G_ "new user")
                 #:canonical-path "/users/new"
                 #:is-logged-in #t
                 #:body `((div (@ (class ,(mk-class '(px-4 py-4))))
                               (div ,(h2 (G_ "New User")))
                               ;; A creation that was refused -- a missing
                               ;; name or an address already in use -- says
                               ;; so here, above the form.
                               ,@(if error
                                     `((div (@ (class ,(mk-class '(my-2 px-4
                                                                   py-2
                                                                   max-w-prose
                                                                   rounded-xl
                                                                   border-2
                                                                   border-redwood-700/50
                                                                   text-onyx-700
                                                                   dark:text-stone-300)))
                                               (role "alert"))
                                            ,error))
                                     '())
                               (div (@ (class ,(mk-class '(flex flex-col
                                                           gap-4
                                                           my-8
                                                           py-8
                                                           px-4
                                                           rounded-xl
                                                           bg-stone-300
                                                           dark:bg-onyx-900))))
                                    (form (@ (method POST)
                                             (action "/users/new"))
                                          (div ,(field #:label (G_ "username")
                                                       #:name 'username
                                                       #:autocomplete "off"
                                                       #:required #t))
                                          (div ,(field #:label (G_ "email")
                                                       #:name 'email
                                                       #:type 'email
                                                       #:autocomplete "email"
                                                       #:required #t))
                                          (div (@ (class ,(mk-class '(my-6))))
                                               ,(sub-h4 (G_ "user permissions"))
                                               (div (@ (class ,(mk-class '(flex
                                                                           flex-col
                                                                           gap-1))))

                                                    ,(map
                                                      make-permission-checkbox
                                                      all-permissions))
                                               (div ,(submit-button (G_
                                                                     "create"))))))))))

(define* (make-edit-permission-checkbox p
                                        #:key label
                                        name
                                        (type 'checkbox)
                                        (checked #f)
                                        (input-css '(p-3 max-w-prose
                                                         rounded-xl
                                                         border-stone-300
                                                         dark:border-onyx-100
                                                         dark:text-stone-300
                                                         bg-stone-300/75
                                                         dark:bg-onyx-700/75
                                                         border-2
                                                         shadow-md))
                                        (label-css '(text-sm font-bold
                                                     text-onyx-100
                                                     dark:text-stone-300))
                                        (input-flex-css '(my-2 flex flex-row
                                                               gap-1)))

  `((div (@ (class ,(mk-class input-flex-css)))
         (label (@ (class ,(mk-class label-css))
                   (for ,name))
                ,label)
         (input (@ (class ,(mk-class input-css))
                   (name ,name)
                   ,(if checked
                        '(checked "")
                        '(not-checked ""))
                   (type ,(symbol->string type))) ""))))

(define* (edit-user-page G_ u)
  (let ((granted (permissions-from-column (assq-ref u 'permissions))))
    (html-template G_
                 #:title (G_ "edit user")
                 #:canonical-path "/users/manage"
                 #:is-logged-in #t
                 #:body `((div (@ (class ,(mk-class '(px-4 py-4))))
                               (div ,(h2 (G_ "Edit User")))
                               (div (@ (class ,(mk-class '(flex flex-col
                                                           gap-4
                                                           my-8
                                                           py-8
                                                           px-4
                                                           rounded-xl
                                                           bg-stone-300
                                                           dark:bg-onyx-900))))
                                    (form (@ (method POST)
                                             (action ,(format #f
                                                       "/users/edit/~a"
                                                       (assq-ref u
                                                                 'id))))
                                          (input (@ (hidden "")
                                                    (value ,(assq-ref u
                                                                      'id))))
                                          (div ,(field #:label (G_ "username")
                                                       #:value (assq-ref u
                                                                         'username)
                                                       #:name 'username
                                                       #:required #t))
                                          (div ,(field #:label (G_ "email")
                                                       #:name 'email
                                                       #:value (assq-ref u
                                                                         'email)
                                                       #:type 'email
                                                       #:required #t))
                                          (div (@ (class ,(mk-class '(my-6))))
                                               ,(sub-h4 (G_ "user permissions"))
                                               (div (@ (class ,(mk-class '(flex
                                                                           flex-col
                                                                           gap-1))))

                                                    ,(map (lambda (p)
                                                            (make-edit-permission-checkbox
                                                             p
                                                             #:label (symbol->string
                                                                      p)
                                                             #:name p
                                                             #:checked (not (nil?
                                                                             (member
                                                                              p
                                                                              granted)))))
                                                          all-permissions))
                                               (div ,(submit-button (G_ "edit")))))))))))
