(test "first look"
  (steps
    (expect-visible (text "10000 people"))
    (click (button "Add"))
    (click (button "Add"))
    (select (list-view "Rows") "Ada Abbot")
    (expect-selection (list-view "Rows") "Ada Abbot")
    (fill (text-field "Edit Name") "Zed Abbot")
    (key-press "Return")
    (show)
    (expect-list-rows (list-view "Rows") "x")
    ))
