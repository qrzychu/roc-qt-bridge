# roc-qt showcase

What roc-qt code looks like, app by app, and how it compares with C++ or with the app it was
ported from. Every app has the same shape: a Roc object is a state, the props QML sees, and a slot
handler that returns the next state. The QML is ordinary Qt Quick.

Line counts here leave out blank lines and comment lines. Numbers of time and memory are only the
ones measured in the app's README or in [performance.md](performance.md), and each says where it
comes from.

## Where to look first

1. [calculator](#calculator): the same QML in front of Roc and of C++, about 108 lines against 188.
2. [subscription](#subscription): rules as plain functions of the state, next to Qt's bindable
   properties.
3. [data-grid](#data-grid): a table of 10,000 people, searched and sorted, from a `QtCache` and a
   `QtView`.
4. [http](#http): the smallest app with an effect: a request goes out, the answer comes back as a
   message.
5. [terminal-workspace](#terminal-workspace): a terminal whose escape sequences are parsed in one
   pure, tested Roc function.

## Qt examples, in Roc and in C++

Qt 6.8 examples as Qt Quick apps, once with the logic in Roc and once in C++, with the same QML.
See [qt-comparison](../examples/qt-comparison/README.md). In memory and time they are close:
25.1 MB against 25.6 MB after the start of the calculator, and 17 µs against 14 µs for a digit
([performance.md](performance.md#roc-against-c-with-the-same-qml)).

### calculator

A pocket calculator where `1 + 2 × 3` is 7, with memory, and `####` when there is no result.

Read first:

- [main.roc:28-70](../examples/qt-comparison/calculator/main.roc#L28-L70): `calculate`, `total`,
  `show` and the two operator helpers. They are C++'s `calculate`, `total`, `showResult`,
  `sumOperator` and `productOperator`; compare with
  [cpp/calculator.cpp:56-99](../examples/qt-comparison/calculator/cpp/calculator.cpp#L56-L99).
- [main.roc:72-134](../examples/qt-comparison/calculator/main.roc#L72-L134): `update`, one branch
  per button.
- [main.roc:146-178](../examples/qt-comparison/calculator/main.roc#L146-L178): tests that press
  keys and read the display.

Shows: `with_public_props`, `with_update`, a `Try` per operation, `expect` tests of the logic.

Against C++: 108 lines of Roc against 188 of C++, of which 53 are the header
([README](../examples/qt-comparison/calculator/README.md)). The C++ is easy to read too; most of
the difference is the declarations. In C++ the slots change the object, so the order of the
statements matters; in Roc a slot returns a new state. The numbers are `Dec` in Roc and `double`
in C++, and `Dec` is why the Roc checks the size of a product first (`fits`).

### subscription

The price of a subscription from the country, the interval and the age.

Read first:

- [main.roc:14-42](../examples/qt-comparison/subscription/main.roc#L14-L42): the rules, each a
  function of the state.
- [main.roc:44-53](../examples/qt-comparison/subscription/main.roc#L44-L53): `update` and the object.

Shows: the state as props plus two more (`with_more_props`), props computed from the state on every
message, tags as props (`country`).

Against C++: 41 lines against 84 ([README](../examples/qt-comparison/subscription/README.md)). The
C++ uses Qt's bindable properties, which find out by themselves what a rule depends on; Roc works
every prop out again and compares the results, which doesn't matter for a price. Each C++ property
is declared four times. The C++ QML compares with real enum values, ours with text, so a typo
there isn't caught before the app runs. Measured: 18 µs against 14 µs to change the age
([performance.md](performance.md#roc-against-c-with-the-same-qml)).

### contactlist

Qt's contact list: contacts by first letter, with add, edit and remove. The QML is Qt's, with a few
lines changed.

Read first:

- [main.roc:32-58](../examples/qt-comparison/contactlist/main.roc#L32-L58): the byte order of
  names, the sorted insert and `update`.
- [main.roc:60-62](../examples/qt-comparison/contactlist/main.roc#L60-L62): the whole model for
  QML: `.with_public_props(|list| { items: list })`.

Shows: a plain `List` of records as a list model; the host finds the rows that changed.

Against C++: 48 lines against Qt's 104 of `contactmodel.h` and `.cpp`
([README](../examples/qt-comparison/contactlist/README.md)). The C++ names every field in an enum,
`data`, `roleNames`, `get`, `append` and `set`, and needs the right `beginInsertRows` for each
change. C++ does better at sorting text (Roc 0.1.0 has no order for text, so the app compares
bytes) and at moving a row: with a plain `List` a renamed contact that moves far updates every row
in between. For long lists see [performance.md](performance.md#lists): the same app with a
`QtList` changes one of 10,000 contacts in 22 µs, against 5.7 µs in C++ and 5,383 µs with a plain
list prop.

## Native Windows apps

Ports of the examples of [roc-native-windows](https://github.com/lukewilliamboswell/roc-native-windows),
where the interface is Roc too. Here it is QML. The logic modules and the tests mostly follow the
originals, so the comparison is about where things live, not Roc against another language. There
are no measurements of the originals ([performance.md](performance.md#all-examples)); the memory
and start time of each app here are in that table.

### counter

The smallest app: a count, three buttons and a badge.

Read first: [main.roc:6-28](../examples/native-windows-apps-comparison/counter/main.roc#L6-L28).

Shows: an object in three lines. In the original a button changes the count itself; here it sends
a message (`Counter.increase()`) and Roc decides what it means
([README](../examples/native-windows-apps-comparison/counter/README.md)). 33 lines of Roc, the
original's test unchanged.

### http

Fetch a URL; see the status, the time, the headers and the body.

Read first:

- [main.roc:77-86](../examples/native-windows-apps-comparison/http/main.roc#L77-L86): `fetch!`,
  which calls `Http.start!`.
- [main.roc:113-157](../examples/native-windows-apps-comparison/http/main.roc#L113-L157): the
  object; the answer arrives as `HttpDone`, a failure is a tag per reason, and the slot returns a
  signal.
- [Show.roc](../examples/native-windows-apps-comparison/http/Show.roc): formatting, with tests.

Shows: `Http`, `Clipboard.write!`, signals. Against the original: there a request lives in a cell
and changing the cell cancels it; here that is `Http.cancel!`
([README](../examples/native-windows-apps-comparison/http/README.md)). The tests run against a TLS
server inside the test runner. 160 lines of Roc.

### tcp

HTTP/1.1 by hand over TCP: one connection kept open for several requests, another that streams a
response line by line.

Read first:

- [main.roc:168-203](../examples/native-windows-apps-comparison/tcp/main.roc#L168-L203): what
  happens on the page's connection, one `TcpEvent` at a time.
- [main.roc:225-255](../examples/native-windows-apps-comparison/tcp/main.roc#L225-L255): the
  streamed lines, a `QtList` where each new line past 1,000 pushes out the oldest.
- [Wire.roc:20-36](../examples/native-windows-apps-comparison/tcp/Wire.roc#L20-L36): putting lines
  together from pieces of bytes.

Shows: `Tcp`, `QtList`. Against the original: there the connection is a task that can wait, which
is shorter for a conversation with steps; here everything is a message and the state remembers how
far it is ([README](../examples/native-windows-apps-comparison/tcp/README.md)). 365 lines of Roc.

### clipboard-history

The last 50 things copied, text and images: search, pin, copy again.

Read first:

- [main.roc:79-100](../examples/native-windows-apps-comparison/clipboard-history/main.roc#L79-L100):
  `capture`, what a copy does to the model.
- [main.roc:136-183](../examples/native-windows-apps-comparison/clipboard-history/main.roc#L136-L183):
  the slots, with `Clipboard.watch_all!`.
- [History.roc:1-38](../examples/native-windows-apps-comparison/clipboard-history/History.roc#L1-L38):
  the history, as in the original.

Shows: `Clipboard`, a tray icon in QML. Against the original: one message brings the whole copy,
where the original asks for a summary first and then for the content
([README](../examples/native-windows-apps-comparison/clipboard-history/README.md)). The list stays
a plain `List`: it has at most 50 entries.

### files

Pick, drop or open files and folders, and look at them: text, bytes, pictures, SHA-256.

Read first:

- [main.roc:157-184](../examples/native-windows-apps-comparison/files/main.roc#L157-L184): starting
  the background reads of the selected file.
- [main.roc:266-318](../examples/native-windows-apps-comparison/files/main.roc#L266-L318): the
  answers, each a message with the number of its job.

Shows: `Files` (describe, list, read, hash, watch). Against the original: there a watcher on the
selection asks for the digest, so nothing has to be stopped by hand; here `inspect!` stops and
starts the jobs ([README](../examples/native-windows-apps-comparison/files/README.md)). 397 lines
of Roc.

### database-browser

Look around in a SQLite file: tables, pages of rows, queries of your own.

Read first:

- [main.roc:65-95](../examples/native-windows-apps-comparison/database-browser/main.roc#L65-L95):
  a page read in the background, and the app's own queries.
- [main.roc:129-190](../examples/native-windows-apps-comparison/database-browser/main.roc#L129-L190):
  the slots, `QueryDone`, and errors of this object turned into a message.
- [Browser.roc:5-22](../examples/native-windows-apps-comparison/database-browser/Browser.roc#L5-L22):
  parameters from text.

Shows: `SQLite.start!`, `SQLite.query!`, `Files.write!`, a `handle_errors` for one object.
Against the original: there a worker task follows a cell; here the handler does the effects
([README](../examples/native-windows-apps-comparison/database-browser/README.md)). The rows stay a
plain `List`: SQLite makes the pages.

### device-configurator

Serial ports and HID devices: list them, and talk to one. It starts with simulated devices; the
part for real hardware has never been tried with a device.

Read first:

- [main.roc:160-169](../examples/native-windows-apps-comparison/device-configurator/main.roc#L160-L169):
  a row for the log, a `QtList` that keeps the newest 256.
- [main.roc:208-263](../examples/native-windows-apps-comparison/device-configurator/main.roc#L208-L263):
  connecting, to the simulation or to `Devices.open!`.

Shows: `Devices`, `QtList`, a simulation that answers with the same messages as a device, so the
tests go through the real code. Against the original: there a connection is a value and `Grants`
limit what may be opened; here the connection is a number and the check is the app's own
([README](../examples/native-windows-apps-comparison/device-configurator/README.md)).

### system-monitor

Processor, memory, disk, network and graphics memory over 60 samples, and a table of processes.

Read first:

- [main.roc:36-44](../examples/native-windows-apps-comparison/system-monitor/main.roc#L36-L44):
  `follow!`, measuring or not.
- [main.roc:123-148](../examples/native-windows-apps-comparison/system-monitor/main.roc#L123-L148):
  the slots, with `Measured`.
- [Monitor.roc:5-44](../examples/native-windows-apps-comparison/system-monitor/Monitor.roc#L5-L44):
  the history, the filter and the sort, as in the original.

Shows: `Telemetry`, Qt Graphs for the charts. Against the original: there a watcher on the cells
starts and stops the sampling; here every handler that changes them calls `follow!`
([README](../examples/native-windows-apps-comparison/system-monitor/README.md)). Measured: 90
seconds of measuring didn't make the memory grow ([performance.md](performance.md#all-examples)).

### terminal-workspace

Command Prompt, PowerShell and WSL in tabs.

Read first:

- [main.roc:104-148](../examples/native-windows-apps-comparison/terminal-workspace/main.roc#L104-L148):
  starting a shell with `Pty.start!`, and what comes back.
- [Screen.roc:80-111](../examples/native-windows-apps-comparison/terminal-workspace/Screen.roc#L80-L111):
  `feed`, the parser of what the shell writes.
- [Screen.roc:601-628](../examples/native-windows-apps-comparison/terminal-workspace/Screen.roc#L601-L628):
  one-line tests of the screen.

Shows: `Pty`, `Clipboard`, a large pure module with tests. Against the original: QML draws an item
per run of a line, any keyboard layout works, and scrollback, scroll regions and vim's alternate
screen are there ([README](../examples/native-windows-apps-comparison/terminal-workspace/README.md)).
Measured in that README: 8,000 lines take 30 ms in an optimised build (545 KB of plain text) and
62 ms with five colour changes a line.

### graphics

Pictures made in Roc: a time series of 12,000 samples, a node graph, a map with a table, six charts.

Read first:

- [main.roc:60-109](../examples/native-windows-apps-comparison/graphics/main.roc#L60-L109): an
  object whose shapes are a computed prop, and an SVG export.
- [main.roc:125-139](../examples/native-windows-apps-comparison/graphics/main.roc#L125-L139):
  clicks, keys and panning on the node graph.
- [Graph.roc:54-86](../examples/native-windows-apps-comparison/graphics/Graph.roc#L54-L86): the
  graph as a list of shapes.

Shows: `Drawing`, `with_computed`, `Drawing.navigate`, `Drawing.to_svg`. Against the original:
1,220 lines of Roc and 480 of QML, against 2,541 of Roc; there the charts and the map come with the
platform ([README](../examples/native-windows-apps-comparison/graphics/README.md)). Measured in
that README: 500 circles that all change take 15 ms a frame with `Drawing`, 28 with QML's `Canvas`
and 84 with QML items.

### shaders

Four shaders that follow the pointer and three sliders, with a meter for the frame rate.

Read first:

- [main.roc:40-66](../examples/native-windows-apps-comparison/shaders/main.roc#L40-L66): `update`,
  a message per frame.
- [Studio.roc:67-95](../examples/native-windows-apps-comparison/shaders/Studio.roc#L67-L95): the
  pacing, with tests below it.

Shows: `Motion.watch!`, a shader's uniforms as props. Against the original: there the platform
runs the clock; here it is Roc, and so it can be tested
([README](../examples/native-windows-apps-comparison/shaders/README.md)).

### media-player

Plays a queue of music and video, with light trails that follow the music.

Read first:

- [main.roc:356-375](../examples/native-windows-apps-comparison/media-player/main.roc#L356-L375):
  the object, with two computed props, and the effects with the taskbar progress.
- [main.roc:383-419](../examples/native-windows-apps-comparison/media-player/main.roc#L383-L419):
  tests of the queue and the seeking.

Shows: `Motion`, `Taskbar`, `Files`, `with_computed`, `with_effects`, signals, and `RocQt.Audio`, a C++ QML module
of the platform. Against the original: one Qt `MediaPlayer` plays both kinds, but QML keeps it in
step by hand, which Roc can't check
([README](../examples/native-windows-apps-comparison/media-player/README.md)). Measured in that
README: a message with 1,024 numbers took 1.7 ms.

### business-dashboard

Harbourline, a game: run three refrigerated depots for 13 weeks.

Read first:

- [main.roc:60-82](../examples/native-windows-apps-comparison/business-dashboard/main.roc#L60-L82):
  forecasting only when the plan changes, and closing a week.
- [main.roc:206-250](../examples/native-windows-apps-comparison/business-dashboard/main.roc#L206-L250):
  the slots and the CSV export.

Shows: one object with many props, from pure modules. The simulation, `Harbourline.roc`, is the
original's. Against the original: here the charts are QML and can't be tested from Roc; there they
are Roc values the platform draws
([README](../examples/native-windows-apps-comparison/business-dashboard/README.md)).

### fluent

A gallery of Fluent 2 controls with one theme, backdrop and density, and a command palette.

Read first:

- [main.roc:76-121](../examples/native-windows-apps-comparison/fluent/main.roc#L76-L121): commands
  that go to other objects with `slots.send!`.
- [main.roc:268-286](../examples/native-windows-apps-comparison/fluent/main.roc#L268-L286): a pure
  change, then the effects (`with_effects`): a toast and `WindowFrame.set!`.
- [Forms.roc:104-121](../examples/native-windows-apps-comparison/fluent/Forms.roc#L104-L121): a
  number box that works out `12 * 3`.

Shows: nine objects that send each other messages, `WindowFrame`, `Clipboard`, `Files`. Against the
original: 1,020 lines of Roc in `main.roc`, 930 in modules and 3,200 of QML, against 5,200 lines of
Roc ([README](../examples/native-windows-apps-comparison/fluent/README.md)).

## Roc and C++ together

### roc-and-cpp

A savings calculator: Roc works out the numbers and Qt Graphs, a C++ library, draws them.

Read first: [main.roc:18-62](../examples/roc-and-cpp/main.roc#L18-L62): the sums, and the lists
that become bars.

Shows: a list prop as a JS array (`Savings.paid.values`) for a C++ component, and a click on a bar
as a message. Neither side knows about the other; they meet in QML
([README](../examples/roc-and-cpp/README.md)). 52 lines of Roc. For C++ of your own,
`RocQt.Audio` in [host/audio](../host/audio) is the example.

## Lists and tables

### long-list

10,000 rows as a `QtList`, where a change to one row costs what it costs in a list of five.

Read first:

- [main.roc:71-100](../examples/long-list/main.roc#L71-L100): `update`, the list's functions with
  `?`.
- [main.roc:39-56](../examples/long-list/main.roc#L39-L56): `place`, finding a row's place by
  halving, with `get`.
- [main.roc:105-118](../examples/long-list/main.roc#L105-L118): a handler that can fail.

Shows: `QtList` (`update`, `insert`, `move`, `remove`, `replace`), and a UI test that fails when a
change copies the list ([README](../examples/long-list/README.md)). Measured with the contact list
as a `QtList` at 10,000 contacts: 23 µs to change one, against 6.3 µs in C++; a rename that sorts
the contact in again took 113 µs against 171
([performance.md](performance.md#with-a-qtlist)).

### data-grid

A table of 10,000 people: search, sort by a column, scroll through all rows, edit in place, live
updates.

Read first:

- [main.roc:108-123](../examples/data-grid/main.roc#L108-L123): `update`, plain functions on the
  cache.
- [main.roc:126-148](../examples/data-grid/main.roc#L126-L148): the sort key, the filter and the
  view, defined once.
- [main.roc:152-165](../examples/data-grid/main.roc#L152-L165): the object, `with_view`.

Shows: `QtCache`, `QtView`, a grid component in QML. Against the same table in C++ with a
`QSortFilterProxyModel` ([performance.md](performance.md#tables)), at 100,000 people: a change to
one person takes 17 µs against 2.5, adding one 68 against 335, a change that moves the row in the
order 21 against 223, and turning the order around 48 µs against 204 ms.

### todos

A todo list where every todo is an object of its own. It shows how objects talk to each other, and
isn't the simplest way to write a todo app ([README](../examples/todos/README.md)).

Read first:

- [main.roc:57-91](../examples/todos/main.roc#L57-L91): the list's `update`, with a draft that
  is checked as it is typed.
- [main.roc:98-129](../examples/todos/main.roc#L98-L129): objects made and removed with their
  entries, and one object sending to many.
- [main.roc:136-159](../examples/todos/main.roc#L136-L159): `create_many`, one object per todo.

Shows: writable props, `create_many`, `slots.send!`. Measured: editing one of 10,000 todos took
247 µs, against 3.5 µs in C++ written for the measurement
([performance.md](performance.md#with-a-plain-list)).
