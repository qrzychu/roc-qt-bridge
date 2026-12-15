(test "the price follows the country and the interval"
  (steps
    (click (button "Germany"))
    (expect-visible (text "price 80"))
    (click (radio-button "Quarterly"))
    (expect-visible (text "price 72"))
    (click (button "Norway"))
    (expect-visible (text "price 90"))
    (click (radio-button "Yearly"))
    (expect-visible (text "price 60"))))

(test "it is only valid from 13"
  (steps
    (click (button "Finland"))
    (expect-disabled (text "price 80"))
    (fill (spin-box "Age") "12")
    (key-press "Return")
    (expect-disabled (text "price 80"))
    (fill (spin-box "Age") "13")
    (key-press "Return")
    (expect-enabled (text "price 80"))))
