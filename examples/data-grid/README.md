# Data grid

A table of 10,000 people: search, a click on a header to sort, pages, a row that is edited where
it is, and live updates.

    roc cli/roc-qt.roc -- dev examples/data-grid
    roc cli/roc-qt.roc -- package examples/data-grid
    roc cli/roc-qt.roc -- ui-test examples/data-grid

This one isn't based on an existing sample. It shows `QtCache` and `QtObject.with_view`
([README](../../README.md#tables-qtcache-and-views)), and has a grid component for them.

## In Roc

The state has the people by id, in no order, and what the user chose:

```roc
Model : { people : QtCache(U64, Person), search : Str, column : Str, descending : Bool, page : U64, page_size : U64, selected : I64, ... }
```

The changes are pure functions on the cache, in a pure `update`:

```roc
Rename(id, name) => { people: all.update(id, |p| { ..p, name }), ... }
Remove(id) => { people: all.remove(id), ... }
Reload => { people: all.load(rows, |p| p.id), ... }
```

What QML sees is a view of the cache:

```roc
.with_view(
    |model|
        model.people.view()
            .filter_with(model.search.with_ascii_lowercased(), matches)
            .sort_with(model.column, sort_key)
            .descending(model.descending)
            .page(model.page, model.page_size)
            .map(|p| p),
    |rows, info| { rows, total: info.total, page: info.page, pages: info.pages },
)
```

A change to one person moves that one row in the view. "Tick", and the "Live updates" switch
ten times a second, give ten people another score: sort by score and watch them move. A new
search text or another column filters and sorts all rows again; another page or the other
direction only sends the page. "Load again" loads the list as a server would send it once more,
with a few differences: only those are changes. "100,000 people" does what it says.

## The grid component

[qml/DataGrid.qml](qml/DataGrid.qml) is a search field, headers, rows and paging for any such
view. It shows what it is given and says what the user asked for:

```qml
DataGrid {
    rows: People.rows
    columns: [{ role: "name", title: "Name", width: 260, editable: true }, { role: "age", title: "Age", width: 100 }]
    keyRole: "id"; selectedKey: People.selected
    sortRole: People.column; descending: People.descending
    page: People.page; pages: People.pages; total: People.total; pageSize: People.pageSize
    onSortRequested: role => People.sortBy(role)
    onRowSelected: key => People.select(key)
    onCellEdited: (key, role, text) => People.rename(key, text)
    onPageRequested: page => People.setPage(page)
}
```

- **A `ListView`, not a `TableView`.** The platform's list model has one column and a role for
  each field. A `TableView` wants a column for each, which would take a model in between, in the
  host. A `ListView` delegate reads roles: a row is one delegate with a cell for each entry of
  `columns`, which reads `model[role]`. A row that moves keeps its delegate, and a changed field
  updates the one cell bound to it. What is lost: columns are not made on demand, so this is for
  tens of columns, and their widths are fixed.
- **The selection is a key.** The grid gets `selectedKey` and compares it with each row's
  `keyRole`. Roc keeps it in the state, so it survives sorting, filtering, paging and a hot reload,
  and shows again when the row is back on the page.
- **Editing.** The selected row shows a text field in the columns that are `editable`. What is
  typed goes out as `cellEdited` when the field is left or Return is pressed; the grid changes nothing itself.

## The tests

`tests/data-grid.scm`: sorting, the search, pages, the selection, editing, rows that come and
go, live updates, and a hot reload that keeps all of it.

A view changes its order where it is only while nothing else holds it, and the cache likewise.
That can be lost without any of those tests failing, so there is one for it, with an optimised build:

    roc cli/roc-qt.roc -- ui-test examples/data-grid examples/data-grid/tests-in-place --opt=speed
