# Harbourline

A game: run three refrigerated depots for 13 weeks. Deliver at least 95% of the ordered pallets,
earn at least 14% operating margin, and lose at most 145 pallets. There is $120,000 to invest.

**Original:** the business dashboard of roc-native-windows
([source](https://github.com/lukewilliamboswell/roc-native-windows/tree/main/examples/business-dashboard)).
The simulation is theirs: `Harbourline.roc` is unchanged but for an import, `Ledger.roc` nearly so.
Both are under the UPL, see `../LICENSE-roc-native-windows.txt`. `Random.roc` is the part they use of
[roc-random](https://github.com/kili-ilo/roc-random), also UPL, see `LICENSE-roc-random.txt`; the
original downloads it as a package. So the same scenario has the same incidents and orders in both.

    roc cli/roc-qt.roc -- dev examples/native-windows-apps-comparison/business-dashboard
    roc cli/roc-qt.roc -- package examples/native-windows-apps-comparison/business-dashboard

## Playing

- **Weekly plan:** something goes wrong every week. Choose a response, move capacity, add shifts or
  buy a project, and see what each does to the forecast. *Advance week* makes it final.
- **Investment:** the four projects compared.
- **Finance:** the week against a week in which you do nothing, with a copy to export as CSV.
- **Quarter log:** what was decided, and what came of it. It opens when the quarter ends.

One way to win scenario 2026: always reroute, buy the cooling retrofit in week 1 and the dispatch
software in week 2. The UI tests play it.

## How it is made

One Roc object has the game, the plan, and what is chosen on the pages. `Desk.roc`,
`Investment.roc` and `Accounts.roc` turn that into texts and numbers, without Qt, so `roc test` covers
them. A change of the plan runs the forecast again, 40 scenarios each time.

The charts come about in two ways:

- bars in [Qt Graphs](https://doc.qt.io/qt-6/qtgraphs-index.html), with Roc's lists as their values;
- the others are rectangles and `Shape`s. Qt Graphs 6.8 has no dashed lines or bridge charts.

In the original, charts are Roc values (`Viz.Plan`) that their platform draws. One value gives the
picture, the table next to it, keyboard access and an SVG file, and can be compared in a test. That is
the better way for this many charts, and it is why the original has 29 in its investment section.
Here each kind is a QML file of its own, which can be changed while the app runs, and can't be tested from Roc.

## What differs

| | Here | Original |
| --- | --- | --- |
| Interface | 18 QML files | in Roc |
| Colours | Windows' light or dark | its own, light |
| State | one object | a store of cells |

## Missing

- Service operations: the investigation of one late order, with seven diagrams. It doesn't affect the game.
- In Investment, the pilot study (funding, customers, outcomes and network, 24 charts) and two
  of the five charts of priorities, the scorecard and the ranges. The scorecard's figures are in the table.
- In Finance, the tree of profit drivers, and exports to Excel, Word, PDF and SVG. CSV is there, with
  simpler columns. The tests don't cover saving the file: they can't use the system's file dialog.
- Arrow keys in charts, and a layout for windows narrower than 1000 pixels

## Building from scratch

Set up Roc, the Visual Studio 2022 Build Tools and Qt 6.8.3 as in [the main README](../../../README.md#building-from-scratch)
(steps 1 to 3; step 4, the Roc source, is for `glue` only), and run `roc cli/roc-qt.roc -- host` once. From the
`roc-qt-bridge` folder:

    roc cli/roc-qt.roc -- ui-test examples/native-windows-apps-comparison/business-dashboard
    roc cli/roc-qt.roc -- dev examples/native-windows-apps-comparison/business-dashboard
    roc cli/roc-qt.roc -- build examples/native-windows-apps-comparison/business-dashboard
    roc cli/roc-qt.roc -- package examples/native-windows-apps-comparison/business-dashboard

`ui-test` runs the tests in `tests/` without a window; `build` makes `build\business-dashboard.exe`.

**Qt Graphs.** The QML imports `QtGraphs`, so install the conda package `qt6-graphs=6.8.3` as well (in step 3 of the main
README it already is). It brings Qt Quick 3D, which Qt Graphs loads. Both are GPL-3.0 or commercial, with no LGPL option, which
matters for a `package` that you give away: see
[Licences](../../../README.md#licences-before-you-give-a-package-to-anyone). Without the package the QML check of `build` and `dev`
fails with a missing module.
