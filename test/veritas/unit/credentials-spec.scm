;; lucidplan - free and open project management for everyone
;;
;; SPDX-License-Identifier: MIT
;; Copyright © Josep Bigorra <jjbigorra@gmail.com>

;;; Whether a password is the one a row was written with.
;;;
;;; A row keeps a salt and the SHA-256 of the password with that salt, so
;;; signing in is a comparison.  The row is found by address, and an address
;;; nobody signed up with answers nothing at all -- which is the case these
;;; readings are here for: it has to be refused, and refused the same way a
;;; wrong password is, rather than raise where it is compared.
;;;
;;; The row below is a real one: `hunter2' with the salt `s3salt' hashes to the
;;; digest it carries, written here out of band, so what is read is the module's
;;; own work rather than the same computation made twice in one run.

(define-module (veritas unit credentials-spec)
  #:use-module (veritas veritas)
  #:use-module (lucidplan auth)
  #:export (spec))

(define a-row
  '((id . "9d3f0f7a-0000-4000-8000-000000000000")
    (username . "Lena")
    (email . "lena@example.org")
    (salt . "s3salt")
    (password
     .
     "6129507c66a1a64636e076a69846bdf681014f570288a44e3316a6b9606118e8")))

(define credentials-suite
  (suite "a row says whether a password is its own"
         (test "the password the row was written with is accepted"
               (assert-true (password-matches? "hunter2" a-row)
                            #:name "the password the row holds is accepted"))
         (test "another password is refused"
               (assert-false (password-matches? "hunter2!" a-row)
                             #:name "a password the row does not hold is refused"))
         (test "an address nobody signed up with is refused, not an error"
               #:shuffle? #f
               (assert-false (password-matches? "hunter2" #f)
                             #:name "no row answers no match"))
         (test "a request that carried no password is refused"
               (assert-false (password-matches? #f a-row)
                             #:name "no password answers no match"))))

;;; ====== The hashes this application writes now ======
;;;
;;; A password stored today is derived with Argon2id, and the string says so;
;;; the row above is one written before that, and it still has to open.  These
;;; readings pin the pair -- and the account that was invited and never
;;; followed its link, whose column is empty and must not be an empty password.

(define a-derived-hash
  (hash-password "hunter2"))

(define hash-suite
  (suite "a stored password says how it was made"
         (test "what is written today is derived, not hashed once"
               (assert-false (password-hash-legacy? a-derived-hash)
                             #:name "the row above is the old shape, this is not")
               (assert-true (verify-password "hunter2"
                                             #:hash a-derived-hash)
                            #:name "and the password it was made from opens it")
               (assert-false (verify-password "hunter2!"
                                              #:hash a-derived-hash)
                             #:name "another password does not"))
         (test "the hashes written before it still open"
               (assert-true (password-hash-legacy? (assq-ref a-row 'password))
                            #:name "the old shape is recognised")
               (assert-true (verify-password "hunter2"
                                             #:hash (assq-ref a-row 'password)
                                             #:salt (assq-ref a-row 'salt))
                            #:name "and checked the way it was written"))
         (test "an account nobody has claimed answers no password"
               (assert-false (verify-password "hunter2" #:hash "")
                             #:name "an empty column is not an empty password")
               (assert-false (verify-password "" #:hash "")
                             #:name "not even for an empty candidate"))))

;;; ====== What a permissions column holds ======
;;;
;;; The column is written as the printed form of a quoted list and used to be
;;; read back with `eval-string', which runs whatever a row holds.  It is read
;;; as data now, so these readings are the contract: the grants the column
;;; names, and nothing a row could talk this process into.

(define permissions-suite
  (suite "a permissions column is read as data"
         (test "the shape the application writes is read back"
               (assert-equal #:name
                             "a quoted list of grants"
                             #:expect '(lucidplan:ticket-create
                                        lucidplan:modify-permissions)
                             #:got (permissions-from-column
                                    "`(lucidplan:ticket-create lucidplan:modify-permissions)")))
         (test "a name no grant answers is dropped"
               (assert-equal #:name
                             "an unknown grant is not a grant"
                             #:expect '(lucidplan:ticket-create)
                             #:got (permissions-from-column
                                    "`(lucidplan:ticket-create system:root)")))
         (test "a column that holds code runs none of it"
               (assert-equal #:name
                             "an expression is read as names, not evaluated"
                             #:expect '()
                             #:got (permissions-from-column
                                    "(system \"rm -rf /\")"))
               (assert-equal #:name
                             "an empty column grants nothing"
                             #:expect '()
                             #:got (permissions-from-column "()")))))

(define (spec)
  (veritas-run credentials-suite)
  (veritas-run hash-suite)
  (veritas-run permissions-suite))
