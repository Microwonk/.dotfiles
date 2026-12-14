(require "helix/editor.scm")
(require "helix/misc.scm")
(require (prefix-in helix. "helix/commands.scm"))
(require (prefix-in helix.static. "helix/static.scm"))
(require-builtin helix/core/text as text.)

(provide merge-next
         merge-prev
         merge-ours
         merge-theirs
         merge-base
         merge-both
         merge-none
         merge-done
         merge-abort)

;; Git mergetool integration. Configure git with
;;
;;   [mergetool "hx"]
;;       cmd = HX_MERGE_LOCAL=\"$LOCAL\" HX_MERGE_BASE=\"$BASE\" \
;;             HX_MERGE_REMOTE=\"$REMOTE\" HX_MERGE_MERGED=\"$MERGED\" hx \"$MERGED\"
;;       trustExitCode = true
;;
;; When those variables are set on startup, the views are laid out like vimdiff:
;; LOCAL | BASE | REMOTE on top, MERGED below. The conflict commands work on any buffer.

(define (getenv name)
  (with-handler (lambda (_) #false) (env-var name)))

;; doc id of the MERGED buffer, set once the mergetool layout is up
(define *merged-doc-id* #false)

(define (focused-doc-id)
  (editor->doc-id (editor-focus)))

(define (setup-layout local base remote merged)
  (helix.open local)
  (helix.hsplit merged)
  (set! *merged-doc-id* (focused-doc-id))
  (helix.static.jump_view_up)
  (helix.vsplit base)
  (helix.vsplit remote)
  (helix.static.jump_view_down)
  (merge-next-from -1 #false))

;; Conflict parsing

;; line without its line ending
(define (line-string rope idx)
  (trim-end-matches (trim-end-matches (text.rope->string (text.rope->line rope idx)) "\n") "\r"))

;; a marker is 7 marker characters followed by end of line or a space and a label
(define (marker? line marker)
  (or (equal? line marker) (starts-with? line (string-append marker " "))))

;; Conflicts as vectors of line indices: (start base-or-#false mid end), in document order. A diff3
;; or zdiff3 style conflict has a base section, a merge style one does not.
(define (parse-conflicts rope)
  (define n (text.rope-len-lines rope))
  (let loop ([i 0] [start #false] [base #false] [mid #false] [acc '()])
    (if (>= i n)
        (reverse acc)
        (let ([line (line-string rope i)])
          (cond
            [(marker? line "<<<<<<<") (loop (+ i 1) i #false #false acc)]
            [(and start (not mid) (marker? line "|||||||")) (loop (+ i 1) start i #false acc)]
            [(and start (not mid) (equal? line "=======")) (loop (+ i 1) start base i acc)]
            [(and start mid (marker? line ">>>>>>>"))
             (loop (+ i 1) #false #false #false (cons (vector start base mid i) acc))]
            [else (loop (+ i 1) start base mid acc)])))))

(define (conflict-start c) (vector-ref c 0))
(define (conflict-base c) (vector-ref c 1))
(define (conflict-mid c) (vector-ref c 2))
(define (conflict-end c) (vector-ref c 3))

(define (list-last lst)
  (if (null? (cdr lst)) (car lst) (list-last (cdr lst))))

(define (focused-rope)
  (editor->text (focused-doc-id)))

(define (current-line)
  (helix.static.get-current-line-number))

(define (goto-conflict c)
  (helix.goto-line (+ (conflict-start c) 1))
  (helix.static.align_view_center))

;; Navigation

(define (merge-next-from line wrap?)
  (define conflicts (parse-conflicts (focused-rope)))
  (define next (filter (lambda (c) (> (conflict-start c) line)) conflicts))
  (cond
    [(not (null? next)) (goto-conflict (car next))]
    [(and wrap? (not (null? conflicts)))
     (goto-conflict (car conflicts))
     (set-status! "Wrapped to first conflict")]
    [else (set-status! "No conflicts")]))

;;@doc
;; Jump to the next conflict, wrapping around at the end of the buffer
(define (merge-next)
  (merge-next-from (current-line) #true))

;;@doc
;; Jump to the previous conflict, wrapping around at the start of the buffer
(define (merge-prev)
  (define conflicts (parse-conflicts (focused-rope)))
  (define line (current-line))
  (define prev (filter (lambda (c) (< (conflict-start c) line)) conflicts))
  (cond
    [(not (null? prev)) (goto-conflict (list-last prev))]
    [(not (null? conflicts))
     (goto-conflict (list-last conflicts))
     (set-status! "Wrapped to last conflict")]
    [else (set-status! "No conflicts")]))

;; Resolution

;; text of lines from (inclusive) to (exclusive), line endings included
(define (lines-text rope from to)
  (let loop ([i (- to 1)] [acc '()])
    (if (< i from)
        (apply string-append acc)
        (loop (- i 1) (cons (text.rope->string (text.rope->line rope i)) acc)))))

(define (section-text rope c section)
  (define start (conflict-start c))
  (define base (conflict-base c))
  (define mid (conflict-mid c))
  (define end (conflict-end c))
  (case section
    [(ours) (lines-text rope (+ start 1) (or base mid))]
    [(base) (if base (lines-text rope (+ base 1) mid) "")]
    [(theirs) (lines-text rope (+ mid 1) end)]))

(define (line->char rope line)
  (if (>= line (text.rope-len-lines rope))
      (text.rope-len-chars rope)
      (text.rope-line->char rope line)))

(define (resolve sections)
  (define rope (focused-rope))
  (define line (current-line))
  (define conflict
    (let loop ([cs (parse-conflicts rope)])
      (cond
        [(null? cs) #false]
        [(<= (conflict-start (car cs)) line (conflict-end (car cs))) (car cs)]
        [else (loop (cdr cs))])))
  (cond
    [(not conflict) (set-error! "Cursor is not inside a conflict")]
    [(and (member 'base sections) (not (conflict-base conflict)))
     (set-error! "Conflict has no base section, set merge.conflictStyle to diff3 or zdiff3")]
    [else
     (helix.static.set-current-selection-object!
       (helix.static.range->selection
         (helix.static.range (line->char rope (conflict-start conflict))
                             (line->char rope (+ (conflict-end conflict) 1)))))
     (let ([replacement (apply string-append
                               (map (lambda (s) (section-text rope conflict s)) sections))])
       (if (equal? replacement "")
           (helix.static.delete_selection_noyank)
           (helix.static.replace-selection-with replacement)))
     (helix.static.collapse_selection)
     (helix.goto-line (+ (conflict-start conflict) 1))]))

;;@doc
;; Resolve the conflict under the cursor with our (LOCAL) side
(define (merge-ours)
  (resolve '(ours)))

;;@doc
;; Resolve the conflict under the cursor with their (REMOTE) side
(define (merge-theirs)
  (resolve '(theirs)))

;;@doc
;; Resolve the conflict under the cursor with the common ancestor (BASE)
(define (merge-base)
  (resolve '(base)))

;;@doc
;; Resolve the conflict under the cursor with our side followed by theirs
(define (merge-both)
  (resolve '(ours theirs)))

;;@doc
;; Resolve the conflict under the cursor by dropping both sides
(define (merge-none)
  (resolve '()))

;; Finishing

;;@doc
;; Write MERGED and exit successfully, refusing while conflicts remain
(define (merge-done)
  (define remaining (length (parse-conflicts (focused-rope))))
  (cond
    [(not *merged-doc-id*) (set-error! "Not running as git mergetool")]
    [(not (equal? (focused-doc-id) *merged-doc-id*)) (set-error! "Focus the MERGED view first")]
    [(> remaining 0) (set-error! (string-append (int->string remaining) " conflict(s) remaining"))]
    [else
     (helix.write)
     ;; LOCAL, BASE and REMOTE are temporary files that git removes afterwards
     (helix.quit-all!)]))

;;@doc
;; Exit with a failure code so git keeps the file marked as unresolved
(define (merge-abort)
  (helix.cquit! "1"))

;; Startup

(let ([local (getenv "HX_MERGE_LOCAL")]
      [base (getenv "HX_MERGE_BASE")]
      [remote (getenv "HX_MERGE_REMOTE")]
      [merged (getenv "HX_MERGE_MERGED")])
  (when (and local base remote merged)
    ;; defer until the editor has opened the files given on the command line
    (enqueue-thread-local-callback (lambda () (setup-layout local base remote merged)))))
