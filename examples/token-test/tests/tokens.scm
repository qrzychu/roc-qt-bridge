; EXPERIMENT (tokens-research, ideas/tokens.md).
;   roc cli/roc-qt.roc -- ui-test examples/token-test
;   roc cli/roc-qt.roc -- ui-test examples/token-test examples/token-test/tests --opt=speed
; Also tests-slices (both ways), tests-reload, and tests-reload-speed with --opt=speed.
;
; expect-tokens: the ids the host has a block for. expect-tokens-gone: the ids
; whose last block Roc freed. Both wait; then a pause and the same with "-now"
; shows that nothing more went.

(test "tokens in the state stay, and one dropped from a list goes"
  (steps
    (expect-tokens-now "")
    (click (button "Add 3"))
    (expect-visible (text "items: 1 2 3"))
    (expect-visible (text "handles: 3"))
    (expect-tokens "1 2 3")
    (expect-token-counts-now 3 0 3)
    (click (button "Drop first"))
    (expect-visible (text "items: 2 3"))
    (expect-tokens "2 3")
    (expect-tokens-gone "1")
    (wait 200)
    (expect-tokens-now "2 3")
    (expect-tokens-gone-now "1")
    (click (button "Drop all"))
    (expect-tokens "")
    (expect-tokens-gone "1 2 3")))

(test "a token that is also selected stays until it is unselected"
  (steps
    (click (button "Add 3"))
    (click (button "Select first"))
    (expect-visible (text "selected: 1"))
    (click (button "Drop first"))
    (expect-visible (text "items: 2 3"))
    (wait 200)
    (expect-tokens-now "1 2 3")
    (expect-tokens-gone-now "")
    (click (button "Unselect"))
    (expect-tokens "2 3")
    (expect-tokens-gone "1")))

(test "a token given to another object in a message lives there"
  (steps
    (click (button "Add 3"))
    (click (button "Give"))
    (expect-visible (text "kept: 1"))
    (expect-visible (text "items: 2 3"))
    (wait 200)
    (expect-tokens-now "1 2 3")
    (expect-tokens-gone-now "")
    (click (button "Forget"))
    (expect-tokens "2 3")
    (expect-tokens-gone "1")))

(test "a token that is only in a message goes when the message was handled"
  (steps
    (click (button "Add 3"))
    (click (button "Show"))
    (expect-visible (text "looks: 1"))
    (expect-tokens "2 3")
    (expect-tokens-gone "1")))

(test "a token that is only in messages that wait stays as long as they do"
  (steps
    (click (button "Add 3"))
    (click (button "Hold"))
    (expect-visible (text "holding: true"))
    (expect-visible (text "items: 2 3"))
    (wait 300)
    (expect-tokens-now "1 2 3")
    (expect-tokens-gone-now "")
    (click (button "Release"))
    (expect-tokens "2 3")
    (expect-tokens-gone "1")))

(test "a handler that fails frees nothing of the state it leaves, and all it made"
  (steps
    (click (button "Add 3"))
    (click (button "Select first"))
    (click (button "Drop all and fail"))
    (wait 200)
    (expect-visible (text "items: 1 2 3"))
    (expect-tokens-now "1 2 3")
    (expect-tokens-gone-now "")
    (click (button "Add 2 and fail"))
    (expect-tokens-gone "4 5")
    (expect-tokens-now "1 2 3")
    (expect-visible (text "next: 4"))))

(test "a list that is shared and then changed is copied, the tokens are not"
  (steps
    (click (button "Add 3"))
    (click (button "Backup"))
    (click (button "Rename first"))
    (click (button "Rename first"))
    (expect-visible (text "saved: 1 2 3"))
    (expect-token-counts 3 0 3)
    (click (button "Drop all"))
    (wait 200)
    (expect-tokens-now "1 2 3")
    (expect-tokens-gone-now "")
    (click (button "Add 1"))
    (click (button "Rename first"))
    (click (button "Drop backup"))
    (expect-tokens "4")
    (expect-tokens-gone "1 2 3")
    (click (button "Drop first"))
    (expect-tokens-gone "1 2 3 4")))

(test "tokens in a QtList"
  (steps
    (click (button "Rows add 3"))
    (expect-visible (text "rows: 1 2 3"))
    (click (button "Rows rename first"))
    (wait 100)
    (expect-token-counts-now 3 0 3)
    (click (button "Rows remove first"))
    (expect-visible (text "rows: 2 3"))
    (expect-tokens "2 3")
    (expect-tokens-gone "1")
    (click (button "Rows rename first"))
    (wait 100)
    (expect-tokens-now "2 3")
    (click (button "Rows clear"))
    (expect-tokens "")
    (expect-tokens-gone "1 2 3")))

(test "tokens in a QtCache"
  (steps
    (click (button "Cache add 3"))
    (expect-visible (text "cached: 3"))
    (click (button "Cache rename 1"))
    (wait 100)
    (expect-token-counts-now 3 0 3)
    ; owning-research: the cache writes down which slot changed, not the row, so
    ; a row that went is held by nothing. (Before, it stayed for 128 changes.)
    (click (button "Cache remove 2"))
    (expect-visible (text "cached: 2"))
    (expect-tokens "1 3")
    (expect-tokens-gone "2")
    (click (button "Cache rename 1 x200"))
    (wait 200)
    (expect-tokens-now "1 3")
    (click (button "Cache clear"))
    (expect-visible (text "cached: 0"))
    (expect-tokens "")
    (expect-tokens-gone "1 2 3")
    (expect-token-counts-now 0 3 0)))

(test "thousands of tokens come and go and none is left"
  (steps
    (click (button "Add 1000"))
    (expect-token-counts 1000 0 1000)
    (click (button "Rename first"))
    (click (button "Drop first"))
    (expect-token-counts 999 1 999)
    (click (button "Drop all"))
    (expect-token-counts 0 1000 0)
    (click (button "Churn 1000"))
    (expect-token-counts 0 2000 0)
    (click (button "Rows add 1000"))
    (expect-token-counts 1000 2000 1000)
    (click (button "Rows remove first"))
    (click (button "Rows clear"))
    (expect-token-counts 0 3000 0)
    (click (button "Cache add 1000"))
    (expect-token-counts 1000 3000 1000)
    (click (button "Cache clear"))
    (click (button "Cache reset"))
    (expect-token-counts 0 4000 0)))

(test "what the host's check costs"
  (steps
    (click (button "Add 1000"))
    (click (button "Measure"))
    ;; The slab: a `roc_realloc` of a block moves it out and says so (`roc::tokens::checkRealloc`),
    ;; and blocks freed on other threads keep the counts right (`roc::tokens::checkThreads`).
    (expect-log "so it no longer holds it")
    (expect-visible (text "checked: realloc handled, threads right"))
    (show)
    (expect-token-counts 1000 0 1000)))
