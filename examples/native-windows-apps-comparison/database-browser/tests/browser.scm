; The steps of the original's browser.scm, as far as they apply here.

(test "pages of a table"
  (steps
    (expect-visible (text "sample.db"))
    (expect-visible (text "1–200"))
    (expect-visible (text "2026-01-01 00:00:01"))
    (expect-disabled (button "Previous"))
    (click (button "Next"))
    (expect-visible (text "201–400"))
    (click (button "Previous"))
    (expect-visible (text "1–200"))))

(test "the schema, and a table from it"
  (steps
    (click (button "columns of events"))
    (expect-visible (text "latency_ms  REAL"))
    (expect-visible (text "events_by_project (index)"))
    (click (button "projects"))
    (expect-visible (text "Catalog"))
    (expect-visible (text "1–4"))
    (expect-disabled (button "Next"))))

(test "values keep their type"
  (steps
    (click (button "Typed values"))
    (expect-text (text-field "Parameter ?1") "42")
    (click (button "Run"))
    (expect-visible (text "NULL"))
    (expect-visible (text "42"))
    (expect-visible (text "1.25"))
    (expect-visible (text "London"))
    (expect-visible (text "X'00CAFE'"))
    (fill (text-field "Parameter ?1") ":007")
    (click (button "Run"))
    (expect-visible (text "007"))))

(test "the database can't be changed, and errors are shown"
  (steps
    (expect-visible (text "1–200"))
    (fill (text-area "SQL") "DROP TABLE events")
    (click (button "Run"))
    (expect-visible (text "Database error: attempt to write a readonly database"))
    (click (button "Summary"))
    (click (button "Run"))
    (expect-visible (text "Inventory"))))

(test "a slow query doesn't stop the app, and can be cancelled"
  (steps
    (expect-visible (text "1–200"))
    (click (button "Slow recursive query"))
    (click (button "Run"))
    (expect-visible (text "status: Running…"))
    (wait 500)
    (expect-disabled (button "Run"))
    (click (button "Cancel"))
    (expect-visible (text "status: Query cancelled"))
    (click (button "Summary"))
    (click (button "Run"))
    (expect-visible (text "Inventory"))))

(test "saved queries"
  (steps
    (expect-visible (text "1–200"))
    (click (button "Typed values"))
    (click (button "Save query"))
    (expect-visible (text "status: Query saved"))
    (click (button "Events"))
    (click (button "Saved queries"))
    (click (button "Edit query"))
    (expect-text (text-field "Parameter ?1") "42")
    (click (button "Saved queries"))
    (click (button "Remove"))
    (expect-visible (text "No saved queries yet."))))

(test "the page as a CSV file"
  (steps
    (expect-visible (text "1–200"))
    (click (button "Typed values"))
    (click (button "Run"))
    (expect-visible (text "London"))
    (save-file-at "results.csv")
    (click (button "Export CSV"))
    (expect-visible (text "status: Exported 1 rows"))
    (expect-file "results.csv" "missing,count,ratio,city,trace\r\nNULL,42,1.25,London,X'00CAFE'\r\n")))

(test "a failed export is shown by the object's recover"
  (steps
    (expect-visible (text "1–200"))
    (send "Database" "Export" "no-such-folder/a<b>.csv")
    (expect-visible (text "status: Query failed"))
    (expect-visible (text "1–200"))))
