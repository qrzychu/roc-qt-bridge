(test "0.1 + 0.2 - 0.3 is 0"
  (steps
    (click (button "."))
    (click (button "1"))
    (click (button "+"))
    (click (button "."))
    (click (button "2"))
    (click (button "-"))
    (expect-text (text-field "display") "0.3")
    (click (button "."))
    (click (button "3"))
    (click (button "="))
    (expect-text (text-field "display") "0")))

(test "the product comes before the sum"
  (steps
    (click (button "1"))
    (click (button "+"))
    (click (button "2"))
    (click (button "×"))
    (click (button "3"))
    (click (button "="))
    (expect-text (text-field "display") "7")
    (click (button "÷"))
    (click (button "0"))
    (click (button "="))
    (expect-text (text-field "display") "####")
    (click (button "8"))
    (expect-text (text-field "display") "8")))
