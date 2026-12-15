; The original's test without saving and printing.
(test "analytics tab mounts all six charts with interactive legend and toggleable data table"
  (setup (window-size 1000 760))
  (steps
    (select (tabs "Views") "analytics")
    (expect-visible (text "Quarterly telemetry"))
    (expect-visible (text "Stacked capacity"))
    (expect-visible (text "Regional throughput"))
    (expect-visible (text "Latency histogram"))
    (expect-visible (text "Throughput vs latency"))
    (expect-visible (text "Weekday load matrix"))
    (click (button "Show data table"))
    (expect-visible (button "Hide data table"))
    (select-row (list-view "Telemetry table") "0")
    (expect-row-selected (list-view "Telemetry table") "0")
    (click (button "Hide data table"))
    (expect-visible (button "Show data table"))
    (toggle (checkbox "Queue depth"))
    (expect-unchecked (checkbox "Queue depth"))))
