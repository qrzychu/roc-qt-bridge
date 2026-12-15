; The other files here are the original's, see the README for what was changed.

(test "a file that changes on disk is read again"
  (steps
    (files "tests/fixtures/hello.txt" "tests/fixtures/field-guide.md")
    (expect-text (text-area "Contents") "hello\n  from a fixture\n")
    (write-file "tests/fixtures/hello.txt" "new\n")
    (expect-text (text-area "Contents") "new\n")
    (expect-visible (text "4 bytes"))
    (expect-visible (text "Queue size: 47 B"))
    (expect-visible (text "hello.txt changed on disk."))
    (select (tabs "File details") "fingerprint")
    (expect-visible (text "SHA-256: 7aa7a5359173d05b63cfd682e3c38487f3cb4f7f1d60659fe59fab1505977d4c"))
    (delete-file "tests/fixtures/hello.txt")
    (expect-visible (text "hello.txt was moved or deleted."))
    (write-file "tests/fixtures/hello.txt" "back\n")
    (expect-visible (text "5 bytes"))))

(test "a file that isn't selected is not watched"
  (steps
    (files "tests/fixtures/hello.txt" "tests/fixtures/field-guide.md")
    (select (list-box "Picked files") "2")
    (expect-text (text-area "Contents") "# Field guide\n  Keep the markdown preview.\n")
    (write-file "tests/fixtures/hello.txt" "new\n")
    (write-file "tests/fixtures/field-guide.md" "both\n")
    (expect-visible (text "field-guide.md changed on disk."))
    (expect-text (text-area "Contents") "both\n")
    (expect-visible (text "Queue size: 28 B"))))

(test "a cancelled dialog changes nothing, and some files can be refused"
  (steps
    (files "tests/fixtures/hello.txt")
    (expect-visible (text "1 file"))
    (files)
    (folder)
    (expect-visible (text "1 file"))
    (drop-files (file-drop-target "Drop files here") "tests/fixtures/field-guide.md" "tests/fixtures/folders" "tests/fixtures/missing.txt")
    (expect-visible (text "2 selected files could not be opened."))
    (expect-visible (text "1 file"))
    (click (button "Close the message"))
    (expect-absent (text "2 selected files could not be opened."))))

(test "ways to look at a picture"
  (steps
    (files "tests/fixtures/inspection.png")
    (expect-visible (text "Image ready"))
    (select (combo-box "Image view") "contrast")
    (expect-visible (image "Contrast-adjusted image"))
    (expect-absent (image "Original image"))
    (select (combo-box "Image view") "compare")
    (set-slider (slider "Comparison divider") 20)
    (expect-visible (text "Comparison divider: 20%"))
    (click (image "Image comparison"))
    (expect-visible (text "Comparison divider: 50%"))
    (select (combo-box "Image view") "calibration")
    (expect-visible (image "Calibration reference"))
    (files "tests/fixtures/hello.txt")
    (expect-text (text-area "Contents") "hello\n  from a fixture\n")))
