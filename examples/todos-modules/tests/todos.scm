; roc cli/roc-qt.roc -- ui-test examples/todos-modules

(test "a new todo is a new object, and tells the list when it is ticked"
  (steps
    (expect-visible (text "1 remaining"))
    (expect-disabled (button "Add"))
    (fill (text-field "new todo") "Docs")
    (click (button "Add"))
    (expect-text (text-field "new todo") "")
    (expect-visible (text "2 remaining"))
    (click (checkbox "Docs"))
    (expect-checked (checkbox "Docs (done)"))
    (expect-visible (text "1 remaining"))))

(test "a duplicate can't be added, and a long title is cut off"
  (steps
    (fill (text-field "new todo") "Hot reload")
    (expect-visible (text "draft error: Already on the list"))
    (expect-disabled (button "Add"))
    (fill (text-field "new todo") "12345678901234567890123456789012345678901234567890")
    (expect-text (text-field "new todo") "1234567890123456789012345678901234567890")))

(test "the details show one todo at a time, and its row knows it"
  (steps
    (expect-absent (text-area "details text"))
    (click (button "details of Write the Qt platform"))
    (expect-text (text-area "details text") "C++ host, Roc platform, QML")
    (expect-visible (button "hide details of Write the Qt platform"))
    (click (button "details of Hot reload"))
    (expect-text (text-area "details text") "")
    (expect-visible (button "details of Write the Qt platform"))
    (expect-visible (button "hide details of Hot reload"))
    (fill (text-area "details text") "for later")
    (click (button "details of Write the Qt platform"))
    (expect-text (text-area "details text") "C++ host, Roc platform, QML")
    (click (button "details of Hot reload"))
    (expect-text (text-area "details text") "for later")
    (click (button "hide details of Hot reload"))
    (expect-absent (text-area "details text"))
    (expect-visible (button "details of Hot reload"))))

(test "removing the todo shown closes the details"
  (steps
    (click (button "details of Hot reload"))
    (expect-visible (text-area "details text"))
    (click (button "remove Hot reload"))
    (expect-absent (text-area "details text"))
    (click (button "details of Write the Qt platform"))
    (expect-text (text-area "details text") "C++ host, Roc platform, QML")))

(test "the list talks to all todos at once, and deletes the done ones"
  (steps
    (click (button "Mark all done"))
    (expect-checked (checkbox "Hot reload (done)"))
    (expect-visible (text "0 remaining"))
    (click (button "remove Write the Qt platform"))
    (expect-absent (checkbox "Write the Qt platform (done)"))
    (click (button "Clear done"))
    (expect-absent (checkbox "Hot reload (done)"))
    (fill (text-field "new todo") "Again")
    (key-press "Return")
    (expect-visible (checkbox "Again"))))


(test "hot reload keeps every object and its state"
  (steps
    (click (checkbox "Hot reload"))
    (click (button "details of Hot reload"))
    (fill (text-area "details text") "kept")
    ; The details and the two todos.
    (expect-tokens "1000000 1000001 1000002")
    ; A field the list's state didn't have: it takes its value from the first state,
    ; which the new build makes. (A new field in the state of a kind of objects
    ; can't: a kind has no first state.)
    (edit-file "Todos.roc" "var $model = { entries: QtList.from_list([]), draft: \"\", details }" "var $model = { entries: QtList.from_list([]), draft: \"\", details, stars: 3.U64 }")
    (edit-file "Todos.roc" "can_add: Todos.can_add(model)," "can_add: Todos.can_add(model), stars: model.stars,")
    (edit-file "qml/TodoRow.qml" "Item { Layout.fillWidth: true }" "Label { text: row.modelData.title + \": \" + Todos.stars + \" stars\" }")
    ; Only the new code has stars. A fresh app has none of the rest.
    (expect-visible (text "Hot reload: 3 stars"))
    ; Nothing made twice: the new build's details and todos (1000003 to 1000005)
    ; went with its first state, and were never made.
    (expect-tokens "1000000 1000001 1000002")
    (expect-tokens-gone "1000003 1000004 1000005")
    (expect-checked (checkbox "Hot reload (done)"))
    (expect-visible (text "0 remaining"))
    (expect-text (text-area "details text") "kept")
    (click (checkbox "Hot reload (done)"))
    (expect-visible (text "1 remaining"))
    (click (button "Mark all done"))
    (expect-visible (text "0 remaining"))))

(test "hot reload: a new field takes its objects from the new build's first state, and only those"
  (steps
    (click (checkbox "Hot reload"))
    (expect-tokens "1000000 1000001 1000002")
    ; The new build makes its first state: new details (1000003), the spare
    ; (1000004) and two todos (1000005, 1000006). Only the spare is new, so only
    ; it is kept; the others were never made, and the old ones stay.
    (edit-file "Todos.roc" "var $model = { entries: QtList.from_list([]), draft: \"\", details }" "var $model = { entries: QtList.from_list([]), draft: \"\", details, spare: objects.create!(TodoDetails.new({})) }")
    (edit-file "Todos.roc" "can_add: Todos.can_add(model)," "can_add: Todos.can_add(model), spare: model.spare.address(),")
    (edit-file "qml/TodoRow.qml" "Item { Layout.fillWidth: true }" "Label { text: row.modelData.title + (Todos.spare ? \": spare\" : \": none\") }")
    (expect-visible (text "Hot reload: spare"))
    (expect-checked (checkbox "Hot reload (done)"))
    (expect-visible (text "0 remaining"))
    (expect-tokens "1000000 1000001 1000002 1000004")
    (expect-tokens-gone "1000003 1000005 1000006")
    (click (button "details of Hot reload"))
    (expect-visible (button "hide details of Hot reload"))))

(test "hot reload that keeps the state: the first state isn't made again"
  (steps
    (click (checkbox "Write the Qt platform (done)"))
    (expect-visible (text "2 remaining"))
    (edit-file "Todos.roc" "count + 1" "count + 10")
    (expect-visible (text "20 remaining"))
    (expect-unchecked (checkbox "Write the Qt platform"))
    (expect-tokens "1000000 1000001 1000002")
    (expect-tokens-gone "")))

(test "hot reload that starts the state fresh: the first state, made once"
  (steps
    (click (checkbox "Hot reload"))
    ; A new field in a todo's state: a kind has no first state to take it from,
    ; so the whole state starts fresh, from the new build's first state.
    ; Its module annotates the state, so both change.
    (edit-file "TodoItem.roc" "details : TodoItem.Details, showing : Bool }" "details : TodoItem.Details, showing : Bool, stars : U64 }")
    (edit-file "TodoItem.roc" "details, showing: Bool.False })" "details, showing: Bool.False, stars: 0 })")
    (expect-unchecked (checkbox "Hot reload"))
    (expect-visible (text "1 remaining"))
    (expect-tokens "1000003 1000004 1000005")
    (expect-tokens-gone "1000000 1000001 1000002")
    (click (button "details of Hot reload"))
    (expect-visible (button "hide details of Hot reload"))))
