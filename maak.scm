;; lucidplan - free and open project management for everyone
;;
;; SPDX-License-Identifier: MIT
;; Copyright © Josep Bigorra <jjbigorra@gmail.com>

(define-module (maak)
  #:export (agents build-manual container-build container-push container-run
            default deploy dev diagrams docs fetch-assets 
            fetch-skill fmt hot-reload hr i18n-compile i18n-compile* 
            i18n-extract* i18n-init* i18n-init-en i18n-init-es i18n-init-ja 
            i18n-init-nl i18n-merge i18n-merge* i18n-new-template 
            i18n-sources i18n-update-template import-production-database 
            import-production-env init-db js kill-server local-login migrate 
            olive-css production-server repl server slurp test 
            test-integration version version-check sync-version release)
  #:declarative? #t
  #:use-module (maak maak)
  ;; The container helpers are imported under a prefix because this file's own
  ;; task is named `container-build', and a task may not shadow the helper it
  ;; calls.
  #:use-module ((maak container) #:prefix ct:)
  #:use-module ((ice-9 rdelim) #:select (read-line))
  ;; `scandir' is what `maak diagrams' lists the mermaid sources with.
  #:use-module (ice-9 ftw)
  #:use-module (ice-9 regex)
  #:use-module (ice-9 string-fun)
  #:use-module (srfi srfi-1))

;; ====== Maak constants ======

;; The TCP port on which the web server will listen.
(define http-port
  50025)

(define deploy-dir
  "/srv/http/jointhefreeworld.org")

;; The stylesheet the API reference is read in, served by the same host the
;; manual is published to.
(define api-docs-css-url
  "https://jointhefreeworld.org/static/css/jointhefreeworld.css")

;; The library, as dokgen is handed it.  dokgen names a module relative to the
;; parent of the root it is given, so the root is the directory the modules sit
;; in -- `(lucidplan domain ticket)' is `lib/lucidplan/domain/ticket.scm' -- and
;; not the project root.  The Artanis web layer under `app/' is named from the
;; project root instead, and is therefore not part of this chapter.
(define library-root
  "./lib/lucidplan")

;; Beside the documentation, where `maak docs' puts the empty `(lucidplan env)'
;; a checkout that keeps no `env.scm' is read with.  The generator is given this
;; on its load path, so what it looks for is the run's, not the tree's.
(define docs-load-path-dir
  "doc/load-path")

;; The file where the Lucidplan DB is located.
(define lucidplan-db
  "lucidplan.db")

;; The engine mutastructura is pointed at, and the directory holding the
;; migrations it applies to it.  The migrations are plain SQL files, run in
;; filename order, so the name of a file is its place in the queue: the
;; `YYYY-MM-DD_HH:MM:SS_some-name.sql' shape the project uses sorts the way
;; the schema grew.  A second engine would bring its own directory here.
(define db-engine
  "sqlite3")

(define db-migrations-dir
  "./resources/migrations/sqlite")

;; The server `maak test-integration' reads.  It is a server of its own: a port
;; beside the development one, a database of its own rather than the file a
;; developer keeps their work in, and the rows the specs expect already in it.
;; The configuration is written from `conf/artanis.conf' into `tmp/' by the
;; task, so a setting added to the real configuration reaches the suite.
(define integration-port
  50026)

(define integration-db-name
  "lucidplan-test")

(define integration-db
  (~ "~a.db" integration-db-name))

(define integration-conf
  "tmp/test.conf")

;; The rows the integration suite reads.  A page that lists nothing proves
;; nothing, so the fixture writes one project with one ticket in it after the
;; migrations have made the schema.
(define integration-fixture
  "test/fixtures/integration.sql")

;; The main copyright holders of the project.
(define copyright-holders
  '("Josep Bigorra"))

;; The path to the directory where the i18n resources are located.
(define i18n-dir
  "./sys/i18n/locale")

;; The text domain for the i18n translations.
(define i18n-textdomain
  "translate")

(define i18n-locales
  '(en_US nl_NL es_ES ja_JP))

;;; The file types a running server is restarted for.  A script is watched in
;;; its source form rather than its compiled one: `maak js' writes `pub/js' out
;;; of `resources/ts', so a saved `.ts' is the change, and the restart that
;;; follows compiles it before the server reads it.
(define hot-reload-file-types
  '(scm css ts))

;; The Emacs Lisp script to run for publishing the manual.  The manual is the
;; README: the two documents were merged into one, so the HTML the project's
;; site serves is that document exported, not a second file kept in step with
;; it by hand.
;; The manual's figures and example blocks carry a `#+name:', and this makes the
;; exporter use those names as the HTML ids instead of inventing a fresh
;; `orgXXXXXX' one on every build -- an id that changes on every build is an
;; anchor no reader can keep.
(define emacs-lisp-manual-publish-cmd
  '(progn (require 'ox-html)
          (setq org-html-prefer-user-labels t)
          (find-file "./README.org")
          (org-html-export-to-html)
          (message "finished publishing Lucidplan manual")))

;; ====== Maak i18n abstractions ======

(define (i18n-compile* lang)
  "Compile the translation file (.po) into a machine-readable (.mo) format

Args: lang represents the language code (e.g., en_US, nl_NL, etc.)

Use msgfmt to compile the .po file into a .mo file for the specified language
The output .mo file will be placed in the LC_MESSAGES directory under the language's folder."
  (run (list "msgfmt" "-v" "-o"
             (~ "~a/~a/LC_MESSAGES/~a.mo" i18n-dir lang i18n-textdomain)
             (~ "~a/~a/LC_MESSAGES/~a.po" i18n-dir lang i18n-textdomain))))

(define (i18n-init* lang)
  "Initialize a new translation file from a template (.pot) for a specific language.

Args: lang represents the language code (e.g., en_US, nl_NL, etc.)

Use msginit to generate a .po file from the .pot template for the specified language
The -l option sets the language, and --no-translator means no translator is pre-filled in the .po file
The generated .po file is placed in the LC_MESSAGES directory for the given language"
  (mkdir-p (~ "~a/~a/LC_MESSAGES" i18n-dir lang))
  (run (list "msginit" "-l" (~ "~a.UTF8" lang)
             "-o" (~ "~a/~a/LC_MESSAGES/~a.po" i18n-dir lang i18n-textdomain)
             "-i" (~ "~a/~a.pot" i18n-dir i18n-textdomain)
             "--no-translator")
       #:verbose? #t))

(define (i18n-merge* lang)
  "Merge translation updates from the template (.pot) into an existing .po file.

Args: lang represents the language code (e.g., en_US, nl_NL, etc.)

Use msgmerge to update the specified language's .po file with new translations from the template (.pot)
The -U flag updates the .po file in place
This ensures the .po file stays up-to-date with the latest changes in the template"
  (run (list "msgmerge" "-U"
             (~ "~a/~a/LC_MESSAGES/~a.po" i18n-dir lang i18n-textdomain)
             (~ "~a/~a.pot" i18n-dir i18n-textdomain))))

(define (i18n-sources)
  "Answer the files xgettext reads, as the globs it is handed.

A directory that is not there is left out rather than passed on: xgettext
takes an unmatched glob literally and then stops without writing the template
at all, so one absent directory -- `lib/lucidplan/job/', which a checkout may
or may not keep -- would silently cost the project every string it has.
`ENTRY' is a file rather than a directory, and is always read."
  (append (filter-map (lambda (dir)
                        (and (file-exists? dir)
                             (~ "~a/*.scm" dir)))
                      '("lib/lucidplan/job" "lib/lucidplan" "app/controllers"
                        "app/views" "app/api"))
          '("ENTRY")))

(define* (i18n-extract* #:key (update? #t))
  "Extract translatable strings from Scheme source files using xgettext.
Args: update? represents whether we should update a template or create a new one."
  ;; The sources are globs, and xgettext expands no glob of its own, so the
  ;; line is handed to the shell to name the files it reads.
  (run (append (list "xgettext"
                     (~ "--default-domain=~a" i18n-textdomain)
                     (~ "--output=~a/~a.pot" i18n-dir i18n-textdomain)
                     "--language=Scheme"
                     "--keyword=G_"
                     "--sort-by-file")
               (if update? (list "--join-existing") '())
               (list (~ "--copyright-holder=\"~a\""
                        (string-join copyright-holders ","))
                     (~ "--package-name=~a" i18n-textdomain))
               (i18n-sources)
               (list "--from-code" "UTF-8"))
       #:expand? #t
       #:verbose? #t))

;; ====== Maak vendored theme assets ======

;; LucidPlan wears a theme it serves itself.  The three web families the shell
;; is set in and the Phosphor icon face used to be fetched from other people's
;; servers while a page was loading -- the faces from a font service, the icons
;; from a CDN -- so every visitor of every self-hosted instance depended on
;; hosts the operator does not run, and the instance was slower and less honest
;; about where its bytes came from.
;;
;; They now live under `pub/' as files of this project and are handed out by
;; the instance itself (see `asset-url' in the manual for pointing that at
;; another host).  `fetch-assets' refetches them from the very places they came
;; from, so keeping them current is one command and the provenance of every
;; file is written down here rather than remembered.

;; The two web families the theme asks for by name: Work Sans for prose and
;; Source Serif 4 for long-form reading.  Their stylesheets are captured with
;; them, so the weight axis and the subset split stay the font service's choice
;; rather than one made here.
(define web-font-families
  '("Work+Sans:ital,wght@0,100..900;1,100..900"
    "Source+Serif+4:ital,opsz,wght@0,8..60,200..900;1,8..60,200..900"))

;; JuliaMono, the monospace face, is not in the Google Fonts catalogue: it is
;; taken from its own project, at a release tag rather than a branch, so a
;; refresh fetches the release this tree was built against.  The two files are
;; the latin subsets of the regular and the bold weight, which is the pair a
;; page of code needs.
(define juliamono-version
  "v0.63.2")

(define juliamono-font-base
  (~ "https://raw.githubusercontent.com/cormullion/juliamono/~a/webfonts"
     juliamono-version))

(define juliamono-fonts
  '(("JuliaMono-RegularLatin.woff2" . "juliamono-normal-latin.woff2")
    ("JuliaMono-BoldLatin.woff2" . "juliamono-bold-latin.woff2")))

;; The icon set the interface draws with.
(define phosphor-version
  "2.1.1")

(define phosphor-font-base
  (~ "https://cdn.jsdelivr.net/npm/@phosphor-icons/web@~a/src/regular"
     phosphor-version))

;; The icon stylesheet names four formats of its one face, weakest last.  Only
;; the first two are taken: a TrueType file and an SVG font are what a browser
;; falls back to when it cannot read woff2 or woff, which no current browser
;; cannot, and the SVG font alone is three megabytes of a format every engine
;; has dropped.  The lines naming them are dropped from the sheet as it is
;; taken, so it points at the files that are here and no others.
(define phosphor-fonts
  '("Phosphor.woff2" "Phosphor.woff"))

;; Each source in the list is separated from the next by a comma *after* it,
;; so dropping a source means taking the comma before the one that follows,
;; and the last source kept keeps its terminating semicolon.
(define phosphor-font-forms-left-out
  '(",
    url(\"../fonts/Phosphor.ttf\") format(\"truetype\")"
    ",
    url(\"../fonts/Phosphor.svg#Phosphor\") format(\"svg\")"))

;; A font service answers an ordinary browser with woff2 and answers a bare
;; HTTP client with something older, so the request wears a browser's name: the
;; files are taken in the format the pages will actually use.
(define asset-user-agent
  "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0 Safari/537.36")

(define asset-css-dir
  "pub/css")

(define asset-font-dir
  "pub/fonts")

;; The monospace family, as the stylesheet declares it.  JuliaMono is not in the
;; Google Fonts catalogue, so there is no fetched stylesheet of its own to keep
;; a copy of; this block names the two files `pub/fonts/' holds instead.  It is
;; written relative to the stylesheet's own address (`../fonts/'), so the faces
;; follow the sheet wherever the instance hands it out from.  JuliaMono ships
;; static weights, hence the pair split at 600.
(define juliamono-font-face-css
  "/* --- JuliaMono --- */

@font-face {
  font-family: 'JuliaMono';
  font-style: normal;
  font-weight: 300 500;
  font-display: swap;
  src: url('../fonts/juliamono-normal-latin.woff2') format('woff2');
}

@font-face {
  font-family: 'JuliaMono';
  font-style: normal;
  font-weight: 600 900;
  font-display: swap;
  src: url('../fonts/juliamono-bold-latin.woff2') format('woff2');
}
")

;; ====== Maak tasks ======

(define (repl)
  "Development REPL."
  (time-machine-manifest-shell (list "guile" "-L" "./lib" "-L" "."
                                     "-c" "'((@ (ares server) run-nrepl-server))'")))

(define (default)
  "Default task to be run, list available tasks."
  (list-tasks))

(define (build-manual)
  "Render the project's manual."
  ;; The exporter's expression is one argument, so it keeps the quoting a shell
  ;; would need to read it as one word.
  (time-machine-manifest-shell (list "emacs" "-Q" "--batch"
                                     "--eval" (~ "'~s'"
                                                 emacs-lisp-manual-publish-cmd))
                               #:verbose? #t))

(define (docs)
  "Generate the library's API reference and render it as HTML.

The reference is extracted from the loaded modules by guile-dokgen, so a name a
caller can reach is a name the reference documents, with the docstring the
module gives it.  What is documented is the library -- the domain, the storage
and the services under `lib/lucidplan' -- rather than the Artanis web layer,
whose controllers and views are named from the project root and answer a
request rather than being called by one.

The modules are loaded rather than read, so what they import has to be
findable, and `(lucidplan env)' is the one thing that is not: a deployment
keeps its keys in an `env.scm' at the root of its checkout, and the repository
holds no such file.  Nothing in the reference needs the keys, so the run below
is given an empty module of that name beside the documentation to read -- the
stub is a stand-in for a deployment's file, not a second answer to what a
deployment's settings are.

Beside the Texinfo dokgen writes the stylesheet and the script the page is read
with, and a directory of diagrams for the commentaries that carry one; Texinfo
copies neither, so both are put beside the page that points at them."
  (delete-file-recursively "doc")
  ;; The empty `(lucidplan env)' the run reads when the checkout keeps no
  ;; `env.scm'.  It is written under `doc/', which this task deletes first, so
  ;; it is a file of the run rather than of the tree.
  (let ((stub (~ "~a/lucidplan/env.scm" docs-load-path-dir)))
    (unless (file-exists? stub)
      (mkdir-p (~ "~a/lucidplan" docs-load-path-dir))
      (call-with-output-file stub
        (lambda (port)
          (display ";; Written by `maak docs': see the docs task in maak.scm.\n"
                   port)
          (display "(define-module (lucidplan env))\n" port)))))
  (time-machine-manifest-shell
   (list "dokgen" "api"
         "--destination" "doc/api"
         library-root)
   #:env (list (~ "GUILE_LOAD_PATH=lib:~a" docs-load-path-dir))
   #:verbose? #t)
  (mkdir-p "doc/api-dist")
  ;; `-I doc/api' is what finds the diagrams beside the chapter, and the head
  ;; below points the pages at the stylesheet and the script dokgen writes
  ;; there.  `--no-split' keeps the reference one page.
  (time-machine-manifest-shell
   (list "texi2any" "-v" "--html" "--no-split"
         (~ "--css-ref=~a" api-docs-css-url)
         "-I" "doc/api"
         "-c" (shell-quote
               (string-append
                "EXTRA_HEAD="
                "<link rel=\"stylesheet\" href=\"dokgen.css\">"
                "<script src=\"dokgen.js\" defer></script>"))
         "-o" "doc/api-dist/index.html"
         "./doc/api/index.texi")
   #:verbose? #t)
  ;; `dokgen' writes the stylesheet, the script, the bundled Mermaid and the
  ;; chapter's index beside the Texinfo, and `texi2any' copies none of them, so
  ;; the names are read off the directory rather than listed here.
  (for-each (lambda (name)
              (cp (~ "doc/api/~a" name) "doc/api-dist"
                  #:force? #t #:verbose? #t))
            (scandir "doc/api" (lambda (name) (string-prefix? "dokgen" name))))
  (when (file-exists? "doc/api/diagrams")
    (cp "doc/api/diagrams" "doc/api-dist" #:force? #t #:verbose? #t)))

(define (diagrams)
  "Render every mermaid source under resources/diagrams to the SVG beside it.

The images are committed, because the manual shows them and a checkout should
read without a renderer installed; this task is how they are made again after a
source changes.  The reference under `doc/api' carries its own diagrams, drawn
from the modules' commentaries by `maak docs'."
  (for-each
   (lambda (name)
     (let* ((source (in-vicinity "resources/diagrams" name))
            (image (string-append (string-drop-right source 4) ".svg")))
       (run (list "mmdc" "-i" source "-o" image
                  "--backgroundColor" "transparent")
            #:verbose? #t)))
   (scandir "resources/diagrams"
            (lambda (name)
              (and (not (member name '("." "..")))
                   (string-suffix? ".mmd" name))))))

(define (deploy)
  "Deploy the project's documentation."
  (build-manual)
  (mkdir-p (~ "~a/manuals/lucidplan" deploy-dir))
  (delete-file-recursively (~ "~a/manuals/lucidplan/index.html" deploy-dir))
  (mv "README.html"
      (~ "~a/manuals/lucidplan/index.html" deploy-dir)))

(define (fmt)
  "Format Scheme source code files according to the Guix style guide."
  (run (list "find" "." "-maxdepth" "8" "-name" "*.scm" "-type" "f"
             "-exec" "guix" "style" "-f" "{}" ";")
       #:verbose? #t))

(define (test)
  "Run the test suite with veritas.

The tests live under `test/veritas/': `unit/' for the ones that run on every
change, `integration/' for the ones that read a server, and `benchmark/' for
those that measure rather than assert, which veritas keeps apart because they
answer a different question and take a different amount of time.  The
application's own directories are on the load path, so a test names the module
it tests the way the application does.

This runs the unit specs and then the integration suite, which is what a change
has to pass.  An integration reading is the only one that sees the route, the
request pipeline and the database pool together, so it is the one that catches
a framework that answers differently than it did yesterday."
  ;; The two settings the run is described by are handed to the run with
  ;; `#:env' rather than written in front of `guile': what follows the `--' of a
  ;; guix shell is exec'd, not read by a shell, so an assignment written there is
  ;; taken for the name of a program and the run answers `command not found'.
  ;; The loader's own defaults agree with both of them; they are said anyway, so
  ;; a run from here is the run that was asked for.
  (time-machine-manifest-shell
   (list "guile" "--fresh-auto-compile" "-L" "." "-L" "lib" "-L" "test"
         "-c" "'(begin (setlocale LC_ALL \"C.UTF-8\") (use-modules (veritas runner)) (run-tests))'")
   #:env '("VERITAS_TEST_TYPE=unit" "VERITAS_RUN_BENCHMARKS=true"))
  (test-integration))

;; ---- The server the integration suite reads -------------------------------

(define (integration-conf!)
  "Write the configuration the integration server runs with.

It is the application's `conf/artanis.conf' with three settings moved: the
database is a file of the run's rather than the one a developer keeps their work
in, and the host name and port are the ones this server answers on.  The copy is
written rather than kept in the tree so that a setting added to the real
configuration reaches the suite without a second file to remember."
  (let* ((conf (read-file "conf/artanis.conf"))
         (rewritten (string-replace-substring
                     (string-replace-substring
                      (string-replace-substring
                       conf
                       "db.name = lucidplan"
                       (~ "db.name = ~a" integration-db-name))
                      "host.port = 50025"
                      (~ "host.port = ~a" integration-port))
                     "host.name = localhost:50025"
                     (~ "host.name = localhost:~a" integration-port))))
    (mkdir-p "tmp")
    (write-file integration-conf rewritten)))

(define (integration-database!)
  "Make the database the integration server reads.

A fresh one every run, so a reading never depends on what a previous run left
behind: the schema is what the migrations make of an empty file, and the fixture
is written into that.  WAL is set here as `init-db' sets it, because the pool
the server opens needs it."
  (for-each (lambda (suffix)
              (delete-file-recursively (~ "~a~a" integration-db suffix)))
            '("" "-shm" "-wal"))
  ;; The pragma is one argument, quoted so the shell keeps the semicolon in it.
  (time-machine-manifest-shell (list "sqlite3" integration-db
                                     "'PRAGMA journal_mode=WAL;'"))
  (time-machine-manifest-shell (list "mutastructura"
                                     "--database" db-engine
                                     "--connection" integration-db
                                     "--migrations" db-migrations-dir))
  (time-machine-manifest-shell (list "sqlite3" integration-db
                                     (shell-quote (~ ".read ~a"
                                                     integration-fixture)))))

(define (integration-port-answers?)
  "Answer #t when something is listening on the integration port.

`fuser' prints the pids that hold the port on its standard output, and exits
non-zero when there are none, which is the answer this reading is made of
rather than a failure of the task."
  (not (string-null?
        (string-trim-both
         (capture (~ "fuser ~a/tcp 2>/dev/null" integration-port)
                  #:allow-failure? #t)))))

(define (wait-for-integration-server! server)
  "Wait until SERVER answers on its port, or stop the task saying why it does not.

A server that has stopped is reported as such rather than waited out: its output
has already gone to the terminal, so what a reader needs is the reason the task
gave up, not a minute of silence first."
  (let loop ((seconds 120))
    (cond
      ((integration-port-answers?) #t)
      ((and (job? server) (job-done? server))
       (task-error "test-integration: the server stopped before it answered on port ~a"
                   #:args (list integration-port)
                   #:hint "Its output is above; `maak server' reproduces it against the development database."))
      ((zero? seconds)
       (task-error "test-integration: the server did not answer on port ~a"
                   #:args (list integration-port)
                   #:hint "Something else may hold the port; `fuser -k 50026/tcp' frees it."))
      (else
       (run (list "sleep" "1"))
       (loop (- seconds 1))))))

(define (stop-integration-server!)
  "Stop whatever answers on the integration port, and let it go."
  (run (list "fuser" "-k" (~ "~a/tcp" integration-port)) #:allow-failure? #t)
  (run (list "sleep" "1")))

(define (integration-suite)
  "Run the integration specs against the server the task started."
  (time-machine-manifest-shell
   (list "guile" "--fresh-auto-compile" "-L" "." "-L" "lib" "-L" "test"
         "-c" "'(begin (setlocale LC_ALL \"C.UTF-8\") (use-modules (veritas runner)) (run-tests))'")
   #:env (list "VERITAS_TEST_TYPE=integration"
               (~ "LUCIDPLAN_TEST_URL=http://127.0.0.1:~a" integration-port))))

(define (test-integration)
  "Run the integration suite against a server of this checkout.

The specs are the ones under `test/veritas/integration/': they ask addresses
rather than call procedures, so the server has to exist for them to read.  This
task makes it: a database migrated from the project's own migrations with the
fixture in it, and `art work' on a port of its own, against the configuration
`integration-conf!' writes.

The server is stopped whatever the suite said -- a failing reading is the one
worth running again, and a port left listening makes that run fail for a reason
that has nothing to do with the change."
  (integration-conf!)
  (integration-database!)
  (run (list "fuser" "-k" (~ "~a/tcp" integration-port)) #:allow-failure? #t)
  (cond
    ((dry-run?)
     ;; A dry run prints the plan: the server it would start, and the suite it
     ;; would read against it.  There is no process to wait for and none to
     ;; stop, so the two commands are named rather than made.
     (run (list "art" "work" "-c" integration-conf))
     (integration-suite))
    (else
     (let ((server (time-machine-manifest-shell
                    (list "art" "work" "-c" integration-conf)
                    #:async? #t)))
       (dynamic-wind
         (lambda () #t)
         (lambda ()
           (wait-for-integration-server! server)
           (integration-suite))
         (lambda () (stop-integration-server!)))))))

(define (hot-reload)
  "Hot-reloading developer's setup."
  (time-machine-manifest-shell (list "watchexec"
                                     "--clear"
                                     (~ "--exts ~a"
                                        (string-join (map symbol->string
                                                          hot-reload-file-types)
                                                     ","))
                                     "--on-busy-update=restart"
                                     "--shell" "bash"
                                     "--watch" "."
                                     ;; A saved script is a source rather than
                                     ;; the file a page carries, so it is
                                     ;; compiled before the server that reads it
                                     ;; is started again.
                                     "--" "maak" "js" "&&" "maak" "server")))

(define (hr)
  "Alias to hot-reloading."
  (hot-reload))

(define (dev)
  "Developer's setup."
  (hot-reload))

(define (kill-server)
  "Kill any running HTTP server in the same port."
  ;; `fuser' exits non-zero when nothing holds the port, which is the answer
  ;; this task wants rather than a failure.
  (run (list "fuser" "-k" (~ "~a/tcp" http-port))
       #:allow-failure? #t)
  (run (list "sleep" "1")))

(define (server)
  "Target to start the lucidplan server with the default configuration."
  (kill-server)
  (time-machine-manifest-shell (list "art" "work")))

(define (production-server)
  "Target to start the lucidplan server with the production configuration."
  (kill-server)
  (time-machine-manifest-shell (list "art" "work" "-c" "conf/production.conf")))

(define (migrate)
  "Bring the database up to the schema the migrations describe.

Every migration in the migrations directory that the ledger has not recorded
yet is applied, in filename order, each inside its own transaction; a
database that is already up to date is left alone, and one that is not is
never half-migrated, because a migration that fails takes its own statements
back with it.  The ledger is what makes that possible -- it is the record of
what has run, and mutastructura is the only thing that writes it -- so the
migrations are applied here and nowhere else, by hand or otherwise.

The run is then read back, and a ledger that disagrees with the files is a
failure here rather than a note in a deploy's output.  A migration edited
after it was applied, or a ledger row whose file has gone, stops the plan
from applying anything new -- the run answers `NOTHING TO DO!' whether or not
there is something to do -- so a deployment whose ledger has drifted serves a
schema its code has moved past, and the pages that read the new columns are
the pages that answer 500.  `validate' is the same plan with an exit code, so
the deploy that would have served it goes red instead, and the message names
what to repair (`mutastructura repair', or the ledger rows to drop, both in
the manual)."
  (time-machine-manifest-shell (list "mutastructura"
                                     "--database" db-engine
                                     "--connection" lucidplan-db
                                     "--migrations" db-migrations-dir))
  (time-machine-manifest-shell (list "mutastructura"
                                     "validate"
                                     "--database" db-engine
                                     "--connection" lucidplan-db
                                     "--migrations" db-migrations-dir)))

(define (init-db)
  "Initialize a new database, migrate it, and enable WAL mode for higher
concurrent writes to SQLite 3."
  (delete-file-recursively lucidplan-db)
  (delete-file-recursively (~ "~a-shm" lucidplan-db))
  (delete-file-recursively (~ "~a-wal" lucidplan-db))
  ;; The pragma is one argument, quoted so the shell keeps the semicolon in it.
  (time-machine-manifest-shell (list "sqlite3" lucidplan-db
                                     "'PRAGMA journal_mode=WAL;'"))
  (migrate))

;; ====== Maak i18n tasks ======

(define (i18n-compile)
  "Compile the translation files for all locales."
  (for-each i18n-compile* i18n-locales))

(define (i18n-init-en)
  "Initialize a new translation file for en_US."
  (i18n-init* 'en_US))

(define (i18n-init-nl)
  "Initialize a new translation file for nl_NL."
  (i18n-init* 'nl_NL))

(define (i18n-init-es)
  "Initialize a new translation file for es_ES."
  (i18n-init* 'es_ES))

(define (i18n-init-ja)
  "Initialize a new translation file for ja_JP."
  (i18n-init* 'ja_JP))

(define (i18n-merge)
  "Merge translation updates for all locales."
  (for-each i18n-merge* i18n-locales))

(define (i18n-new-template)
  "Create a new i18n template based on strings extracted from source code."
  (i18n-extract* #:update? #f))

(define (i18n-update-template)
  "Update the i18n template based on strings extracted from source code."
  (i18n-extract* #:update? #t))

;;; The Olive CSS release this project is set in.  The stylesheet is fetched
;;; from that tag rather than from a branch, so the file a page reads is the one
;;; the release shipped, and the pruner that reads this project's classes is the
;;; same release's.
(define olive-css-version
  "2.3.1")

(define (olive-css-stylesheet)
  "The address of the lucidplan stylesheet Olive CSS THIS RELEASE ships."
  (~ "https://raw.githubusercontent.com/jjba23/olive-css/v~a/resources/css/lucidplan.olive.min.css"
     olive-css-version))

(define (olive-css)
  "Refresh the stylesheet the pages read, pruned to the classes they use.

One step, no configuration: the release stylesheet is fetched, every class the
views name is read out of the sources (`mk-class' arguments and SXML
attributes), and only the rules those classes reach are written to
`pub/css/lucidplan.olive.min.css'.  A stylesheet of almost four megabytes becomes a few
kilobytes, and the file is checked in because it is what an instance serves."
  (let ((full "/tmp/lucidplan.olive.full.css"))
    (curl-download (olive-css-stylesheet) #:output full)
    (time-machine-manifest-shell (list "guile" "-L" "./lib" "-L" "."
                                       "resources/olive-css/prune.scm")
                                 #:verbose? #t)))

;;; The scripts a page carries, and how they are compiled.
;;;
;;; Each one is written in TypeScript under `resources/ts' and compiled to the
;;; file of the same name under `pub/js', which is what the framework reads at
;;; start-up and writes into the page.  There is no bundler and no module
;;; system -- a source is a plain script, so what the compiler writes is what a
;;; browser runs -- and the compiled file is checked in for the same reason the
;;; stylesheet is: it is what an instance serves.
(define (js)
  "Compile the scripts the pages inline from the TypeScript they are written in.

One command, no configuration: `tsconfig.json' names the sources, the output
directory and the strictness, so this task and an editor agree about what the
code is.  A source that does not type-check writes nothing, which is what keeps
a broken script from ever being what a page serves.

Run it after changing a script: an instance inlines `pub/js/', not
`resources/ts/'.  The suite reads the same files, so a compiled script left
behind its source is a red test rather than a page running old code."
  (time-machine-manifest-shell (list "tsc" "-p" "tsconfig.json")
                              #:verbose? #t))

(define (fetch-assets)
  "Refresh the theme files this instance serves itself, from where they came from.

The faces and the icon set live under `pub/' as files of this project, so a
page load asks this server for them and no other host.  The sources are named
in the constants above; this task takes them again, writes the two
stylesheets that describe them, and leaves everything else alone.  It is
idempotent, so running it when nothing has changed rewrites the same bytes."

  (define (file-name url)
    "The local name a fetched file is kept under."
    (let* ((clean (let ((hash (string-contains url "#")))
                    (if hash
                        (substring url 0 hash) url)))
           (slash (string-rindex clean #\/)))
      (if slash
          (substring clean
                     (+ slash 1)
                     (string-length clean)) clean)))

  (define (web-font-name url)
    "The local name of a file a font service hands out.

They are content-addressed and carry no family name, so they are prefixed to
say where they came from when one is read on its own."
    (~ "gf-~a"
       (file-name url)))

  (define (urls-in css)
    "Every http(s) URL the stylesheet CSS points at, each named once."
    (delete-duplicates (map (lambda (m)
                              (match:substring m 1))
                            (list-matches (make-regexp
                                           "url\\([\"']?(https://[^\"')]+)")
                                          css))))

  (define (fetch-text url)
    "The body the web server at URL answers with."
    (let ((body (curl-text url #:user-agent asset-user-agent)))
      ;; A dry run asks no server, so an empty body is the run, not a failure.
      (when (and (string-null? body) (not (dry-run?)))
        (task-error "fetch-assets: nothing came back from ~a"
                    #:args (list url)
                    #:hint "Check the address the asset is taken from, and that the host answers."))
      body))

  (define (fetch-all! pairs)
    "Take every (URL . FILE) in PAIRS, in a single run of the fetcher."
    (cond
      ;; A dry run has no answer from the network, so there is no pair to hand
      ;; to the fetcher and nothing for an empty list to mean.
      ((null? pairs)
       (unless (dry-run?)
         (task-error "fetch-assets: nothing to fetch"
                     #:hint "Check the sources the assets are taken from."))
       #t)
      (else
       ;; One run for the whole list, so `--fail-early' stops the rest at the
       ;; first source that cannot be taken rather than leaving half a set.
       (curl (append (list "--silent" "--show-error" "--fail" "--fail-early"
                           "--user-agent" asset-user-agent)
                     (append-map (lambda (pair)
                                   (list "--output" (cdr pair) (car pair)))
                                 pairs))))))

  (define (write-asset path text)
    "Write TEXT to PATH, or say what a dry run would have written."
    (if (dry-run?)
        (log-info "would write ~a" path)
        (begin
          (call-with-output-file path
            (lambda (port)
              (display text port)))
          (log-info "wrote ~a" path))))

  ;; A family's stylesheet is captured as the font service wrote it -- the
  ;; @font-face blocks and the subset split are its own -- and then rewritten
  ;; so every file it points at is the copy beside it.
  (define (web-family-css family)
    (let* ((css (fetch-text (~
                             "https://fonts.googleapis.com/css2?family=~a&display=swap"
                             family)))
           (urls (urls-in css)))
      (fetch-all! (map (lambda (url)
                         (cons url
                               (~ "~a/~a" asset-font-dir
                                  (web-font-name url)))) urls))
      (fold (lambda (url sheet)
              (string-replace-substring sheet url
                                        (~ "../fonts/~a"
                                           (web-font-name url)))) css urls)))

  (mkdir-p asset-css-dir)
  (mkdir-p asset-font-dir)

  ;; -- The monospace family ------------------------------------------------
  (log-info "taking JuliaMono from ~a" juliamono-font-base)
  (fetch-all! (map (lambda (f)
                     (cons (~ "~a/~a" juliamono-font-base (car f))
                           (~ "~a/~a" asset-font-dir (cdr f)))) juliamono-fonts))

  ;; -- The two web families ------------------------------------------------
  (log-info "taking the web families from the font service")
  (let ((families (map web-family-css web-font-families)))
    ;; The sheet is assembled rather than formatted: a stylesheet is full of
    ;; `~' -- an attribute selector like `[class~="ph"]' is one -- and a
    ;; format string would read every one of them as a directive.
    (write-asset (~ "~a/fonts.css" asset-css-dir)
                 (string-append (format #f
                                 "/* The faces this instance serves itself.

   Written by `maak fetch-assets' -- edit that task, not this file.  The
   monospace face is taken from ~a, the two web families from the
   font service, and every file is kept beside this sheet in `pub/fonts/'. */

"
                                 juliamono-font-base) juliamono-font-face-css
                                "\n" (string-join families "\n") "\n")))

  ;; The mark a link preview shows is `pub/img/logo.png', drawn from the
  ;; project's own icon and checked in beside the pages: unlike the typefaces
  ;; and the icon face, it is this project's own artwork, so a build has
  ;; nothing to fetch for it.

  ;; -- The icon face and its stylesheet ------------------------------------
  (log-info "taking the icon set from ~a" phosphor-font-base)
  (fetch-all! (map (lambda (f)
                     (cons (~ "~a/~a" phosphor-font-base f)
                           (~ "~a/~a" asset-font-dir f))) phosphor-fonts))
  (let* ((css (fetch-text (~ "~a/style.css" phosphor-font-base)))
         (local (string-replace-substring css "./Phosphor."
                                          "../fonts/Phosphor."))
         (trimmed (fold (lambda (line sheet)
                          (string-replace-substring sheet line "")) local
                        phosphor-font-forms-left-out)))
    ;; A sheet that still pointed at a file this instance does not serve would
    ;; send a browser after it and land a 404, so the trimming is checked
    ;; rather than trusted.
    (when (string-contains trimmed "Phosphor.ttf")
      (task-error "fetch-assets: could not drop the TrueType source from the icon sheet"
                  #:hint "Check the src list the icon stylesheet declares; the form to drop has changed."))
    (when (string-contains trimmed "Phosphor.svg")
      (task-error "fetch-assets: could not drop the SVG source from the icon sheet"
                  #:hint "Check the src list the icon stylesheet declares; the form to drop has changed."))
    ;; A separator left dangling is a broken declaration, so the shape of what
    ;; is left is checked too, not only what went away.
    (when (string-contains trimmed ",;")
      (task-error "fetch-assets: the icon sheet's src list is malformed"
                  #:hint "A dangling separator means the forms to drop no longer match the sheet."))
    (write-asset (~ "~a/phosphor.css" asset-css-dir)
                 (string-append (format #f
                                 "/* The icon face this instance serves itself (Phosphor ~a).

   Written by `maak fetch-assets' -- edit that task, not this file.  The
   face and its stylesheet are taken from ~a and kept as written there,
   except that the TrueType and SVG sources are dropped from the face's own
   src list: they are what a browser falls back to when it cannot read woff2
   or woff, and of the two the SVG font alone is three megabytes. */

"
                                 phosphor-version phosphor-font-base) trimmed
                                "\n")))

  (log-info "theme assets refreshed"))

(define (import-production-database)
  "Import production env's database to local workspace via SSH/SCP"
  ;; The wildcard is the remote side's, which scp expands on the host it reads
  ;; from, so it is one argument here.
  (run (list "scp" "wolk-jjba:/etc/byggsteg/job-clone/lucidplan/trunk/lucidplan.db*" ".")))

(define (import-production-env)
  "Import production env's database to local workspace via SSH/SCP"
  (run (list "scp" "wolk-jjba:/etc/byggsteg/job-clone/lucidplan/trunk/env.scm" ".")))

(define (local-login)
  (run (list "http" "--form" "POST" "http://localhost:50025/api/v1/login"
             "email=jjbigorra@gmail.com" "password=***")))

;; ====== Agent skills ======

;; AGENTS.md is generated, never edited by hand.  The section has two halves:
;; the data below, which is this project's, and the task itself, which is not.
;; Another repository copies the whole section and replaces the data - the
;; header, the pinned skills (repository, commit, path, licence) and the
;; practices - and `maak agents' writes its own AGENTS.md.  Regeneration is
;; deterministic: the same pins and the same text produce the same file, byte
;; for byte, and it needs nothing but curl.  The skill URLs assume GitHub, so a
;; skill hosted elsewhere needs a URL of its own.

(define ponytail-commit
  "96608e078b2d5ea607c5c3b8b5a54d1c1fba6846")

(define tdd-commit
  "22f0b463e7a5e579904dd6211a520321035526f7")

;; Name, repository, commit, the path the repository keeps the skill at and the
;; licence.  A skill arrives whole: trimming it means scanning for headings, and
;; such a scan cannot tell a heading from a `##' line inside a code fence.
(define agent-skills
  (list (list "ponytail"
              "DietrichGebert/ponytail"
              ponytail-commit
              "skills/ponytail/SKILL.md"
              "MIT")
        (list "test-driven-development"
              "obra/superpowers"
              tdd-commit
              "skills/test-driven-development/SKILL.md"
              "MIT")))

(define agent-skills-dir
  "reports/agent-skills")

(define agents-header
  "# AGENTS.md

Generated by `maak agents` from the pinned skills and the practices in
`maak.scm`; edit that task, never this file.  The pins and the text are the whole
input, so regenerating gives the same document.  The repository's own rules win
over general advice, and the narrowest rule here wins over the broadest.
")

;; Practices this project keeps.  They are short on purpose: a rule a reader
;; checks in a second is a rule that gets followed.  The pinned skills are the
;; long form of the same habits.
(define agent-practices
  (list
   "## Documentation

- Every user-visible change reaches the documentation: the page that owns the
  feature, the manual page for a flag or an environment variable, and the
  release notes under the unreleased heading.
- Keep the table of contents in step with the headings.  A section with no entry
  is a section nobody finds.
- The guide is Org: one `*` heading per page, `**` for sections, `#+TITLE` and
  `#+EMAIL` at the top, a `CUSTOM_ID` on anything linked from elsewhere, and
  `file:` links between pages.
- Explain why and when, never what: the code already says what.  A docstring's
  first line works as a summary on its own.
- Spell an identifier the way the code spells it - the exact name, not a
  description of it.
- An example must run as written, copied from a real invocation.
- No promises about the future and no changelog in the guide; history lives in
  the release notes.
"
   "## Security

- No secrets in the tree.  Tokens, keys and passwords arrive through the
  environment, and no recipe, workflow or example embeds one.
- Validate at the edge: anything from a file, a report, a path or a subprocess
  is untrusted until it has been checked.
- Never build a shell string out of data.  Tasks pass argument lists, and Guile
  calls `(system \"program\" \"arg\")` or `open-pipe*`, never a command
  assembled with `string-append`.
- Do not `eval` or `read` input you did not write; parse with `(json)` or a
  reader built for the format.
- Escape what leaves the process: a name that came from input is escaped when
  it is written to XML, HTML or a data file.
- Fail closed.  A file that cannot be read is an error, not an empty result.
- Input never chooses the path of a written file; writes stay inside the
  directory reserved for them.
- A dependency is a security decision: it must be needed, MIT compatible and
  pinned.
- Report a vulnerability privately, not in a public issue.
"
   "## Performance

- Measure first.  A before and after belongs in the benchmark, and a speedup
  claimed without a number is not a speedup.
- Prefer not doing the work: cache it, skip it, batch it, or delete the call,
  before making the call faster.
- Then the algorithm, then the data structure (hash table, vector), then the
  micro-optimisation.  In that order, for that reason.
- Guile specifics: keep module resolution and long `assoc` chains out of loops,
  use `#:declarative?` modules and compiled `.go` files at startup, and reach
  for `statprof` instead of guessing where the time goes.
- A shortcut that buys speed costs clarity; it gets a measurement and a
  `shortcut:` comment saying what it costs and when to revisit it.
- Coverage instrumentation is slow by design: iterate without it, and measure
  before finishing.
"
   "## Architecture decisions

- A decision that is expensive to reverse gets a short record: the context, the
  decision, the consequences, and the alternatives that lost.  A small decision
  belongs in the commit body instead.
- Two paragraphs beat a design document; record the choice while it is still a
  choice, not after it has become a fact.
- An accepted record is not rewritten.  Supersede it with a new one and link the
  two directions.
- The record lives next to its subject: the documentation for anything a user
  would notice, the release notes for the release-level result.
- Changes to the public API, a file format, the pipeline or the licence get this
  treatment at a minimum in the commit body.
"
   "## Semantic versioning

- The project follows SemVer 2.0.0 for its public API: the exported functions,
  the CLI flags and environment variables, and the shape of its file formats.
- A breaking change bumps MAJOR, a new feature MINOR, a fix PATCH.  A new export
  is MINOR; removing or changing one is MAJOR.
- One version string, named everywhere it appears: the source, the build
  recipes, the manual page and the packaging.
- A release is a dated release-notes section, an annotated `vX.Y.Z` tag on the
  release commit, and a packaging checksum updated afterwards from the published
  archive.
"
   "## Conventional commits

- `type(scope): summary`, imperative, lower case, no full stop, about seventy
  characters.
- Types in use: `feat`, `fix`, `perf`, `refactor`, `test`, `docs`, `build`, `ci`,
  `chore`.  A `!` after the type or a `BREAKING CHANGE:` footer marks a MAJOR
  change, and says what breaks.
- The subject says what changed.  The body says why, and what was rejected.
- One logical change per commit: a refactor and a fix travel apart, so either
  can be reverted alone.
- Run the full validation task before committing, and never commit a red suite
  without saying so in the message.
- Reference the issue in the footer - `Closes #12` - not in the subject.
"
   "## Functional programming and immutability

- Pure functions in the core, effects at the edges.  Whatever touches the file
  system or the clock sits at the edge; the core does not.
- Prefer `let` and new values to `set!`.  Build results with `map`, `filter`,
  `fold` and named `let`, not with index loops that push into a list.
- A record is a value: construct a new one instead of mutating a shared one, and
  pass configuration as arguments or parameters rather than as globals.
- Handle an exception at the boundary: catch it there, turn it into a result
  record, and let the caller decide what it means.
- A function that both computes and prints is two functions.
- Temporary effects - a changed directory, a bound environment variable - go
  through `dynamic-wind`.
- Prefer the expression style: `if` and `cond` that return a value, not a branch
  that assigns one.
"
   "## Do not reinvent the wheel

- Guile's standard library first: `(ice-9 ...)` for the runtime, `(srfi srfi-1)`
  for lists, `(srfi srfi-9)` for records, `(srfi srfi-13)` for strings, `(json)`
  for JSON.  The project already depends on all of them.
- Then this codebase: read the existing modules before writing a helper, and use
  the one that is nearly right instead of adding a second one.
- A new dependency needs a reason the standard library cannot meet, a licence
  the project can carry, and a paragraph in the commit body.
- Prefer deleting a special case to writing code that handles it.
- The best diff removes lines and keeps the behaviour; the second best is a
  small diff that is obvious a year later.
"))

(define (slurp path)
  "Return the whole of @var{path} as a string."
  (call-with-input-file path
    (lambda (port)
      (let loop ((lines '())
                 (line (read-line port)))
        (if (eof-object? line)
            (string-concatenate-reverse lines)
            (loop (cons (string-append line "\n") lines)
                  (read-line port)))))))

(define (fetch-skill name repository commit path)
  "Download one skill pinned at @var{commit}, into the reports tree.

  Returns the skill's text."
  (let ((target (~ "~a/~a.md" agent-skills-dir name))
        (url (~ "https://raw.githubusercontent.com/~a/~a/~a"
                repository commit path)))
    (run (list "curl" "--fail" "--silent" "--show-error" "--location"
               "--output" target url)
         #:verbose? #t)
    (slurp target)))

(define (agents)
  "Regenerate AGENTS.md from the pinned skills and the practices."
  (run (list "mkdir" "-p" agent-skills-dir))
  ;; Every download happens before the file is opened, so a fetch that fails
  ;; leaves the previous AGENTS.md in place rather than a half-written one.
  (let ((skills (map (lambda (skill)
                       (append skill
                               (list (fetch-skill (list-ref skill 0)
                                                  (list-ref skill 1)
                                                  (list-ref skill 2)
                                                  (list-ref skill 3)))))
                     agent-skills)))
    (call-with-output-file "AGENTS.md"
      (lambda (port)
        (display agents-header port)
        (for-each (lambda (skill)
                    (format port
                            "~%## ~a~%~%`~a` at `~a`, `~a`, ~a licensed.~%~%"
                            (list-ref skill 0)
                            (list-ref skill 1)
                            (list-ref skill 2)
                            (list-ref skill 3)
                            (list-ref skill 4))
                    (display (list-ref skill 5) port))
                  skills)
        (for-each (lambda (practice)
                    (newline port)
                    (display practice port))
                  agent-practices)))))

;; ====== The container image ======
;;
;; lucidplan as a self-contained Podman (or Docker) image: the Containerfile at
;; the root builds the checkout, GNU Artanis and every Guile library the project
;; pins, at the releases `channels.scm' names, on Alpine Linux.  Nothing in it
;; comes from a Guix store, so neither the build nor the deployment needs Guix.
;;
;; What a deployment owns is not in the image: `env.scm' and `lucidplan.db' live
;; in a state directory mounted at `/etc/lucidplan` (see `compose.yaml') which
;; the image links into `/app`.  The attachments and pictures an instance serves
;; are rows of that database, so those two files are the whole of it.

;; Where `maak container-push' publishes.  GitHub Packages takes
;; `ghcr.io/<owner>/<project>', and `.github/workflows/container.yml' publishes
;; a release there; the container engine has to be logged in to push.
(define container-registry
  "ghcr.io/jjba23/lucidplan")

;; The image as a local build names it: what `compose.yaml' runs, and no
;; registry has to answer for it.
(define container-local-image
  "localhost/lucidplan")

;; Where a deployment's own files are mounted in the container.
(define container-state-directory
  "/etc/lucidplan")

(define (container-build)
  "Build lucidplan's container image from the Containerfile in this checkout.

The image is tagged `localhost/lucidplan:<version>' and
`localhost/lucidplan:latest', where the version is the release this checkout
would be released as (`maak version').  It carries the checkout, GNU Artanis
and every Guile library the project pins; a container engine (Podman or
Docker) builds it, and nothing else has to be installed."
  (let ((version (release-version)))
    (log-info "Building ~a:~a." container-local-image version)
    (ct:container-build "."
                        #:file "Containerfile"
                        #:tag (~ "~a:~a" container-local-image version)
                        #:build-args (list (~ "VERSION=~a" version))
                        #:verbose? #t)
    (ct:container-tag (~ "~a:~a" container-local-image version)
                      (~ "~a:latest" container-local-image))))

(define* (container-run #:optional (state-directory
                                    (or (getenv "LUCIDPLAN_STATE")
                                        "/srv/lucidplan")))
  "Run lucidplan's container image in the foreground, on this machine's port.

STATE-DIRECTORY, `LUCIDPLAN_STATE' or `/srv/lucidplan' by default, is mounted
at `/etc/lucidplan' and holds `env.scm' and `lucidplan.db'.  The container
shares the host's network, so the server listens on the host's loopback where
conf/production.conf puts it (127.0.0.1:50025)."
  (ct:container-run (~ "~a:latest" container-local-image)
                    #:name "lucidplan"
                    #:network "host"
                    #:volume (list (~ "~a:~a" state-directory
                                     container-state-directory))
                    #:verbose? #t))

(define* (container-push #:key (registry container-registry))
  "Publish the built image to REGISTRY, as the version and `latest'.

REGISTRY defaults to `ghcr.io/jjba23/lucidplan' (GitHub Packages).  The
container engine has to be logged in there already, as the account the
namespace belongs to (`podman login ghcr.io')."
  (let ((version (release-version)))
    (for-each (lambda (tag)
                (let ((target (~ "~a:~a" registry tag)))
                  (ct:container-tag (~ "~a:~a" container-local-image version)
                                    target)
                  (ct:container-push target)))
              (list version "latest"))))

;; ====== Releases ======
;;
;; One ritual, the same in every repository that keeps this block:
;;
;;   maak version        the version this checkout would be released as
;;   maak version-check  do the files that name the version name the same one?
;;   maak sync-version   write the version source's version into its copies
;;   maak release [X.Y.Z] [NOTES]
;;                       the whole ritual: the copies, the notes, the gate, the
;;                       commit, the tag, the push, and the release on the forge
;;
;; The version is written by hand once, in the version source.  Every other
;; place that cannot read it carries a copy, found by a regular expression
;; rather than by a line number, and only the captured span is ever rewritten,
;; so each file keeps its own wording, quoting and alignment.  A pattern that
;; stops matching is reported instead of silently checking nothing.
;;
;; The tasks are `version', `version-check', `sync-version' and `release'; the
;; procedures they are made of are hidden from the listings.

;; ---- What this repository calls things ------------------------------------

(define package-name "lucidplan")

;; The file the version is written by hand in, and the pattern that finds it
;; there -- the first group is the version.  #f when the repository keeps no
;; version of its own; then the newest tag is the version and `maak release
;; X.Y.Z' is how it moves.
(define version-source #f)
(define version-source-pattern
  "")

;; Every other file that carries the version, and the pattern that finds it
;; there.  The first group of each pattern is the version.
(define version-copies
  '())

;; The file the release notes are kept in, the level its release headings are
;; written at, and the heading its notes sit under.  #f when the repository
;; keeps no notes of its own.
(define changelog-file "CHANGELOG.org")
(define changelog-level "*")

;; The Debian changelog and the distribution recipe whose %changelog is a list
;; of releases.  #f where the repository has neither.
(define debian-changelog-file #f)
(define spec-file #f)

;; What has to pass before the release commit is made, as tasks of this file.
(define release-gate '("test"))

;; #t when the tag workflow publishes the release itself, with the artefacts
;; that repository ships; #f when `maak release' opens it on the forge.
(define release-by-workflow? #f)

;; Files whose *name* carries the version -- a badge that shows it, a formula
;; that is matched by it -- are listed here as the directory they live in and
;; the prefix their name carries, and `sync-version' renames them: rewriting the
;; references without renaming the file would leave a link to nothing.
(define version-paths '())

;; A file that records the version and has to be regenerated rather than
;; written -- a lock file naming the package's own version -- is refreshed by
;; this command once the copies are written.  `()' where there is none.
(define version-refresh '())

;; The library's own helpers, bound under names of this block's making: a
;; repository is free to name a task `run' or `git', and such a task would
;; otherwise be what this ritual called.
(define release-run (@ (maak maak) run))
(define release-capture (@ (maak maak) capture))
(define release-read (@ (maak maak) read-file))
(define release-write (@ (maak maak) write-file))
(define release-move (@ (maak maak) mv))
(define release-git (@ (maak maak) git))
(define release-git-output (@ (maak maak) git-output))
(define release-git-tags (@ (maak maak) git-tags))
(define release-git-tag (@ (maak maak) git-tag))
(define release-git-describe-tag (@ (maak maak) git-describe-tag))
(define release-git-dirty? (@ (maak maak) git-dirty?))

;; ---- Reading and writing the version --------------------------------------

(define (release-text file)
  "Return the whole of FILE, or #f when the checkout does not keep it."
  (and file (file-exists? file) (release-read file)))

(define (release-match pattern text)
  "Return the version PATTERN finds in TEXT, or #f."
  (let ((found (and text (string-match pattern text))))
    (and found (match:substring found 1))))

(define (release-rewrite pattern text version)
  "Return TEXT with the span PATTERN captures replaced by VERSION."
  (regexp-substitute/global
   #f pattern text 'pre
   (lambda (match)
     (regexp-substitute/global #f "[0-9]+\\.[0-9]+\\.[0-9]+"
                               (match:substring match 0)
                               'pre version 'post))
   'post))

(define (release-version)
  "Return the version this checkout would be released as.

The version source answers, and a repository that keeps none is released as
the newest tag says."
  (or (release-match version-source-pattern (release-text version-source))
      (let ((tag (release-git-describe-tag)))
        (if (and tag (not (string=? tag "")))
            (let ((bare (if (string-prefix? "v" tag)
                            (substring tag 1)
                            tag)))
              (if (release-match "([0-9]+\\.[0-9]+\\.[0-9]+)" bare)
                  (release-match "([0-9]+\\.[0-9]+\\.[0-9]+)" bare)
                  (task-error "release: the newest tag (~a) names no version"
                              #:args (list tag)
                              #:hint "Name the version source, or tag a version.")))
            (task-error "release: this checkout names no version"
                        #:hint "Write one in the version source, or tag one.")))))

(define (release-disagreements version)
  "Return the copies that do not say VERSION, as (FILE . WHAT IT SAYS)."
  (let loop ((sites version-copies) (found '()))
    (if (null? sites)
        (reverse found)
        (let* ((site (car sites))
               (file (car site))
               (text (release-text file))
               (said (release-match (cdr site) text)))
          (cond ((not text)
                 (loop (cdr sites)
                       (cons (cons file "is not in the working tree") found)))
                ((not said)
                 (loop (cdr sites)
                       (cons (cons file "has no version this task can find")
                             found)))
                ((string=? said version) (loop (cdr sites) found))
                (else (loop (cdr sites) (cons (cons file said) found))))))))

(define (release-rename-in dir prefix names version)
  "Rename the NAMES under DIR that carry PREFIX and another version."
  (let loop ((names names) (renamed '()))
    (if (null? names)
        renamed
        (let* ((name (car names))
               (wanted (~ "^~a([0-9]+\\.[0-9]+\\.[0-9]+)" (regexp-quote prefix)))
               (found (string-match wanted name)))
          (if (and found (not (string=? (match:substring found 1) version)))
              (let* ((start (match:start found 1))
                     (end (match:end found 1))
                     (target (~ "~a~a~a"
                                (substring name 0 start)
                                version
                                (substring name end))))
                (release-move (~ "~a/~a" dir name) (~ "~a/~a" dir target))
                (loop (cdr names)
                      (cons (cons (~ "~a/~a" dir name) (~ "~a/~a" dir target))
                            renamed)))
              (loop (cdr names) renamed))))))

(define (release-rename! version)
  "Rename every file whose name carries another version, and return the pairs.

A missing directory is not an error: a project that keeps no badge keeps no
directory either, and a checkout is allowed to be a source tarball."
  (let loop ((places version-paths) (renamed '()))
    (if (null? places)
        (reverse renamed)
        (let* ((place (car places))
               (dir (car place))
               (prefix (cdr place))
               (names (if (file-exists? dir)
                          (string-split
                           (string-trim-both (release-capture (~ "ls -1 ~a" dir)))
                           #\newline)
                          '())))
          (loop (cdr places)
                (append (reverse (release-rename-in dir prefix names version))
                        renamed))))))

(define (release-stale-names version)
  "Return the files whose name carries a version other than VERSION."
  (let loop ((places version-paths) (stale '()))
    (if (null? places)
        (reverse stale)
        (let* ((place (car places))
               (dir (car place))
               (prefix (cdr place))
               (names (if (file-exists? dir)
                          (string-split
                           (string-trim-both (release-capture (~ "ls -1 ~a" dir)))
                           #\newline)
                          '())))
          (loop (cdr places)
                (append (reverse
                         (release-stale-in dir prefix names version))
                        stale))))))

(define (release-stale-in dir prefix names version)
  "Return the NAMES under DIR whose PREFIX is followed by another version."
  (let loop ((names names) (stale '()))
    (if (null? names)
        stale
        (let* ((name (car names))
               (wanted (~ "^~a([0-9]+\\.[0-9]+\\.[0-9]+)" (regexp-quote prefix)))
               (found (string-match wanted name)))
          (if (and found
                   (not (string=? (match:substring found 1) version)))
              (loop (cdr names) (cons (~ "~a/~a" dir name) stale))
              (loop (cdr names) stale))))))

(define (release-sync! version)
  "Write VERSION into every copy, and return the files that changed."
  (let loop ((sites version-copies) (changed '()))
    (if (null? sites)
        (reverse changed)
        (let* ((site (car sites))
               (file (car site))
               (text (release-text file)))
          (if (not text)
              (loop (cdr sites) changed)
              (let ((rewritten (release-rewrite (cdr site) text version)))
                (if (string=? text rewritten)
                    (loop (cdr sites) changed)
                    (begin
                      (release-write file rewritten)
                      (loop (cdr sites) (cons file changed))))))))))

;; ---- The words a release carries ------------------------------------------

(define (release-refresh!)
  "Regenerate the files that record the version rather than carry a copy."
  (unless (null? version-refresh)
    (release-run version-refresh #:verbose? #t)))

(define (release-indent text)
  "Return TEXT as the body of an Org bullet, its later lines indented."
  (let ((lines (string-split (string-trim-both text) #\newline)))
    (string-join
     (cons (car lines) (map (lambda (line) (~ "  ~a" line)) (cdr lines)))
     "\n")))

(define (release-day) (string-trim-both (release-capture "date +%Y-%m-%d")))

(define (release-stamp) (string-trim-both (release-capture "date -R")))

(define (release-maintainer)
  "Return the name and address a changelog entry is signed with."
  (~ "~a <~a>"
     (string-trim-both (release-git-output (list "config" "user.name")))
     (string-trim-both (release-git-output (list "config" "user.email")))))

(define (release-changelog-heading text)
  "Return the match of the first release heading in TEXT, or #f.

A release heading is `** v1.2.3' -- the level this file says its releases are
written at, and a version that may carry the `v' the file gives it.  It is
found by walking the matches rather than by anchoring with `^', which this
regexp engine reads as the start of the whole string rather than of a line."
  (let ((pattern (~ "~a(v?)([0-9]+\\.[0-9]+\\.[0-9]+)"
                    (regexp-quote (string-append changelog-level " ")))))
    (let loop ((offset 0))
      (let ((found (string-match pattern text offset)))
        (cond ((not found) #f)
              ((or (= (match:start found) 0)
                   (char=? (string-ref text (1- (match:start found))) #\newline))
               found)
              (else (loop (+ 1 (match:start found)))))))))

(define (release-changelog! version notes)
  "Write the entry for VERSION into the changelog, where the releases begin.

Returns the file when it changed, and #f when the repository keeps no notes or
the entry was already there."
  (let ((text (release-text changelog-file)))
    (if (not text)
        #f
        (let* ((heading (release-changelog-heading text))
               (prefix (if heading (match:substring heading 1) ""))
               (wanted (~ "~a ~a~a" changelog-level prefix version))
               (entry (~ "~a ~a~a (~a)\n\n~a* Changed\n\n- ~a\n\n"
                         changelog-level prefix version (release-day)
                         changelog-level (release-indent notes))))
          (if (string-contains text wanted)
              #f
              (if heading
                  (begin
                    (release-write changelog-file
                                   (~ "~a~a~a"
                                      (substring text 0 (match:start heading))
                                      entry
                                      (substring text (match:start heading))))
                    changelog-file)
                  (task-error "release: ~a has no release heading this task can find"
                              #:args (list changelog-file)
                              #:hint "Write one as (** v0.0.1 (2026-01-01)).")))))))

(define (release-debian! version notes)
  "Write the Debian changelog entry for VERSION, signed and dated today."
  (let ((text (release-text debian-changelog-file)))
    (and text
         (let* ((package (or (release-match "^(\\S+) \\(" text) package-name))
                (entry (~ "~a (~a-1) unstable; urgency=medium\n\n  * ~a\n\n -- ~a  ~a\n\n"
                          package version (release-indent notes)
                          (release-maintainer) (release-stamp))))
           (release-write debian-changelog-file (~ "~a~a" entry text))
           debian-changelog-file))))

(define (release-spec! version notes)
  "Write the %changelog entry for VERSION into the distribution recipe."
  (let ((text (release-text spec-file))
        ;; The recipe's dates are read in the C locale whatever the machine
        ;; says, so `rpm -q --changelog' reads the same everywhere.
        (stamp (string-trim-both (release-capture "LC_ALL=C date +'%a %b %d %Y'"))))
    (and text (string-contains text "%changelog")
         (let* ((at (+ (string-contains text "%changelog")
                       (string-length "%changelog")))
                (entry (~ "\n* ~a ~a - ~a\n- ~a"
                          stamp (release-maintainer) version
                          (release-indent notes))))
           (release-write spec-file (~ "~a~a~a"
                                    (substring text 0 at)
                                    entry
                                    (substring text at)))
           spec-file))))

(define (release-notes-text version notes)
  "Return the release notes for VERSION, read from a file when NOTES names one."
  (let ((notes (and notes (string-trim-both notes))))
    (cond ((not notes) "A version bump; nothing else changed.")
          ((file-exists? notes) (string-trim-both (read-file notes)))
          (else notes))))

(define (release-body version notes)
  "Return the body the release is published with.

A repository that keeps no notes file has none to point at, so the sentence
says what that checkout does instead of describing one it does not have."
  (~ "## Changed\n\n- ~a\n\n## Notes\n\n~a ~a: ~a\n"
     (release-indent notes) package-name version
     (if changelog-file
         "the notes are the changelog's, and the tag is on the commit that wrote them."
         "no tracked file carries the version, so the tag is the version and this release is its record.")))

;; ---- The gate, the commit, the tag, the push, the release -----------------

(define (release-gate!)
  "Run every task the release has to pass, in the order they are named."
  (for-each (lambda (task) (release-run (list "maak" task) #:verbose? #t))
            release-gate))

(define (release-commit! version notes)
  "Commit the release VERSION, and return what was committed.

A repository whose version lives in the tag has nothing to write into the tree,
and the release commit is still the record the tag points at, so it is allowed
to be empty."
  (let ((message (~ "chore: Release v~a\n\nWrite ~a into the files that carry the version, and the notes\nthat say what the release is.\n\n~a"
                    version version notes)))
    (release-git (list "commit" "--allow-empty" "--all" "-m" message) #:verbose? #t)
    message))

(define (release-tag! version)
  "Tag the release commit, and return the tag."
  (let ((tag (~ "v~a" version)))
    (if (member tag (release-git-tags))
        (task-error "release: ~a is already a tag; bump the version first"
                    #:args (list tag)
                    #:hint "Write the next version into the version source.")
        (begin
          (release-git-tag tag #:message (~ "~a ~a" package-name version))
          tag))))

(define (release-publish! version notes)
  "Push the release, and open it on the forge unless the tag workflow does."
  (let* ((tag (~ "v~a" version))
         (branch (string-trim-both
                  (release-git-output (list "rev-parse" "--abbrev-ref" "HEAD")))))
    (release-git (list "push" "origin" branch) #:verbose? #t)
    (release-git (list "push" "origin" tag) #:verbose? #t)
    (if release-by-workflow?
        (log-info "Tagged ~a; the tag workflow publishes the release." tag)
        (begin
          (release-run (list "gh" "release" "create" tag
                     "--title" (~ "~a ~a" package-name version)
                     "--notes" (release-body version notes))
               #:verbose? #t)
          (log-info "Released ~a ~a." package-name version)))))

;; ---- The tasks ------------------------------------------------------------

(define (version)
  "Print the version this checkout would be released as."
  (log-info "~a ~a" package-name (release-version)))

(define (version-check)
  "Check that every file that names the version names the same one.

This is the reading half of `sync-version', and what a pipeline runs: a copy
that drifted is a release that would ship two answers to what it is."
  (let* ((version (release-version))
         (wrong (append (release-disagreements version)
                        (map (lambda (file)
                               (cons file "is named for another version"))
                             (release-stale-names version)))))
    (if (null? wrong)
        (log-info "Every file that names the version says ~a~a."
                  version
                  (if (null? version-copies)
                      ""
                      (~ " (~a file~a)"
                         (length version-copies)
                         (if (= 1 (length version-copies)) "" "s"))))
        (begin
          (for-each (lambda (each)
                      (log-error "~a says ~a" (car each) (cdr each)))
                    wrong)
          (task-error "version-check: ~a file(s) disagree with ~a"
                      #:args (list (length wrong) version)
                      #:hint "Run `maak sync-version' to write the copies.")))))

(define (sync-version)
  "Write the version source's version into every file that carries a copy."
  (let* ((version (release-version))
         (changed (release-sync! version))
         (renamed (begin (release-refresh!) (release-rename! version))))
    (when (null? changed)
      (log-info "Every copy already says ~a." version))
    (for-each (lambda (file) (log-info "Wrote ~a into ~a." version file))
              changed)
    (for-each (lambda (pair)
                (log-info "Renamed ~a to ~a." (car pair) (cdr pair)))
              renamed)))

(define* (release #:optional version notes)
  "Cut a release: the copies, the notes, the gate, the commit, the tag, the push.

With VERSION, the version moves to it first -- written into the version source
-- and without one the version already written is released.  NOTES is what the
release says about itself: a sentence, or the name of a file that holds it.
They go into the changelog, the Debian changelog, the distribution recipe, and
the release on the forge.

The worktree has to be clean before this runs, so that the release commit is
the release and not everything a reader had in progress.  A version whose tag
already exists is refused rather than retagged, and a release whose gate fails
is not committed at all."
  (when (release-git-dirty?)
    (task-error "release: the worktree is not clean"
                #:hint "Commit or stash what is in progress, then run it again."))
  (let* ((version (if version
                      (begin
                        (unless (release-match "^([0-9]+\\.[0-9]+\\.[0-9]+)$" version)
                          (task-error "release: ~a does not look like a version"
                                      #:args (list version)
                                      #:hint "Name one as X.Y.Z."))
                        (when version-source
                          (let ((text (release-text version-source)))
                            (unless text
                              (task-error "release: no ~a in the working tree"
                                          #:args (list version-source)))
                            (release-write version-source
                                        (release-rewrite version-source-pattern
                                                         text version))))
                        version)
                      (release-version)))
         (tag (~ "v~a" version))
         (notes (release-notes-text version notes)))
    (when (member tag (release-git-tags))
      (task-error "release: ~a is already a tag; bump the version first"
                  #:args (list tag)
                  #:hint "Run `maak release X.Y.Z' with the next version."))
    (log-info "Releasing ~a ~a." package-name version)
    (release-sync! version)
    (release-refresh!)
    (release-rename! version)
    (release-changelog! version notes)
    (release-debian! version notes)
    (release-spec! version notes)
    (let ((wrong (release-disagreements version)))
      (unless (null? wrong)
        (for-each (lambda (each) (log-error "~a says ~a" (car each) (cdr each)))
                  wrong)
        (task-error "release: the copies do not agree on ~a" #:args (list version))))
    (release-gate!)
    (release-commit! version notes)
    (release-tag! version)
    (release-publish! version notes)))

;; The procedures above are what the tasks are made of, not tasks of their own:
;; the module's export list names the four tasks a project runs, and maak reads
;; the task list from it.
