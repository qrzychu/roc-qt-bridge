; What the original's tests don't cover.
(test "pointing at a sample, a stage and a region names it"
  (setup (window-size 1000 760))
  (steps
    (hover (test-id "series-chart") 500 500)
    (expect-visible (text "Sample #6,000 · 69.6 (+17.6)"))
    (select (tabs "Views") "graph")
    (hover (test-id "graph") 361 300)
    (expect-visible (text "Pointing at Parser"))
    (click (item "Codegen"))
    (expect-visible (text "Selected stage: Codegen"))
    (select (tabs "Views") "regions")
    (hover (item "Glenrock, 830 mm") 500 500)
    (expect-visible (text "Pointing at Glenrock"))))

(test "a box selects the regions in it, and the keys in the table move on"
  (setup (window-size 1000 760))
  (steps
    (select (tabs "Views") "regions")
    (shift-drag (test-id "map") 250 250 750 750 6)
    (expect-visible (text "Box selected 2 region(s)"))
    (expect-row-selected (list-view "Regions") "106")
    (expect-row-selected (list-view "Regions") "107")
    (select-row (list-view "Regions") "111")
    (key-press (list-view "Regions") "ArrowDown")
    (expect-visible (text "Selected region: Longmarsh, 760 mm"))
    (key-press (list-view "Regions") "Return")
    (expect-absent (text "Map: Zoom 1.00x, pan 0, 0"))
    (key-press (test-id "map") "Escape")
    (expect-visible (text "Selected region: none"))))
