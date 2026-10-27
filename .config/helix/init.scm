(require "helix/keymaps.scm")
(require "helix/configuration.scm")

(define-lsp "steel-language-server" (command "steel-language-server") (args '()))
(define-language "scheme"
  (language-servers '("steel-language-server")))

(require "oil/oil.scm")
(oil-configure! #true #true)
(keymap (global)
  (normal
    (space
      (o
        (o ":oil")
        (e ":oil-enter")
        (u ":oil-up")
        (g ":oil-root")
        (s ":oil-save")
        (r ":oil-refresh")
        (q ":oil-close")
        (h ":oil-toggle-hidden")
        (i ":oil-toggle-git-ignored")
        (m
          (y ":oil-yank")
          (x ":oil-cut")
          (p ":oil-paste")
          (c ":oil-clipboard-clear"))))))

(require "forest/forest.scm")
(forest-configure! 'left #:ignore (list ".git" "target"))
(forest-set-style! 'snacks)
(forest-set-sidebar-bg! #:focused "#1e1e2e" #:unfocused "#181825")

(keymap (global)
  (normal (space (E ":forest-open"))))

(require "showkeys/showkeys.scm")

(require "plugins/git.scm")

(keymap (global)
  (normal
    (space
      (g
        (d ":git-diff")
        (D ":git-diff-all")
        (c ":git-commit")
        (C ":git-commit-apply")
        (t
         (s ":git-insert-trailer-signed-off-by")
         (r ":git-insert-trailer-reviewed-by")
         (t ":git-insert-trailer-tested-by")
         (a ":git-insert-trailer-acked-by")
         (b ":git-insert-trailer-reported-by")
         (c ":git-insert-trailer-co-authored-by")
         (u ":git-insert-trailer-suggested-by"))
        (s
          (a ":git-stage")
          (A ":git-stage-all")
          (u ":git-unstage")
          (U ":git-unstage-all"))))))

(require "plugins/rust-analyzer.scm")

(keymap (global)
  (normal (space (m ":rust-analyzer-expand-macro"))))

(require "plugins/rustowl.scm")
(keymap (global)
  (normal
    (space
      (O
        (o ":rustowl-select")
        (l ":rustowl-select-lifetime")
        (b ":rustowl-select-borrows")
        (m ":rustowl-select-moves")
        (e ":rustowl-select-errors")
        (i ":rustowl-info")
        (a ":rustowl-analyze")))))

(require "plugins/searcher.scm")
(keymap (global)
  (normal (space (S ":search-duckduckgo"))))
