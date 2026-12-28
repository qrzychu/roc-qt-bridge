; roc cli/roc-qt.roc -- ui-test examples/pin-lock
; The rules are in Lock.roc, an opaque type; QML only sees status, tries_left and note.
(test "the right PIN opens the lock, and it closes again"
  (steps
    (expect-visible (text "Status: Closed"))
    (expect-visible (text "Tries left: 3"))
    (fill (text-field "PIN") "1234")
    (click (button "Open"))
    (expect-visible (text "Status: Open"))
    (click (button "Close"))
    (expect-visible (text "Status: Closed"))))

(test "a wrong PIN uses up a try, and the right one forgives it"
  (steps
    (fill (text-field "PIN") "0000")
    (click (button "Open"))
    (expect-visible (text "Wrong PIN"))
    (expect-visible (text "Tries left: 2"))
    (fill (text-field "PIN") "1234")
    (click (button "Open"))
    (expect-visible (text "Status: Open"))
    (click (button "Close"))
    (expect-visible (text "Tries left: 3"))))

(test "three wrong PINs block the lock"
  (steps
    (fill (text-field "PIN") "1")
    (click (button "Open"))
    (fill (text-field "PIN") "2")
    (click (button "Open"))
    (fill (text-field "PIN") "3")
    (click (button "Open"))
    (expect-visible (text "Status: Blocked"))
    (expect-visible (text "Too many wrong PINs"))
    (expect-disabled (button "Open"))
    (expect-disabled (text-field "PIN"))))

(test "the PIN only changes while the lock is open"
  (steps
    (fill (text-field "PIN") "5678")
    (click (button "Change PIN"))
    (expect-visible (text "Open the lock first"))
    (fill (text-field "PIN") "1234")
    (click (button "Open"))
    (fill (text-field "PIN") "56")
    (click (button "Change PIN"))
    (expect-visible (text "A PIN is 4 to 8 digits"))
    (fill (text-field "PIN") "5678")
    (click (button "Change PIN"))
    (expect-visible (text "PIN changed"))
    (click (button "Close"))
    (fill (text-field "PIN") "1234")
    (click (button "Open"))
    (expect-visible (text "Wrong PIN"))
    (fill (text-field "PIN") "5678")
    (click (button "Open"))
    (expect-visible (text "Status: Open"))))
