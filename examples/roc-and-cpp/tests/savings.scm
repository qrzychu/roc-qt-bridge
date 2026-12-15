(test "Roc's numbers reach the chart, and a click on a bar comes back"
  (steps
    (expect-visible (text "year 10: 31056"))
    (wait 500)
    (click (item "bar 2"))
    (expect-visible (text "year 2: 5037"))))

(test "the chart follows the sliders"
  (steps
    (set-slider (slider "Interest") 0)
    (expect-visible (text "year 10: 24000"))
    (set-slider (slider "Years") 3)
    (expect-visible (text "year 3: 7200"))
    (expect-visible (item "bar 3"))
    (expect-absent (item "bar 4"))))
