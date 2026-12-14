;; lucidplan - free and open project management for everyone
;;
;; SPDX-License-Identifier: MIT
;; Copyright © Josep Bigorra <jjbigorra@gmail.com>

;;; The stylesheet the pages read, and how it is kept to the classes they use.
;;;
;;; Olive CSS generates every utility a page could ask for and cannot know which
;;; ones this site does, so the release stylesheet is almost four megabytes of
;;; rules and a page reads a few hundred of them.  The pruner keeps the rules
;;; whose classes appear in the sources, and what it writes is what the pages
;;; link -- kilobytes rather than megabytes.
;;;
;;; The views hand their classes to `mk-class' as quoted symbol lists, so the
;;; scan reads sources rather than rendered pages: the `scheme' mode follows
;;; every `(mk-class '(...))' argument, and the SXML attributes beside it.  Most
;;; of a page's classes are not handed to `mk-class' at all, though -- they are
;;; handed to a component as a keyword argument (`#:size '(text-3xl)') and built
;;; into one inside the framework -- so the quoting itself is read too (see
;;; `quoted-classes'), and the scripts that add a class to a card while it is
;;; dragged are read beside them.
;;;
;;; It reads `app', `lib' and `pub/js' rather than the whole checkout: the built
;;; manual, the vendored node modules and a saved page under a dot directory all
;;; name classes no page asks for.
;;;
;;; One place knows the file fetched, the file written and the scan between
;;; them, so the build script and its test cannot drift.

(define-module (lucidplan olive-css)
  #:declarative? #t
  #:use-module (ice-9 ftw)
  #:use-module (ice-9 regex)
  #:use-module (ice-9 textual-ports)
  #:use-module (srfi srfi-1)
  #:use-module (srfi srfi-13)
  #:use-module (olive-css tree-shaking)
  #:export (shipped-stylesheet
            stylesheet
            stylesheet-file
            scan-directories
            framework-directory
            scanned-classes
            quoted-classes
            defines-class?
            undefined-classes
            unsupported-steps
            prune-stylesheet!))

;;; Where `maak olive-css' put the stylesheet the Olive CSS release ships for
;;; this project.  It is a temporary file: what the site serves is the pruned
;;; one, and it is checked in.
(define shipped-stylesheet
  "/tmp/lucidplan.olive.full.css")

;;; The name the pages link, and the file that name is served from.
(define stylesheet
  "css/lucidplan.olive.min.css")

(define stylesheet-file
  "pub/css/lucidplan.olive.min.css")

;;; The directories a page is rendered from, and the language each is written
;;; in: the views and the library are Scheme, and the scripts add a class to a
;;; card while it is dragged.  The pruner takes one directory per call, so each
;;; is read on its own and the answer is their union.
;;;
;;; The framework's own sources are read beside the tree, because a component
;;; names most of what it wears in its defaults and those defaults are the half
;;; of a page this repository never quotes: a `select' says which plate it
;;; wears, a card body says its own padding, a `stat-card' says the ink its
;;; label is set in.  A class the scan never sees is a rule the prune drops, so
;;; the component renders with whatever the other theme would have said --
;;; what that looked like was a pale grey pill on a near-black page and a card
;;; body flush against its own edges.  Guile's load path is what names the
;;; release being built against, so there is no second version to keep in step.
(define (framework-directory)
  "The directory the framework's sources are installed in, or #f without one.

The load path may name a merged profile, where every module is a symlink into
the store, and a walk that follows no symlinks would find the directory and
then read none of it -- so the answer is the file's real path, one level up."
  (let ((found (search-path %load-path "hygguile/hygguile.scm")))
    (and found (dirname (canonicalize-path found)))))

(define (scan-directories)
  "The directories to scan, and the language each is written in.

The framework's is absent rather than guessed at when it cannot be found: a
build that cannot see it still writes a stylesheet, and the pages it serves
are then missing the classes its components name."
  (let ((framework (framework-directory)))
    `((scheme "app" "lib" ,@(if framework (list framework) '()))
      (js "pub/js"))))

;;; A class list is quoted data -- `'(text-3xl md:text-5xl)' handed to a
;;; component, `'(bg-stone-100/75)' bound to a name and appended into one,
;;; `'align-bottom' as a lone name -- so the quoting is what this reads.  A quote
;;; may stand away from the list it quotes, because `guix style' wraps a long
;;; `(append '` onto the next line.
(define quoted-list-regexp
  (make-regexp "'[[:space:]]*\\(([^()]*)\\)"))

(define quoted-name-regexp
  (make-regexp "'([-[:alnum:]_@:./%]+)"))

(define (quoted-classes text)
  "The classes TEXT quotes, in a list or as a lone name.

The words are escaped the way CSS spells them, and a word no stylesheet selects
on is harmless: the prune keeps the rules a class reaches, and a quoted word
that is not a class reaches none.  A script quotes a class the same way, so the
same reader serves both languages."
  (append (append-map (lambda (found)
                        (class-names-in-text (match:substring found 1)))
                      (list-matches quoted-list-regexp text))
          (append-map (lambda (found)
                        (class-names-in-text (match:substring found 1)))
                      (list-matches quoted-name-regexp text))))

(define (scanned-classes)
  "The classes this project's sources name, escaped the way CSS spells them."
  (delete-duplicates
   (append-map
    (lambda (root)
      (parameterize ((scan-mode (car root))
                     (scan-extractors (list quoted-classes)))
        (append-map scan-used-classes (cdr root))))
    (scan-directories))))

;; What can stand in front of the dot that opens a class selector: the start of
;; the sheet, a block or selector boundary, or the space of a descendant.
(define selector-openers
  '(#\{ #\} #\, #\( #\) #\space #\newline #\tab #\> #\~ #\+))

(define (defines-class? sheet class)
  "True when SHEET selects on CLASS, in a rule or in a state of one.

A stylesheet writes the name after a dot and then either opens the block of
rules it selects or carries a state or a combinator before doing so, so the
name is looked for at one of those boundaries: `.p-2' followed by a comma opens
another selector, while `.p-24' is a longer name that merely starts the same
way.  The dot has to open a selector as well: a dot inside a declaration's value
-- `scale:1.1 1' -- follows a colon or a digit, and a name looked for there is a
name the sheet never selects."
  (let loop
    ((from 0))
    (let ((at (string-contains sheet (string-append "." class) from)))
      (cond
        ((not at)
         #f)
        ((and (or (= at 0)
                  (memv (string-ref sheet (- at 1)) selector-openers))
              (let ((after (+ at 1 (string-length class))))
                (or (>= after (string-length sheet))
                    (memv (string-ref sheet after)
                          '(#\{ #\: #\, #\space #\newline #\tab #\> #\~)))))
         #t)
        (else (loop (+ at 1)))))))

(define (sheet-text)
  "Every stylesheet this instance serves, read from the tree it serves them from.

The pages link the pruned Olive sheet and the companion sheets beside it, and a
class either of them defines is answered; reading the whole directory keeps that
list from having to be written out twice."
  (apply string-append
         (map (lambda (name)
                (call-with-input-file (string-append "pub/css/" name)
                  get-string-all))
              (scandir "pub/css" (lambda (name)
                                   (string-suffix? ".css" name))))))

(define (undefined-classes)
  "The names the views ask for that no stylesheet in `pub/css/' defines."
  (let ((sheet (sheet-text)))
    (remove (lambda (class)
              (defines-class? sheet class))
            (scanned-classes))))

(define (without-opacity-step class)
  "CLASS without the `/<step>' it carries, or CLASS itself when it has none.

The names arrive escaped - `bg-x-500\\/15' - so the backslash the escape added
goes with the step."
  (let ((slash (string-rindex class #\/)))
    (cond
      ((not slash)
       class)
      ((and (> slash 0)
            (char=? (string-ref class (- slash 1)) #\\))
       (substring class 0 (- slash 1)))
      (else (substring class 0 slash)))))

(define (release-sheet-text)
  "The stylesheet the Olive CSS release ships, as `maak olive-css' fetched it."
  (call-with-input-file shipped-stylesheet
    get-string-all))

(define (unsupported-steps)
  "The names that ask for an opacity step the release does not generate.

They are the ones worth failing on: the class without its step is in the release
stylesheet (`bg-x-500' is), so the view meant a tint of a colour the framework
knows by a step it does not have -- one of 1, 5, 10, 25, 50, 75, 90 and 95.  The
pruned sheet cannot answer this: a step nobody asked for is a rule the prune
dropped."
  (let ((sheet (release-sheet-text)))
    (filter (lambda (class)
              (and (string-index class #\/)
                   (defines-class? sheet (without-opacity-step class))
                   (not (defines-class? sheet class))))
            (scanned-classes))))

(define (prune-stylesheet!)
  "Write the stylesheet the pages read, pruned to the classes they use.

Returns what `tree-shake' reports: the files it read and wrote and the number of
classes it kept.  The stylesheet it reads is `shipped-stylesheet', so a build
fetches the release first.

The scan has already run, so the prune is a `manifest' one: the classes arrive
as the names a rule carries, and `preserved-classes' takes them the way the
markup writes them -- `bg-x-500/50', not `bg-x-500\\/50' -- so they are
unescaped on the way in and escaped again by the pruner."
  (parameterize ((artifact-path "pub")
                 (scan-mode 'manifest)
                 (preserved-classes (map unescape-class-name
                                         (scanned-classes)))
                 (base-stylesheet-path shipped-stylesheet)
                 (output-css-target stylesheet-file))
    (tree-shake)))
