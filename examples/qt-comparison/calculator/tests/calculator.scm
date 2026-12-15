; The same tests run on the Roc and the C++ version.

(test "a sum of fractions"
  (steps
    (click (button "."))
    (click (button "5"))
    (click (button "+"))
    (click (button "."))
    (click (button "2"))
    (click (button "5"))
    (click (button "-"))
    (expect-text (text-field "display") "0.75")
    (click (button "1"))
    (click (button "="))
    (expect-text (text-field "display") "-0.25")))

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

(test "memory, and typing over mistakes"
  (steps
    (click (button "0"))
    (click (button "7"))
    (expect-text (text-field "display") "7")
    (click (button "MS"))
    (click (button "5"))
    (click (button "6"))
    (click (button "Backspace"))
    (click (button "M+"))
    (click (button "Clear All"))
    (expect-text (text-field "display") "0")
    (click (button "MR"))
    (expect-text (text-field "display") "12")
    (click (button "x²"))
    (expect-text (text-field "display") "144")
    (click (button "Sqrt"))
    (expect-text (text-field "display") "12")
    (click (button "±"))
    (click (button "Sqrt"))
    (expect-text (text-field "display") "####")))
