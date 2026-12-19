# Memory and processor time

Measured on 16 December 2026: Ryzen 7 PRO 4750U, Windows 11, Qt 6.8.3, Roc 0.1.0. All apps are optimised
builds. They ran without a window, so Qt painted in software and no graphics card was used. Other work ran on the
computer, so small differences mean nothing.

## In short

- **Memory is the same** as for C++. Qt takes nearly all of it.
- **A call takes a few µs longer** than in C++, 17 against 14 µs for a digit in the calculator.
- **Long lists cost more, unless the list is a `QtList`.** Only the rows that changed go to QML, but to find them
  Roc looks at every row of a plain list, where C++ touches one. A `QtList` writes down its own changes: changing
  one of 10,000 contacts takes 0.02 ms with it, 1.7 ms with `with_rows` and 5 ms without, against 0.006 ms in
  C++. See [Lists](#lists).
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

Measured on 19 December 2026 with the contact list, which uses a `QtList`, built with `roc-qt build` (optimised,
not packaged), against Qt's C++ with the same QML and the same script in it, both without a window. The time of one
call in µs, medians of three runs.

| | `QtList` | `with_rows` | Plain list prop | C++ |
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
  plain prop every row is encoded as well.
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

| | Before | Roc | Roc, `with_rows` | C++ |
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
- **`with_rows`**: Roc compares the rows of the state with `==` and encodes only the rows that changed. About 25 ns
  for a row. The app's own code is then what takes longest: sorting a contact in is half of the 128 µs, because Roc
  has no order for text and the app compares bytes it has to copy first.
- **C++**: Qt's own model. Its `set` leaves a renamed contact where it is; for "rename one" it got a `setSorted` that
  moves the row. The C++ of the todos was written for this, with the same QML.
- A row that comes, goes or moves is drawn at the view's next frame, in both. That time is not in these numbers.

What is left grows with the list, because a Roc value doesn't change: a changed list is a new list. The app copies it,
Roc compares it with the old one and frees the old one. Removing a contact shows what that costs, as the app does
nothing else there: 0.08 ms for 1,000 rows and 0.8 ms for 10,000. C++ changes the one row.

"Change all" is no faster than before: every row is encoded, and the host makes Qt values of all of them at once,
which takes 1 µs for a row. C++ keeps its own strings and hands Qt only the rows on screen.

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
