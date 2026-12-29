; UI tests start in English (ROC_QT_LANGUAGE=en), whatever the computer's
; language is.

(test "English at the start: texts from QML, from Roc, and Qt's own"
  (steps
    (expect-visible (text "Type your name."))
    (expect-visible (button "Add one"))
    (expect-visible (text "A big number: 1,234,567.5"))
    (expect-visible (button "Cancel"))))

(test "a text Roc chose, with its arguments, follows the language at once"
  (steps
    (fill (text-field "Your name") "Ada")
    (click (button "Add one"))
    (expect-visible (text "Hello, Ada! Clicks: 1."))
    (select (combo-box "Language") "pl")
    (expect-visible (text "Cześć, Ada! Kliknięcia: 1."))
    (expect-visible (button "Dodaj jeden"))
    (expect-text (text-field "Twoje imię") "Ada")
    (click (button "Dodaj jeden"))
    (expect-visible (text "Cześć, Ada! Kliknięcia: 2."))))

; A QML reload makes a new engine, which starts in the system's language: the
; host gives it the chosen one. A Roc reload keeps the state, the language too.
(test "the language stays across hot reloads"
  (steps
    (select (combo-box "Language") "pl")
    (expect-visible (text "Wpisz swoje imię."))
    (edit-file "qml/Main.qml" "font.pixelSize: 18" "font.pixelSize: 19")
    (expect-visible (text "Wpisz swoje imię."))
    ; Qt.locale(Qt.uiLanguage): Polish groups digits with no-break spaces (U+00A0).
    (expect-visible (text "Duża liczba: 1 234 567,5"))
    (expect-visible (button "Anuluj"))
    (edit-file "main.roc" "Tr.NameMissing\n" "Tr.WindowTitle\n")
    (expect-visible (text "Powitania"))))

(test "Spanish: numbers in its own way, and Qt's own texts"
  (steps
    (select (combo-box "Language") "es")
    (expect-visible (text "Escribe tu nombre."))
    (expect-visible (text "Un número grande: 1.234.567,5"))
    (expect-visible (button "Cancelar"))
    (select (combo-box "Idioma") "en")
    (expect-visible (text "Type your name."))
    (expect-visible (button "Cancel"))))

; `roc-qt dev` watches the i18n folder: a saved text is made again
; (`roc-qt translations`) and shown at once, in the language the app has, and
; nothing else changes.
(test "a text changed in i18n shows at once, and the state stays"
  (steps
    (fill (text-field "Your name") "Ada")
    (select (combo-box "Language") "pl")
    (expect-visible (button "Dodaj jeden"))
    (edit-file "i18n/pl.txt" "Add = Dodaj jeden" "Add = Dodaj jeszcze jeden")
    (expect-visible (button "Dodaj jeszcze jeden"))
    (expect-text (text-field "Twoje imię") "Ada")))

(test "a mistake in a text file is reported, and the texts stay"
  (steps
    (select (combo-box "Language") "pl")
    (expect-visible (button "Dodaj jeden"))
    (edit-file "i18n/pl.txt" "Add = Dodaj jeden" "Add Dodaj jeden")
    (expect-log "the texts have problems")
    (expect-visible (button "Dodaj jeden"))))
