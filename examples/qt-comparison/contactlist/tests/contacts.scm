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

; Only the rows that changed reach the view: the others keep their delegates,
; and with them what the delegate itself knows, like being open.
(test "an open contact stays open when another one moves past it"
  (steps
    (click (button "Grant Crawford"))
    (expect-checked (button "Grant Crawford"))
    (hold (button "Angel Hogan"))
    (click (button "Edit..."))
    (fill (text-field "Full Name") "Zoe Hogan")
    (click (button "OK"))
    (expect-visible (button "Zoe Hogan"))
    (expect-checked (button "Grant Crawford"))
    (expect-unchecked (button "Gretchen Little"))))

; The list is a QtList, and a contact that is sorted in again is moved, not
; taken out and put in: it keeps its delegate, so it is still open.
(test "a contact that moves stays open"
  (steps
    (click (button "Angel Hogan"))
    (expect-checked (button "Angel Hogan"))
    (hold (button "Angel Hogan"))
    (click (button "Edit..."))
    (fill (text-field "Full Name") "Zoe Hogan")
    (click (button "OK"))
    (expect-visible (button "Zoe Hogan"))
    (expect-checked (button "Zoe Hogan"))
    (expect-unchecked (button "Felicia Patton"))))

(test "hot reload keeps the contacts, and the list still follows"
  (steps
    (click (button "+"))
    (fill (text-field "Full Name") "Bob Ross")
    (fill (text-field "Address") "Canvas Road 1")
    (fill (text-field "City") "Muncie")
    (fill (text-field "Number") "0311 1")
    (click (button "OK"))
    (expect-visible (button "Bob Ross"))
    (edit-file "main.roc" "{ items: list }" "{ items: list.map(|c| { ..c, fullName: \"${c.fullName}!\" }) }")
    ; Only the new code adds the "!". A fresh app has no Bob Ross.
    (expect-visible (button "Bob Ross!"))
    (expect-visible (button "Angel Hogan!"))
    (hold (button "Felicia Patton!"))
    (click (button "Remove"))
    (expect-absent (button "Felicia Patton!"))
    (expect-visible (button "Bob Ross!"))))

; The list model keeps a row as bytes and makes a Qt value of it when QML asks.
; Stephanie's row is not sent again after this reload (only Angel's differs),
; so "Edit..." reads what the model took from the old code, after that code
; was unloaded. Her address is a text of 26 bytes written in main.roc: Roc
; keeps such a text in the app's DLL, not in a block of its own.
(test "a row taken before a hot reload is read after it"
  (steps
    (edit-file "main.roc" "{ items: list }" "{ items: list.map(|c| if c.fullName == \"Angel Hogan\" { { ..c, fullName: \"Angel Hogan!\" } } else { c }) }")
    (expect-visible (button "Angel Hogan!"))
    (hold (button "Stephanie Moss"))
    (click (button "Edit..."))
    (expect-text (text-field "Full Name") "Stephanie Moss")
    (expect-text (text-field "Address") "Piazza Trieste e Trento 77")
    (expect-text (text-field "City") "Roata Chiusani")))
