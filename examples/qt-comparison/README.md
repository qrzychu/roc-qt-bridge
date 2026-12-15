# Qt examples in Roc and C++

Official Qt 6.8 examples rebuilt on roc-qt, next to the C++ they come from
(`original/` in each folder, unchanged, BSD-3-Clause: `LICENSE-Qt-BSD-3-Clause.txt`).

These compare with the code Qt publishes, not with the best C++ one could write.
Each page also says where C++ does better. Results of the C++ versions come from
building and running them with Qt 6.8.3. Line counts leave out blank lines, comments and
tests.

| App | C++ | Roc | QML | Shows |
| --- | --- | --- | --- | --- |
| [calculator](calculator) | 343 | 117 | 55 | a state machine and errors, against Qt Widgets |
| [contactlist](contactlist) | 104 | 59 | 263 (Qt's) | a list model, and a bug in the original |
| [subscription](subscription) | 179 or 148 | 55 | 54 | values that depend on each other |

    roc cli/roc-qt.roc -- dev examples/qt-comparison/calculator
    roc cli/roc-qt.roc -- ui-test examples/qt-comparison/calculator
