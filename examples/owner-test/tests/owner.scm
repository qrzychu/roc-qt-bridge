; EXPERIMENT: roc cli/roc-qt.roc -- ui-test examples/owner-test
(test "an item reports to the board whose address it keeps, and goes with its row"
  (steps
    (click (button "Add"))
    (click (button "Add"))
    (expect-visible (text "rows: item0 item1"))
    (expect-visible (text "objects: 2"))
    (click (button "Poke first"))
    (expect-visible (text "poked: 0"))
    (click (button "Remove first"))
    (expect-visible (text "rows: item1"))
    (expect-visible (text "objects: 1"))
    (click (button "Poke first"))
    (expect-visible (text "poked: 0 1"))))

(test "after a hot reload the item still reports to the board in its state"
  (steps
    (click (button "Add"))
    (expect-visible (text "objects: 1"))
    (edit-file "main.roc" "rows: Str.join_with(model.rows.items().map(|row| row.title), \" \")," "rows: Str.join_with(model.rows.items().map(|row| \"${row.title}!\"), \" \"),")
    (expect-visible (text "rows: item0!"))
    (click (button "Poke first"))
    (expect-visible (text "poked: 0"))))
