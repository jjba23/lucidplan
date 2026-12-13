;; lucidplan - free and open project management for everyone
;;
;; SPDX-License-Identifier: MIT
;; Copyright © Josep Bigorra <jjbigorra@gmail.com>

;;; Commentary:
;;;
;;; Everything that turns "is this person allowed to do this?" into an answer
;;; lives here: the session a sign-in mints, the cookie that carries it, the
;;; two operations that keep a password from being stored readably, and the
;;; guards a route is wrapped in.
;;;
;;; A session is a bewaking token in an HttpOnly cookie and nothing is kept on
;;; the server about it.  What a token *claims* is the grant it was minted
;;; with; what an account *holds* is its row, and the two can differ the
;;; moment an operator edits an account or deletes one.  The guards therefore
;;; answer from the row: a deleted account is signed out on its next request
;;; and a changed grant reaches its reader without asking anyone to sign in
;;; again.  The page-level helpers below (`session-has-permission?' and its
;;; neighbours) still read the token, because a page asks them per control and
;;; the guard is what decides: a page can offer a control that the guard then
;;; refuses, which is the harmless direction.
;;;
;;; Passwords were stored as a bare SHA-256 of the password and the row's
;;; salt, which is one round of a fast hash: cheap to test guesses against a
;;; stolen database.  `hash-password' now derives the stored value with
;;; Argon2id (bewaking's, which records the algorithm, its cost and its salt
;;; in the string it returns), `verify-password' still answers for the hashes
;;; written the old way so nobody is locked out, and `upgrade-password-hash!'
;;; replaces one as soon as a sign-in has proved the reader knows the
;;; password.

(define-module (lucidplan auth)
  #:use-module (web uri)
  #:use-module (ice-9 regex)
  #:use-module (srfi srfi-1)
  #:use-module (srfi srfi-13)
  #:use-module (artanis artanis)
  #:use-module (artanis cookie)
  #:use-module (artanis route)
  #:use-module (artanis security nss)
  #:use-module (bewaking bewaking)
  ;; `hash-password' and `verify-password' mean something slightly different
  ;; there -- they take the password as a keyword and know nothing about the
  ;; hashes this application wrote before it derived them -- so they are
  ;; imported under a prefix and read through the two wrappers below.
  #:use-module ((bewaking password) #:prefix password:)
  #:use-module (lucidplan env)
  ;; Who a project is for is read from the project's own row, and both
  ;; questions a request asks about it -- may this be listed, and is what is
  ;; inside it public -- are answered in `(lucidplan domain project)'.
  #:use-module (lucidplan domain project)
  #:use-module (lucidplan domain user)
  #:export (back-to-login unauthorized-api-message
                          bewaking-endpoint
                          bewaking-api-endpoint
                          session-cookie-name
                          session-token-validity-seconds
                          mint-session-token
                          remember-cookie!
                          forget-cookie!
                          strong-password?
                          hash-password
                          verify-password
                          password-hash-legacy?
                          password-matches?
                          upgrade-password-hash!
                          permissions-from-column
                          all-permissions
                          session-has-permission?
                          session-permissions
                          session-owner-id
                          readable-projects
                          project-readable?
                          project-refusal))

;;; ====== The session ======

(define session-cookie-name
  "x-bewaking-lucidplan")

(define (cookie-name name)
  "Answer NAME as the string the framework reads a cookie by.

A guard is handed the cookie's name, and the sites that call one spell it both
ways -- with the symbol `(lucidplan auth)' has always taken and with
`session-cookie-name' above -- so the string is what they are reduced to."
  (if (symbol? name) (symbol->string name) name))

;;; How long a session lasts, as one number rather than three.  The cookie the
;;; browser keeps and the deadline sealed into the envelope are set from it,
;;; so a cookie cannot outlive the token it carries or the other way round --
;;; which is what happened while the cookie said 31 days and the payload said
;;; 7: a reader was signed out by a cookie that looked alive.
(define session-token-validity-seconds
  (* 31 24 3600))

(define* (mint-session-token #:key owner
                             (validity session-token-validity-seconds))
  "Answer the sealed session token for OWNER, good for VALIDITY seconds.

OWNER is the account's details in the shape bewaking reads them -- `id',
`email', `name' and `permissions' -- and this is the one place a session is
minted, so the sign-in form and the REST API cannot drift into sealing two
kinds of session.

The envelope's header carries the deadline as well as the payload: the
payload's expiry is for this site to read, and the envelope's is what a reader
that never looked inside would still be refused by, since the header is
authenticated by the same tag as the body."
  (generate-token #:encryption-key encryption-key
                  #:signing-key signing-key
                  #:get-owner-details (lambda ()
                                        owner)
                  #:token-validity-seconds validity
                  #:ttl-seconds validity))

;;; ====== A cookie belongs to the answer that sets it ======
;;;
;;; `:cookies-set!' is the shortcut that looks right and is not.  Artanis
;;; builds one cookie record for a rule when the rule is registered, keeps it
;;; in the closure the rule's cookie handler is, and appends that same record
;;; to every answer the rule gives -- so a value one request writes is handed
;;; to whoever reads the next page.  With a session token that is the last
;;; visitor's sign-in arriving in a stranger's jar: a refused sign-in answered
;;; with somebody else's live session.
;;;
;;; A record built here, in the request that made the choice, belongs to that
;;; answer alone, which is what a cookie is.

(define* (remember-cookie! rc name value
                           #:key (expires session-token-validity-seconds))
  "Add NAME, holding VALUE, to the answer the request in RC is about to send.

The cookie is good for the whole site and out of reach of a script, and lapses
after EXPIRES seconds -- a session's life unless the caller says otherwise.

VALUE of @code{#f} asks the reader's browser to drop the cookie, which is what
`forget-cookie!' is for; a past expiry is what does it, since emptying the
value alone would leave an empty cookie in the jar until its own expiry."
  (rc-set-cookie! rc
                  (cons (new-cookie #:npv `((,name . ,value))
                                    #:expires (if value expires #t)
                                    #:path "/"
                                    #:secure #t
                                    #:http-only #t)
                        (rc-set-cookie rc))))

(define* (forget-cookie! rc name)
  "Expire NAME in the answer the request in RC is about to send."
  (remember-cookie! rc name #f))

;;; ====== What an account may do ======

;;; Every grant this application has.  The order is the order the operator's
;;; checkboxes are drawn in, and a column naming anything else holds no grant
;;; at all.
(define all-permissions
  '(lucidplan:ticket-create
    lucidplan:ticket-delete
    lucidplan:project-create
    lucidplan:project-delete
    lucidplan:user-create
    lucidplan:user-delete
    lucidplan:modify-permissions))

(define (permissions-from-column value)
  "Read the `permissions' column of an account as the grants it holds.

The column is written as the printed form of a quoted list -- ``(a b)' -- and
this reads it the way the list reads rather than by evaluating it: a row is
storage, and a value that came back from storage is not something to hand
@code{eval-string}.  A name this application does not have is dropped, so a
row can never carry a grant that code does not know to check."
  (if (or (not (string? value))
          (string-null? value))
      '()
      (let ((words (string-split (string-map (lambda (c)
                                               (if (memv c
                                                         '(#\` #\' #\( #\) #\,))
                                                   #\space c))
                                             value)
                                 char-set:whitespace)))
        (delete-duplicates
         (filter-map (lambda (word)
                       (let ((name (string->symbol word)))
                         (and (memq name all-permissions) name)))
                     words)
         eq?))))

;;; ====== Passwords ======

(define legacy-password-hash-regexp
  (make-regexp "^[0-9a-f]{64}$"))

(define* (strong-password? #:key password (min-score 3))
  "Answer #t when PASSWORD clears the strength this instance insists on.

The score is bewaking's own -- 0 very weak to 4 very strong -- and MIN-SCORE is
the floor, which is configuration (`password-min-score' in `(lucidplan
config)').  It lives beside the hashing and the checking so that a controller
asks one module about a password, and cannot end up holding two procedures of
the same name from two different libraries."
  (password:strong-password? #:password password #:min-score min-score))

(define (password-hash-legacy? hash)
  "Answer #t when HASH is a password this application wrote before it derived them.

The old scheme stored a bare SHA-256 of the password and the row's salt: 64
hexadecimal characters, which says nothing about how they were made because
there was only one way.  A derived hash names its algorithm and its
parameters, so the shape is enough to tell the two apart."
  (and (string? hash)
       (regexp-exec legacy-password-hash-regexp hash)
       #t))

(define (hash-password password)
  "Answer the string to store for PASSWORD.

The derivation is bewaking's Argon2id, and the string it returns records the
algorithm, the cost and the salt, so a later change of parameters still
verifies the passwords already on file.  The users table's own `salt' column
is left empty for a row written this way."
  (password:hash-password #:password password))

(define* (verify-password password #:key hash salt)
  "Answer #t when PASSWORD is the one HASH was made from.

Both schemes are read: a password derived here, and one written by the
application before it derived them, which is checked against the row's SALT
the way it was written.  An account with no password yet -- one that was
invited and has not followed its link -- answers #f for every candidate,
which is what keeps an empty column from being an empty password."
  (cond
    ((not (and (string? password) (string? hash)))
     #f)
    ((string-null? hash)
     #f)
    ((password-hash-legacy? hash)
     (let ((salt (if (string? salt) salt "")))
       (equal? (string->sha-256 (string-append password salt)) hash)))
    (else (password:verify-password #:password password #:hash hash))))

(define (password-matches? password user)
  "Answer @code{#t} when @var{password} is the one @var{user}'s row was
written with.

@var{user} is the row the address answered -- @code{#f} when nobody signed up
with it -- and a request that carried no password has none to compare, so both
answer @code{#f} rather than raise where they are read: an address that exists
and one that does not are refused the same way, which is also all a reader is
told."
  (and user
       (verify-password password
                        #:hash (assq-ref user 'password)
                        #:salt (assq-ref user 'salt))))

(define* (upgrade-password-hash! #:key rc user password)
  "Replace USER's stored password with a derived one, when it is still the old kind.

A sign-in is the one moment this process holds the plaintext that proves the
reader knows the password, so it is the moment to replace a hash written the
old way.  Nothing is asked of the reader and nothing is lost: the account keeps
the password it had, stored so that guessing it is expensive."
  (when (and user (password-hash-legacy? (assq-ref user 'password)))
    (update-user-by-id (account-repository rc)
                       (assq-ref user 'id)
                       `((password unquote (hash-password password))
                         (salt . ""))))
  user)

;;; ====== The guards ======

(define (project-repository rc)
  "Answer the repository projects are kept in -- resolved on first use, for the
reason `account-repository' gives."
  ((module-ref (resolve-module '(lucidplan sqlite project))
               'make-sqlite-project-repository)
   rc))

(define (account-repository rc)
  "Answer the repository this application keeps its accounts in.

The storage layer is resolved here rather than imported at the top of this
module, and the reason is the framework's own loader: every controller imports
@code{(lucidplan auth)}, and the loader reads the controllers one at a time
while the first of them is still being resolved.  A storage import here changed
what that load resolved -- the controllers stopped being read as controllers --
so the one dependency the guards need from storage is asked for when a guarded
request first needs it, which is a moment later and not part of any import.
It is the same repository either way."
  ((module-ref (resolve-module '(lucidplan sqlite user))
               'make-sqlite-user-repository)
   rc))

(define* (session-account-row #:key rc token)
  "Answer the account row TOKEN names, as it is now, or @code{#f}.

A row that cannot be read -- the account was closed, or the database is not
answering -- answers @code{#f}, so a caller refuses rather than admits a
request it cannot judge."
  (catch #t
         (lambda ()
           (and token
                (get-user-by-id (account-repository rc)
                                (assoc-ref token 'owner-id))))
         (lambda _
           #f)))

(define* (live-permissions #:key rc token)
  "Answer the grants the account behind TOKEN holds now, or @code{#f}.

A token names its account and the grants it was minted with; the row says what
that account may do at this moment.  A row that cannot be read -- deleted, or a
database that is not answering -- answers @code{#f}, so a guard refuses rather
than admits a request it cannot judge."
  (let ((row (session-account-row #:rc rc #:token token)))
    (and row
         (permissions-from-column (assq-ref row 'permissions)))))

(define* (guarded #:key rc token needed-permissions happy-flow unhappy-flow)
  "Call HAPPY-FLOW when TOKEN's account may do what NEEDED-PERMISSIONS asks."
  (let* ((payload (and (string? token)
                       (not (string-null? token))
                       (decrypt-token #:token token
                                      #:encryption-key encryption-key
                                      #:signing-key signing-key)))
         (permissions (and payload
                           (token-valid? #:token payload)
                           (live-permissions #:rc rc #:token payload))))
    (if (and permissions
             (has-needed-permissions? #:needed needed-permissions
                                      #:present permissions))
        (happy-flow)
        (unhappy-flow rc))))

(define* (bewaking-endpoint #:key token-name
                            needed-permissions
                            happy-flow
                            unhappy-flow
                            rc)
  "Protect an HTTP endpoint with bewaking, preventing unauthorized access and
executing either happy-flow-thunk or unhappy-flow-thunk."
  (guarded #:rc rc
           #:token (:cookies-value rc (cookie-name token-name))
           #:needed-permissions needed-permissions
           #:happy-flow happy-flow
           #:unhappy-flow unhappy-flow))

(define* (bewaking-api-endpoint #:key token-name
                                needed-permissions
                                happy-flow
                                unhappy-flow
                                rc)
  "Protect an HTTP REST endpoint with bewaking, preventing unauthorized access and
executing either happy-flow-thunk or unhappy-flow-thunk."
  (guarded #:rc rc
           #:token (get-header rc token-name)
           #:needed-permissions needed-permissions
           #:happy-flow happy-flow
           #:unhappy-flow unhappy-flow))

;;; ====== Who a project is for ======
;;;
;;; A project says whether it is for anyone, for the people signed in, or for
;;; nobody who is not (see `project-visibilities' in `(lucidplan domain
;;; project)').  An instance is public by being reachable, so a project that
;;; wants to be quieter than the instance has to be quieter than the instance
;;; here: what a request may list, and what it may open, are answered in one
;;; place so that no page can answer either of them its own way.
;;;
;;; "Signed in" is `session-owner-id', not the presence of a cookie: an
;;; expired token is a reader who is signed out, and a project does not become
;;; readable because a stale cookie is still in the jar.  Accounts here are
;;; made by an operator (there is no sign-up), so a session is as close to
;;; "one of us" as this application has.

(define* (readable-projects #:key rc projects)
  "The ones of PROJECTS this request may know exist.

A listed project -- public, or listed with a private backlog -- is known to
anyone, which is what listing it means.  A private one is known to the people
it is shared with and to an operator, and the question is asked of those rows
alone: a page of projects is mostly listed ones."
  (let ((token (session-token #:rc rc)))
    (filter (lambda (p)
              (or (project-listed? p)
                  (and token
                       (or (superuser? #:rc rc #:token token)
                           (project-member? #:rc rc #:project p
                                            #:who (assoc-ref token
                                                             'owner-id))))))
            projects)))

;;; Who a project is for, in three widening circles: the instance (a public
;;; project), the people it is shared with (its owner and the teams it names),
;;; and the operators, who hold `lucidplan:modify-permissions' and can already
;;; do anything.  Belonging is not a grant: it says who a thing is *for*, and
;;; every write still answers to the permission the guard asks for.

(define* (superuser? #:key rc token)
  "Answer #t when the session in RC holds the grant that may change grants."
  (let ((row (session-account-row #:rc rc #:token token)))
    (and row
         (memq 'lucidplan:modify-permissions
               (permissions-from-column (assq-ref row 'permissions)))
         #t)))

(define* (session-token #:key rc)
  "Answer the session of the request in RC as its decrypted payload, or #f."
  (let ((raw (:cookies-value rc session-cookie-name)))
    (and (string? raw)
         (not (string-null? raw))
         (catch #t
                (lambda ()
                  (let ((t (decrypt-token #:token raw
                                          #:encryption-key encryption-key
                                          #:signing-key signing-key)))
                    (and t (token-valid? #:token t) t)))
                (lambda _
                  #f)))))

(define* (project-member? #:key rc project who)
  "Answer #t when WHO is the owner of PROJECT or belongs to one of its teams."
  (and project who
       (catch #t
              (lambda ()
                (project-for-user (project-repository rc)
                                  (assq-ref project 'id)
                                  who))
              (lambda _
                #f))))

(define* (project-readable? #:key rc project)
  "Answer #t when the request in RC may open PROJECT.

A public project is for anyone.  The other two are for the people they are
shared with -- the account they name as owner, and the accounts in the teams
they name -- and for an operator, who holds the grant that may change grants.
Everyone else is refused, which `project-refusal' is what says in the shape a
route needs."
  (cond
    ((not project) #f)
    ;; A public project is for whoever asks.
    ((project-backlog-public? project) #t)
    (else
     (let ((token (session-token #:rc rc)))
       (and token
            (or
             ;; A listed project with a private backlog is for the people of
             ;; this instance: listing it is a promise that it exists, and the
             ;; session is what makes a reader one of them.
             (equal? "backlog-private" (project-visibility project))
             ;; A private project is for the people it names, and for an
             ;; operator, who may change who those are.
             (superuser? #:rc rc #:token token)
             (project-member? #:rc rc #:project project
                              #:who (assoc-ref token 'owner-id))))))))

(define* (project-refusal #:key rc project (route "project"))
  "Answer what a request for PROJECT is owed, or #f when it may be read.

PROJECT is the row the route looked up, or #f when there is none.  A project
that is not there, and one that is private to a reader who is not signed in,
are answered the same way -- the page that says there is nothing at this
address -- because a locked door that says whose door it is names its owner
to anyone who guesses.  A backlog that is private answers with the sign-in
page, which is what every other protected page of this instance does, and
that project is listed and therefore public knowledge already.

ROUTE names the address in the 404, as the framework writes it."
  (cond
    ((not project)
     (throw 'artanis-err 404 'project-refusal route "no such project"))
    ((project-readable? #:rc rc #:project project)
     #f)
    ((equal? "private" (project-visibility project))
     (throw 'artanis-err 404 'project-refusal route "no such project"))
    (else (back-to-login rc))))

;;; ====== What a page asks about its reader ======
;;;
;;; A page and the guard on it answer from different places, deliberately: a
;;; page asks per control, so these read the token it already holds rather than
;;; the row for every one of them.  The guard is what admits or refuses a
;;; request, and it reads the row; a page can therefore offer a control that
;;; the guard then refuses, which is the safe way round.

(define* (session-permissions #:key rc token-name)
  "Answer the permissions of the request's session, or the empty list when
it carries no valid session.

@var{token-name} is the cookie name the token travels in, as the guards name
it.  A missing, malformed or expired token is not an error here -- it is a
reader who is simply signed out -- so it answers the empty list."
  (let ((raw (:cookies-value rc (cookie-name token-name))))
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
  (let ((raw (:cookies-value rc (cookie-name token-name))))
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

(define (back-to-login rc)
  (redirect-to rc
               (string->uri (format #f "~a/login"
                                    (current-myhost)))
               #:status 302))
