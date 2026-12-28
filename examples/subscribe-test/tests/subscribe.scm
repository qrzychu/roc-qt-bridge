; roc cli/roc-qt.roc -- ui-test examples/subscribe-test
; The ids the platform picks start at 1000000; the log shows them from 0.
(test "a change the board cares about sends one message, other changes send none"
  (steps
    (click (button "Add"))
    (expect-visible (text "objects: 1"))
    (click (button "Toggle first"))
    (expect-visible (text "log: done0=yes"))
    (click (button "Bump first"))
    (click (button "Toggle first"))
    (expect-visible (text "log: done0=yes done0=no"))))

(test "several kinds of messages, and a quiet title sends none"
  (steps
    (click (button "Add"))
    (click (button "Rename first"))
    (expect-visible (text "log: title0=x"))
    (click (button "Rename first quietly"))
    (click (button "Toggle first"))
    (expect-visible (text "log: title0=x done0=yes"))
    ; the same title again: nothing changed
    (click (button "Rename first quietly"))
    (click (button "Rename first"))
    (expect-visible (text "log: title0=x done0=yes title0=x"))))

(test "Delete tells the board, Ping doesn't"
  (steps
    (click (button "Add"))
    (click (button "Add"))
    (expect-visible (text "objects: 2"))
    (click (button "Ping first"))
    (click (button "Delete first"))
    (expect-visible (text "log: removed0"))
    (expect-visible (text "rows: 1"))
    (expect-visible (text "objects: 1"))))

(test "an item that is gone sends nothing more"
  (steps
    (click (button "Add"))
    (click (button "Toggle first"))
    (expect-visible (text "log: done0=yes"))
    (click (button "Drop first"))
    (expect-visible (text "objects: 0"))
    (click (button "Toggle dropped"))
    (click (button "Add"))
    (click (button "Toggle first"))
    (expect-visible (text "log: done0=yes done1=yes"))))

(test "after a hot reload the board still hears from its items"
  (steps
    (click (button "Add"))
    (click (button "Toggle first"))
    (expect-visible (text "log: done0=yes"))
    (edit-file "main.roc" "rows: model.rows.len()," "rows: model.rows.len() + 100,")
    ; an optimised build (--opt=speed) takes longer than an expectation waits
    (wait 9000)
    (expect-visible (text "rows: 101"))
    (click (button "Toggle first"))
    (expect-visible (text "log: done0=yes done0=no"))
    (click (button "Rename first"))
    (expect-visible (text "log: done0=yes done0=no title0=x"))
    (click (button "Delete first"))
    (expect-visible (text "rows: 100"))
    (expect-visible (text "objects: 0"))))
