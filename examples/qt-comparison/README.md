# Qt examples in Roc and C++

Qt 6.8 examples as Qt Quick apps, once with the logic in Roc and once in C++. The interface is
QML on both sides, so only the language behind it differs.

| App | C++ | Roc | Original |
| --- | --- | --- | --- |
| [calculator](calculator) | 188 | 123 | [source](https://github.com/qt/qtbase/tree/6.8/examples/widgets/widgets/calculator) |
| [contactlist](contactlist) | 104 | 54 | [source](https://github.com/qt/qtdeclarative/tree/6.8/examples/quickcontrols/contactlist) |
| [subscription](subscription) | 84 | 56 | [source](https://github.com/qt/qtbase/tree/6.8/examples/corelib/bindableproperties) |

Lines of logic, without blank lines, comments and tests. Each page says what the numbers leave
out, and where C++ does better.

**Who wrote the C++:** the contact list is Qt's own code (BSD-3-Clause,
`LICENSE-Qt-BSD-3-Clause.txt`). The originals of the other two use Qt Widgets instead of QML, so
their C++ is written for this comparison, in current C++. If it can be better, please say so.

**Speed:** both use the same memory. A call takes a few microseconds longer in Roc, and much
longer with long lists. See [the measurements](../../docs/performance.md).

## Running them

Roc:

    roc cli/roc-qt.roc -- dev examples/qt-comparison/calculator
    roc cli/roc-qt.roc -- dev examples/qt-comparison/contactlist
    roc cli/roc-qt.roc -- dev examples/qt-comparison/subscription
    roc cli/roc-qt.roc -- ui-test examples/qt-comparison/calculator

As a folder that runs on a Windows computer without Qt (`<app>\build\package\<name>\`, see
[the main README](../../README.md#giving-an-app-to-someone-package)):

    roc cli/roc-qt.roc -- package examples/qt-comparison/calculator
    roc cli/roc-qt.roc -- package examples/qt-comparison/contactlist
    roc cli/roc-qt.roc -- package examples/qt-comparison/subscription

C++ (calculator and subscription): see `CMakeLists.txt`. The C++ versions run the same UI tests.

## Building from scratch

Set up Roc, the Visual Studio 2022 Build Tools and Qt 6.8.3 as in [the main README](../../README.md#building-from-scratch)
(steps 1 to 3; step 4, the Roc source, is for `glue` only), and run `roc cli/roc-qt.roc -- host` once. The Roc versions then
build with the commands under "Running them", and need nothing beyond `qt6-main`.

The C++ versions of calculator and subscription (the contact list's C++ is Qt's own and is not built) come from the
`CMakeLists.txt` in this folder. From a *x64 Native Tools Command Prompt for VS 2022* (or after `vcvars64.bat`), with Qt's `bin`
folder on `PATH`, in `examples\qt-comparison`:

    set PATH=<qt prefix>\bin;%PATH%
    cmake -S . -B build -G Ninja -DCMAKE_BUILD_TYPE=Release -DCMAKE_PREFIX_PATH=<qt prefix>
    cmake --build build
    build\calculator-cpp.exe
    build\calculator-cpp-test.exe calculator\tests
    build\subscription-cpp-test.exe subscription\tests

`<qt prefix>` is the folder with `lib\cmake\Qt6`: `..\..\..\tools\qtenv\Library` for the layout of the main README. Besides Qt
(Core, Gui, Network, Qml, Quick, Sql), the build compiles a few files of `host/src` into the test runner, so build it from a
clone, not from a copy of this folder alone.
