# Contact List

Contacts grouped by first letter, with add, edit and remove.

**Original:** Qt's contact list example
([page](https://doc.qt.io/qt-6/qtquickcontrols-contactlist-example.html),
[source](https://github.com/qt/qtdeclarative/tree/6.8/examples/quickcontrols/contactlist)). Its C++ and
QML are in `original/`, unchanged.

**The QML is Qt's own.** Seven places changed: the calls go to `Contacts` instead of the model,
and one missing contact is handled. Five more lines give controls a name for the tests.
(`.ui.qml` files are renamed to `.qml`, and Qt Design Studio's mock model is left out.)

What differs is the model: 104 lines of C++ (`contactmodel.h`, `contactmodel.cpp`) against
44 lines of Roc. Eleven lines on each side are the contacts themselves, and the Roc count
includes 7 lines of `main`, which C++ has in a file of its own.

## What C++ needs to show a list

```cpp
enum ContactRole { FullNameRole = Qt::DisplayRole, AddressRole = Qt::UserRole, CityRole, NumberRole };
int rowCount(const QModelIndex & = QModelIndex()) const;
QVariant data(const QModelIndex &index, int role = Qt::DisplayRole) const;
QHash<int, QByteArray> roleNames() const;
```

Each field appears in the enum, `data`, `roleNames`, `get`, `append` and `set`, and every change
needs the right `beginInsertRows`, `endInsertRows` or `dataChanged`. In Roc:

```roc
.with_public_props(|list| { items: list })
```

Roc compares the old and the new list, and tells the view which rows changed.

## A bug in the original

`append` puts a contact where its name belongs. `set` replaces it where it is, so after renaming
Angel Hogan to Zoe Hogan, Zoe is still the first row (checked by running `contactmodel.cpp`). In
Roc both go through `insert`:

```roc
Append(fullName, address, city, number) => insert(list, contact(...))
Set(row, fullName, address, city, number) => insert(list.drop_at(row), contact(...))
```

Nothing about C++ makes this bug necessary. But there, replacing one row is the easy thing to
do, and moving it needs `beginMoveRows`.

## Where C++ does better

- **Sorting text.** `fullName > other.fullName` is one operator, and Qt has
  `localeAwareCompare`. Roc 0.1.0 has no order for text; the platform's `Text.compare_exact`
  compares bytes, which is the order of `>` here too. Neither puts `É` next to `E`.
- **Control over rows.** Roc finds the rows that changed by comparing the whole old and new list, and
  only keeps the start and end that stayed the same. Moving a contact far updates every row in
  between, and the view can't animate it as a move. A `QtList` has `move` for that (see
  [long-list](../../long-list)); this list is a plain `List`.

## Running it

    roc cli/roc-qt.roc -- dev examples/qt-comparison/contactlist
    roc cli/roc-qt.roc -- package examples/qt-comparison/contactlist

`package` makes `examples\qt-comparison\contactlist\build\package\contactlist\`, a folder that runs on a Windows computer
without Qt; see [the main README](../../../README.md#giving-an-app-to-someone-package).

## Building from scratch

Set up Roc, the Visual Studio 2022 Build Tools and Qt 6.8.3 as in [the main README](../../../README.md#building-from-scratch)
(steps 1 to 3; step 4, the Roc source, is for `glue` only), and run `roc cli/roc-qt.roc -- host` once. The Roc version, from the
`roc-qt-bridge` folder:

    roc cli/roc-qt.roc -- ui-test examples/qt-comparison/contactlist
    roc cli/roc-qt.roc -- dev examples/qt-comparison/contactlist
    roc cli/roc-qt.roc -- package examples/qt-comparison/contactlist

It needs nothing beyond `qt6-main`.

There is no C++ version to build: the C++ here is Qt's own (`original/`, with its `main.cpp`, model and QML, unchanged), kept
to read and not part of `CMakeLists.txt`.
