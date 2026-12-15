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
  (`qt_add_qml_module`), works the same way if `QML_IMPORT_PATH` has the folder of the
  module. There is no example of that here yet.
