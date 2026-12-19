# Graphics

Pictures made in Roc: a time series of 12,000 samples, a node graph, a map with a table, and six
charts. All but the charts can be panned and zoomed.

**Original:** the graphics example of roc-native-windows
([source](https://github.com/lukewilliamboswell/roc-native-windows/tree/main/examples/graphics)).
The data, the texts and the tests follow it.

    roc cli/roc-qt.roc -- dev examples/native-windows-apps-comparison/graphics
    roc cli/roc-qt.roc -- package examples/native-windows-apps-comparison/graphics

## How Roc says what to draw

A picture is a list of shapes, a prop like any other. Each shape is a tag with its geometry and how
it looks:

```roc
dots = Graph.stages.map_with_index(
	|{ name, color, x, y }, id|
		Circle({ x, y, r: 13 }, [Fill(color), Stroke("card", 2), Mark({ layer: "nodes", id, label: name })]),
)
```

QML shows it with `Drawing`, a type that every roc-qt app has, and sends back what the user does:

```qml
Drawing {
    shapes: Stages.shapes
    view: Stages.view
    colors: page.colors
    onInput: event => Stages.canvas(event)
}
```

```roc
stages_event = |state, event|
	match event {
		Click({ mark: Mark({ id, .. }), .. }) => { ..state, selected: Stage(id) }
		Hover({ mark, .. }) => { ..state, hovered: stage_of(mark) }
		...
		_ => { ..state, view: Drawing.navigate(state.view, event, graph_navigation) }
	}
```

So what is drawn and what a click, a drag or a key means are both plain Roc functions, and
`roc test` can check them. `platform/Drawing.roc` lists all shapes and events.

- `view` pans and zooms in Qt without sending the shapes again. Line widths, dots and text keep
  their size.
- Colours can be names. QML says what they are, so light and dark need nothing from Roc.
- Only the shapes that changed are sent to Qt.
- `Drawing.to_svg` writes the same list as an SVG file.
- Marks with a label are visible to screen readers and to the UI tests: `(click (item "Parser"))`.

## Why a C++ item paints the list

`bench/` measures three painters for the same list, on 720 by 260 pixels. Milliseconds per frame,
with everything: the message, Roc making the list, sending it, and painting. "No painter" is the
same without the last part.

| What changes every frame | no painter | `Drawing` (C++) | QML `Canvas` | QML items |
| --- | --- | --- | --- | --- |
| a line of 1,440 points | 6 | **12** | 16 | 15 |
| 500 circles | 9 | **15** | 28 | 84 |
| 2,000 circles | 19 | **42** | 231 | 364 |
| one of 2,000 circles | 10 | 20 | 172 | **10** |

(QML items: a `Shape` for the line, a `Rectangle` per circle.)

`Canvas` needs no C++, but JavaScript has to read every shape, which is too slow from a few hundred
on. An item per shape is best when few of them change and worst when all do, and zooming moves them
all. So `Drawing` is a C++ item of 670 lines that paints with QPainter. For this app it is fast
enough: of the 16 ms a frame has at 60 Hz, painting the time series takes about 6, and Roc 1 to 2.

How far to trust this: best of several runs of an optimized build on a computer that was also doing other
work. They ran without a window, where Qt paints everything on the processor; with a graphics card the
QML items would do better, and `Drawing` has to copy its image there. To try it in a window:

    roc cli/roc-qt.roc -- run examples/native-windows-apps-comparison/graphics/bench

Limits that follow from it:

- With more than about 500 shapes that all change at once, it is no longer smooth. Points of a line are much
  cheaper than shapes, so put many values in one `Polyline`.
- Props from `with_public_props` are made again for every message to the object. So the time series
  and the map have their shapes in `with_computed`, which makes them again only when its key changed:

  ```roc
  	.with_computed(
  		|{ view, .. }| view,
  		|_state, view| { shapes: Series.shapes(view), overview: Series.overview(view) },
  	)
  ```

  A moving pointer then leaves the chart alone. Panning and zooming change the view, so they still
  make it: optimized, such a message to the time series takes 1 to 2 ms. In `dev` and `ui-test`,
  which don't optimize, it is about 20 ms, so dragging can feel slow there. `dev --opt=speed`
  optimizes, but a build then takes most of a minute.

## What differs

| | Here | Original |
| --- | --- | --- |
| Shapes | a list of tags | layers with a column per property, like `x`, `y` and `fill` |
| Panning | a message to Roc for every movement | previewed by the host, then told to Roc |
| Charts, map | made from shapes in this app (`Charts.roc`, `Regions.roc`) | ready in the platform (`Charts`, `GeoMap`) |
| Interface | QML, seven files | in `src/main.roc` |
| Roc | 1,230 lines | 2,541 lines |
| QML | 480 lines | none |

A list of shapes is easier to write, and columns are more compact for many marks. The original's
platform has more: charts with axes, legends and tooltips, maps, labels that avoid each other,
animation, and a view that follows the mouse without waiting for Roc. For ordinary charts in Qt, Qt Graphs does more than
`Charts.roc`.

Left out:

- printing, and copying a picture to the clipboard
- the animation of "Reset view" and of the buttons of the map
- smooth curves in the line and area charts, and saving a chart of the last page as SVG
- choosing several regions in the table (a box or a lasso on the map does)
- the small histogram in the rainfall slider

## Tests

Nine of the original's twelve specs are copied unchanged and pass, pixels included. `analytics-charts` is
without its saving and printing. `chart-export` is missing, as it is about file dialogs and
printing, and so is `demo`, which is a recording. `more.scm` adds pointing, boxes and the table's
keys. Two-finger zoom is tested as a touchpad gesture, not with two fingers on a screen.

## Building from scratch

Set up Roc, the Visual Studio 2022 Build Tools and Qt 6.8.3 as in [the main README](../../../README.md#building-from-scratch)
(steps 1 to 3; step 4, the Roc source, is for `glue` only), and run `roc cli/roc-qt.roc -- host` once. From the
`roc-qt-bridge` folder:

    roc cli/roc-qt.roc -- ui-test examples/native-windows-apps-comparison/graphics
    roc cli/roc-qt.roc -- dev examples/native-windows-apps-comparison/graphics
    roc cli/roc-qt.roc -- build examples/native-windows-apps-comparison/graphics
    roc cli/roc-qt.roc -- package examples/native-windows-apps-comparison/graphics

`ui-test` runs the tests in `tests/` without a window; `build` makes `build\graphics.exe`.

Nothing more: the charts here are drawn by `Drawing` (C++ in the host, QPainter), not by Qt Graphs. `bench/` is a second app
with the three painters compared; it opens a window: `roc cli/roc-qt.roc -- run examples/native-windows-apps-comparison/graphics/bench`.
