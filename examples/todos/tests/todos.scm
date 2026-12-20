; roc cli/roc-qt.roc -- ui-test examples/todos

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
    (expect-visible (text "draft error: Already on the"))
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
    ; A field the list's state didn't have: it takes its first value. (A new field
    ; in the state of a kind of objects can't: a kind has no first state.)
    (edit-file "main.roc" "initial = { entries: QtList.from_list([]), draft: \"\", details: NotYet }" "initial = { entries: QtList.from_list([]), draft: \"\", details: NotYet, stars: 3.U64 }")
    (edit-file "main.roc" "can_add: can_add(model)," "can_add: can_add(model), stars: model.stars,")
    (edit-file "qml/TodoRow.qml" "Item { Layout.fillWidth: true }" "Label { text: row.modelData.title + \": \" + Todos.stars + \" stars\" }")
    ; Only the new code has stars. A fresh app has none of the rest.
    (expect-visible (text "Hot reload: 3 stars"))
    (expect-checked (checkbox "Hot reload (done)"))
    (expect-visible (text "0 remaining"))
    (expect-text (text-area "details text") "kept")
    (click (checkbox "Hot reload (done)"))
    (expect-visible (text "1 remaining"))
    (click (button "Mark all done"))
    (expect-visible (text "0 remaining"))))
