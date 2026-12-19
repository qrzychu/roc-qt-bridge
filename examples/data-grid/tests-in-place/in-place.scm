; Run with an optimised build:
;   roc cli/roc-qt.roc -- ui-test examples/data-grid examples/data-grid/tests-in-place --opt=speed
;
; 10,000 people are a block of about 900,000 bytes in the cache, and the view
; remembers their order in a block of 80,000. No call that changes a few of
; them may ask for a block near that size: it would be a copy of the cache or
; of the view's order. This fails when something holds the state or the view's
; part while a handler runs, and in a build that is not optimised.
(test "a call that changes rows copies neither the cache nor the view's order"
  (steps
    (expect-visible (text "10000 people"))
    ; The first new row makes the blocks larger, once.
    (click (button "Add"))
    (expect-visible (text "10001 people"))
    (watch-allocations)
    (click (button "Tick"))
    (click (button "Tick"))
    (click (button "Add"))
    (expect-visible (text "10002 people"))
    (select (list-view "Rows") "Ada Abbot")
    (fill (text-field "Edit Name") "Zed Abbot")
    (key-press "Return")
    (expect-absent (text "Zed Abbot"))
    (select (list-view "Rows") "Ada Abbot 10")
    (click (button "Remove selected"))
    (expect-visible (text "10001 people"))
    (click (button "Next"))
    (expect-visible (text "Page 2 of 501"))
    (click (button "Tick"))
    (expect-allocations-below 65536)))

; The check itself: sorting by another column goes over all rows, and that is seen.
(test "sorting all rows anew is a large block"
  (steps
    (expect-visible (text "10000 people"))
    (watch-allocations)
    (click (button "Age"))
    (expect-visible (button "Age, first to last"))
    (expect-allocations-from 80000)))
