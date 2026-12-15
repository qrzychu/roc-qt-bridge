(test "a new contact goes where its name belongs"
  (steps
    (click (button "+"))
    (fill (text-field "Full Name") "Bob Ross")
    (fill (text-field "Address") "Canvas Road 1")
    (fill (text-field "City") "Muncie")
    (fill (text-field "Number") "0311 1")
    (click (button "OK"))
    (expect-visible (button "Bob Ross"))
    (expect-visible (text "B"))))

(test "a contact with a new name moves to its new place"
  (steps
    (hold (button "Angel Hogan"))
    (click (button "Edit..."))
    (expect-text (text-field "City") "Clearwater")
    (fill (text-field "Full Name") "Gil Hogan")
    (click (button "OK"))
    (expect-visible (button "Gil Hogan"))
    (expect-absent (text "A"))))

(test "a contact can be removed"
  (steps
    (hold (button "Felicia Patton"))
    (click (button "Remove"))
    (expect-absent (button "Felicia Patton"))
    (expect-absent (text "F"))))
