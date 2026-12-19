# Terminal Workspace

Command Prompt, PowerShell and WSL in tabs.

**Original:** the terminal workspace of roc-native-windows
([source](https://github.com/lukewilliamboswell/roc-native-windows/tree/main/examples/terminal-workspace)).
The profiles, the colours and the structure of a tab follow it.

    roc cli/roc-qt.roc -- dev examples/native-windows-apps-comparison/terminal-workspace
    roc cli/roc-qt.roc -- package examples/native-windows-apps-comparison/terminal-workspace

**The shells run real commands as you.** Pasted text goes straight to the shell, and each line of it
is run at once.

## How it works

A shell runs in a Windows pseudoconsole. The platform module `Pty` starts it, writes to it, resizes
and stops it; what it does comes back as messages:

```roc
Pty.start!(terminal, id, { program: "cmd.exe", arguments: ["/d"], folder: "", columns, rows })
Press(key) => send!(state, Keyboard.sends(key))
PtyEvent({ id, answer }) => ...      # Started, Output(text), Exited(code), NotFound, Failed(message)
```

Reading and writing have threads of their own (`host/src/Pty.cpp`). At most one message with output
comes every 16 ms, as the screen shows no more than that. If the app can't keep up, the shell waits.

## The escape sequences are read in Roc

A shell's output is text with commands in it: go to row 3, erase the line, green from here on.
`Screen.roc` turns that into lines of coloured characters, and QML draws them. In Roc it is one pure
function, `Screen.feed(screen, text)`. Its tests are one line each, hot reload keeps the screen, and
the C++ only passes text on. The only reason against it would be speed, so it was measured, on a
screen of 120 x 30 (`bench.roc`):

| 8,000 lines | `--opt=speed` | `--opt=dev` (as in `roc-qt dev`) |
| --- | --- | --- |
| plain text, 545 KB | 30 ms | 270 ms |
| five colour changes in every line, 611 KB | 62 ms | 390 ms |

That is 10 to 18 MB per second in a release build. In the running app, showing a 5 MB log with `type`
took about 10 s. Windows' console needed all of that: the app never had output waiting. A message
took Roc 1.3 ms on average and Qt another 6 ms, when all lines changed. In a development build Roc
took 12 ms, so even that keeps up.

What made the difference in Roc was to handle a stretch of text at once instead of each character,
and in QML to let a line keep its items when its text changes (that was 27 ms before).

## Nothing keeps running

Each shell is in a Windows job object from its first instruction on, and so is everything it starts.
Windows ends them all when the job is closed: with the tab, with the app, and also when the app
crashes. This was checked with a shell in a shell and a background program, for a closed tab, a failed
test and a killed app: no process was left.

It also means that a program with a window started from here, like `notepad`, closes with the tab. In
Windows Terminal it would stay.

## Compared with the original

| | Here | Original |
| --- | --- | --- |
| Reading the output | Roc | Roc |
| Starting and talking to a shell | effects in the handlers, answers as messages | worker tasks, which pass a control handle back and forth |
| Drawing | QML, an item for each piece of a line | a canvas, a label for each character |
| Keyboard | text as Windows types it, in any layout | US layout |
| Lines that scrolled off | the last 1,000, with the mouse wheel | not kept |
| Inserting and deleting, a part that scrolls, the second screen of `vim` | yes | no |
| Wide characters | two columns | one |
| Tests | a real `cmd.exe` | a simulated one, so also without Windows' console |
| First tab | Command Prompt | PowerShell |

The original says in types what may start programs (`Grants.pty`). Here every part of an app can. Its
simulated shell also makes its tests independent of the computer; here they need Windows 10 or later.

## What is missing

- Selecting text with the mouse; only the whole screen can be copied. Also missing in the original.
- Moving the divider between the sidebar and the terminal.
- Italic, underlined and dim text, accents that are characters of their own, emoji made of several.
- Mouse support, input methods, and everything else of a complete terminal.
- All lines of very fast output when scrolling back: Windows' console leaves out lines that it has no
  time to draw.
- If hot reload can't keep the state, shells that were open run on, unseen, until the app ends.

PowerShell and WSL haven't been run yet, only `cmd.exe`: the tests here don't start programs with the
user's own settings. The tests in `Screen.roc` cover the sequences PowerShell is expected to send, but no
real output of it.

## Building from scratch

Set up Roc, the Visual Studio 2022 Build Tools and Qt 6.8.3 as in [the main README](../../../README.md#building-from-scratch)
(steps 1 to 3; step 4, the Roc source, is for `glue` only), and run `roc cli/roc-qt.roc -- host` once. From the
`roc-qt-bridge` folder:

    roc cli/roc-qt.roc -- ui-test examples/native-windows-apps-comparison/terminal-workspace
    roc cli/roc-qt.roc -- dev examples/native-windows-apps-comparison/terminal-workspace
    roc cli/roc-qt.roc -- build examples/native-windows-apps-comparison/terminal-workspace
    roc cli/roc-qt.roc -- package examples/native-windows-apps-comparison/terminal-workspace

`ui-test` runs the tests in `tests/` without a window; `build` makes `build\terminal-workspace.exe`.

**Windows 10 or later**, because a shell runs in a Windows pseudoconsole; the UI tests start a real `cmd.exe`.

`bench.roc` is a separate program that measures `Screen.roc`. In this folder: `roc build --opt=speed --output=build/bench.exe bench.roc`,
then `build\bench.exe`. It is a basic-cli app, so the first build downloads basic-cli 0.28.1.
