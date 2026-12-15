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
Increase => Ok(({ count: state.count + 1 }, []))
```

`tests/counter.scm` is the original's test, unchanged.

**What the original has and this doesn't:** the window's Mica background, the app icon, icons and
tooltips on the buttons, and buttons that stack in a narrow window.
