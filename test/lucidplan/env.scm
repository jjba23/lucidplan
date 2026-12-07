;; lucidplan - free and open project management for everyone
;;
;; SPDX-License-Identifier: MIT
;; Copyright © Josep Bigorra <jjbigorra@gmail.com>

;;; The `(lucidplan env)' a test suite runs with.
;;;
;;; A deployment's keys live in an `env.scm' at the root of its checkout, which
;;; is not in the repository because it holds secrets, and which ENTRY loads
;;; when the server starts.  Nothing loads one for the suite, so a spec that
;;; imports a module using it -- `(lucidplan auth)', `(lucidplan mail)', the
;;; controllers -- has no module to read those names from, and a reading that
;;; reaches one fails with "unbound variable" somewhere inside bewaking rather
;;; than saying what is missing.
;;;
;;; This file is that env for the suite: the same names, with values that are
;;; obviously nobody's.  It is found because `maak test' puts ./test on the load
;;; path, where a module named `(lucidplan env)' is `lucidplan/env.scm'.  A
;;; deployment never adds that directory, and its server loads its own
;;; `env.scm' before any of these modules is used, so the keys an instance
;;; signs with are always its own and never these.
;;;
;;; Nothing here is a secret, and nothing here should be: a token minted with
;;; these keys is worth nothing outside the process that minted it.

(define-module (lucidplan env))

;; The two keys bewaking encrypts and signs a session with.  Any string would
;; do for a test; these are UUID-shaped so that a reading which prints one
;; looks like the key it stands in for.
(define-public encryption-key
  "00000000-0000-4000-8000-000000000001")

(define-public signing-key
  "00000000-0000-4000-8000-000000000002")

;; Pingwing, the mail service a deployment may use for invitations and password
;; resets.  A test never sends anything: the address is one nothing answers at,
;; and the credentials are dummies.
(define-public pingwing-url
  "http://pingwing.invalid")

(define-public pingwing-basic-auth-user
  "lucidplan-spec")

(define-public pingwing-basic-auth-password
  "lucidplan-spec-password")
