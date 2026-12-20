; The steps of the original's collections-dnd-pinning.scm and the collections of
; its gallery.scm. The original leaves out the export's file dialog; the last test, ours, has it.

(test "lists, trees and sorting"
  (setup (window-size 1120 740))
  (steps
    (select (list-box "Categories") "collections")
    (select (list-box "Pinned palettes") "forest")
    (expect-selection (list-box "Pinned palettes") "forest")
    (expect-visible (button "Colors.roc"))
    (click (button "Collapse Tokens"))
    (expect-absent (button "Colors.roc"))
    (click (button "Expand Tokens"))
    (expect-visible (button "Colors.roc"))
    (select (list-box "Control catalog") "info-bar")
    (click (button "Control"))
    (expect-visible (button "Control, ascending"))
    (click (button "Control, ascending"))
    (expect-visible (button "Control, descending"))
    (expect-selection (list-box "Control catalog") "info-bar")
    (click (button "Control, descending"))
    (expect-visible (button "Control"))))

(test "a score is edited in the table, and checked"
  (setup (window-size 1120 1000))
  (steps
    (select (list-box "Categories") "collections")
    (expect-visible (text "Average score 80.0"))
    (fill (text-field "Fluent Tabs score") "95")
    (key-press "Return")
    (expect-text (text-field "Fluent Tabs score") "95")
    (expect-visible (text "Average score 82.2"))
    (fill (text-field "Data Grid score") "140")
    (key-press "Return")
    (expect-visible (text "Score must be between 0 and 100"))
    (expect-visible (text "Average score 82.2"))
    (click (button "Score"))
    (expect-visible (button "Score, ascending"))
    (expect-text (text-field "Data Grid score") "140")))

(test "rows are dragged, and a flyout opens"
  (setup (window-size 1120 740))
  (steps
    (select (list-box "Categories") "collections")
    (scroll-to (text "Queue order: default > iris > forest > amber"))
    (drag (item "drag amber") (item "drag default"))
    (expect-visible (text "Queue order: amber > default > iris > forest"))
    (expect-visible (text "Moved amber to the place of default."))
    (click (button "Move amber down"))
    (expect-visible (text "Queue order: default > amber > iris > forest"))
    (expect-visible (text "Flyout: Closed"))
    (click (button "Open anchored flyout"))
    (expect-visible (text "Flyout: Open"))
    (key-press "Escape")
    (expect-visible (text "Flyout: Closed"))))

(test "the metrics are exported"
  (setup (window-size 1120 740))
  (steps
    (select (list-box "Categories") "collections")
    (scroll-to (button "Export CSV..."))
    (click (button "Export CSV..."))
    (save-file-at "metrics.csv")
    (expect-visible (text "Saved 5 rows."))
    (expect-file "metrics.csv" "Component,Category,Score,Coverage,Health\nFluent Button,Input,96,98%,Excellent\nFluent Tabs,Navigation,84,92%,Good\nData Grid,Collections,71,87%,Good\nDate Picker,Pickers,58,79%,Needs work\nContent Dialog,Overlays,91,95%,Excellent\n")))
