; The C++ todos (README.md here): build\todoapp-test.exe tests
; A first set; TODO-1 makes them the tests of both versions.

(test "starts with three todos and nothing selected"
  (steps
    (expect-visible (checkbox "Buy groceries"))
    (expect-visible (checkbox "Write the report"))
    (expect-visible (checkbox "Call the dentist"))
    (expect-visible (text "Done: 0"))
    (expect-visible (text "Pending: 3"))
    (expect-visible (text "Total: 3"))
    (expect-visible (text "Select a todo to see its details"))
    (expect-disabled (button "Add"))))

(test "a new todo is added, selected and counted"
  (steps
    (fill (text-field "What needs doing?") "Docs")
    (expect-enabled (button "Add"))
    (click (button "Add"))
    (expect-text (text-field "What needs doing?") "")
    (expect-visible (checkbox "Docs"))
    (expect-text (text-field "Title") "Docs")
    (expect-visible (text "Pending: 4"))
    (expect-visible (text "Total: 4"))
    (fill (text-field "What needs doing?") "Again")
    (key-press "Return")
    (expect-visible (checkbox "Again"))
    (expect-text (text-field "Title") "Again")
    (expect-visible (text "Total: 5"))))

(test "a blank title adds nothing"
  (steps
    (fill (text-field "What needs doing?") "   ")
    (expect-disabled (button "Add"))
    (key-press "Return")
    (expect-visible (text "Total: 3"))))

(test "the row and the details pane show the same todo"
  (steps
    (click (button "select Buy groceries"))
    (expect-text (text-field "Title") "Buy groceries")
    (fill (text-field "Title") "Buy milk")
    (expect-visible (checkbox "Buy milk"))
    (expect-absent (checkbox "Buy groceries"))
    (click (checkbox "Done"))
    (expect-checked (checkbox "Buy milk"))
    (expect-visible (text "Done: 1"))
    (expect-visible (text "Pending: 2"))
    (click (checkbox "Buy milk"))
    (expect-unchecked (checkbox "Done"))
    (expect-visible (text "Done: 0"))))

(test "ticking in the row counts, and the description stays with its todo"
  (steps
    (click (checkbox "Write the report"))
    (click (checkbox "Call the dentist"))
    (expect-visible (text "Done: 2"))
    (expect-visible (text "Pending: 1"))
    (click (button "select Write the report"))
    (expect-checked (checkbox "Done"))
    (fill (text-area "description") "for Monday")
    (click (button "select Call the dentist"))
    (expect-text (text-area "description") "")
    (click (button "select Write the report"))
    (expect-text (text-area "description") "for Monday")))

(test "removing the selected todo clears the selection"
  (steps
    (click (checkbox "Call the dentist"))
    (click (button "select Call the dentist"))
    (expect-text (text-field "Title") "Call the dentist")
    (click (button "remove Call the dentist"))
    (expect-absent (checkbox "Call the dentist"))
    (expect-visible (text "Select a todo to see its details"))
    (expect-visible (text "Done: 0"))
    (expect-visible (text "Total: 2"))
    (click (button "remove Buy groceries"))
    (click (button "remove Write the report"))
    (expect-visible (text "Nothing to do 🎉"))
    (expect-visible (text "Total: 0"))))
