; Counters QML makes (`creatable_in_qml`).
;   roc cli/roc-qt.roc -- ui-test examples/qml-made
; Each counter has a key; "joined" counts the counters that introduced
; themselves to the tally, "counters" is CounterModel.count.

(test "each counter QML declares has its own state, with what it declares"
  (steps
    (expect-visible (text "apples: 0 step 2 key apples"))
    (expect-visible (text "pears: 1"))
    (click (button "Apples +"))
    (click (button "Apples +"))
    (click (button "Pears +"))
    (expect-visible (text "apples: 4 step 2 key apples"))
    (expect-visible (text "pears: 2"))
    (click (button "Row 0 +"))
    (click (button "Row 2 +"))
    (click (button "Row 2 +"))
    (expect-visible (text "row 0: 1"))
    (expect-visible (text "row 1: 0"))
    (expect-visible (text "row 2: 6"))
    (click (button "Step apples"))
    (click (button "Apples +"))
    (expect-visible (text "apples: 9 step 5 key apples"))
    (expect-visible (text "counters: 6"))
    (expect-visible (text "joined: 6"))
    (expect-token-counts 6 0 0)))

(test "the handlers get the key"
  (steps
    (click (button "Poke all"))
    (expect-visible (text "poked: apples extra pears row-0 row-1 row-2"))))

(test "a counter QML destroys goes in Roc, and a message to it is Undelivered"
  (steps
    (expect-visible (text "counters: 6"))
    (click (button "Row 2 +"))
    (expect-visible (text "row 2: 3"))
    (click (button "Fewer rows"))
    (expect-visible (text "counters: 5"))
    (expect-absent (text "row 2: 3"))
    (expect-token-counts 5 1 0)
    (click (button "Poke all"))
    (expect-visible (text "poked: apples extra pears row-0 row-1"))
    (expect-log "Counter#")
    (expect-log "which is gone, was dropped: \"Poke\"")
    ; Made again, it is another counter, which starts afresh.
    (click (button "More rows"))
    (expect-visible (text "row 2: 0"))
    (expect-visible (text "counters: 6"))
    (expect-visible (text "joined: 7"))
    (click (button "Hide extra"))
    (expect-visible (text "counters: 5"))
    (click (button "Show extra"))
    (expect-visible (text "extra: 0"))
    (expect-visible (text "counters: 6"))
    (expect-token-counts 6 2 0)))

(test "a counter without a key, or with one another has, is an error and no Roc object"
  (steps
    (expect-visible (text "counters: 6"))
    (click (button "Make keyless"))
    (expect-log "keyless.qml:1:")
    (expect-log "a Counter needs a key")
    (click (button "Make another apples"))
    (expect-log "another Counter has the key \"apples\"")
    (wait 200)
    (expect-visible (text "counters: 6"))
    (expect-visible (text "joined: 6"))))

(test "the key is set once"
  (steps
    (click (button "Rename apples"))
    (expect-log "the key of a Counter is set once")
    (expect-visible (text "apples: 0 step 2 key apples"))))
