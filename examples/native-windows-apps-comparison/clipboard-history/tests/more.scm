; clipboard-history.scm is the original's, unchanged.

(test "search, and a copy that was there already"
  (steps
    (set-clipboard-text "Release checklist")
    (set-clipboard-text "Second note")
    (fill (text-field "Search clipboard history") "RELEASE")
    (expect-list-rows (list-view "Captured clipboard items") "clip-1")
    (expect-text (text-area "Copied text") "Release checklist")
    (fill (text-field "Search clipboard history") "")
    (expect-selection (list-view "Captured clipboard items") "clip-2")
    (set-clipboard-text "Release checklist")
    (expect-list-rows (list-view "Captured clipboard items") "clip-1" "clip-2")
    (expect-visible (text "Capturing · 2 saved"))))

(test "an image is shown"
  (steps
    (expect-disabled (button "Pin"))
    (set-clipboard-image "tests/fixtures/sample.png")
    (expect-visible (image "Captured clipboard image preview"))
    (expect-absent (text-area "Copied text"))
    (expect-disabled (button "Copy"))
    (expect-visible (text "Captured image from an unknown app"))))
