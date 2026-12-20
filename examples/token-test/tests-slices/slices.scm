; EXPERIMENT (tokens-research): what a list that is a part of another list's
; block keeps. `drop_first` and `drop_last` give such a list: the rows that
; went are still in the block, and are freed with it. The block goes when the
; list is next copied, here by adding a row.
(test "a row taken out with drop_first is freed when the list is next copied"
  (steps
    (click (button "Add 3"))
    (click (button "Slice first"))
    (expect-visible (text "items: 2 3"))
    (wait 200)
    (expect-tokens-now "1 2 3")
    (expect-tokens-gone-now "")
    (click (button "Add 1"))
    (expect-visible (text "items: 2 3 4"))
    (expect-tokens "2 3 4")
    (expect-tokens-gone "1")))

(test "a row taken out with drop_last is freed when the list is next copied"
  (steps
    (click (button "Add 3"))
    (click (button "Slice last"))
    (expect-visible (text "items: 1 2"))
    (wait 200)
    (expect-tokens-now "1 2 3")
    (expect-tokens-gone-now "")
    ; `set` can't change such a list where it is either.
    (click (button "Rename first"))
    (expect-tokens "1 2")
    (expect-tokens-gone "3")))
