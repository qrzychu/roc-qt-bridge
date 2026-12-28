; roc cli/roc-qt.roc -- ui-test examples/owner-test
; The ids the platform picks start at 1000000; "poked" shows them from 0.
; expect-tokens: the ids something in Roc still holds a strong handle of.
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

(test "an item and its partner hold each other's address, and both go when the board drops them"
  (steps
    (click (button "Add pair"))
    (expect-visible (text "pairs: 1"))
    (expect-visible (text "objects: 1"))
    (expect-visible (text "partners: 1"))
    ; the item sends to the address of its partner, which reports to the board
    (click (button "Poke first partner"))
    (expect-visible (text "poked: 1"))
    (expect-tokens "1000000 1000001")
    (click (button "Remove pairs"))
    (expect-visible (text "pairs: 0"))
    (expect-visible (text "objects: 0"))
    (expect-visible (text "partners: 0"))
    (expect-tokens "")
    (expect-tokens-gone "1000000 1000001")))

(test "after a hot reload the item still reports to the board in its state"
  (steps
    (click (button "Add"))
    (click (button "Add pair"))
    (expect-visible (text "objects: 2"))
    (expect-visible (text "partners: 1"))
    (edit-file "main.roc" "rows: Str.join_with(model.rows.items().map(|row| row.title), \" \")," "rows: Str.join_with(model.rows.items().map(|row| \"${row.title}!\"), \" \"),")
    ; an optimised build (--opt=speed) takes longer than an expectation waits
    (wait 9000)
    (expect-visible (text "rows: item0!"))
    (click (button "Poke first"))
    (expect-visible (text "poked: 0"))
    (click (button "Poke first partner"))
    (expect-visible (text "poked: 0 2"))
    ; the strong handles in the state came through: dropping them still removes
    (click (button "Remove first"))
    (expect-visible (text "objects: 1"))
    (click (button "Remove pairs"))
    (expect-visible (text "objects: 0"))
    (expect-visible (text "partners: 0"))
    (expect-tokens "")))
