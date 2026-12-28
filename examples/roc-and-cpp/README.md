# Roc next to a C++ library

A savings calculator. Roc works out the numbers, and [Qt Graphs](https://doc.qt.io/qt-6/qtgraphs-index.html),
a C++ library with QML components, draws them.

    roc cli/roc-qt.roc -- dev examples/roc-and-cpp
    roc cli/roc-qt.roc -- package examples/roc-and-cpp

`package` makes `examples\roc-and-cpp\build\package\roc-and-cpp\`, a folder that runs on a Windows
computer without Qt (71 MB). Qt Graphs is under the GPL or a commercial licence, with no LGPL
option, and so is such a package: see
[Licences](../../README.md#licences-before-you-give-a-package-to-anyone).

This one isn't based on an existing sample.

Roc objects and C++ components meet in QML, so neither knows about the other, and nothing in
the platform is specific to Qt Graphs.

**Roc to C++.** A list prop has `values`, a JS array that stays up to date:

```qml
BarSet { label: "Paid in"; values: Savings.paid.values }
```

**C++ to Roc.** A click on a bar is a message:

```qml
TapHandler { onTapped: Savings.barClicked(bar.index) }
```

## Other libraries

- **Qt's own:** install the module and import it. Qt Graphs is the package `qt6-graphs`
  from conda-forge, in the same version as Qt (6.8.3).
- **Your own C++:** a class with `QML_ELEMENT`, built as a QML module
  (`qt_add_qml_module`), works the same way. The example is `RocQt.Audio`: the classes are in
  [`host/audio`](../../host/audio), the end of [`host/CMakeLists.txt`](../../host/CMakeLists.txt)
  builds them, and the [media player](../native-windows-apps-comparison/media-player) uses them.
  `roc-qt` looks for modules in `platform/targets/qml`, so one that is built into that folder is
  found by `dev`, `build`, `ui-test` and `package`.

## Building from scratch

Set up Roc, the Visual Studio 2022 Build Tools and Qt 6.8.3 as in [the main README](../../README.md#building-from-scratch)
(steps 1 to 3; step 4, the Roc source, is for `glue` only), and run `roc cli/roc-qt.roc -- host` once. From the
`roc-qt-bridge` folder:

    roc cli/roc-qt.roc -- ui-test examples/roc-and-cpp
    roc cli/roc-qt.roc -- dev examples/roc-and-cpp
    roc cli/roc-qt.roc -- build examples/roc-and-cpp
    roc cli/roc-qt.roc -- package examples/roc-and-cpp

`ui-test` runs the tests in `tests/` without a window; `build` makes `build\roc-and-cpp.exe`.

**Qt Graphs.** The QML imports `QtGraphs`, so you need the conda package `qt6-graphs=6.8.3` (in step 3 of the main README it
already is), which brings Qt Quick 3D too. Without it the QML check of `build` and `dev` fails with a missing module. Both are
GPL-3.0 or commercial: see
[Licences](../../README.md#licences-before-you-give-a-package-to-anyone).

**No C++ of its own.** Qt Graphs is the C++ library, and it is used as it comes; nothing in the repository is compiled for
this example beyond `host.lib`. For your own C++ in a QML module, `host/audio` and the end of `host/CMakeLists.txt` are the
pattern (see "Other libraries" above); `roc-qt host` builds it.
