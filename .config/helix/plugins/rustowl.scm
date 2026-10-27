(require "helix/editor.scm")
(require "helix/misc.scm")
(require-builtin helix/core/text as text.)
(require (prefix-in helix.static. "helix/static.scm"))

(provide rustowl-analyze
         rustowl-select
         rustowl-select-lifetime
         rustowl-select-borrows
         rustowl-select-moves
         rustowl-select-errors
         rustowl-info)

(define RUSTOWL "rustowl")

;; Decoration kinds as reported by the server in the "type" field
(define ALL-KINDS
  '("lifetime" "imm_borrow" "mut_borrow" "move" "call" "shared_mut" "outlive"
    "definitely_live" "maybe_initialized"))

(define (current-doc-id)
  (editor->doc-id (editor-focus)))

(define (rustowl-attached?)
  (let loop ([clients (get-active-lsp-clients)])
    (cond
      [(null? clients) #false]
      [(equal? (lsp-client-name (car clients)) RUSTOWL) #true]
      [else (loop (cdr clients))])))

;; RustOwl positions count Unicode scalar values, which matches helix char indices
(define (lsp-position->char rope pos)
  (define last-line (- (text.rope-len-lines rope) 1))
  (define line (min (hash-ref pos 'line) last-line))
  (define line-len (text.rope-len-chars (text.rope->line rope line)))
  (+ (text.rope-line->char rope line) (min (hash-ref pos 'character) line-len)))

(define (cursor-params path)
  (hash "position" (hash "line" (helix.static.get-current-line-number)
                         "character" (helix.static.get-current-line-character "utf-32"))
        "document" (hash "uri" (string-append "file://" path))))

;; The server only reports usable decorations once analysis has finished, so explain an
;; empty result instead of silently doing nothing
(define (report-empty result)
  (define status (hash-ref result 'status))
  (cond
    [(equal? status "analyzing") (set-status! "rustowl: analysis in progress")]
    [(equal? status "error") (set-error! "rustowl: analysis failed")]
    [(not (hash-ref result 'is_analyzed))
     (set-warning! "rustowl: not analyzed yet, save the buffer or run :rustowl-analyze")]
    [else (set-status! "rustowl: nothing to show at cursor")]))

;; Overlapped decorations are hidden by the reference clients as well, since another
;; decoration already covers the same span
(define (visible-decorations result kinds)
  (filter (lambda (deco)
            (and (not (hash-ref deco 'overlapped))
                 (member (hash-ref deco 'type) kinds)))
          (hash-ref result 'decorations)))

;; Request decorations for the cursor and hand the non-empty result to on-result
;; Edits drop the server's analysis, so a dirty buffer reports as not analyzed rather than
;; returning ranges that no longer match the text
(define (with-decorations on-result)
  (define doc-id (current-doc-id))
  (define path (editor-document->path doc-id))
  (cond
    [(not (rustowl-attached?)) (set-error! "rustowl is not attached to this buffer")]
    [(not path) (set-error! "Buffer has no path")]
    [else
     (send-lsp-command RUSTOWL
                       "rustowl/cursor"
                       (cursor-params path)
                       (lambda (result)
                         (if (and (hash? result) (not (null? (hash-ref result 'decorations))))
                             (on-result doc-id result)
                             (report-empty result))))]))

(define (select-decorations doc-id decorations)
  (define rope (editor->text doc-id))
  (define ranges
    (filter (lambda (r) (< (car r) (cdr r)))
            (map (lambda (deco)
                   (define range (hash-ref deco 'range))
                   (cons (lsp-position->char rope (hash-ref range 'start))
                         (lsp-position->char rope (hash-ref range 'end))))
                 decorations)))
  (unless (null? ranges)
    (helix.static.save_selection)
    (helix.static.set-current-selection-object!
     (helix.static.range->selection (helix.static.range (car (car ranges)) (cdr (car ranges)))))
    ;; push merges overlapping ranges, so shared spans collapse into one selection
    (for-each (lambda (r) (helix.static.push-range-to-selection! (helix.static.range (car r) (cdr r))))
              (cdr ranges)))
  (length ranges))

(define (summarize decorations)
  (define counts
    (map (lambda (kind)
           (cons kind (length (filter (lambda (d) (equal? (hash-ref d 'type) kind)) decorations))))
         ALL-KINDS))
  (string-join (map (lambda (c) (string-append (car c) ":" (number->string (cdr c))))
                    (filter (lambda (c) (> (cdr c) 0)) counts))
               " "))

;;@doc
;; Ask RustOwl to (re)analyze the workspace of the current buffer
(define (rustowl-analyze)
  (if (rustowl-attached?)
      (send-lsp-command RUSTOWL
                        "rustowl/analyze"
                        (hash)
                        (lambda (_) (set-status! "rustowl: analysis started")))
      (set-error! "rustowl is not attached to this buffer")))

;;@doc
;; Select the RustOwl decorations for the variable under the cursor.
;; Optionally restrict to the given kinds, e.g. `:rustowl-select imm_borrow mut_borrow`.
;; Kinds: lifetime imm_borrow mut_borrow move call shared_mut outlive
;; definitely_live maybe_initialized
(define (rustowl-select . kinds)
  (define wanted (if (null? kinds) ALL-KINDS kinds))
  (with-decorations
   (lambda (doc-id result)
     (define decorations (visible-decorations result wanted))
     (if (= 0 (select-decorations doc-id decorations))
         (set-status! (string-append "rustowl: no " (string-join wanted "/") " at cursor"))
         (set-status! (string-append "rustowl: " (summarize decorations)))))))

;;@doc
;; Select the lifetime of the variable under the cursor
(define (rustowl-select-lifetime)
  (rustowl-select "lifetime"))

;;@doc
;; Select the immutable and mutable borrows of the variable under the cursor
(define (rustowl-select-borrows)
  (rustowl-select "imm_borrow" "mut_borrow"))

;;@doc
;; Select the moves and function calls of the variable under the cursor
(define (rustowl-select-moves)
  (rustowl-select "move" "call"))

;;@doc
;; Select spans where the variable outlives its lifetime or is borrowed mutably and shared
(define (rustowl-select-errors)
  (rustowl-select "outlive" "shared_mut"))

;;@doc
;; Show a summary of the RustOwl decorations at the cursor without changing the selection
(define (rustowl-info)
  (with-decorations
   (lambda (_ result)
     (define decorations (visible-decorations result ALL-KINDS))
     (set-status! (if (null? decorations)
                      "rustowl: nothing to show at cursor"
                      (string-append "rustowl: " (summarize decorations)))))))

;; did_change drops the server's analysis, so saving is the natural point to re-run it
(register-hook 'document-saved
               (lambda (doc-id)
                 (when (and (equal? (editor-document->language doc-id) "rust")
                            (equal? (editor->doc-id (editor-focus)) doc-id)
                            (rustowl-attached?))
                   (send-lsp-command RUSTOWL "rustowl/analyze" (hash) (lambda (_) (void))))))
