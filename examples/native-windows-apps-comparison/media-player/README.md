# Aurora, a media player

Plays a queue of music and video, with light trails that follow the music.

**Original:** the media player of roc-native-windows
([source](https://github.com/lukewilliamboswell/roc-native-windows/tree/main/examples/media-player)).
The look, the shader, `Player.roc`, `Peaks.roc` and the tests follow it.

    roc cli/roc-qt.roc -- dev examples/native-windows-apps-comparison/media-player
    roc cli/roc-qt.roc -- package examples/native-windows-apps-comparison/media-player

It needs `roc-qt host` once, for the QML module with the C++ for sound.

| Key | |
| --- | --- |
| Ctrl+P | play or pause |
| Ctrl+Left, Ctrl+Right | previous, next |
| Ctrl+M | mute |
| F11, Escape | fullscreen, and back |

## Who does what

Roc keeps the queue, what should be happening (`Play`, `Pause` or `Stop`), the position, the volume, the
tone, and how the trails move. Qt Multimedia plays. `qml/Media.qml` is the only file that knows both: it
does what the props say, and reports with messages.

```qml
onPositionChanged: Aurora.moved(...)
onMediaStatusChanged: if (mediaStatus === MediaPlayer.EndOfMedia) Qt.callLater(media.ended)
```

```roc
Ended => (if model.action == Play { skip(model, Ended) } else { model }, [])
```

Going to a position happens once, so it is a signal, `SeekTo(ms)`, and not a prop.

The trails get a `Frame` message 60 times a second. The rows of the queue and the picture of the tone
don't change with it, so they are made only when what they come from changes:

```roc
.with_computed(|{ songs, index, .. }| (songs, index), |_model, (songs, index)| { songs: queue(songs, index) })
.with_computed(|model| model.tone, |_model, { wave, frequency, .. }| { tone_shape: Player.shape(wave, frequency) })
```

In the original both are in Roc: the app watches cells and runs commands such as `Audio.play(track)` on a
handle. Music and video are two different parts of its platform, and the app joins them. Here one
`MediaPlayer` plays both, so that isn't needed. On the other hand `Media.qml` has to keep Qt's player in
step with Roc by hand, and Roc can't check that it does.

## The C++ for sound: RocQt.Audio

Two things Qt Multimedia only offers to C++ are in a QML module of their own, in `host/audio`:

```qml
import RocQt.Audio

Listener { player: player; active: Aurora.listening; onHeard: (samples, rate) => Aurora.heard({ samples: samples, rate: rate }) }
Synth { playing: Aurora.tone_on; frequency: Aurora.frequency; ... }
```

`roc-qt host` builds it as a DLL, which is loaded when QML imports it. So apps without sound don't need
Qt Multimedia, as they would if this were in the host itself.

**Listener** is the original's `Audio.watch_waveform`: about every 50 ms up to 1,024 samples, mono,
from before volume and mute, at the position that is playing. Roc works out bass, middle and treble
from them (`Player.bands`), as in the original. So the trails follow any file.

A message with 1,024 numbers took 1.7 ms, a tenth of a frame at 60 Hz. Nearly all of that was the list on its
way to Roc. So the samples travel as a string with one character each, and the same message takes 0.3 ms.
A sample has 7 bits that way, where the original has 8.

**Synth** makes the test tone in C++, in a thread of its own, and Roc decides frequency, waveform and when.
The original makes the samples in Roc, in a worker: 10 ms at a time, with an integer phase. Here
every change fades for about 10 ms; the original jumps. The tone is as loud as in the original, 8% of the maximum, and
doesn't follow the volume slider.

## What is tested

The UI tests open and play the real files, but silently: without a window there is no `AudioOutput`, `Synth`
doesn't open the sound card, and Qt plays against the clock. `Listener` works without an output, so the tests
do check that sound from a file reaches Roc. Not tested:

- **The sound itself**: that it comes out, from the chosen output, and that volume and mute change it.
- That the trails keep time with what you hear.
- The pictures (see [shaders](../shaders)). The trails and a video frame were looked at once, drawn with Direct3D
  and with made-up values in place of Roc.
- The taskbar button, which needs a window. The tests check what the app asks for.

## What differs

- **No ffmpeg** (`package --no-ffmpeg`): Windows plays the files, and Qt gives no samples then. The trails move
  but don't follow the music. The check at the end of `package` shows `Cannot play ...` among the
  values in that case: Windows wants an output, and the check has none. With an output the files load.
- One output for music, films and the tone. In the original, films always use Windows' default.
- When the chosen output is disconnected, playing pauses, and Play goes on with Windows' default. The
  original waits for the output to come back, or for another choice. The list of outputs keeps itself up to
  date, so there is no *Refresh devices*.
- The trails change smoothly between reports.
- No icon for the app: the platform can't set one yet.
- The original can step a virtual clock in its tests. Here playing takes real time, so the tests ask
  for less precise times.

## Recordings

| File | What | Changed |
| --- | --- | --- |
| `polymorphic-defunctionalization.mp3` | music, 3 minutes, see below | no |
| `tidal.mp3` | synthetic music, 12 s | from WAV to MP3 |
| `glass.mp3`, `afterglow.mp3` | synthetic music, 8 and 16 s | no |
| `signal.mp4` | animation with music, 10 s | no |
| `sync-test.mp4` | a beep and a flash every second, 10 s | no |

[Polymorphic Defunctionalization Through Lambda Set Specialization](https://gist.github.com/lukewilliamboswell/be88b49154f602495f2821a01f995d1f)
by Luke Boswell is licensed under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). The recording is
unchanged; the player shows a shorter title. The app has this credit too, under *About this track*.

The others are under the original's licence, the Universal Permissive License
(`../LICENSE-roc-native-windows.txt`). The original's README calls them original recordings made for it, and
Signal an original animation with a synthesized score. The files in `tests/fixtures` were made here, with ffmpeg.

Qt plays with FFmpeg. The build that comes with the Qt from conda-forge is under the GPL,
which matters if you give a packaged app to others: see
[Licences](../../../README.md#licences-before-you-give-a-package-to-anyone).

## Rebuilding the shader

It is GLSL in `shaders/`. After a change, in this folder:

```powershell
$qt = "..\..\..\..\tools\qtenv\Library"   # where Qt is
$env:PATH = "$qt\bin;$env:PATH"
& "$qt\lib\qt6\bin\qsb.exe" --glsl "100 es,120,150" --hlsl 50 --msl 12 -o assets\shaders\aurora.frag.qsb shaders\aurora.frag
```

## Building from scratch

Set up Roc, the Visual Studio 2022 Build Tools and Qt 6.8.3 as in [the main README](../../../README.md#building-from-scratch)
(steps 1 to 3; step 4, the Roc source, is for `glue` only), and run `roc cli/roc-qt.roc -- host` once. From the
`roc-qt-bridge` folder:

    roc cli/roc-qt.roc -- ui-test examples/native-windows-apps-comparison/media-player
    roc cli/roc-qt.roc -- dev examples/native-windows-apps-comparison/media-player
    roc cli/roc-qt.roc -- build examples/native-windows-apps-comparison/media-player
    roc cli/roc-qt.roc -- package examples/native-windows-apps-comparison/media-player

`ui-test` runs the tests in `tests/` without a window; `build` makes `build\media-player.exe`.

**Qt Multimedia.** The QML imports `QtMultimedia` and `RocQt.Audio`, so you need the conda package `qt6-multimedia=6.8.3` (in
step 3 of the main README it already is; it brings a GPL build of ffmpeg). `RocQt.Audio` is C++ in `host/audio`, built by
`roc cli/roc-qt.roc -- host` only if Qt Multimedia is installed at that time: if you installed it later, run `host` again.
`package` adds about 120 MB for Qt Multimedia with ffmpeg; `package --no-ffmpeg` leaves ffmpeg out (see the notes above and
[Licences](../../../README.md#licences-before-you-give-a-package-to-anyone)).

To rebuild the shader, see "Rebuilding the shader" above: it uses `qsb.exe` from `qt6-main`.
