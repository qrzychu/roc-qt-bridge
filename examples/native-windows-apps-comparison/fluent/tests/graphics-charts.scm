; The steps of the original's graphics-charts.scm, and the canvas of its
; gallery.scm.

(test "the canvas, and numbers per locale"
  (setup (window-size 1120 740))
  (steps
    (select (combo-box "Mode") "light")
    (select (combo-box "Theme") "iris")
    (select (list-box "Categories") "graphics")
    (expect-visible (text "Selected: Tokens — Palette & Type (42 tokens)"))
    (click (button "Controls"))
    (expect-visible (text "Selected: Controls — Fluent 2 UI (36 widgets)"))
    (click (button "Zoom 1.5x"))
    (expect-visible (text "Viewport: 1.50x · Pan (-90, -36)"))
    (click (button "Reset view"))
    (expect-visible (text "Viewport: 1.00x · Pan (0, 0)"))
    (expect-visible (text "Compact: 1.5M · Currency: $84,250.75"))
    (select (combo-box "Format locale") "de-DE")
    (expect-visible (text "Compact: 1,5M · Currency: 84.250,75 €"))
    (expect-visible (text "Render Throughput (LineChart)"))
    (expect-visible (text "Controls vs Specs (BarChart)"))
    (expect-visible (text "Platform Mix (DonutChart)"))
    (select (combo-box "Mode") "dark")
    (expect-status "Category: Graphics & Surfaces" "Theme: Iris" "Mode: Dark" "Backdrop: Mica")))
