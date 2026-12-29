# Memory and processor time

Measured on 16 December 2026: Ryzen 7 PRO 4750U, Windows 11, Qt 6.8.3, Roc 0.1.0. All apps are optimised
builds. They ran without a window, so Qt painted in software and no graphics card was used. Other work ran on the
computer, so small differences mean nothing.

## In short

- **Memory is the same** as for C++. Qt takes nearly all of it.
- **A call takes a few µs longer** than in C++, 17 against 14 µs for a digit in the calculator.
- **Long lists cost more, unless the list is a `QtList`.** Only the rows that changed go to QML, but to find them
  Roc looks at every row of a plain list, where C++ touches one. A `QtList` writes down its own changes: changing
  one of 10,000 contacts takes 0.02 ms with it and 5 ms without, against 0.006 ms in C++. See [Lists](#lists).
- **A table that is searched, sorted and paged** (`QtCache` and a view): a change to one of 100,000 rows takes
  8 to 21 µs, also when the row moves in the order, against 2 µs in C++ when it stays and 223 µs when it moves.
  Adding and removing take 68 and 84 µs against 335 and 920. A new search text or sort column goes over all
  rows in both, and takes Roc a half to a third of the time. See [Tables](#tables).
- **An app that does nothing uses no processor time**, in both.

## Roc against C++, with the same QML

The three apps in [qt-comparison](../examples/qt-comparison). A script in the QML made the same calls in both, and the
time includes what QML does with the result. Medians of five runs.

| | Roc | C++ |
| --- | --- | --- |
| **Memory after the start** (private) | | |
| calculator | 25.1 MB | 25.6 MB |
| subscription | 24.6 MB | 24.7 MB |
| contactlist | 27.8 MB | 27.9 MB |
| **Memory after the calls below** | | |
| calculator, 55,000 calls | 25.6 MB | 26.1 MB |
| subscription, 60,000 calls | 25.3 MB | 25.5 MB |
| contactlist, 1,000 contacts | 33.8 MB | 32.6 MB |
| **Time of one call** | | |
| calculator: type a digit | 17 µs | 14 µs |
| calculator: `12 + 34 =`, seven calls | 99 µs | 78 µs |
| subscription: change the age | 18 µs | 14 µs |
| subscription: change the country | 28 µs | 30 µs |
| contactlist | see [Lists](#lists) | |
| **The exe, without Qt** | 1.1 MB | 0.05 to 0.12 MB |

Starting took about half a second of processor time in both. The Roc apps were a little quicker (0.41 to 0.55 s
against 0.48 to 0.64 s), but they ran from a package, with fewer Qt plugins to look through, so that says nothing
about Roc.

### Why Roc takes longer

For a digit in the calculator, Roc needs about 3 µs to read the message, run the slot, make the props and compare them.
The rest is Qt, as in C++: it tells QML, which runs its bindings and lays out the text.

- **Values are converted, but not to text.** A message and the changed props cross as a flat list of small nodes in memory,
  because the host can't know the types of the app ([native boundary](native-boundary.md)). It is part of the 3 µs.
- **QML finds the objects as singleton types**, as it does C++'s. They used to be context properties, which Qt looks up by
  name each time, and a call took 2 to 4 times as long as now. QML files in a folder whose `qmldir` has no `import Roc`
  still get them that way.
- For a list it grows with the list, also if one row changed: see [Lists](#lists). `with_computed` leaves it out when
  the list did *not* change: typing in another field next to 10,000 rows took 8.8 ms without it and 0.1 ms with it.

The measuring also found a slow function in the contact list itself, which copied the list once per row. Fixing it made
a change 3 times faster. C++ code can have the same mistake, but there a list isn't copied unless you ask for it.

### Lists

#### With a `QtList`

> Note: the contact list in the repository is a plain `List` again (commit 824a254); the sorted insert and the rename that
> moves a row are now in [examples/long-list](../examples/long-list), which uses a `QtList`. The `QtList` columns below were
> measured with the contact list written with a `QtList`, which is no longer in the repository. The numbers are unchanged.

Measured on 19 December 2026 with the contact list, which uses a `QtList`, built with `roc-qt build` (optimised,
not packaged), against Qt's C++ with the same QML and the same script in it, both without a window. The time of one
call in µs, medians of three runs.

| | `QtList` | `with_rows` (since removed) | Plain list prop | C++ |
| --- | --- | --- | --- | --- |
| **1,000 contacts** | | | | |
| change one where it is | 16 | 92 | 602 | 5.8 |
| add one | 27 | 103 | 517 | 17 |
| remove one | 33 | 97 | 557 | 10 |
| rename one, which sorts it in again | 41 | 138 | 638 | 22 |
| change all | 2,130 | 2,615 | 4,025 | 95 |
| **10,000 contacts** | | | | |
| change one where it is | 22 | 1,667 | 5,383 | 5.7 |
| add one | 147 | 847 | 5,977 | 70 |
| remove one | 147 | 850 | 6,293 | 63 |
| rename one, which sorts it in again | 238 | 1,739 | 6,100 | 133 |
| change all | 22,820 | 24,025 | 28,095 | 245 |

- **`QtList`**: the app as it is in the repository. A change to one row no longer grows with the list, and the list is
  changed where it is: a copy would be a block of memory of 96 KB or 960 KB, and the largest block Roc asked
  for in a change or a rename was 4 KB. In adding and removing, one call of 300 asked for a block of the list's
  size: the list growing, and once after the first row was removed. The second is gone since (see below).
- **`with_rows`** and **plain list prop**: the same app with a `List` in the state, the same search, and
  `List.insert` and `drop_at` for the changes. These two columns are from another run of the same day, with a
  counter of Roc's allocations in the host and more other work on the computer; in that run the `QtList` column
  was 22 to 44 at 1,000 contacts and 27 at 10,000. With `with_rows` the list is copied once or twice a call, with a
  plain prop every row is encoded as well. `with_rows`, which compared the rows of the state with `==`, was removed on 29
  December 2026: a `QtList` is faster in every row of the table, and no app used it.
- **C++**: Qt's own model, with two functions added that find a contact's place by halving, as the Roc app does,
  and move a renamed contact with `beginMoveRows`. Qt's own `append` searches from the front and its `set` leaves a
  renamed contact where it is. "Change one where it is" is Qt's own `set`, which doesn't search; Roc's does.
- A row that comes, goes or moves is drawn at the view's next frame, in both. That time is not in these numbers.

**Since that table**, two things changed, and the `QtList` column for adding, removing and renaming is lower:

- The host shifts its rows with one `memmove` when a row comes, goes or moves. Qt moved them one by one, which
  was most of the host's time for such a call.
- `QtList.remove` of the first row no longer leaves the list as a slice of its block. Roc copies such a list at
  the next row that comes or goes, so a list that drops its oldest row for each new one copied all rows at every
  second call.

Measured again the same day, medians of three runs, another session than the table's (µs):

| 10,000 contacts | `QtList` | C++ |
| --- | --- | --- |
| change one where it is | 23 | 6.3 |
| add one | 97 | 77 |
| remove one | 107 | 73 |
| rename one, which sorts it in again | 113 | 171 |

At 1,000 contacts: 22, 33, 23 and 36 against 6.3, 17, 13 and 26. The rename is faster than the C++ because the
C++ model moves its contacts one by one, as the host did.

**How even a call is.** With a list of 10,000 rows of 40 bytes, 3,000 calls of each kind, five runs (µs for the
whole call; the median of each call over the runs, so without what other programs did to one run):

| | Median | 99 of 100 calls below | Slowest |
| --- | --- | --- | --- |
| change a row | 11 | 14 | 167 |
| add a row inside | 70 | 152 | 311 |
| remove a row inside | 56 | 146 | 943 |
| move a row | 58 | 160 | 207 |
| add at the end | 21 | 39 | 745 |

What makes a call slow, from the largest: QML's garbage collector (0.2 to 1.4 ms, about one call in 2,300 that
changes a count shown in a binding), a row that is on screen (100 to 150 µs for its delegate), the list's block
or the host's row array growing (once for each doubling, 80 to 190 µs in Roc at these lengths), and the list's
log of changes dropping its older half (2 µs every 64 changes). None is a copy of the list.

**Since then too**, the list model makes Qt values only of the rows QML reads (see
[architecture.md](architecture.md)), and all rows of a `QtList` go to the host without a copy on the way. That is
for the calls that send all rows. Measured in one session with the host before, the host after and C++ in turn, more
other work on the computer than for the table above; medians of three runs:

| | Before | Now | C++ |
| --- | --- | --- | --- |
| change all, 1,000 contacts | 2,545 | 555 | 115 |
| change all, 10,000 contacts | 17,655 | 4,545 | 190 |
| 1,000 new contacts in one call | 2,089 | 551 | 770 |
| 10,000 new contacts in one call | 15,610 | 5,852 | 7,238 |

The other rows of the table above changed by less than the runs differ. 10,000 contacts take 3.8 MB instead of 6.5 MB
(C++ 2.1 MB) while only roles are read; a row read whole (`modelData`, `get`, `values`) is kept as a Qt value as
well, and with all rows read that way it is 8.7 MB.

What is left of the difference:

- **One row: about 16 µs more than C++.** About 10 µs in Roc (the message is parsed, the props are encoded in
  short twice, the row is encoded, and about 35 small blocks of memory are asked for and freed), and 7 µs in the
  host, which makes Qt values of the row.
- **Adding and removing: about a third more than C++ at 10,000 rows** (twice, in the table above). Both shift
  half the list on average. Roc does it in its state, and the host does it again in its copy for the view. Roc's
  `insert` and `move` swap the row along one place at a time, 6 ns a place for a row of 40 bytes and about 14
  for a contact: `List.insert` would copy the list. `remove` costs about as much for each row behind the one
  that goes.
- **Change all: 5 to 24 times C++.** Every row is still encoded in Roc (0.25 µs a row, more than half of the call),
  copied into the model's bytes and freed. C++ keeps its own strings, says "all changed", and Qt reads the rows on
  screen. `map` and `replace` send all rows by design. Without encoding the rows the call would take about 0.2 ms
  in Roc for 10,000 rows: the host would have to ask Roc for the rows it shows. Not built.
- **The app's own search.** Roc has no order for text, so each comparison copies both names to bytes first: 10
  to 14 comparisons for a place, two small blocks each.

#### With a plain list

Measured on 17 December 2026 with the contact list, built with `roc-qt build` (optimised, not packaged). The time of
one call in µs, medians of three runs. Other work ran on the computer: single runs differed by up to a third.

| | Before | Roc | Roc, `with_rows` (since removed) | C++ |
| --- | --- | --- | --- | --- |
| **1,000 contacts** | | | | |
| change one where it is | 1,035 | 441 | 128 | 4.5 |
| add one | 1,130 | 347 | 120 | 23 |
| remove one | 1,090 | 290 | 77 | 10 |
| rename one, which sorts it in again | 1,700 | 331 | 156 | 23 |
| change all | 2,410 | 1,810 | 1,975 | 85 |
| **10,000 contacts** | | | | |
| change one where it is | 10,070 | 6,320 | 2,010 | 5.3 |
| add one | 10,670 | 6,350 | 1,090 | 133 |
| remove one | 10,350 | 5,440 | 777 | 60 |
| rename one, which sorts it in again | 16,200 | 5,950 | 1,770 | 157 |
| change all | 21,430 | 22,120 | 22,550 | 210 |
| **One of many objects** (`create_many`, [todos](../examples/todos)) | | | | |
| edit one of 1,000 todos | 2,060 | 32 | | 3.2 |
| edit one of 10,000 todos | 38,100 | 247 | | 3.5 |

- **Before**: Roc encoded the whole list, compared it and sent it whole, and the host hashed every row. For a group it
  sent the props of every object.
- **Roc**: the app as it is. Roc still encodes every row, then compares the rows and sends the ones that changed.
- **`with_rows`** (removed since, see [`QtList`](#lists)): Roc compared the rows of the state with `==` and encoded
  only the rows that changed. About 25 ns for a row. The app's own code was then what took longest: sorting a contact in was half of the 128 µs, because Roc
  has no order for text and the app compares bytes it has to copy first.
- **C++**: Qt's own model. Its `set` leaves a renamed contact where it is; for "rename one" it got a `setSorted` that
  moves the row. The C++ of the todos was written for this, with the same QML.
- A row that comes, goes or moves is drawn at the view's next frame, in both. That time is not in these numbers.

What is left grows with the list, because a Roc value doesn't change: a changed list is a new list. The app copies it,
Roc compares it with the old one and frees the old one. Removing a contact shows what that costs, as the app does
nothing else there: 0.08 ms for 1,000 rows and 0.8 ms for 10,000. C++ changes the one row.

"Change all" is no faster than before: every row is encoded, and the host makes Qt values of all of them at once,
which takes 1 µs for a row. C++ keeps its own strings and hands Qt only the rows on screen.

### Tables

Measured on 19 December 2026 with the table of [examples/data-grid](../examples/data-grid): a `QtCache` of people
and a view of it (search in two fields, sort by a column, pages of 50), built with `roc-qt build`. Against the same
table in C++ for the same QML: a `QAbstractListModel`, a `QSortFilterProxyModel` that reads the people directly, and
a model for one page of it. Both without a window. µs for one call, without what QML takes to make the call: in Roc
the call into Roc and the host taking the changes, in C++ the method with the signals it sends. 1,000 calls of each
kind (30 of the three that go over all rows, 10 loads), medians of three runs.

| | Roc | 99 of 100 below | Slowest | C++ | 99 of 100 below | Slowest |
| --- | --- | --- | --- | --- | --- | --- |
| **10,000 people** | | | | | | |
| change one on the page | 24 | 293 | 377 | 1.3 | 2.5 | 15 |
| change one on another page | 14 | 30 | 84 | 1.6 | 3.0 | 17 |
| change one that the filter leaves out | 9.0 | 19 | 52 | 1.0 | 1.9 | 11 |
| add one | 46 | 149 | 1,001 | 62 | 134 | 976 |
| remove one | 59 | 157 | 672 | 122 | 267 | 592 |
| change one so that it moves in the order | 13 | 48 | 74 | 36 | 71 | 135 |
| type a letter in the search field | 1,275 | | 10,816 | 2,037 | | 12,930 |
| sort by another column | 3,742 | | 10,309 | 8,664 | | 23,365 |
| turn the order around | 55 | | 259 | 5,908 | | 13,083 |
| another page | 74 | 197 | 638 | 27 | 91 | 620 |
| load the list again, 5 differences | 4,259 | | 4,974 | 2,262 | | 3,191 |
| **100,000 people** | | | | | | |
| change one on the page | 17 | 170 | 266 | 2.5 | 4.0 | 26 |
| change one on another page | 13 | 23 | 60 | 2.3 | 4.5 | 25 |
| change one that the filter leaves out | 8.1 | 14 | 46 | 1.6 | 3.0 | 12 |
| add one | 68 | 205 | 1,134 | 335 | 786 | 4,837 |
| remove one | 84 | 191 | 564 | 920 | 2,003 | 2,503 |
| change one so that it moves in the order | 21 | 60 | 108 | 223 | 506 | 767 |
| type a letter in the search field | 11,201 | | 89,620 | 24,272 | | 851,924 |
| sort by another column | 44,270 | | 90,320 | 151,454 | | 358,683 |
| turn the order around | 48 | | 274 | 204,455 | | 234,158 |
| another page | 51 | 191 | 344 | 39 | 116 | 534 |
| load the list again, 41 differences | 42,694 | | 50,053 | 38,814 | | 55,368 |

The run at 10,000 had more other work on the computer than the one at 100,000: an earlier run gave 16, 12, 7, 37,
49, 10 µs for the first six rows in Roc and about the same as here in C++.

- **A change that doesn't move a row: 8 to 24 µs against 1 to 2.5.** It doesn't grow with the table in either. Roc's
  are the fixed costs of a call (26 to 68 small blocks of memory, the props encoded in short, the message parsed),
  plus finding the row's place by halving, which C++ doesn't need when the sort column didn't change. A row that is on
  screen takes 150 to 300 µs in Roc, one call in about 20 here: the model says the whole row changed, so all its cells
  are read again, where the C++ names the one role.
- **Adding, removing and moving: Roc is 3 to 11 times faster at 100,000.** The view moves numbers of 8 bytes, half
  of them on average, in one go. `QSortFilterProxyModel` keeps two tables of rows and goes over them at each such
  change.
- **Typing in the search field and sorting by another column go over all rows in both**: 11 and 44 ms in Roc for
  100,000 people, 24 and 151 ms in C++. Roc makes each row's sort key once, lower case, and compares bytes; the C++
  compares two `QString`s without regard to case each time.
- **Turning the order around: 48 µs against 204 ms.** The view reads its order from the other end.
  `QSortFilterProxyModel` sorts again.
- **Another page: 51 to 74 µs against 27 to 39.** Roc encodes the 50 rows and the model compares them with the ones
  it has; the C++ says "these rows changed".
- **Loading the list again: 43 against 39 ms** at 100,000. Both make the fresh list, which is most of it, and
  compare it with what is there by key.
- **The slowest calls** are QML's garbage collector and the blocks that grow, as for a `QtList`.

**Memory**, with 100,000 people, after the load: 47 MB in Roc and 57 MB in C++ for the whole process (both 29 to 30
MB with five people). In Roc that is the cache (a slot of 88 bytes for each person, names up to 23 bytes inside it,
and 16 bytes for each in the index of keys) and the view's order (8 bytes for each row that passes the filter). The
model in the host has the 50 rows of the page.

**Nothing of the table's size is copied.** The largest block Roc asked for in a call that changed, moved or removed a
row was 14,992 bytes, at 10,000 and at 100,000 people, where the view's order is 800,008 bytes and the cache's
slots 8.8 MB. In 1,000 calls that add a row, one asked for 1,600,008 bytes: the view's order growing. A new search
text or sort column asks for blocks of that size (4.8 MB: each row's sort key next to its slot), as it goes over
all rows. [examples/data-grid/tests-in-place](../examples/data-grid/tests-in-place) fails when a change copies.

What still grows with the table: the numbers that shift when a row comes, goes or moves (about 25 µs more for 100,000
than for 10,000 when it is the first row), a new search text or sort column (every row), `load` (every row is looked up and
compared), and more changes in one call than the cache's threshold (the view starts over).

## All examples

Memory some seconds after the start (private, and the working set, which includes Qt's shared files), processor time until
then, and while nobody touches the app. One core is 100%. Medians of three runs.

| App | Private | Working set | To start | Idle |
| --- | --- | --- | --- | --- |
| calculator | 25 MB | 40 MB | 0.5 s | 0 |
| subscription | 25 MB | 40 MB | 0.5 s | 0 |
| todos | 25 MB | 41 MB | 0.5 s | 0 |
| contactlist | 28 MB | 46 MB | 0.6 s | 0 |
| roc-and-cpp | 33 MB | 53 MB | 0.7 s | 0 |
| counter | 36 MB | 52 MB | 0.5 s | 0 |
| http | 40 MB | 58 MB | 0.6 s | 0 |
| clipboard-history | 41 MB | 60 MB | 0.6 s | 0 |
| tcp | 41 MB | 59 MB | 0.7 s | 0 |
| shaders | 41 MB | 60 MB | 0.7 s | 3%, animated |
| terminal-workspace | 42 MB | 60 MB | 0.8 s | 0 |
| files | 42 MB | 62 MB | 0.8 s | 0 |
| device-configurator | 44 MB | 63 MB | 0.8 s | 0 |
| database-browser | 47 MB | 67 MB | 0.8 s | 0 |
| fluent | 47 MB | 67 MB | 1.1 s | 0 |
| graphics | 55 MB | 74 MB | 0.8 s | 0 |
| system-monitor | 60 MB | 84 MB | 1.9 s | 1 to 2%, measures all the time |
| business-dashboard | 61 MB | 86 MB | 1.5 s | 0 |
| media-player | 80 MB | 91 MB | 2.9 s | 5%, animated |

- The Fluent 2 style takes about 11 MB more than Qt's basic style: compare `counter` with `calculator`.
- Memory didn't grow: 90 seconds of measuring in `system-monitor` and 60,000 calls in `subscription` left it where it was.
- For the apps ported from roc-native-windows there are no numbers of the originals. They would have to be built and run
  with a window.

## Not measured

A real window with a graphics card, the time until the first frame, battery use, and playing sound or video.
