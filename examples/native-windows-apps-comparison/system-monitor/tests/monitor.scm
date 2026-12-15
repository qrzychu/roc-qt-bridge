; The steps of the original's monitor.scm, as far as they apply here. The
; measurements are fixed: every time the app starts to measure (at the start,
; after a new interval, Resume or a tab), the next run of measurements.json comes. The list of intervals
; opens in a quarter of a second, and until then its items aren't in place.

(test "sample at an interval, pause, and sample once"
  (steps
    (expect-visible (text "CPU · 29%"))
    (expect-visible (text "2 logical processors"))
    (expect-visible (text "Memory · 8.1 GiB of 16 GiB"))
    (expect-visible (text "Disk · Read 3 MiB/s · Write 1.5 MiB/s"))
    (expect-visible (text "Samples · 2 of 60    Uptime · 1 h 30 min"))
    (expect-disabled (button "Sample once"))
    (click (combo-box "Sampling interval"))
    (wait 400)
    (click (button "250 ms"))
    (expect-visible (text "CPU · 30%"))
    (click (button "Pause"))
    (expect-visible (text "Paused"))
    (click (button "Sample once"))
    (expect-visible (text "CPU · 34%"))
    (expect-disabled (combo-box "Sampling interval"))
    (click (button "Resume"))
    (expect-visible (text "Live"))
    (expect-visible (text "CPU · 40%"))))

(test "hide one line of a chart"
  (steps
    (expect-visible (text "CPU · 29%"))
    (click (button "Read"))
    (expect-unchecked (button "Read"))
    (expect-checked (button "Write"))))

(test "sort and filter processes"
  (steps
    (expect-visible (text "CPU · 29%"))
    (click (button "Processes"))
    (expect-visible (text "3 processes sampled"))
    (expect-visible (item "1: roc.exe 4242 28% 150 MiB 900 MiB 200 300"))
    (click (button "Pause"))
    (click (button "Working set"))
    (expect-visible (item "1: System 4 1.5% 200 MiB 50 MiB 180 4000"))
    (click (button "Working set"))
    (expect-visible (item "1: explorer.exe 812 2% 90 MiB 120 MiB 60 2400"))
    (click (button "Threads"))
    (expect-visible (item "1: roc.exe 4242 28% 150 MiB 900 MiB 200 300"))
    (click (button "Handles"))
    (expect-visible (item "1: System 4 1.5% 200 MiB 50 MiB 180 4000"))
    (fill (text-field "Filter processes") "ROC")
    (expect-visible (item "1: roc.exe 4242 28% 150 MiB 900 MiB 200 300"))
    (expect-absent (text "explorer.exe"))
    ; The row gets new values, and the filter stays.
    (click (button "Sample once"))
    (expect-visible (item "1: roc.exe 4242 32% 150 MiB 900 MiB 200 300"))
    (fill (text-field "Filter processes") "812")
    (expect-visible (text "explorer.exe"))
    (expect-absent (text "roc.exe"))
    (fill (text-field "Filter processes") "")
    (expect-visible (text "System"))
    (click (button "Performance"))
    (expect-visible (text "CPU · 34%"))))
