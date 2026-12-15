; Lists the devices of this computer, whatever they are. That opens none of them,
; and nothing here chooses one.
(test "real devices can be listed"
  (steps
    (toggle (toggle-switch "My real devices"))
    (expect-checked (toggle-switch "My real devices"))
    (expect-absent (button "Simulated adapter (COM7)"))
    (click (button "Refresh"))
    (expect-visible (text "Ready"))
    (expect-visible (text "Offline"))
    (toggle (toggle-switch "My real devices"))
    (expect-visible (button "Simulated adapter (COM7)"))))
