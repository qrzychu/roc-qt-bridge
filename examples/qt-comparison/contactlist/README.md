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
74 lines of Roc. Eleven lines on each side are the contacts themselves, and the Roc count
includes 13 lines of `main`, which C++ has in a file of its own. It was 54 lines with a plain
`List` and a search from the front, as Qt's has; the other 20 are a search by halves and the
types written out, for long lists.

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

The list is a [`QtList`](../../../README.md#long-lists-qtlist), which writes down what is done
to it, and the view is told about those rows. With a plain `List` the line is the same: Roc
then compares the lists, which is as good for eleven contacts and slower for ten thousand.

## A bug in the original

`append` puts a contact where its name belongs. `set` replaces it where it is, so after renaming
Angel Hogan to Zoe Hogan, Zoe is still the first row (checked by running `contactmodel.cpp`). In
Roc both go through `insert`:

```roc
Append(fullName, address, city, number) => {
	at = place(list.items(), fullName, none)
	list.insert(at, contact(fullName, address, city, number))
}
Set(row, fullName, address, city, number) => {
	to = place(list.items(), fullName, row)
	list.set(row, contact(fullName, address, city, number)).move(row, to)
}
```

Nothing about C++ makes this bug necessary. But there, replacing one row is the easy thing to
do, and moving it needs `beginMoveRows`. In Roc it is `move`, and the row keeps its delegate:
a contact that is open stays open when it is renamed.

## Where C++ does better

- **Sorting text.** `fullName > other.fullName` is one operator, and Qt has
  `localeAwareCompare`. Roc 0.1.0 has no order for text, so `before` compares bytes: it
  puts `É` after `Z`.
- **Speed.** A change to one contact takes two to three times as long as in C++, whatever
  the length of the list ([numbers](../../../docs/performance.md#lists)). Changing every
  contact at once takes far longer: Roc sends all rows, and C++ only says that they changed.
- **One place for the data.** The C++ model is the list the view reads. In Roc the list is in
  the state, and the host has a copy of the rows for the view.

## Running it

    roc cli/roc-qt.roc -- dev examples/qt-comparison/contactlist
    roc cli/roc-qt.roc -- package examples/qt-comparison/contactlist

`package` makes `examples\qt-comparison\contactlist\build\package\contactlist\`, a folder that runs on a Windows computer
without Qt; see [the main README](../../../README.md#giving-an-app-to-someone-package).
