# Memory and processor time

Measured on 16 December 2026: Ryzen 7 PRO 4750U, Windows 11, Qt 6.8.3, Roc 0.1.0. All apps are optimised
builds. They ran without a window, so Qt painted in software and no graphics card was used. Other work ran on the
computer, so small differences mean nothing.

## In short

- **Memory is the same** as for C++. Qt takes nearly all of it.
- **A call takes about 30 to 90 µs longer** than in C++, mostly because of how QML finds the object
  ([below](#why-roc-takes-longer)). A frame at 60 Hz has 16,700 µs, so nobody
  notices it on a click or a key.
- **Long lists cost more.** After a change Roc compares the whole list, where C++ only touches one row. At 1,000
  rows that is 1.7 ms against 0.01 ms.
- **An app that does nothing uses no processor time**, in both.

## Roc against C++, with the same QML

The three apps in [qt-comparison](../examples/qt-comparison). A script in the QML made the same calls in both, and the
time includes what QML does with the result. Medians of five runs.

| | Roc | C++ |
| --- | --- | --- |
| **Memory after the start** (private) | | |
| calculator | 25.1 MB | 25.4 MB |
| subscription | 24.5 MB | 24.8 MB |
| contactlist | 27.7 MB | 28.1 MB |
| **Memory after the calls below** | | |
| calculator, 55,000 calls | 26.0 MB | 25.7 MB |
| subscription, 60,000 calls | 25.2 MB | 25.7 MB |
| contactlist, 1,000 contacts | 33.7 MB | 32.7 MB |
| **Time of one call** | | |
| calculator: type a digit | 41 µs | 13 µs |
| calculator: `12 + 34 =`, seven calls | 232 µs | 74 µs |
| subscription: change the age | 43 µs | 13 µs |
| subscription: change the country | 120 µs | 27 µs |
| contactlist: change one of 11 contacts | 165 µs | 30 µs |
| contactlist: add one, on the way to 1,000 | 515 µs | 15 µs |
| contactlist: change one of 1,000 | 1,730 µs | 10 µs |
| **The exe, without Qt** | 1.1 MB | 0.05 to 0.12 MB |

Starting took about half a second of processor time in both. The Roc apps were a little quicker (0.44 to 0.56 s
against 0.50 to 0.67 s), but they ran from a package, with fewer Qt plugins to look through, so that says nothing
about Roc.

### Why Roc takes longer

Mostly not because of Roc. Typing a digit in the calculator, timed inside the host on a quieter computer:

| | Roc | Roc, singleton types (tried) | C++ |
| --- | --- | --- | --- |
| Roc: read the message, run the slot, make and compare the props | 3.3 µs | 2.9 µs | |
| Qt: tell QML, run its bindings, lay out the text | 17 µs | 11 µs | 9 µs |
| the rest: QML's call, making the message, C++'s own logic | 7 µs | 2 µs | 2 µs |
| **together** | **27 µs** | **16 µs** | **11 µs** |

- **Looking up the object costs the most.** The host gives objects to QML as context properties, which Qt looks up by name
  each time: reading `Calculator.display` takes 4.1 µs, against 0.3 µs in C++. Registered as singleton types, as C++ does,
  ours takes 0.3 µs too. That was an experiment; the host doesn't do it yet.
- **Values are converted, but not to text.** A message and the changed props cross as a flat list of small nodes in memory,
  because the host can't know the types of the app ([native boundary](native-boundary.md)). It is part of the 3 µs.
- For a list it grows with the list, also if one row changed. `with_computed` leaves it out when the list did *not*
  change: typing in another field next to 10,000 rows took 8.8 ms without it and 0.1 ms with it.
- Objects of their own (`create_many`, as in [todos](../examples/todos)) don't help with this yet: the whole group is sent.

The measuring also found a slow function in the contact list itself, which copied the list once per row. Fixing it made
a change 3 times faster. C++ code can have the same mistake, but there a list isn't copied unless you ask for it.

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
