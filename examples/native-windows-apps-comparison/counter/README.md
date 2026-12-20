# Counter

**Original:** the counter of roc-native-windows
([source](https://github.com/lukewilliamboswell/roc-native-windows/tree/main/examples/counter)).

Both are Roc. The difference is where the interface lives:

| | Here | Original |
| --- | --- | --- |
| State and messages | `main.roc` | `src/main.roc` |
| Interface | `qml/Main.qml` | `src/main.roc` too |

In the original a button changes the count itself:

```roc
Ui.button("Increase", { on_press: count.update(|n| n + 1), emphasis: Accent, ... })
```

Here it sends a message, and Roc decides what that means:

```qml
Button { text: "Increase"; highlighted: true; onClicked: Counter.increase() }
```

```roc
Increase => count + 1
```

`tests/counter.scm` is the original's test, unchanged.

**What the original has and this doesn't:** the window's Mica background, the app icon, icons and
tooltips on the buttons, and buttons that stack in a narrow window.

## Running it

    roc cli/roc-qt.roc -- dev examples/native-windows-apps-comparison/counter
    roc cli/roc-qt.roc -- package examples/native-windows-apps-comparison/counter

`package` makes `examples\native-windows-apps-comparison\counter\build\package\counter\`, a folder that runs on a Windows computer
without Qt; see [the main README](../../../README.md#giving-an-app-to-someone-package).

## Building from scratch

Set up Roc, the Visual Studio 2022 Build Tools and Qt 6.8.3 as in [the main README](../../../README.md#building-from-scratch)
(steps 1 to 3; step 4, the Roc source, is for `glue` only), and run `roc cli/roc-qt.roc -- host` once. From the
`roc-qt-bridge` folder:

    roc cli/roc-qt.roc -- ui-test examples/native-windows-apps-comparison/counter
    roc cli/roc-qt.roc -- dev examples/native-windows-apps-comparison/counter
    roc cli/roc-qt.roc -- build examples/native-windows-apps-comparison/counter
    roc cli/roc-qt.roc -- package examples/native-windows-apps-comparison/counter

`ui-test` runs the tests in `tests/` without a window; `build` makes `build\counter.exe`.
It needs nothing beyond `qt6-main`.
