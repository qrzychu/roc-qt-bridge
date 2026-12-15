; What the original's player.scm, playback.scm and folder.scm check, as far as
; it applies. Qt really opens and plays the files here, but without an audio
; output: no sound, and no sound card needed.

(test "play, seek, switch tracks and stop"
  (setup (window-size 1160 760))
  (steps
    (expect-visible (text "Selected: Glass"))
    (expect-visible (text "1  /  4"))
    (expect-visible (item "Music visualization"))
    (expect-visible (text "0:08"))
    (click (button "Play"))
    (expect-visible (button "Pause"))
    (expect-absent (text "0:00"))
    (click (button "Pause"))
    (set-slider (slider "Seek") 500)
    (expect-visible (text "0:04"))
    (wait 300)
    (expect-visible (text "0:04"))
    (click (button "Next"))
    (expect-visible (text "Selected: Afterglow"))
    (expect-visible (text "0:16"))
    (expect-visible (button "Pause"))
    (click (button "Previous"))
    (click (button "Previous"))
    (expect-visible (text "Selected: A/V sync"))
    (click (button "Play Tidal"))
    (expect-visible (text "Selected: Tidal"))
    (expect-visible (text "3  /  4"))
    (click (button "Stop"))
    (expect-visible (button "Play"))
    (expect-visible (text "0:00"))))

(test "the next track starts at the end of one, and playing stops at the last"
  (setup (window-size 1160 760))
  (steps
    (expect-visible (text "0:08"))
    (set-slider (slider "Seek") 950)
    (click (button "Play"))
    (expect-visible (text "Selected: Afterglow"))
    (expect-visible (button "Pause"))
    (click (button "Play A/V sync"))
    (expect-visible (text "00:10.0"))
    (set-slider (slider "Seek") 950)
    (expect-visible (button "Play"))
    (expect-visible (text "Selected: A/V sync"))
    ; Play starts it again.
    (click (button "Play"))
    (click (button "Pause"))
    (expect-absent (text "00:09.9"))))

(test "volume and mute stay with the next item"
  (setup (window-size 1160 760))
  (steps
    (set-slider (slider "Volume") 44)
    (click (button "Mute"))
    (click (button "Next"))
    (expect-visible (button "Unmute"))
    (expect-text (slider "Volume") "44")
    (click (button "Unmute"))
    (expect-visible (button "Mute"))))

(test "waveform and light trails"
  (setup (window-size 1160 760))
  (steps
    (click (button "Waveform"))
    (expect-visible (item "Waveform of Glass"))
    (expect-absent (item "Music visualization"))
    (click (button "Visualize"))
    (expect-visible (item "Music visualization"))))

(test "review a clip: seek, step, speed, fit and details"
  (setup (window-size 1160 760))
  (steps
    (click (button "Play A/V sync"))
    (expect-visible (text "00:10.0"))
    (click (button "Pause"))
    (expect-absent (item "Music visualization"))
    (set-slider (slider "Seek") 675)
    (expect-visible (text "00:06.7"))
    (click (button "+1 frame"))
    (click (button "+1 frame"))
    (click (button "+1 frame"))
    (expect-visible (text "00:06.8"))
    (click (button "−1 frame"))
    (expect-visible (text "00:06.7"))
    (click (button "Speed 1×"))
    (wait 500) ; the menu unfolds
    (click (button "2×"))
    (expect-visible (button "Speed 2×"))
    (click (button "Fit Contain"))
    (wait 500)
    (click (button "Cover"))
    (expect-visible (button "Fit Cover"))
    (click (button "Clip details"))
    (expect-visible (text "1280 × 720"))
    (click (button "Done"))
    (wait 500) ; the dialog fades out, and takes clicks until then
    (expect-absent (text "1280 × 720"))
    (click (button "Fullscreen"))
    (expect-visible (button "Exit fullscreen"))
    (expect-absent (button "Play Glass"))
    (expect-visible (text "00:06.7"))
    (click (button "Exit fullscreen"))
    (expect-visible (button "Play Glass"))))

(test "remove an item and restore the collection"
  (setup (window-size 1160 760))
  (steps
    (click (button "Manage"))
    (wait 500) ; it unfolds
    (click (button "Remove current item"))
    (expect-visible (text "Selected: Afterglow"))
    (expect-visible (text "1  /  3"))
    (expect-visible (button "Play"))
    (click (button "Manage"))
    (wait 500) ; it unfolds
    (click (button "Restore collection"))
    (expect-visible (text "Selected: Glass"))
    (expect-visible (text "1  /  4"))))
