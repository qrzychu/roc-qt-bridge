; roc cli/roc-qt.roc -- ui-test examples/object-props
; Shelf.books is a list of Book objects; each delegate binds one and calls its slots.
(test "a list of objects: each delegate binds its object's props and calls its slots"
  (steps
    (click (button "Add"))
    (click (button "Add"))
    (expect-visible (text "books: 2"))
    (expect-visible (text "row 0: book0 #1"))
    (expect-visible (text "row 1: book1 #2"))
    (click (button "Toggle book1"))
    (expect-visible (text "row 1: book1 read #2"))
    (click (button "Rename book0"))
    (expect-visible (text "row 0: book0x #1"))))

(test "selected follows the choice, is null for none, and becomes null when the object goes"
  (steps
    (click (button "Add"))
    ; a new book is selected in the call that makes it
    (expect-visible (text "selected: book0"))
    (click (button "Add"))
    (expect-visible (text "selected: book1"))
    (click (button "Select book0"))
    (expect-visible (text "selected: book0"))
    ; the selected object's own change reaches the binding
    (click (button "Rename book0"))
    (expect-visible (text "selected: book0x"))
    (click (button "Select none"))
    (expect-visible (text "selected: none"))
    (click (button "Select book1"))
    (expect-visible (text "selected: book1"))
    (click (button "Remove selected"))
    (expect-visible (text "books: 1"))
    (expect-visible (text "selected: none"))))

(test "an object moved in the list keeps its delegate"
  (steps
    (click (button "Add"))
    (click (button "Add"))
    (click (button "Add"))
    (expect-visible (text "delegates made: 3"))
    (click (button "Move last first"))
    (expect-visible (text "row 0: book2 #3"))
    (expect-visible (text "row 1: book0 #1"))
    (expect-visible (text "row 2: book1 #2"))
    (expect-visible (text "delegates made: 3"))
    (click (button "Toggle book2"))
    (expect-visible (text "row 0: book2 read #3"))))

; with_setters_for, with_update and with_effects on a kind: QML assigns an object's prop;
; the effects run after a slot, not after a write; the shelf, which listens to its books
; (with_subscriptions), hears both, and the first value when it starts to listen.
(test "an object's prop is assigned from QML, and its effects and changes reach the shelf"
  (steps
    (click (button "Add"))
    (click (button "Mark book0 read"))
    (expect-visible (text "row 0: book0 read #1"))
    (expect-visible (text "selected: book0"))
    (expect-visible (text "read changes: 2"))
    (expect-visible (text "toggles: 0"))
    (click (button "Toggle book0"))
    (expect-visible (text "row 0: book0 #1"))
    (expect-visible (text "toggles: 1"))
    (expect-visible (text "read changes: 3"))))

(test "an object prop is assigned from QML: an object, or null"
  (steps
    (click (button "Add"))
    (click (button "Add"))
    (expect-visible (text "selected: book1"))
    (click (button "Choose book0"))
    (expect-visible (text "selected: book0"))
    (click (button "Choose none"))
    (expect-visible (text "selected: none"))))
