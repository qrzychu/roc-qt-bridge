; Counters QML made, through a hot reload: of the QML, and of Roc.
;   roc cli/roc-qt.roc -- ui-test examples/qml-made examples/qml-made/tests-reload
; The new QML makes new objects; each takes the state and the id of the old
; one with its key, so the tally's addresses still reach them. The old window
; goes a little later, and with it the old objects: that must not remove the
; state the new ones took.

(test "a QML reload: each counter keeps its state, its id and its address"
  (steps
    (click (button "Apples +"))
    (click (button "Apples +"))
    (click (button "Row 1 +"))
    (expect-visible (text "apples: 4 step 2 key apples"))
    (expect-visible (text "row 1: 2"))
    (edit-file "qml/Main.qml" "title: \"QML-made\"" "title: \"QML-made again\"")
    (expect-visible (window "QML-made again"))
    ; The old window goes once the new one has drawn: from then on only the
    ; new QML is on the screen.
    (wait 1500)
    (expect-visible (text "apples: 4 step 2 key apples"))
    (expect-visible (text "row 1: 2"))
    (expect-visible (text "row 2: 0"))
    ; It calls increment() when it is complete: the new QML does it again.
    (expect-visible (text "pears: 2"))
    (expect-visible (text "counters: 6"))
    (expect-visible (text "joined: 6"))
    (expect-token-counts 6 0 0)
    (click (button "Apples +"))
    (expect-visible (text "apples: 6 step 2 key apples"))
    (click (button "Poke all"))
    (expect-visible (text "poked: apples extra pears row-0 row-1 row-2"))
    (expect-no-log "which is gone")))

(test "a Roc reload that keeps the objects: the state stays"
  (steps
    (click (button "Apples +"))
    (expect-visible (text "apples: 2 step 2 key apples"))
    (edit-file "main.roc" "count: state.count + state.step }" "count: state.count + state.step * 10 }")
    ; Shows when the reload is done.
    (edit-file "main.roc" "{ joined: model.counters.len()," "{ joined: model.counters.len() + 100,")
    (expect-visible (text "joined: 106"))
    (click (button "Apples +"))
    (expect-visible (text "apples: 22 step 2 key apples"))
    ; The QML stayed: pears wasn't made again.
    (expect-visible (text "pears: 1"))
    (expect-visible (text "counters: 6"))))

(test "a Roc reload that makes the objects and the QML again: the new QML's counters take the state"
  (steps
    (click (button "Apples +"))
    (click (button "Row 2 +"))
    (expect-visible (text "apples: 2 step 2 key apples"))
    (expect-visible (text "row 2: 3"))
    (edit-file "main.roc" "{ joined: model.counters.len()," "{ joined: model.counters.len(), version: 2,")
    ; The new QML calls increment() on pears again: it was made again.
    (expect-visible (text "pears: 2"))
    (wait 1500)
    (expect-visible (text "apples: 2 step 2 key apples"))
    (expect-visible (text "row 2: 3"))
    (expect-visible (text "counters: 6"))
    (expect-visible (text "joined: 6"))
    (expect-token-counts 6 0 0)
    (click (button "Poke all"))
    (expect-visible (text "poked: apples extra pears row-0 row-1 row-2"))
    (expect-no-log "which is gone")))

(test "two counters with one key after a reload: an error, and one of them isn't a Roc object"
  (steps
    (click (button "Apples +"))
    (expect-visible (text "apples: 2 step 2 key apples"))
    (edit-file "qml/Main.qml" "key: \"pears\"" "key: \"apples\"")
    (expect-log "another Counter has the key \"apples\"")
    ; Which one: QML completes the objects of a file last first.
    (wait 1500)
    (expect-visible (text "counters: 5"))))
