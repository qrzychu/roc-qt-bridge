# Database Browser

Look around in a SQLite file: its tables, pages of rows, and queries of your own.

**Original:** the database browser of roc-native-windows
([source](https://github.com/lukewilliamboswell/roc-native-windows/tree/main/examples/database-browser)).
`Browser.roc`, the sample data and the tests follow it.

    roc cli/roc-qt.roc -- dev examples/native-windows-apps-comparison/database-browser
    roc cli/roc-qt.roc -- package examples/native-windows-apps-comparison/database-browser

`package` makes `examples\native-windows-apps-comparison\database-browser\build\package\database-browser\`,
a folder that runs on a Windows computer without Qt; see
[the main README](../../../README.md#giving-an-app-to-someone-package). The sample database in
`assets\` goes along.

## Queries in the background

A query runs in another thread, so a slow one doesn't stop the window. Both versions say what to
read, and get told when it is done.

Here the answer is a message to the object, handled like any other:

```roc
Run => read_page!(state, state.sql, state.parameter, 0)
Cancel => { SQLite.cancel!(rows_query) ... }
QueryDone({ id, answer }) => ...
```

`SQLite.start!` takes the address of the object, so Roc knows that the object gets a `QueryDone`, and
leaving that slot out is an error.

The original declares the work as a worker task (`read_page`) and watches a cell: setting
`pending` to `Running(request)` starts it, and setting it to `Idle` cancels it. That keeps effects
out of the handlers; here a handler does them itself.

## What differs

| | Here | Original |
| --- | --- | --- |
| Interface | QML, five files | in `src/main.roc` |
| Schema | a list with columns that unfold | a tree view |
| Rows | a list of rows, 200 at a time | a data grid with resizable columns, 500 at a time |
| Saved queries | in the app's own database | the same |
| Time limit for a query | none, only Cancel | one minute |
| Sample | 5,000 events | 50,000 events |

## Building from scratch

Set up Roc, the Visual Studio 2022 Build Tools and Qt 6.8.3 as in [the main README](../../../README.md#building-from-scratch)
(steps 1 to 3; step 4, the Roc source, is for `glue` only), and run `roc cli/roc-qt.roc -- host` once. From the
`roc-qt-bridge` folder:

    roc cli/roc-qt.roc -- ui-test examples/native-windows-apps-comparison/database-browser
    roc cli/roc-qt.roc -- dev examples/native-windows-apps-comparison/database-browser
    roc cli/roc-qt.roc -- build examples/native-windows-apps-comparison/database-browser
    roc cli/roc-qt.roc -- package examples/native-windows-apps-comparison/database-browser

`ui-test` runs the tests in `tests/` without a window; `build` makes `build\database-browser.exe`.

Nothing more. SQLite comes with `qt6-main` (the SQL driver `qsqlite`), and the sample database `assets\sample.db` is in the
repository.
