; roc cli/roc-qt.roc -- ui-test examples/todos-elm

(test "a new todo is added, and counted when it is ticked"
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

(test "all todos marked done at once, and the done ones deleted"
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


(test "hot reload keeps the state, and a new field takes its value from the first state"
  (steps
    (click (checkbox "Hot reload"))
    (click (button "details of Hot reload"))
    (fill (text-area "details text") "kept")
    (edit-file "main.roc" "shown: Nothing," "shown: Nothing, stars: 3.U64,")
    (edit-file "main.roc" "can_add: can_add(model) }" "can_add: can_add(model), stars: model.stars }")
    (edit-file "qml/TodoRow.qml" "Item { Layout.fillWidth: true }" "Label { text: row.modelData.title + \": \" + Todos.stars + \" stars\" }")
    (expect-visible (text "Hot reload: 3 stars"))
    (expect-checked (checkbox "Hot reload (done)"))
    (expect-visible (text "0 remaining"))
    (expect-text (text-area "details text") "kept")
    (expect-visible (button "hide details of Hot reload"))
    (click (checkbox "Hot reload (done)"))
    (expect-visible (text "1 remaining"))))

(test "hot reload that keeps the state: only the code is new"
  (steps
    (click (checkbox "Write the Qt platform (done)"))
    (expect-visible (text "2 remaining"))
    (edit-file "main.roc" "entries.count_if(|entry| !entry.done)" "entries.count_if(|entry| !entry.done) * 10")
    (expect-visible (text "20 remaining"))
    (expect-unchecked (checkbox "Write the Qt platform"))))

(test "hot reload that starts the state fresh: a new field in every todo"
  (steps
    (click (checkbox "Hot reload"))
    (fill (text-field "new todo") "Docs")
    (click (button "Add"))
    (expect-visible (checkbox "Docs"))
    (edit-file "main.roc" "todo = |id, title, description, done| { id, title, description, done }" "todo = |id, title, description, done| { id, title, description, done, stars: 0.U64 }")
    (expect-unchecked (checkbox "Hot reload"))
    (expect-absent (checkbox "Docs"))
    (expect-visible (text "1 remaining"))))
