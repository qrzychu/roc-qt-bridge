# Clipboard History

Keeps the last 50 things you copied, text and images: search them, pin them, and copy a text again.

**Original:** the clipboard history of roc-native-windows
([source](https://github.com/lukewilliamboswell/roc-native-windows/tree/main/examples/clipboard-history)).
`History.roc` follows its logic, and `tests/clipboard-history.scm` is its test, unchanged.

    roc cli/roc-qt.roc -- dev examples/native-windows-apps-comparison/clipboard-history
    roc cli/roc-qt.roc -- package examples/native-windows-apps-comparison/clipboard-history

The history is only in memory, and gone when the app closes. Choose **Pause Capture** before
copying something nobody should see. Copies that ask clipboard histories to skip them, as password
managers do, are not read.

## Watching the clipboard

Both versions get told when something was copied. Here that is one message with everything in it:

```roc
Clipboard.watch_all!(clips, clipboard)
...
Copied({ answer, .. }) => Ok((capture(state, answer), []))
```

The original first gets a summary (formats, app), keeps it in a cell, and that starts a second
request for the text or image. It is more code, but the app decides what to read; here the host
always reads the text or the image. The original also has to ask for the right to read the clipboard
(`Grants.clipboard_read`), which roc-qt doesn't have.

An image arrives as a `data:` URL with a PNG, which QML's `Image` shows as it is. It is made in
another thread. The original hands around a decoded image, which is simpler to draw on.

## What differs

| | Here | Original |
| --- | --- | --- |
| Interface | QML, two files | in `src/main.roc` |
| A copy made with the **Copy** button | the host says it is the app's own | the app remembers the text and skips it once |
| Tray icon | `SystemTrayIcon` in QML; minimizing hides the window | the same, as a prop of the window |
| Looks | Fluent without the see-through background | with it |

## Not tested

The tests use a clipboard inside the app, never the real one. So these parts only ran as far as the
compiler: the name of the app a copy came from, skipping private copies, and the tray icon. Without
a tray, Qt prints that it has no tray icon and the app works on; the window then minimizes as usual.

## Building from scratch

Set up Roc, the Visual Studio 2022 Build Tools and Qt 6.8.3 as in [the main README](../../../README.md#building-from-scratch)
(steps 1 to 3; step 4, the Roc source, is for `glue` only), and run `roc cli/roc-qt.roc -- host` once. From the
`roc-qt-bridge` folder:

    roc cli/roc-qt.roc -- ui-test examples/native-windows-apps-comparison/clipboard-history
    roc cli/roc-qt.roc -- dev examples/native-windows-apps-comparison/clipboard-history
    roc cli/roc-qt.roc -- build examples/native-windows-apps-comparison/clipboard-history
    roc cli/roc-qt.roc -- package examples/native-windows-apps-comparison/clipboard-history

`ui-test` runs the tests in `tests/` without a window; `build` makes `build\clipboard-history.exe`.
It needs nothing beyond `qt6-main`.
