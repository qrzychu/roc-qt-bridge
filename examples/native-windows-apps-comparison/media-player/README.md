# Aurora, a media player

Plays a queue of music and video, with light trails that follow the music.

**Original:** the media player of roc-native-windows
([source](https://github.com/lukewilliamboswell/roc-native-windows/tree/main/examples/media-player)).
The look, the shader, `Player.roc` and the tests follow it.

    roc cli/roc-qt.roc -- dev examples/native-windows-apps-comparison/media-player
    roc cli/roc-qt.roc -- package examples/native-windows-apps-comparison/media-player

## Who does what

Roc keeps the queue, what should be happening (`Play`, `Pause` or `Stop`), the position, the volume, and
how the trails move. Qt Multimedia plays. `qml/Media.qml` is the only file that knows both: it does
what the props say, and reports with messages.

```qml
onPositionChanged: Aurora.moved(...)
onMediaStatusChanged: if (mediaStatus === MediaPlayer.EndOfMedia) Qt.callLater(media.ended)
```

```roc
Ended => (if model.action == Play { skip(model, Ended) } else { model }, [])
```

Going to a position happens once, so it is a signal, `SeekTo(ms)`, and not a prop.

In the original both are in Roc: the app watches cells and runs commands such as `Audio.play(track)` on a
handle. Music and video are two different parts of its platform, and the app joins them. Here one
`MediaPlayer` plays both, so that isn't needed. On the other hand `Media.qml` has to keep Qt's player in
step with Roc by hand, and Roc can't check that it does.

## The light trails

The original listens: its platform gives the app samples every 50 ms, and Roc works out bass, middle and
treble. Qt 6.8 has that too, as `QAudioBufferOutput`, but only for C++. The host would then need Qt
Multimedia for every app, also those without sound.

So here the bundled recordings were measured in advance. `tools/levels.roc` does the original's
calculation and writes `Levels.roc`, and Roc looks up the level at the current position. **For your own
files there is nothing to look up:** the trails move, but don't follow the music.

To measure again, in this folder, with ffmpeg on the PATH (Qt's folder has one, in `bin`):

```powershell
mkdir -Force build
foreach ($t in "tidal", "glass", "afterglow") { ffmpeg -y -loglevel error -i assets/$t.mp3 -ac 1 -ar 44100 -f u8 build/$t.raw }
roc tools/levels.roc -- tidal build/tidal.raw glass build/glass.raw afterglow build/afterglow.raw | Set-Content -Encoding ascii Levels.roc
```

The shader is GLSL in `shaders/`. After a change, in this folder:

```powershell
$qt = "..\..\..\..\tools\qtenv\Library"   # where Qt is
$env:PATH = "$qt\bin;$env:PATH"
& "$qt\lib\qt6\bin\qsb.exe" --glsl "100 es,120,150" --hlsl 50 --msl 12 -o assets\shaders\aurora.frag.qsb shaders\aurora.frag
```

## What is tested

The UI tests open and play the real files, but silently: without a window there is no `AudioOutput`, and
Qt plays against the clock. So they need no sound card. Two things follow from that:

- **Nobody has listened to this app yet.** That the sound comes out, and that volume and mute change
  it, isn't tested.
- Without an output Qt doesn't report the end of a sound file, so in tests `Media.qml` does. The end of a
  video is Qt's own report.

The tests can't see the trails or the video either (see [shaders](../shaders)). Both were looked at once,
in a picture drawn with Direct3D and made-up values in place of Roc. The file dialog and the keyboard
shortcuts aren't tested.

## What is missing

- Trails that follow your own files, as above.
- Choosing the audio output; it is Windows' default.
- The tone synthesizer: Qt has no way to play samples from QML.
- Adding a folder, or replacing the queue with one. *Open files* takes several files.
- Progress in the taskbar, and standing still when Windows' animations are off.
- The original's longest track and its film *Signal*, to keep the repository small. *Sync test* is an
  ordinary item of the queue here.

## Recordings

All come from the original, under its licence, the Universal Permissive License
(`../LICENSE-roc-native-windows.txt`). Its README calls them original recordings made for that example.

| File | What | Changed |
| --- | --- | --- |
| `glass.mp3`, `afterglow.mp3` | synthetic music, 8 and 16 s | no |
| `tidal.mp3` | synthetic music, 12 s | from WAV to MP3 |
| `sync-test.mp4` | a beep and a flash every second, 10 s | no |

Qt plays with FFmpeg. The build that comes with the Qt from conda-forge is under the GPL, version 3 or later,
which matters if you give a packaged app to others.
