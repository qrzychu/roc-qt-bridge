# System Monitor

Processor, memory, disk, network and graphics memory over the last 60 samples, and a table of
the running processes to sort and filter.

**Original:** the system monitor of roc-native-windows
([source](https://github.com/lukewilliamboswell/roc-native-windows/tree/main/examples/system-monitor)).
`Monitor.roc` and the tests follow it.

    roc cli/roc-qt.roc -- dev examples/native-windows-apps-comparison/system-monitor
    roc cli/roc-qt.roc -- package examples/native-windows-apps-comparison/system-monitor

It only reads, and needs no administrator rights. Windows keeps some processes to itself; their
load, memory and handles show as 0. A process has no load until it was seen twice.

## Measuring

`Telemetry.watch!` measures in another thread and sends a message for every sample:

```roc
Telemetry.watch!(computer, watch, { every_ms: 1000, processes: Bool.True })

Measured({ answer, .. }) => { ..state, history: Monitor.append_sample(state.history, answer.system), ... }
```

Pause is `Telemetry.stop!`, and watching again with the same number replaces the watch before, so
a new interval is the same call. Processes are only listed while their tab is open.

In the original, the view has a `watch_latest` on the mode and the interval: changing one of these
cells starts and stops the sampling, so no handler can forget to. Here every handler that changes
them has to call `follow!`.

Tests don't measure this computer. If `measurements.json` is next to them, `Telemetry` gives what
is in it. The original's test runner also has a virtual clock, so it can test that a sample comes
after 1,000 ms and not after 999. That can't be tested here.

## Charts

[Qt Graphs](https://doc.qt.io/qt-6/qtgraphs-index.html) draws the lines, areas and bars; the little line of
a graphics card is a `Shape`. In the original, charts are part of the platform, take their points
straight from Roc, and come with legends and descriptions for screen readers. Here the legend is our
own, and a few lines of QML hand each list to its line.

## What differs

| | Here | Original |
| --- | --- | --- |
| Interface | QML, nine files | in `src/main.roc` |
| Table | a list with a header; Roc sorts and filters | a data grid with resizable, pinned columns |
| Network | network cards only | every interface but loopback, some of which count the same bytes again |
| Load of each processor | Windows' performance counters | `NtQuerySystemInformation` |
| If measuring fails | zeros | a message |

## Missing

- Pointing at a chart to read a value, and charts for screen readers
- Permission: the original makes an app ask for `Grants.telemetry`, here any app can measure

## Building from scratch

Set up Roc, the Visual Studio 2022 Build Tools and Qt 6.8.3 as in [the main README](../../../README.md#building-from-scratch)
(steps 1 to 3; step 4, the Roc source, is for `glue` only), and run `roc cli/roc-qt.roc -- host` once. From the
`roc-qt-bridge` folder:

    roc cli/roc-qt.roc -- ui-test examples/native-windows-apps-comparison/system-monitor
    roc cli/roc-qt.roc -- dev examples/native-windows-apps-comparison/system-monitor
    roc cli/roc-qt.roc -- build examples/native-windows-apps-comparison/system-monitor
    roc cli/roc-qt.roc -- package examples/native-windows-apps-comparison/system-monitor

`ui-test` runs the tests in `tests/` without a window; `build` makes `build\system-monitor.exe`.

**Qt Graphs.** The QML imports `QtGraphs`, so install the conda package `qt6-graphs=6.8.3` as well (in step 3 of the main
README it already is). It brings Qt Quick 3D, which Qt Graphs loads. Both are GPL-3.0 or commercial, with no LGPL option, which
matters for a `package` that you give away: see
[Licences](../../../README.md#licences-before-you-give-a-package-to-anyone). Without the package the QML check of `build` and `dev`
fails with a missing module.
