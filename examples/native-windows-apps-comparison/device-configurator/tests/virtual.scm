; The steps of the original's virtual.scm. Nothing here uses a device.
; A list moves while it opens, and takes the next click while it closes: hence
; the waiting.
(test "an offline session applies framing and echoes ASCII and binary frames"
  (setup (window-size 1170 780))
  (steps
    (expect-checked (toggle-switch "Virtual Echo Device"))
    (click (combo-box "Baud"))
    (wait 400)
    (click (button "9600"))
    (expect-absent (button "9600"))
    (click (combo-box "Parity"))
    (wait 400)
    (click (button "Even"))
    (expect-absent (button "Even"))
    (click (combo-box "Stop bits"))
    (wait 400)
    (click (button "2"))
    (expect-absent (button "2"))
    (toggle (toggle-switch "DTR"))
    (toggle (toggle-switch "RTS"))
    (click (button "Apply & connect"))
    (expect-visible (text "status: Connected · Settings applied"))
    (expect-text (combo-box "Baud") "9600")
    (expect-text (combo-box "Parity") "Even")
    (expect-text (combo-box "Stop bits") "2")
    (click (button "Send"))
    (expect-visible (text "RX · 50 49 4E 47 · PING"))
    (expect-visible (button "row 1"))
    (expect-visible (button "row 2"))
    (click (combo-box "Format"))
    (wait 400)
    (click (button "Hex"))
    (expect-absent (button "Hex"))
    (fill (text-field "Command") "00 ff 41")
    (click (button "Send"))
    (expect-visible (text "RX · 00 FF 41 · ..A"))
    (screenshot "build/echo.png")
    (click (button "row 1"))
    (expect-visible (text "TX · 50 49 4E 47 · PING"))
    (click (button "Clear"))
    (expect-absent (button "row 1"))
    (fill (text-field "HID feature report · hex") "01 FF 03")
    (click (button "Set feature"))
    (expect-visible (text "status: Feature report written"))
    (fill (text-field "HID feature report · hex") "01")
    (click (button "Get feature"))
    (expect-text (text-field "HID feature report · hex") "01 FF 03")
    (click (button "Disconnect"))
    (expect-disabled (button "Send"))
    (toggle (toggle-switch "Virtual Echo Device"))
    (expect-unchecked (toggle-switch "Virtual Echo Device"))
    (expect-disabled (button "Apply & connect"))))

(test "mistakes are explained"
  (steps
    (click (combo-box "Stop bits"))
    (wait 400)
    (click (button "1.5"))
    (expect-absent (button "1.5"))
    (click (button "Apply & connect"))
    (expect-visible (text "Invalid settings · Check the report ID or framing. 1.5 stop bits need 5 data bits, 2 need more."))
    (click (combo-box "Stop bits"))
    (wait 400)
    (click (button "1"))
    (expect-absent (button "1"))
    (click (button "Apply & connect"))
    (fill (text-field "Command") "café")
    (click (button "Send"))
    (expect-visible (text "ASCII accepts bytes 00 through 7F. Use Hex for binary data."))
    (click (button "Dismiss"))
    (expect-absent (text "ASCII accepts bytes 00 through 7F. Use Hex for binary data."))
    (expect-visible (text "Connected"))))

; The settings are props of `with_setters_for`: a value of the wrong type
; changes nothing, and is logged.
(test "a setting of the wrong type is logged"
  (steps
    (expect-checked (toggle-switch "DTR"))
    (send "Configurator" "=dtr" "yes")
    (expect-log "[Configurator] bad message {\"=dtr\":\"yes\"}")
    (expect-checked (toggle-switch "DTR"))))

; A choice is a tag: a name that is not one of them is logged, not taken.
(test "a choice that is no tag is logged"
  (steps
    (send "Configurator" "=parity" "Bogus")
    (expect-log "[Configurator] bad message {\"=parity\":\"Bogus\"}")
    (expect-text (combo-box "Parity") "None")))
