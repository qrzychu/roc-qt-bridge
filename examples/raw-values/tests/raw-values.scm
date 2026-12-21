; roc cli/roc-qt.roc -- ui-test examples/raw-values
(test "QML gets bytes and words as an ArrayBuffer, a date as a Date"
  (steps
    (expect-visible (text "bytes: 01 02 ff"))
    (expect-visible (text "bytes are an ArrayBuffer: true"))
    ; Words as they are in memory: little-endian.
    (expect-visible (text "words: 01 02 03 04 30 20 10 ff"))
    (expect-visible (text "at is a Date: true"))
    (expect-visible (text "at: 1797854400000"))
    (expect-visible (text "size: 3"))))

(test "an ArrayBuffer and a Date from QML come back as they went"
  (steps
    (click (button "Send bytes"))
    (expect-visible (text "bytes: 09 08 07"))
    (click (button "Grow"))
    (expect-visible (text "bytes: 09 08 07 07"))
    (expect-visible (text "size: 4"))
    (click (button "Send date"))
    (expect-visible (text "at: 946684800000"))
    (expect-visible (text "at is a Date: true"))))

(test "hot reload keeps them"
  (steps
    (click (button "Send bytes"))
    (click (button "Send date"))
    (expect-visible (text "bytes: 09 08 07"))
    (edit-file "main.roc" "size: state.bytes.len() }" "size: state.bytes.len() + 100 }")
    (expect-visible (text "size: 103"))
    (expect-visible (text "bytes: 09 08 07"))
    (expect-visible (text "words: 01 02 03 04 30 20 10 ff"))
    (expect-visible (text "at: 946684800000"))
    (expect-visible (text "at is a Date: true"))))
