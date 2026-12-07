;; lucidplan - free and open project management for everyone
;;
;; SPDX-License-Identifier: MIT
;; Copyright © Josep Bigorra <jjbigorra@gmail.com>

(use-modules (guix packages)
             (gnu)
             (gnu packages)
             (guix git-download)
             (guix build-system gnu)
             (gnu packages guile)
             (gnu packages curl)
             (gnu packages bash)
             (gnu packages password-utils)
             (gnu packages nss)
             (gnu packages gettext)
             (gnu packages gnupg)
             ;; Only the bindings this manifest uses are named: these are the
             ;; names a running Guix may still carry copies of in
             ;; `(gnu packages guile-xyz)', and a `#:select' keeps them from
             ;; colliding with the channel's packages imported below.
             ((gnu packages guile-xyz)
              #:select (guile-ares-rs
                        guile-dbi
                        guile-dbd-sqlite3
                        guile-redis
                        guile-uuid))
             (gnu packages rust-apps)
             (gnu packages pkg-config)
             (gnu packages linux)
             (gnu packages emacs)
             (gnu packages sqlite)
             (gnu packages texinfo)
             (gnu packages autotools)
             ;; The collection LucidPlan is built from -- guile-kracht,
             ;; guile-scriba, guile-veritas, guile-bewaking, guile-hygguile,
             ;; guile-orgwebalchemy, guile-olive-css, mutastructura and
             ;; guile-dokgen -- is taken from the `jointhefreeworld' channel
             ;; named in channels.scm, which is what pins the release of each.
             ;; None of them is defined in this file: a version bump is a
             ;; channel pin there, not an edit here.  They come after the
             ;; `(gnu ...)' imports so that, should Guix ever carry one of the
             ;; same names again, the channel's copy is the one the name below
             ;; refers to.
             (jointhefreeworld packages applications)
             (jointhefreeworld packages guile)
             ((guix licenses)
              #:prefix license:))

;; Artanis runs from the tip of upstream's master branch rather than from the
;; 1.3.0 release Guix carries.  The commit below is the pin; bump
;; it (and the hash) here when a newer master is wanted.  Upstream's
;; `artanis/third-party' json and redis modules are kept: they are the
;; framework's own thin wrappers around guile-json and guile-redis, and
;; `(artanis oht)' still calls `->json-string' from the former, which the
;; release definition in Guix strips.
(define-public artanis
  (package
    (name "artanis")
    ;; Upstream's `.ARTANIS-VERSION' still says 1.3.0, so the pin is named
    ;; after the release it is based on.
    (version "1.3.0-git")
    (source
     (origin
       (method git-fetch)
       (uri (git-reference
             (url "https://git.savannah.gnu.org/git/artanis.git")
             (commit "17b157db763e722c6d565c0e44d07dfe83f3d651")))
       (file-name (git-file-name name version))
       (sha256
        (base32 "0ljxpzvd1day787qk34l8l2lyxr2ix54p31488kblqq40rwqmfp7"))))
    (build-system gnu-build-system)
    ;; guile-readline is what the REPL the `art' command opens reads with;
    ;; guile-curl is what `(artanis client)' requests with.
    (propagated-inputs (list guile-json-4 guile-curl guile-readline guile-redis))
    (inputs (list argon2 bash-minimal guile-3.0-latest nspr nss))
    (native-inputs
     (list autoconf
           automake
           gnu-gettext                 ;for 'AC_LIB_LINKFLAGS_FROM_LIBS' macro
           bash-minimal                           ;for the `source' builtin
           pkg-config
           util-linux))                           ;for the `script' command
    (arguments
     `(#:modules (((guix build guile-build-system)
                   #:select (target-guile-effective-version))
                  ,@%default-gnu-modules)
       #:imported-modules ((guix build guile-build-system)
                           ,@%default-gnu-imported-modules)
       #:make-flags
       ;; The site paths are MOD_PATH here rather than (%site-dir), and guile
       ;; is passed by path because this runs before the set-paths phase.
       (let* ((out (assoc-ref %outputs "out"))
              (effective-version (target-guile-effective-version
                                  (assoc-ref %build-inputs "guile")))
              (scm (string-append out "/share/guile/site/" effective-version))
              (go (string-append out "/lib/guile/" effective-version
                                 "/site-ccache")))
         (list (string-append "MOD_PATH=" scm)
               (string-append "MOD_COMPILED_PATH=" go)))
       #:test-target "test"
       #:phases
       (modify-phases %standard-phases
         (add-after 'unpack 'patch-site-dir
           (lambda* (#:key outputs #:allow-other-keys)
             (substitute* "artanis/commands/help.scm"
               (("\\(%site-dir\\)")
                (string-append "\""
                               (assoc-ref outputs "out")
                               "/share/guile/site/"
                               (target-guile-effective-version)
                               "\"")))))
         (add-after 'unpack 'patch-reference-to-libnss
           (lambda* (#:key inputs #:allow-other-keys)
             (substitute* "artanis/security/nss.scm"
               (("ffi-binding \"libnss3\"")
                (string-append
                 "ffi-binding \""
                 (assoc-ref inputs "nss") "/lib/nss/libnss3.so"
                 "\""))
               (("ffi-binding \"libssl3\"")
                (string-append
                 "ffi-binding \"" (assoc-ref inputs "nss") "/lib/nss/libssl3.so\"")))))
         ;; Master hashes passwords with Argon2 through a foreign call, so the
         ;; library is loaded by absolute path just as libnss3 is.
         (add-after 'unpack 'patch-reference-to-libargon2
           (lambda* (#:key inputs #:allow-other-keys)
             (substitute* "artanis/security/passwd.scm"
               (("ffi-binding \"libargon2\"")
                (string-append "ffi-binding \""
                               (assoc-ref inputs "argon2")
                               "/lib/libargon2.so\"")))))
         ;; `(artanis db)' autoloads `dbi-params-query' and
         ;; `dbi-affected-rows', which guile-dbi only grew in 3.1 (Guix carries
         ;; 2.1.8).  Guile resolves an autoload all at once, so one absent name
         ;; leaves the whole module unbound and the pool cannot open; the two are
         ;; dropped here instead.  The cost is that a `DB-query' handed
         ;; `#:params', and `DB-affected-rows', need a newer guile-dbi; LucidPlan
         ;; asks for neither -- `(lucidplan sqlite util)' hands `DB-query' a
         ;; finished SQL string and reads no affect count -- so nothing here is
         ;; lost.  Bumping guile-dbi would drag the guile-dbd drivers that
         ;; mutastructura migrates the database with along with it.
         (add-after 'unpack 'trim-dbi-autoload
           (lambda _
             (substitute* "artanis/db.scm"
               (("[[:space:]]+dbi-params-query") "")
               (("[[:space:]]+dbi-affected-rows") ""))))
         ;; 1.3.0 opened a sqlite database as `<dbname>.db' in the directory the
         ;; server runs from; master moved it to `prv/<dbname>.sqlite3'.  That
         ;; file is LucidPlan's own data -- the one `maak migrate' fills and
         ;; every command in the manual names -- so the old path is kept here
         ;; rather than moving a deployment's database out from under it.
         (add-after 'unpack 'keep-sqlite-beside-the-entry
           (lambda _
             (substitute* "artanis/db.scm"
               (("\\(format #f \"~a/prv/~a\\.sqlite3\" \\(current-toplevel\\) dbname\\)")
                "(string-append dbname \".db\")"))))
         ;; guile-dbi 2.1.8 ends a result set with `(1 . "no more rows to
         ;; get")' where the series master is written against says `(0 . "row
         ;; end")', and `DB-get-all-rows' decides it has read them all by
         ;; matching that string: against 2.1.8 it throws instead, so every
         ;; read is a 500.  Both spellings are accepted here.
         (add-after 'unpack 'accept-the-older-row-end
           (lambda _
             (substitute* "artanis/db.scm"
               (("\\(\"row end\"")
                "((or \"row end\" \"no more rows to get\")"))))
         ;; Master resets a connection before it goes back into the pool and
         ;; replaces the ones it could not reset; without guile-dbi 3.1's
         ;; `dbi-conn-reset' it cannot reset any, so every recycled connection
         ;; would be closed and another opened in its place.  A driver with no
         ;; primitive for it has no session state to drop -- which is how 1.3.0
         ;; pooled them -- so that is what is reported, and the connection goes
         ;; back with the PRAGMAs the pool set on it.
         (add-after 'unpack 'reset-what-the-driver-can
           (lambda _
             (substitute* "artanis/db.scm"
               (("\\(cons 1 \"installed guile-dbi has no dbi-conn-reset\"\\)")
                "(cons 0 \"nothing to reset: guile-dbi has no dbi-conn-reset\")"))))
         (add-before 'build 'set-shell
           (lambda _ (setenv "SHELL" "/bin/sh")))
         (add-before 'install 'substitute-root-dir
           (lambda* (#:key outputs #:allow-other-keys)
             (let ((out (assoc-ref outputs "out")))
               (substitute* "Makefile"   ;ignore the execution of bash.bashrc
                 ((" /etc/bash.bashrc") " /dev/null"))
               (substitute* "Makefile"   ;set the root of config files to OUT
                 ((" /etc") (string-append " " out "/etc")))
               (mkdir-p (string-append out "/bin")))))
         (add-after 'install 'wrap-art
           (lambda* (#:key inputs outputs #:allow-other-keys)
             (let* ((out (assoc-ref outputs "out"))
                    (effective-version (target-guile-effective-version))
                    (bin (string-append out "/bin"))
                    (scm (string-append out "/share/guile/site/" effective-version))
                    (go (string-append out "/lib/guile/" effective-version
                                       "/site-ccache")))
               (wrap-program (string-append bin "/art")
                 `("GUILE_LOAD_PATH" ":" prefix
                   (,scm ,(getenv "GUILE_LOAD_PATH")))
                 `("GUILE_LOAD_COMPILED_PATH" ":" prefix
                   (,go ,(getenv "GUILE_LOAD_COMPILED_PATH"))))))))))
    (synopsis "Web application framework written in Guile")
    (description "GNU Artanis is a web application framework written in Guile
Scheme.  A web application framework (WAF) is a software framework that is
designed to support the development of dynamic websites, web applications, web
services and web resources.  The framework aims to alleviate the overhead
associated with common activities performed in web development.  Artanis
provides several tools for web development: database access, templating
frameworks, session management, URL-remapping for RESTful, page caching, and
more.")
    (home-page "https://www.gnu.org/software/artanis/")
    (license (list license:gpl3+ license:lgpl3+)))) ;dual license

(packages->manifest
 (list
  ;; `maak olive-css' prunes the stylesheet the pages read with this library,
  ;; and `maak docs' writes the reference with guile-dokgen.  Both are the
  ;; channel's, like the rest of the collection.
  guile-olive-css
  guile-dokgen
  ;; `maak agents' and `maak fetch-assets' run curl, and the suite wants no
  ;; network of its own.
  guile-3.0-latest
  guile-json-4
  guile-ares-rs
  artanis
  guile-hygguile
  guile-scriba
  guile-kracht
  guile-curl
  guile-bewaking
  guile-uuid
  guile-veritas
  mutastructura
  guile-dbi
  guile-gcrypt
  watchexec
  guile-orgwebalchemy
  ;; `maak i18n-extract' and `maak i18n-compile' write and compile the
  ;; translations the pages are read in.
  gnu-gettext
  ;; `maak js' compiles the scripts the pages inline with this: the sources
  ;; are TypeScript, the files a page carries are what it writes beside them.
  (specification->package "node-typescript")
  ;; `maak docs' renders the reference guile-dokgen writes.
  texinfo
  sqlite
  ;; `maak build-manual' exports the manual with this, so a checkout reads
  ;; without an Emacs of its own.
  emacs-no-x
  ;; The locales the translations and the suite are read in.
  glibc-locales
  guile-dbd-sqlite3))
