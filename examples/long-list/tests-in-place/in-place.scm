; Run with an optimised build:
;   roc cli/roc-qt.roc -- ui-test examples/long-list examples/long-list/tests-in-place --opt=speed
;
; 10,000 rows are a block of 400,000 bytes. No call after "Fill" may ask for a
; block near that size: it would be a copy of the list, or all of its rows
; encoded. This fails when something holds the state while a handler runs (the
; platform, or a part of the props that keeps the list), and in a build that is
; not optimised.
(test "a call that changes a long list does not copy it"
  (steps
    (click (button "Fill"))
    (expect-visible (text "10000 rows"))
    ; The first row that is added makes the list's block larger, once.
    (click (button "Add"))
    (expect-visible (text "10001 rows"))
    (watch-allocations)
    (click (button "Bump first"))
    (expect-visible (button "Row 10000: 1"))
    (click (button "First down"))
    (click (button "Remove second"))
    (expect-visible (text "10000 rows"))
    (click (button "Add"))
    (click (button "Shift 1"))
    (click (button "Bump and fail"))
    (expect-visible (text "10001 rows"))
    (expect-allocations-below 65536)))

; Roc takes out the first row of a list by letting the list start one row
; further into its block, and it can't make such a list longer, or take a row
; out of its middle, where it is. So after "Remove first" the next row that
; came or went copied all rows, until QtList.remove stopped using that. The
; last row is here too, though taking it out never did this.
(test "taking out the first or the last row does not make the next change copy the list"
  (steps
    (click (button "Fill"))
    (expect-visible (text "10000 rows"))
    (click (button "Add"))
    (expect-visible (text "10001 rows"))
    (watch-allocations)
    (click (button "Remove first"))
    (click (button "Add"))
    (click (button "Remove first"))
    (click (button "Remove second"))
    (click (button "Remove last"))
    (click (button "Add"))
    (click (button "Remove last"))
    (click (button "Remove second"))
    (click (button "Remove first"))
    (click (button "Remove first"))
    (click (button "Bump first"))
    (click (button "First down"))
    (click (button "Add"))
    (expect-visible (text "9996 rows"))
    (expect-allocations-below 65536)))

; The check itself: after nine moves all rows are sent, and that is seen.
(test "sending all rows is a large block"
  (steps
    (click (button "Fill"))
    (expect-visible (text "10000 rows"))
    (watch-allocations)
    (click (button "Shift 9"))
    (click (button "Bump first"))
    (expect-visible (button "Row 1: 1"))
    (expect-allocations-from 400000)))
