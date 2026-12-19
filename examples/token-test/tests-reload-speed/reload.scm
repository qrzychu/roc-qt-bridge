; EXPERIMENT: the hot reload tests of tests/tokens.scm for --opt=speed, whose build takes longer.
;   roc cli/roc-qt.roc -- ui-test examples/token-test examples/token-test/tests-reload-speed --opt=speed
(test "hot reload: every token of the state and of a waiting message is there again"
  (steps
    (click (button "Add 3"))
    (click (button "Select first"))
    (click (button "Give"))
    (expect-visible (text "kept: 1"))
    (click (button "Rows add 3"))
    (click (button "Cache add 3"))
    (click (button "Hold"))
    (expect-visible (text "holding: true"))
    (expect-visible (text "items: 3"))
    (expect-token-counts 9 0 9)
    (edit-file "main.roc" "version: model.version," "version: model.version + 100,")
    ; An optimised build takes longer than an expectation waits.
    (wait 9000)
    (wait 9000)
    (wait 9000)
    (wait 9000)
    (wait 9000)
    (expect-visible (text "version: 101"))
    (expect-visible (text "items: 3"))
    (expect-visible (text "kept: 1"))
    (wait 300)
    ; Token 1 was one block shared by `selected` and the shelf; now each has its own.
    (expect-token-counts-now 9 0 10)
    (expect-tokens-gone-now "")
    (click (button "Unselect"))
    (wait 200)
    (expect-tokens-now "1 2 3 4 5 6 7 8 9")
    (click (button "Forget"))
    (expect-tokens "2 3 4 5 6 7 8 9")
    (click (button "Release"))
    (expect-tokens "3 4 5 6 7 8 9")
    (click (button "Rows clear"))
    (click (button "Drop all"))
    (expect-tokens "7 8 9")
    (expect-tokens-gone "1 2 3 4 5 6")))

; The state type changes, so the old state doesn't parse: every object starts
; anew, and nothing holds the old tokens. The message that waited still comes.
(test "hot reload with a fresh state: the tokens of the old state go"
  (steps
    (click (button "Add 3"))
    (click (button "Give"))
    (expect-visible (text "kept: 1"))
    (click (button "Hold"))
    (expect-visible (text "holding: true"))
    (expect-token-counts 3 0 3)
    (edit-file "main.roc" "looks : U64 }" "looks : Str }")
    (edit-file "main.roc" "looks: state.looks + 1" "looks: state.looks.concat(\"x\")")
    (edit-file "main.roc" "looks: 0 }" "looks: \"\" }")
    (edit-file "main.roc" "version: 1," "version: 7,")
    ; An optimised build takes longer than an expectation waits.
    (wait 9000)
    (wait 9000)
    (wait 9000)
    (wait 9000)
    (wait 9000)
    ; An optimised build takes longer than an expectation waits.
    (wait 9000)
    (wait 9000)
    (wait 9000)
    (wait 9000)
    (wait 9000)
    (expect-visible (text "version: 7"))
    (expect-visible (text "items: "))
    (expect-tokens "")
    (expect-tokens-gone "1 2 3")))

