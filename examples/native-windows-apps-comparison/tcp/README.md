# TCP

Talk to a web server over a TCP connection: HTTP/1.1 by hand. One connection stays open for several
`HEAD` requests, and another streams the response to a `GET` line by line.

**Original:** the TCP example of roc-native-windows
([source](https://github.com/lukewilliamboswell/roc-native-windows/tree/main/examples/tcp)).
Most texts, the fixtures in `tests/fixtures` and `tools/local_server.py` are from there.

    roc cli/roc-qt.roc -- dev examples/native-windows-apps-comparison/tcp
    roc cli/roc-qt.roc -- package examples/native-windows-apps-comparison/tcp

For the switch "Local test server", start `python tools/local_server.py` first.

## Waiting for the server

In the original, work on a connection is a task in another thread, which can wait. It reads like
what happens:

```roc
connection.write!(request("HEAD", target, path, "keep-alive"))?
head = head_lines!(connection.lines(), [])?
Ok({ connection, head })
```

Here nothing waits. Everything that happens is a message, and the state remembers how far it is:

```roc
Tcp.send!(page_connection, Wire.request("HEAD", model.target, model.path, "keep-alive"))
...
TcpEvent({ id, answer: Received(bytes) }) => ...
```

The bytes come in pieces of any size, so the app puts lines together itself (`Wire.lines`). For a
conversation with steps, the original's way is shorter and easier to follow. There the connection is
also a value, so it closes when nothing has it any more; here it is a number, and the app has to
close it. What you get in return is that there are no tasks to declare, and that the app hears at once
when the server closes a connection it isn't using.

The streamed lines are a [`QtList`](../../../README.md#long-lists-qtlist). Once 1,000 lines are
shown, each new one pushes out the oldest, and QML hears of those two rows. With a plain `List`,
every row would have moved up one place, and all of them would have been sent again.

## Tests

`tests/tcp.scm` has the original's specs, nearly unchanged, with its fixtures. A server inside the
test runner plays them back over real connections. The certificates that have expired or have another
name are real ones too, so this tests what Windows says about them.

## What differs

| | Here | Original |
| --- | --- | --- |
| Where it may connect | any host and port | port 443, and the local server in a development build |
| Local test server | always offered, off at first | in a development build, on at first |
| Long responses | the last 1,000 lines are shown | all |
| Time limit for an answer | until its first byte | for every read |

**What the original has and this doesn't:** permissions, the inspector drawer (the bytes received are
at the bottom of the window), how long the last request took, a limit on the number of connections, and
telling a reset connection from a closed one.

## Building from scratch

Set up Roc, the Visual Studio 2022 Build Tools and Qt 6.8.3 as in [the main README](../../../README.md#building-from-scratch)
(steps 1 to 3; step 4, the Roc source, is for `glue` only), and run `roc cli/roc-qt.roc -- host` once. From the
`roc-qt-bridge` folder:

    roc cli/roc-qt.roc -- ui-test examples/native-windows-apps-comparison/tcp
    roc cli/roc-qt.roc -- dev examples/native-windows-apps-comparison/tcp
    roc cli/roc-qt.roc -- build examples/native-windows-apps-comparison/tcp
    roc cli/roc-qt.roc -- package examples/native-windows-apps-comparison/tcp

`ui-test` runs the tests in `tests/` without a window; `build` makes `build\tcp.exe`.

**Python 3**, only for the optional local test server (`python tools/local_server.py`, standard library only). The UI tests
and the app against real hosts need nothing more.
