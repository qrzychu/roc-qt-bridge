# Qt examples in Roc and C++

Qt 6.8 examples as Qt Quick apps, once with the logic in Roc and once in C++. The interface is
QML on both sides, so only the language behind it differs.

| App | C++ | Roc | Original |
| --- | --- | --- | --- |
| [calculator](calculator) | 188 | 123 | [source](https://github.com/qt/qtbase/tree/6.8/examples/widgets/widgets/calculator) |
| [contactlist](contactlist) | 104 | 74 | [source](https://github.com/qt/qtdeclarative/tree/6.8/examples/quickcontrols/contactlist) |
| [subscription](subscription) | 84 | 56 | [source](https://github.com/qt/qtbase/tree/6.8/examples/corelib/bindableproperties) |

Lines of logic, without blank lines, comments and tests. Each page says what the numbers leave
out, and where C++ does better.

**Who wrote the C++:** the contact list is Qt's own code (BSD-3-Clause,
`LICENSE-Qt-BSD-3-Clause.txt`). The originals of the other two use Qt Widgets instead of QML, so
their C++ is written for this comparison, in current C++. If it can be better, please say so.

**Speed:** both use the same memory. A call takes a few microseconds longer in Roc. With a long
list it takes much longer, unless the list is a `QtList`, as in the contact list. See [the measurements](../../docs/performance.md).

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
