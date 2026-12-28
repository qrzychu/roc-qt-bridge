# Data grid

A table of 10,000 people: search, a click on a header to sort, scrolling through all rows, a row
that is edited where it is, and live updates.

    roc cli/roc-qt.roc -- dev examples/data-grid
    roc cli/roc-qt.roc -- package examples/data-grid
    roc cli/roc-qt.roc -- ui-test examples/data-grid

This one isn't based on an existing sample. It shows `QtCache` and `QtView`
([README](../../README.md#tables-qtcache-and-views)), and has a grid component for them.

## In Roc

The state has the people by id, in no order, and what the user chose:

```roc
Model : { people : QtCache(U64, Person), search : Str, column : [Name, City, Age, Score, Id], descending : Bool, selected : I64, ... }
```

The changes are pure functions on the cache, in a pure `update`:

```roc
Rename(id, name) => { ..model, people: model.people.update(id, |p| { ..p, name }) }
Remove(id) => { ..model, people: model.people.remove(id), selected: ... }
Reload => { ..model, people: model.people.load(fresh(model), |p| p.id), made: model.made + 1 }
```

What QML sees is a view of the cache, defined once. The filter and the order each name what they
depend on in the model:

```roc
people_view =
    QtView.of(|model| model.people)
        .filter(|model| model.search.with_ascii_lowercased(), matches)
        .sort_by(|model| model.column, sort_key)
        .descending(|model| model.descending)

qt_people = QtObject.create(people_object, "/people")
    .with_public_props(...)
    .with_view(people_view, |rows, info| { rows, total: info.total })
```

`People.rows` has all the rows that pass the filter, 10,000 at the start. The grid's `ListView`
only makes delegates for the rows on the screen, so it scrolls through all of them; "100,000
people" loads that many.

A change to one person moves that one row. "Tick", and the "Live updates" switch ten times a
second, give ten people another score: sort by score and watch them move. A new search text or
another column filters and sorts all rows again; the other direction sorts nothing. "Load again"
loads the list as a server would send it once more, with a few differences: only those are changes.

## The grid component

[qml/DataGrid.qml](qml/DataGrid.qml) is a search field, headers and rows for any such view. It
shows what it is given and says what the user asked for:

```qml
DataGrid {
    rows: People.rows
    columns: [{ role: "name", title: "Name", width: 260, editable: true, sortBy: "Name" }, { role: "age", title: "Age", width: 100, sortBy: "Age" }]
    keyRole: "id"; selectedKey: People.selected
    sortedBy: People.column; descending: People.descending
    total: People.total
    onSortRequested: by => People.sortBy(by)
    onRowSelected: key => People.select(key)
    onCellEdited: (key, role, text) => People.rename(key, text)
}
```

- **A `ListView`, not a `TableView`.** The platform's list model has one column and a role for
  each field. A `TableView` wants a column for each, which would take a model in between, in the
  host. A `ListView` delegate reads roles: a row is one delegate with a cell for each entry of
  `columns`, which reads `model[role]`. A row that moves keeps its delegate, and a changed field
  updates the one cell bound to it. What is lost: columns are not made on demand, so this is for
  tens of columns, and their widths are fixed.
- **The selection is a key.** The grid gets `selectedKey` and compares it with each row's
  `keyRole`. Roc keeps it in the state, so it survives sorting, filtering and a hot reload, and
  shows again when the row passes the filter again.
- **Editing.** The selected row shows a text field in the columns that are `editable`. What is
  typed goes out as `cellEdited` when the field is left or Return is pressed; the grid changes
  nothing itself.

## The tests

`tests/data-grid.scm`: sorting, the search, scrolling to the last of 10,000 rows, the selection,
editing, rows that come and go, live updates, and a hot reload that keeps all of it. A list
check reads every row the view has, so most tests search first.

A view changes its order where it is only while nothing else holds it, and the cache likewise.
That can be lost without any of those tests failing, so there is one for it, with an optimised build:

    roc cli/roc-qt.roc -- ui-test examples/data-grid examples/data-grid/tests-in-place --opt=speed

## Building from scratch

Set up Roc, the Visual Studio 2022 Build Tools and Qt 6.8.3 as in [the main README](../../README.md#building-from-scratch)
(steps 1 to 3; step 4, the Roc source, is for `glue` only), and run `roc cli/roc-qt.roc -- host` once. From the
`roc-qt-bridge` folder:

    roc cli/roc-qt.roc -- ui-test examples/data-grid
    roc cli/roc-qt.roc -- dev examples/data-grid
    roc cli/roc-qt.roc -- build examples/data-grid
    roc cli/roc-qt.roc -- package examples/data-grid

`ui-test` runs the tests in `tests/` without a window; `build` makes `build\data-grid.exe`.
It needs nothing beyond `qt6-main`.
