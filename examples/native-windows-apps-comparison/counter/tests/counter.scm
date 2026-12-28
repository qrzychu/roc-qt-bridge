(test "counter increments, decrements and resets"
  (setup (window-size 420 236))
  (steps
    (expect-visible (text "Count: 0"))
    (click (button "Increase"))
    (click (button "Increase"))
    (expect-visible (text "Count: 2"))
    (click (button "Decrease"))
    (expect-visible (text "Count: 1"))
    (click (button "Decrease"))
    (click (button "Decrease"))
    (expect-visible (text "Count: -1"))
    (click (button "Reset"))
    (expect-visible (text "Count: 0"))))

(test "a message that isn't one of the slots is logged and changes nothing"
  (steps
    (click (button "Increase"))
    (send "Counter" "Explode")
    (expect-log "[Counter] bad message")
    (expect-log "Explode")
    (expect-visible (text "Count: 1"))))
