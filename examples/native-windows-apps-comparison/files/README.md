# Files

Pick or drop files, or open a folder, and look at what is in them: text, bytes, pictures, and the
SHA-256. It never writes or deletes anything.

**Original:** the files example of roc-native-windows
([source](https://github.com/lukewilliamboswell/roc-native-windows/tree/main/examples/files)).
Most of its tests run here, see below.

    roc cli/roc-qt.roc -- dev examples/native-windows-apps-comparison/files
    roc cli/roc-qt.roc -- package examples/native-windows-apps-comparison/files

## Reading in the background

Looking files up, listing a folder, reading and hashing run in other threads. The answers are
messages, and a number says what each is for:

```roc
Files.sha256!(inspector, job.digest, file.path)
...
Hashed({ id, answer }) => ...
```

Using a number again drops the answer that was still to come, so selecting another file while one is
being read never shows the wrong text.

In the original, watching the selection does this: "while this file is selected, ask for its digest".
What runs follows from the state, so nothing has to be stopped by hand. Here `inspect!` stops and
starts it, and forgetting that would be a bug.

The original hands the app a `File` that it can read, and only that: a program gets files the user
picked, and nothing else. Here a file is a path, and an app can read any path.

## What differs

| | Here | Original |
| --- | --- | --- |
| Interface | QML, 11 small files | in `src/main.roc` |
| A file that changes on disk | is read again | not noticed |
| Text preview | the first 64 KB | the first 256 bytes |
| Picture formats | what Qt reads, for the same four extensions | the same four |
| Contrast, comparison | Qt's `MultiEffect`, and a picture cut off at the divider | shaders written for it |
| Opening a folder | the first 16 files by name, as in the original | the same |

Missing here:

- printing
- files given on the command line, and passing them to the app that is already running: roc-qt has
  neither yet
- the columns in the grouped list (each row does show its size), the path at the top, and the
  context menu

## Tests

Copied unchanged: `close-main-window`, `compare-windows`, `drop-files`, `file-queue`, `folder-queue`,
`grouped-queue`, `long-filename`. Changed:

- `clipboard`: without the part about a busy clipboard. `Clipboard.write!` doesn't say whether it
  worked.
- `image-preview`: without the picture in the heading and the original's screenshots, and without the
  reason why a picture can't be shown.
- `inspect`: without `within (tabs ..)`.
- `refused-selection`: drops the missing file, because Qt's file dialog never returns one.

`more.scm` is new. The tests answer the file dialogs themselves and work on a copy of `fixtures`. What
they can't show is the adjusted contrast: it needs the graphics card, and tests draw without it.

## Building from scratch

Set up Roc, the Visual Studio 2022 Build Tools and Qt 6.8.3 as in [the main README](../../../README.md#building-from-scratch)
(steps 1 to 3; step 4, the Roc source, is for `glue` only), and run `roc cli/roc-qt.roc -- host` once. From the
`roc-qt-bridge` folder:

    roc cli/roc-qt.roc -- ui-test examples/native-windows-apps-comparison/files
    roc cli/roc-qt.roc -- dev examples/native-windows-apps-comparison/files
    roc cli/roc-qt.roc -- build examples/native-windows-apps-comparison/files
    roc cli/roc-qt.roc -- package examples/native-windows-apps-comparison/files

`ui-test` runs the tests in `tests/` without a window; `build` makes `build\files.exe`.
It needs nothing beyond `qt6-main`.
