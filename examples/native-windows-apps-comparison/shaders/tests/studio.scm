; What the original's specs check, as far as it applies. No picture: without a
; window Qt doesn't run shaders. The clock and the meter are tested in Roc.

(test "shader playback and gallery"
  (setup (window-size 1000 720))
  (steps
    (expect-visible (item "Shader preview: Cursor Field"))
    (expect-visible (text "Pacing: Display sync"))
    (click (button "Pause"))
    (expect-visible (text "Paused"))
    (click (button "Play"))
    (expect-absent (text "Paused"))
    (click (button "Raymarched SDF"))
    (expect-visible (item "Shader preview: Raymarched SDF"))
    (expect-visible (text "Adjust the speed of the morph and the gloss of the surface."))
    (click (button "Ripple Waves"))
    (expect-visible (item "Shader preview: Ripple Waves"))
    (click (button "Ambient Mesh"))
    (expect-visible (item "Shader preview: Ambient Mesh"))
    (expect-absent (item "Shader preview: Cursor Field"))))

(test "a new pacing mode doesn't override Pause"
  (setup (window-size 1000 720))
  (steps
    (click (button "Pause"))
    (click (button "30 fps"))
    (expect-visible (text "Pacing: 30 fps"))
    (expect-visible (text "At most 30 frames per second. A demanding shader can run below that limit."))
    (expect-visible (text "Paused"))
    (click (button "60 fps"))
    (expect-visible (text "Pacing: 60 fps"))
    (click (button "Display sync"))
    (expect-visible (text "Pacing: Display sync"))
    (expect-visible (text "Paused"))))

(test "only Ambient Mesh follows reduced motion"
  (setup (window-size 720 700))
  (steps
    (click (button "Ambient Mesh"))
    (set-animations false)
    (expect-visible (text "Reduced motion"))
    (expect-disabled (button "Play"))
    (click (button "30 fps"))
    (expect-visible (text "Reduced motion"))
    (click (button "Raymarched SDF"))
    (expect-enabled (button "Pause"))
    (click (button "Pause"))
    (click (button "Ambient Mesh"))
    (click (button "Ripple Waves"))
    (expect-visible (text "Paused"))
    (expect-visible (button "Play"))
    ; A paused study stays paused when animations are on again.
    (click (button "Ambient Mesh"))
    (expect-visible (text "Reduced motion"))
    (set-animations true)
    (expect-visible (text "Paused"))))

(test "the sliders set the parameters"
  (setup (window-size 1000 720))
  (steps
    (expect-visible (text "Speed  50"))
    (set-slider (slider "Speed") 80)
    (set-slider (slider "Gloss") 0)
    (set-slider (slider "Hue") 100)
    (expect-visible (text "Speed  80"))
    (expect-visible (text "Gloss  0"))
    (expect-visible (text "Hue  100"))
    (toggle (toggle-switch "Pointer"))
    (expect-unchecked (toggle-switch "Pointer"))))
