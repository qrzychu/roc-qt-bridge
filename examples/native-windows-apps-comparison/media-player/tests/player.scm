; What the original's specs check, as far as it applies. Qt really opens and
; plays the files here, but without an audio output: no sound, and no sound card
; needed.

(test "play, seek, switch tracks and stop"
  (setup (window-size 1160 760))
  (steps
    (expect-visible (text "Selected: Polymorphic Defunctionalization"))
    (expect-visible (text "1  /  5"))
    (expect-visible (text "2:59"))
    (expect-visible (button "Play"))
    (expect-taskbar "none")
    (click (button "Play Glass"))
    (expect-visible (text "0:08"))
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
    (click (button "Previous"))
    (click (button "Previous"))
    (expect-visible (text "Selected: Signal"))
    (click (button "Play Tidal"))
    (expect-visible (text "Selected: Tidal"))
    (expect-visible (text "2  /  5"))
    (click (button "Stop"))
    (expect-visible (button "Play"))
    (expect-visible (text "0:00"))))

(test "the next track starts at the end of one, and playing stops at the last"
  (setup (window-size 1160 760))
  (steps
    (click (button "Play Glass"))
    (expect-visible (text "0:08"))
    (set-slider (slider "Seek") 950)
    (expect-visible (text "Selected: Afterglow"))
    (expect-visible (button "Pause"))
    (click (button "Play Signal"))
    (expect-visible (text "00:10.0"))
    (set-slider (slider "Seek") 950)
    (expect-visible (button "Play"))
    (expect-visible (text "Selected: Signal"))
    (expect-taskbar "none")
    ; Play starts it again.
    (click (button "Play"))
    (expect-visible (button "Pause"))
    (expect-absent (text "00:09.9"))
    (click (button "Pause"))))

(test "the taskbar shows progress while something plays"
  (setup (window-size 1160 760))
  (steps
    (click (button "Play"))
    ; How much is tested in Roc: it changes all the time.
    (expect-taskbar "normal")
    (click (button "Pause"))
    (expect-taskbar "none")))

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

(test "keyboard shortcuts"
  (setup (window-size 1160 760))
  (steps
    (expect-visible (button "Play"))
    (key-press "Ctrl+P")
    (expect-visible (button "Pause"))
    (key-press "Ctrl+M")
    (expect-visible (button "Unmute"))
    (key-press "Ctrl+Right")
    (expect-visible (text "Selected: Tidal"))
    (key-press "Ctrl+Left")
    (expect-visible (text "Selected: Polymorphic Defunctionalization"))
    (key-press "Ctrl+P")
    (expect-visible (button "Play"))
    (key-press "F11")
    (expect-visible (button "Exit fullscreen"))
    (key-press "Escape")
    (expect-visible (button "Fullscreen"))
    ; Not behind a panel, and Escape closes that.
    (click (button "Audio output"))
    (key-press "Ctrl+P")
    (key-press "Escape")
    (expect-absent (button "Done"))
    (expect-visible (button "Play"))))

(test "waveform, cover and light trails"
  (setup (window-size 1160 760))
  (steps
    (click (button "Waveform"))
    (expect-visible (image "Waveform of Polymorphic Defunctionalization"))
    (expect-absent (image "Music visualization"))
    (files "tests/fixtures/music/low.mp3")
    (expect-visible (image "Cover of low.mp3"))
    (click (button "Visualize"))
    (expect-visible (button "Cover"))))

(test "the trails follow any file, as it plays"
  (setup (window-size 1160 760))
  (steps
    (expect-visible (image "Music visualization"))
    ; Muted or not makes no difference.
    (click (button "Mute"))
    (click (button "Play"))
    (expect-visible (image "Music visualization responding to bass, midrange and treble"))
    (files "tests/fixtures/music/low.mp3")
    (expect-visible (text "Selected: low.mp3"))
    (expect-visible (image "Music visualization responding to bass, midrange and treble"))))

(test "nothing to follow in a silent file"
  (setup (window-size 1160 760))
  (steps
    (files "tests/fixtures/music/silence.wav")
    (expect-visible (text "0:01"))
    (expect-visible (button "Play"))
    (expect-visible (image "Music visualization"))))

(test "the trails stand still when Windows' animations are off"
  (setup (window-size 1160 760))
  (steps
    (set-animations false)
    (click (button "Play"))
    (expect-absent (text "0:00"))
    (expect-visible (image "Music visualization"))
    (set-animations true)
    (expect-visible (image "Music visualization responding to bass, midrange and treble"))))

(test "review a clip: seek, step, speed, fit and details"
  (setup (window-size 1160 760))
  (steps
    (click (button "Play Signal"))
    (expect-visible (text "00:10.0"))
    (click (button "Pause"))
    (expect-absent (image "Music visualization"))
    (set-slider (slider "Seek") 675)
    (expect-visible (text "00:06.7"))
    (click (button "+1 frame"))
    (click (button "+1 frame"))
    (expect-visible (text "00:06.8"))
    (click (button "−1 frame"))
    (click (button "−1 frame"))
    (expect-visible (text "00:06.7"))
    (click (button "Speed 1×"))
    (click (button "2×"))
    (expect-visible (button "Speed 2×"))
    (click (button "Fit Contain"))
    (click (button "Cover"))
    (expect-visible (button "Fit Cover"))
    (click (button "Clip details"))
    (expect-visible (text "1280 × 720"))
    (expect-visible (text "Duration 00:10.0"))
    (click (button "Done"))
    (click (button "Fullscreen"))
    (expect-visible (button "Exit fullscreen"))
    (expect-absent (button "Play Glass"))
    (expect-visible (text "00:06.7"))
    (click (button "Exit fullscreen"))
    (expect-visible (button "Play Glass"))))

(test "the sync test is added once, and starts again"
  (setup (window-size 1160 760))
  (steps
    (click (button "Mute"))
    (click (button "Sync test"))
    (expect-visible (text "Selected: A/V sync"))
    (expect-visible (text "6  /  6"))
    (expect-visible (button "Unmute"))
    (expect-visible (text "00:10.0"))
    (click (button "Pause"))
    (set-slider (slider "Seek") 800)
    (expect-visible (text "00:08.0"))
    (click (button "Sync test"))
    (expect-visible (text "6  /  6"))
    (expect-visible (button "Pause"))
    (expect-absent (text "00:08.0"))
    (click (button "Previous"))
    (expect-visible (text "Selected: Signal"))))

(test "add a folder, replace the queue, and go back"
  (setup (window-size 1160 760))
  (steps
    (click (button "Play Afterglow"))
    (expect-visible (text "0:16"))
    (click (button "Add folder"))
    (folder "tests/fixtures/music")
    (expect-visible (text "4  /  7"))
    (expect-visible (button "Play low.mp3"))
    (expect-visible (button "Play silence.wav"))
    (expect-absent (button "Play deeper.wav"))
    (expect-visible (button "Pause"))
    (click (button "Manage"))
    (click (button "Replace with folder…"))
    (folder "tests/fixtures/music")
    (expect-visible (text "1  /  2"))
    (expect-visible (text "Selected: low.mp3"))
    (expect-visible (button "Play"))
    (click (button "Manage"))
    (click (button "Remove current item"))
    (expect-visible (text "Selected: silence.wav"))
    (click (button "Manage"))
    (click (button "Restore collection"))
    (expect-visible (text "Selected: Polymorphic Defunctionalization"))
    (expect-visible (text "1  /  5"))))

(test "files that can't be played"
  (setup (window-size 1160 760))
  (steps
    (files "tests/fixtures/music/notes.txt")
    (expect-visible (text "No supported audio or video files selected."))
    (click (button "Dismiss"))
    (write-file "broken.mp3" "Not music.")
    (files "broken.mp3")
    (expect-visible (text "Selected: broken.mp3"))
    (expect-visible (button "Dismiss"))
    (expect-visible (button "Play"))))

(test "choose an output, and play a tone"
  (setup (window-size 1160 760))
  (steps
    (click (button "Play"))
    (click (button "Audio output"))
    ; The other choices are this computer's.
    (expect-text (combo-box "Output device") "Windows default")
    (select (combo-box "Output device") "")
    (click (button "Done"))
    (expect-visible (button "Pause"))
    (click (button "Tone synth"))
    (expect-visible (button "Play"))
    (expect-visible (text "440 Hz"))
    (expect-visible (text "Silent"))
    (expect-disabled (button "Stop tone"))
    (click (button "Start"))
    (expect-visible (text "Playing"))
    (set-slider (slider "Frequency") 880)
    (select (combo-box "Waveform") "Triangle")
    (expect-visible (text "880 Hz"))
    (expect-text (combo-box "Waveform") "Triangle")
    (click (button "Stop tone"))
    (expect-visible (text "Silent"))
    (click (button "Reset to 440 Hz"))
    (expect-visible (text "440 Hz"))
    (click (button "Start"))
    (click (button "Done"))
    (click (button "Tone synth"))
    (expect-visible (text "Silent"))))

(test "the first track's credit"
  (setup (window-size 1160 760))
  (steps
    (expect-visible (text "Luke Boswell  ·  CC BY 4.0"))
    (click (button "About this track"))
    (expect-visible (button "Open the web page"))
    (expect-visible (text "“Polymorphic Defunctionalization Through Lambda Set Specialization” by Luke Boswell, under the Creative Commons Attribution 4.0 licence (creativecommons.org/licenses/by/4.0). The recording is unchanged, the title is shortened."))))
