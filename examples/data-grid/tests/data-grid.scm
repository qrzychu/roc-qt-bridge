; "zoe quill" finds 19 of the 10,000 people: Zoe Quill, and Zoe Quill 2 to 19.
; A list check reads every row the view has, so most tests search first.
(test "a click on a header sorts, and another one turns the order around"
  (steps
    (expect-visible (text "10000 people"))
    (expect-visible (button "Name, first to last"))
    (fill (text-field "Search") "zoe quill")
    (expect-visible (text "19 found"))
    (click (button "Id"))
    (expect-visible (button "Id, first to last"))
    (expect-list-rows (list-view "Rows") "Zoe Quill" "Zoe Quill 2" "Zoe Quill 3" "Zoe Quill 4" "Zoe Quill 5" "Zoe Quill 6" "Zoe Quill 7" "Zoe Quill 8" "Zoe Quill 9" "Zoe Quill 10" "Zoe Quill 11" "Zoe Quill 12" "Zoe Quill 13" "Zoe Quill 14" "Zoe Quill 15" "Zoe Quill 16" "Zoe Quill 17" "Zoe Quill 18" "Zoe Quill 19")
    (click (button "Id, first to last"))
    (expect-visible (button "Id, last to first"))
    (expect-list-rows (list-view "Rows") "Zoe Quill 19" "Zoe Quill 18" "Zoe Quill 17" "Zoe Quill 16" "Zoe Quill 15" "Zoe Quill 14" "Zoe Quill 13" "Zoe Quill 12" "Zoe Quill 11" "Zoe Quill 10" "Zoe Quill 9" "Zoe Quill 8" "Zoe Quill 7" "Zoe Quill 6" "Zoe Quill 5" "Zoe Quill 4" "Zoe Quill 3" "Zoe Quill 2" "Zoe Quill")
    (click (button "Age"))
    (expect-visible (button "Age, first to last"))
    ; The same age: in the order of the cache.
    (expect-list-rows (list-view "Rows") "Zoe Quill 3" "Zoe Quill 6" "Zoe Quill 9" "Zoe Quill 12" "Zoe Quill 15" "Zoe Quill 18" "Zoe Quill 2" "Zoe Quill 5" "Zoe Quill 8" "Zoe Quill 11" "Zoe Quill 14" "Zoe Quill 17" "Zoe Quill" "Zoe Quill 4" "Zoe Quill 7" "Zoe Quill 10" "Zoe Quill 13" "Zoe Quill 16" "Zoe Quill 19")))

(test "the search field filters by name and city, capital or not"
  (steps
    (fill (text-field "Search") "ZOE QUILL 1")
    (expect-visible (text "10 found"))
    (expect-list-rows (list-view "Rows") "Zoe Quill 10" "Zoe Quill 11" "Zoe Quill 12" "Zoe Quill 13" "Zoe Quill 14" "Zoe Quill 15" "Zoe Quill 16" "Zoe Quill 17" "Zoe Quill 18" "Zoe Quill 19")
    (fill (text-field "Search") "nobody")
    (expect-visible (text "0 found"))
    (expect-list-rows (list-view "Rows"))
    (fill (text-field "Search") "lund")
    (expect-visible (text "833 found"))
    (fill (text-field "Search") "")
    (expect-visible (text "10000 found"))))

; No pages: the list has all 10,000 rows, and scrolls to the last one. Sorted
; by id, that is person 9999, Pia Evans 20.
(test "all rows are in the list, and it scrolls to the last one"
  (steps
    (expect-visible (text "10000 found"))
    (click (button "Id"))
    (expect-visible (button "Id, first to last"))
    (select (list-view "Rows") "Pia Evans 20")
    ; The selected row shows its name in a field to edit it in.
    (expect-text (text-field "Edit Name") "Pia Evans 20")
    (click (button "Id, first to last"))
    (expect-visible (button "Id, last to first"))
    (expect-text (text-field "Edit Name") "Pia Evans 20")))

; The selection is the person's id in Roc, not a row number.
(test "the selected row stays selected when it is sorted or filtered"
  (steps
    (fill (text-field "Search") "zoe quill")
    (select (list-view "Rows") "Zoe Quill 5")
    (expect-selection (list-view "Rows") "Zoe Quill 5")
    (click (button "Age"))
    (expect-selection (list-view "Rows") "Zoe Quill 5")
    (click (button "Age, first to last"))
    (expect-selection (list-view "Rows") "Zoe Quill 5")
    (fill (text-field "Search") "zoe quill 1")
    (expect-selection (list-view "Rows") "")
    (fill (text-field "Search") "zoe quill 5")
    (expect-list-rows (list-view "Rows") "Zoe Quill 5")
    (expect-selection (list-view "Rows") "Zoe Quill 5")))

; The selected row has fields to type in. A new name goes to Roc, which sorts
; the row in again: it moves, and is still the selected one.
(test "a row is edited where it is, and moves to its new place"
  (steps
    (fill (text-field "Search") "zoe quill")
    (select (list-view "Rows") "Zoe Quill 3")
    (fill (text-field "Edit Name") "Zoe Quill 15b")
    (key-press "Return")
    (expect-list-rows (list-view "Rows") "Zoe Quill" "Zoe Quill 10" "Zoe Quill 11" "Zoe Quill 12" "Zoe Quill 13" "Zoe Quill 14" "Zoe Quill 15" "Zoe Quill 15b" "Zoe Quill 16" "Zoe Quill 17" "Zoe Quill 18" "Zoe Quill 19" "Zoe Quill 2" "Zoe Quill 4" "Zoe Quill 5" "Zoe Quill 6" "Zoe Quill 7" "Zoe Quill 8" "Zoe Quill 9")
    (expect-selection (list-view "Rows") "Zoe Quill 15b")
    (fill (text-field "Edit City") "Zug")
    (key-press "Return")
    (expect-text (text-field "Edit City") "Zug")
    ; A name that the search doesn't find: the row goes.
    (fill (text-field "Edit Name") "Somebody Else")
    (key-press "Return")
    (expect-visible (text "18 found"))
    (expect-absent (text "Zoe Quill 15b"))
    (fill (text-field "Search") "zug")
    (expect-list-rows (list-view "Rows") "Somebody Else")
    (expect-selection (list-view "Rows") "Somebody Else")))

(test "rows come and go, and a list that is loaded again changes only what differs"
  (steps
    (click (button "Add"))
    (expect-visible (text "10001 people"))
    (expect-visible (text "10001 found"))
    (fill (text-field "Search") "aaron")
    (expect-list-rows (list-view "Rows") "Aaron Aardvark")
    (fill (text-field "Search") "ada abbot 1")
    (expect-list-rows (list-view "Rows") "Ada Abbot 10" "Ada Abbot 11" "Ada Abbot 12" "Ada Abbot 13" "Ada Abbot 14" "Ada Abbot 15" "Ada Abbot 16" "Ada Abbot 17" "Ada Abbot 18" "Ada Abbot 19")
    (select (list-view "Rows") "Ada Abbot 10")
    (click (button "Remove selected"))
    (expect-visible (text "10000 people"))
    (expect-disabled (button "Remove selected"))
    (expect-list-rows (list-view "Rows") "Ada Abbot 11" "Ada Abbot 12" "Ada Abbot 13" "Ada Abbot 14" "Ada Abbot 15" "Ada Abbot 16" "Ada Abbot 17" "Ada Abbot 18" "Ada Abbot 19")
    ; The list as a server would send it again: person 3 is gone, one is new,
    ; and four moved to Zug. The selected row keeps its delegate.
    (fill (text-field "Search") "ada abbot 2")
    (select (list-view "Rows") "Ada Abbot 2")
    (click (button "Load again"))
    (expect-visible (text "10000 people"))
    (expect-selection (list-view "Rows") "Ada Abbot 2")
    (fill (text-field "Search") "zug")
    (expect-visible (text "4 found"))
    (fill (text-field "Search") "aaron")
    (expect-visible (text "2 found"))))

; "Tick" is what the switch does ten times a second: ten people get another
; score, of whom one is the next by id, so that a test knows who: Ada Abbot,
; from 0 to 125.
(test "live updates change rows and move them"
  (steps
    (fill (text-field "Search") "ada abbot")
    (click (button "Score"))
    (expect-visible (button "Score, first to last"))
    (expect-list-rows (list-view "Rows") "Ada Abbot" "Ada Abbot 9" "Ada Abbot 17" "Ada Abbot 8" "Ada Abbot 16" "Ada Abbot 7" "Ada Abbot 15" "Ada Abbot 6" "Ada Abbot 14" "Ada Abbot 5" "Ada Abbot 13" "Ada Abbot 4" "Ada Abbot 12" "Ada Abbot 20" "Ada Abbot 3" "Ada Abbot 11" "Ada Abbot 19" "Ada Abbot 2" "Ada Abbot 10" "Ada Abbot 18")
    ; Pressed in is the delegate's own: it shows which rows kept theirs.
    (select (list-view "Rows") "Ada Abbot")
    ; Ada Abbot's score is 125 now: she moves down two rows.
    (click (button "Tick"))
    (expect-visible (text "1 updates"))
    (expect-list-rows (list-view "Rows") "Ada Abbot 9" "Ada Abbot 17" "Ada Abbot" "Ada Abbot 8" "Ada Abbot 16" "Ada Abbot 7" "Ada Abbot 15" "Ada Abbot 6" "Ada Abbot 14" "Ada Abbot 5" "Ada Abbot 13" "Ada Abbot 4" "Ada Abbot 12" "Ada Abbot 20" "Ada Abbot 3" "Ada Abbot 11" "Ada Abbot 19" "Ada Abbot 2" "Ada Abbot 10" "Ada Abbot 18")
    (expect-selection (list-view "Rows") "Ada Abbot")
    (expect-visible (text "20 found"))
    (toggle (toggle-switch "Live updates"))
    (wait 400)
    (toggle (toggle-switch "Live updates"))
    (expect-absent (text "1 updates"))
    (expect-visible (text "20 found"))))

(test "hot reload keeps the people, the view and the selection"
  (steps
    (fill (text-field "Search") "zoe quill")
    (click (button "Id"))
    (click (button "Id, first to last"))
    (select (list-view "Rows") "Zoe Quill 3")
    (fill (text-field "Edit Name") "Zoe Quill 99")
    (key-press "Return")
    (expect-list-rows (list-view "Rows") "Zoe Quill 19" "Zoe Quill 18" "Zoe Quill 17" "Zoe Quill 16" "Zoe Quill 15" "Zoe Quill 14" "Zoe Quill 13" "Zoe Quill 12" "Zoe Quill 11" "Zoe Quill 10" "Zoe Quill 9" "Zoe Quill 8" "Zoe Quill 7" "Zoe Quill 6" "Zoe Quill 5" "Zoe Quill 4" "Zoe Quill 99" "Zoe Quill 2" "Zoe Quill")
    (edit-file "main.roc" "count: model.people.len()," "count: model.people.len() + 100,")
    ; Only the new code adds 100, and only the old state has the new name, the
    ; search, the order and the selection.
    (expect-visible (text "10100 people"))
    (expect-visible (button "Id, last to first"))
    (expect-list-rows (list-view "Rows") "Zoe Quill 19" "Zoe Quill 18" "Zoe Quill 17" "Zoe Quill 16" "Zoe Quill 15" "Zoe Quill 14" "Zoe Quill 13" "Zoe Quill 12" "Zoe Quill 11" "Zoe Quill 10" "Zoe Quill 9" "Zoe Quill 8" "Zoe Quill 7" "Zoe Quill 6" "Zoe Quill 5" "Zoe Quill 4" "Zoe Quill 99" "Zoe Quill 2" "Zoe Quill")
    (expect-selection (list-view "Rows") "Zoe Quill 99")
    ; And the view still follows single changes.
    (click (button "Remove selected"))
    (expect-list-rows (list-view "Rows") "Zoe Quill 19" "Zoe Quill 18" "Zoe Quill 17" "Zoe Quill 16" "Zoe Quill 15" "Zoe Quill 14" "Zoe Quill 13" "Zoe Quill 12" "Zoe Quill 11" "Zoe Quill 10" "Zoe Quill 9" "Zoe Quill 8" "Zoe Quill 7" "Zoe Quill 6" "Zoe Quill 5" "Zoe Quill 4" "Zoe Quill 2" "Zoe Quill")
    (expect-visible (text "18 found"))))
