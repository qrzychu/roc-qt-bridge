(test "a changed row is shown, and the others stay"
  (steps
    (click (button "Bump first"))
    (expect-visible (button "Row 0: 1"))
    (click (button "Bump first"))
    (expect-visible (button "Row 0: 2"))
    (expect-list-rows (list-view "Rows") "Row 0" "Row 1" "Row 2" "Row 3" "Row 4")))

(test "rows come, go and move"
  (steps
    (click (button "Add"))
    (expect-visible (text "6 rows"))
    (expect-list-rows (list-view "Rows") "Row 5" "Row 0" "Row 1" "Row 2" "Row 3" "Row 4")
    (click (button "Remove second"))
    (expect-list-rows (list-view "Rows") "Row 5" "Row 1" "Row 2" "Row 3" "Row 4")
    (click (button "First down"))
    (expect-list-rows (list-view "Rows") "Row 1" "Row 5" "Row 2" "Row 3" "Row 4")
    (click (button "Bump first"))
    (expect-visible (button "Row 1: 1"))))

; Being pressed in is the delegate's own. A row that is moved takes it along.
(test "a row that moves keeps its delegate"
  (steps
    (click (button "Row 0: 0"))
    (expect-checked (button "Row 0: 0"))
    (click (button "First down"))
    (expect-list-rows (list-view "Rows") "Row 1" "Row 0" "Row 2" "Row 3" "Row 4")
    (expect-checked (button "Row 0: 0"))
    (expect-unchecked (button "Row 1: 0"))))

; The threshold is 8 here. One move is sent as a move. Nine in one call are not
; sent at all: QML gets all rows, which are the right ones, and the delegates
; stay where they are. So the fourth one, still pressed in, now shows row 1.
(test "more changes in one call than the threshold: all rows are sent"
  (steps
    (click (button "Row 0: 0"))
    (click (button "Shift 1"))
    (expect-list-rows (list-view "Rows") "Row 1" "Row 2" "Row 3" "Row 0" "Row 4")
    (expect-checked (button "Row 0: 0"))
    (click (button "Shift 9"))
    (expect-list-rows (list-view "Rows") "Row 2" "Row 3" "Row 0" "Row 1" "Row 4")
    (expect-checked (button "Row 1: 0"))
    (expect-unchecked (button "Row 0: 0"))
    (click (button "First down"))
    (expect-list-rows (list-view "Rows") "Row 3" "Row 2" "Row 0" "Row 1" "Row 4")))

; The rows start in the order of their titles. A new one goes where its title
; belongs, and one with a new title moves there: a move, so it keeps its delegate.
(test "a list kept in order: a new row is sorted in, and a renamed one moves"
  (steps
    (click (button "Insert Row 25"))
    (expect-list-rows (list-view "Rows") "Row 0" "Row 1" "Row 2" "Row 25" "Row 3" "Row 4")
    (click (button "Row 0: 0"))
    (expect-checked (button "Row 0: 0"))
    (click (button "Rename first to Row 35"))
    (expect-list-rows (list-view "Rows") "Row 1" "Row 2" "Row 25" "Row 3" "Row 35" "Row 4")
    (expect-checked (button "Row 35: 0"))
    (expect-unchecked (button "Row 1: 0"))))

(test "after an error the object keeps the state it had, and QML shows it"
  (steps
    (click (button "Bump and fail"))
    (expect-visible (button "Row 0: 0"))
    (click (button "Bump row 99"))
    (click (button "Bump first"))
    (expect-visible (button "Row 0: 1"))
    (expect-visible (text "5 rows"))
    (expect-list-rows (list-view "Rows") "Row 0" "Row 1" "Row 2" "Row 3" "Row 4")
    (click (button "Remove second"))
    (expect-list-rows (list-view "Rows") "Row 0" "Row 2" "Row 3" "Row 4")))

(test "a long list"
  (steps
    (click (button "Fill"))
    (expect-visible (text "10000 rows"))
    (click (button "Add"))
    (expect-visible (text "10001 rows"))
    (expect-visible (button "Row 10000: 0"))
    (click (button "Bump first"))
    (expect-visible (button "Row 10000: 1"))))

(test "hot reload keeps the rows, and the list still follows"
  (steps
    (click (button "Add"))
    (click (button "Bump first"))
    (expect-visible (button "Row 5: 1"))
    (edit-file "main.roc" "count: model.rows.len() }" "count: model.rows.len() + 100 }")
    ; Only the new code adds 100, and only the old state has row 5.
    (expect-visible (text "106 rows"))
    (expect-list-rows (list-view "Rows") "Row 5" "Row 0" "Row 1" "Row 2" "Row 3" "Row 4")
    (click (button "Bump first"))
    (expect-visible (button "Row 5: 2"))
    ; The threshold came through the reload too: nine moves are still too many,
    ; so the first delegate stays the first.
    (click (button "Row 5: 2"))
    (click (button "Shift 1"))
    (expect-list-rows (list-view "Rows") "Row 0" "Row 1" "Row 2" "Row 5" "Row 3" "Row 4")
    (expect-checked (button "Row 5: 2"))
    (click (button "Shift 9"))
    (expect-list-rows (list-view "Rows") "Row 1" "Row 2" "Row 5" "Row 0" "Row 3" "Row 4")
    (expect-checked (button "Row 0: 0"))))
