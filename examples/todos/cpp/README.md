# Todos in C++

The todos written in plain C++ and QML, without Roc, for comparison with the Roc version
(`examples/todos`). It was built from `instructions.md`.

- `Todo` (`todo.h`): one todo, a QObject with `title`, `description` and `done`, each with a setter
  and a signal.
- `TodoModel`: the list model; each row has one role, `todo`, the object itself.
- `MainViewModel`: owns the todos, has `selected` and the counts `doneCount` and `pendingCount`.
  It is a QML singleton (`QML_SINGLETON`), so `Main.qml` uses it by name, as the Roc version uses its
  objects. The Roc version is to call its main object `MainViewModel` too.

The QML files import no module of the app and type a todo as `QtObject`, so the same files can show
the Roc objects. The row (`TodoItem.qml`) puts its controls beside its `ItemDelegate`, not inside it:
the UI test runner treats everything inside a button as part of the button.

## Building

With the Visual Studio 2022 Build Tools and Qt 6.8 set up as in [the main README](../../../README.md#building-from-scratch),
from the `roc-qt-bridge` folder:

    powershell -File examples\todos\cpp\build.ps1

It finds MSVC with vswhere and uses the Qt in `..\tools\qtenv\Library`; give another with
`-Qt <folder with lib\cmake\Qt6>`. It builds into `examples\todos\cpp\build`:

- `todoapp.exe`, the app;
- `todoapp-test.exe`, the same app with the UI test runner of `examples/qt-comparison`, made of parts
  of roc-qt's host.

The build writes a `qt.conf` next to them, so they find Qt's plugins and QML modules. Qt's DLLs have
to be on `PATH`: add `<qt>\bin` and `<qt>\lib\qt6\bin`.

## UI tests

The tests are in `tests/*.scm`, in the format of `roc-qt ui-test` (`host/src/UiScript.h`). They run
without a window. From `examples\todos\cpp`, with Qt's DLLs on `PATH`:

    build\todoapp-test.exe tests

Each test runs in a fresh app and prints `pass` or `FAIL`; the last line is
`ui-test: <n> passed, <m> failed`, and the exit code is 0 if all passed.
