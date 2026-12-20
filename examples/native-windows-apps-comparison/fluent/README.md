# Fluent 2 Gallery

Fluent controls in eight categories, with one theme, backdrop and density for all of them.
**Ctrl+K** finds a page, a theme or a setting; **Ctrl+I** shows the theme as it is now.

![Collections, in light](light.png)

![Graphics, in dark](dark.png)

**Original:** the Fluent 2 gallery of roc-native-windows
([source](https://github.com/lukewilliamboswell/roc-native-windows/tree/main/examples/fluent)).
The pages, themes, sample data and tests follow it.

    roc cli/roc-qt.roc -- dev examples/native-windows-apps-comparison/fluent
    roc cli/roc-qt.roc -- package examples/native-windows-apps-comparison/fluent

## What Qt's Fluent style has

Qt 6.8 comes with a Fluent style, `QtQuick.Controls.FluentWinUI3`. Compared with what the
original shows:

| In the style | Made here from simpler parts (`qml/fluent`) | Missing |
| --- | --- | --- |
| Button: standard, accent (`highlighted`), subtle (`flat`) | Critical button: an accent button with a red accent | Split button |
| CheckBox with three states, Switch, RadioButton | Label, note and error around a field: `FieldFrame`, `InputField` | Histogram in a range slider |
| Slider, RangeSlider, ProgressBar | `ProgressRing` with a value (the style has only BusyIndicator) | Half-circle and bullet gauges |
| ComboBox | `Choice` (with a label), `SearchBox`, `Chip` | ComboBox with a search |
| TextField, TextArea, SpinBox | Number box, masked fields: an `InputField` and Roc | |
| TabBar, ToolBar, ToolButton | `Segmented`; document tabs, on the Layout page | Breadcrumbs |
| ItemDelegate, for lists | `ColumnHeader`, `TreeList`; the tables are lists with columns | Data grid with pinned and resizable columns |
| Menu, context menu, Popup, Dialog, ToolTip | `Flyout` (also the teaching tip), `ContentDialog` | Shortcuts shown in a menu |
| SplitView, ScrollBar, Drawer, MonthGrid (from Qt's other styles) | `DateField`, `TimeField` | Date range in one field |
| | `Card`, `Badge`, `InfoBar`, `Toast`, `Expander`, `NavigationPane`, `Skeleton`, `EmptyState`, `IconButton`, `FontIcon`, `Caption` | System tray icon |
| Qt Graphs, not part of the style | Line, bar, donut and spark charts, in `qml/charts` | Shader surfaces |

The components in `qml/fluent` know nothing of this app or of Roc. They take their colors from
the palette (`accent`, `windowText`, and `alternateBase` for cards), so the folder can be copied, or
move to a shared place. Each shows what it is told and says what the user did:

```qml
Expander {
    title: "Layout spacing guidelines"
    expanded: Layouts.expanded
    onToggled: expanded => Layouts.expanded = expanded
}
```

## The state, in nine objects

One object for the whole gallery would have some 180 props. Here there is one per
page, because a page's demos belong together and no page needs another's, and two for what all
pages share:

| Object | Keeps |
| --- | --- |
| `Gallery` | the page, the search, the command palette, the toasts |
| `Look` | mode, theme, accent, backdrop, density, frame, size limits; Save and Revert |
| `Samples` | the preview on Appearance, and the swatch on Tokens |
| `Basics`, `Pickers`, `Collections`, `Layouts`, `Overlays`, `Graphics` | the demos of their page |

They talk with messages: the command palette (`Gallery`) sends `SetTheme` to `Look`, and any of
them sends `ShowToast` to `Gallery`. Roc checks that the other one has that slot.

What a message does to an object's state is a function without effects, `change_overlays` and
the like, with tests at the end of `main.roc`. The effects next to it only say what is sent or
written (`Gallery`'s handler does both in one place):

```roc
.with_update(change_pickers)
.with_effects(
	|_, slot|
		match slot {
			Copy(text) => Clipboard.write!(text)
			_ => {}
		},
)
```

What doesn't need an object is in plain modules with their own tests: `Theme.roc` (colors),
`Catalog.roc` (pages, search, commands, queue of toasts), `Forms.roc` (validation, dates, masks,
undo), `Format.roc` (numbers, sums) and `Data.roc` (sorting, trees, the table). Some things Roc does
here:

- A number box takes `12 * 3`. Roc works it out, checks the limits, and keeps the last good number.
- A phone number is kept as digits. The field shows what Roc makes of them, with every key.
- A tree is a list of the rows that are visible; Roc leaves out what is folded.
- The accent is made darker in light and lighter in dark until text on it can be read.

In QML stay the calendar's grid, dragging, scrolling, what is under the mouse, and the four seconds
that a toast is on screen (`Toast` counts them and then tells Roc).

## Compared

| | Here | Original |
| --- | --- | --- |
| Size | 1,020 lines of Roc in `main.roc`, 930 in modules, 3,200 of QML | 5,200 lines of Roc |
| Interface | 13 QML files for the app, 24 components, 5 for charts | `src/main.roc` |
| State | nine objects | one store of some 100 cells |
| Controls | Qt's, plus the components here | a library with all of them, made for Fluent |
| Backdrop | painted in the window | Windows' own Mica and Acrylic, or a shader |
| Density | rows, gaps and padding | also the height of every control |
| Accent of Windows | not offered as a theme | a theme of its own |
| Table | sorts and edits; five rows | virtual, with pinned columns and totals |
| High contrast | not handled | handled |

The original is better where its library is: it has more controls, and they all follow
density. Its whole gallery is one language, and its types reach into the interface. Here the looks
can be changed while the app runs without building anything, and a missing control is a file of
20 to 100 lines of QML.

## What is missing

- Real Mica and Acrylic. They need a see-through window, which can't be tried without showing one.
- The title bar's color, the border and the corners are set with `WindowFrame`, as Windows 11 has
  them. No test can see that: **it hasn't been tried on a real window yet.**
- The tray icon, the split button, the rich text of the original's tooltips, the half-circle gauge,
  and what else is in the last column above.
- A release build takes Roc 0.1.0 about three minutes; `dev` takes a second.
- Dropping files works through Qt's `DropArea`; the tests cover only the Roc part.

## Tests

    roc cli/roc-qt.roc -- ui-test examples/native-windows-apps-comparison/fluent
    roc test examples/native-windows-apps-comparison/fluent/main.roc

The tests are the original's where they apply, in fewer files. Left out are its counts of redraws,
the tray, file dialogs, and the demo. Its steps for data grids and pickers are written with clicks
and typing here.

## Building from scratch

Set up Roc, the Visual Studio 2022 Build Tools and Qt 6.8.3 as in [the main README](../../../README.md#building-from-scratch)
(steps 1 to 3; step 4, the Roc source, is for `glue` only), and run `roc cli/roc-qt.roc -- host` once. From the
`roc-qt-bridge` folder:

    roc cli/roc-qt.roc -- ui-test examples/native-windows-apps-comparison/fluent
    roc cli/roc-qt.roc -- dev examples/native-windows-apps-comparison/fluent
    roc cli/roc-qt.roc -- build examples/native-windows-apps-comparison/fluent
    roc cli/roc-qt.roc -- package examples/native-windows-apps-comparison/fluent

`ui-test` runs the tests in `tests/` without a window; `build` makes `build\fluent.exe`.
It needs nothing beyond `qt6-main`.
