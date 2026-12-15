# roc-qt

A Roc platform for Qt Quick apps. The app logic is Roc: each object is a pure
state machine. Qt shows it through QML, and the C++ host connects the two.

```roc
counter = QtObject.address(Counter)

qt_counter = QtObject.create(counter, "/counter")
	.with_public_props(|state| { count: state.count, dirty: state.unsaved > 0 })
	.with_signals([CounterAtZero, Saved({ count: 0 })])
	.with_slots(|{ state, .. }, slot| match slot { Update(Inc) => Ok((step(state, 1), [])) ... })
```

```qml
Label { text: "Count: " + Counter.count + (Counter.dirty ? " (unsaved)" : "") }
Button { text: "+"; onClicked: Counter.send("Update", "Inc") }
Connections { target: Counter; function onSaved(payload) { console.log(payload.count) } }
```

Each Roc object becomes a real `QObject` (`Counter`) with:

- typed `Q_PROPERTY`s with NOTIFY signals for the public props;
- native list models for `List` props;
- one Qt signal per signal declared with `with_signals`;
- `send(tag, payload)` for slots;
- writable props for two-way bindings, through slots like `SetDraft`.

Roc diffs the props, and only changed fields cross into Qt. See
[the native boundary](docs/native-boundary.md) for what crosses and why.

## Layout

| Path | What |
| --- | --- |
| `platform/` | The Roc platform: `QtObject` (builder), `QApp`, `QtValue` (the value format), `Host`, `Slots`, `SQLite`, `Logger` |
| `host/` | The C++/Qt host (`host.lib`): `RocObject` (dynamic QObject), `RocListModel`, `Host` (objects, invoke, hot reload) |
| `cli/roc-qt.roc` | The CLI, written in Roc (basic-cli) |
| `examples/counter` | Counter + snackbar: typed props, declared signals, SQLite, error handling |
| `examples/todos` | A todo list: `List` of records as a `ListView` model with row-level updates, and a writable `draft` validated as you type |
| `docs/` | [Architecture](docs/architecture.md), [native boundary](docs/native-boundary.md), [hot reload](docs/hot-reload.md) |
| `prototypes/`, `research/` | Earlier experiments (`counter_builder` is what the platform grew from) |
| `DESIGN.md`, `BUILDER-AND-TODOS.md`, `TODO-APP-SPEC.md` | The original design proposals |

## Requirements

- Roc 0.1.0 on `PATH`.
- MSVC 2022 (VS 17.x C++ tools; CMake and Ninja ship with it). The CLI finds
  it with `vswhere`.
- Qt 6 (Core, Gui, Qml, Quick, QuickControls2, Sql). Set `ROC_QT_PREFIX` to
  the Qt prefix (the folder with `lib\cmake\Qt6`). The default is
  `..\tools\qtenv\Library`, a conda-forge `qt6-main` environment.
- For `glue` only: the Roc source at the same version as `roc` (tag `0.1.0`).
  The default is `..\..\roc`; set `ROC_QT_GLUE_SPEC` to use another
  `CGlue.roc`.

## Usage

Run the CLI from anywhere inside this folder (or set `ROC_QT_HOME`):

```
roc cli/roc-qt.roc -- run examples/counter     build host.lib if missing, build, run
roc cli/roc-qt.roc -- dev examples/counter     run with hot reload
roc cli/roc-qt.roc -- new examples/mine        scaffold an app
roc cli/roc-qt.roc -- types examples/counter   describe the Roc objects to QML editors
roc cli/roc-qt.roc -- test examples/counter    roc test
roc cli/roc-qt.roc -- host [--clean]           rebuild host.lib after C++ changes
roc cli/roc-qt.roc -- glue                     regenerate the host's ABI header after platform type changes
```

`roc build cli/roc-qt.roc --output=roc-qt.exe` gives a standalone `roc-qt`.

## Linux

Works on Linux x64 with glibc, in the dev container (Debian 13, Qt 6.8.2, GCC 14):
building an app, `roc test`, and UI tests including hot reload. The calculator,
contact list, subscription and todos examples pass their UI tests there. No app has
been shown in a real window on Linux yet.

In VS Code, with the Dev Containers extension: "Reopen in Container". With Docker
alone, in PowerShell in this folder:

```
docker build -t roc-qt-dev .devcontainer
docker run -it --name roc-qt-linux -v "${PWD}:/source:ro" -v roc-qt-workspace:/workspaces/roc-qt roc-qt-dev

bash /source/.devcontainer/get-source.sh
roc-qt host
roc-qt ui-test examples/qt-comparison/calculator
```

`get-source.sh` copies this folder into a volume, where everything is built;
this folder is only read. VS Code does that once, when it makes the container. Run the
script again to get later changes. What you change in the container stays in the
volume until you push it with git or copy it out.

`roc-qt` is a shell script there (`.devcontainer/roc-qt`) with `host`, `build`, `run`,
`test` and `ui-test`.

Missing:

- The other commands: `cli/roc-qt.roc` only knows Windows paths and MSVC.
- The Fluent style: Debian's Qt doesn't have `QtQuick.Controls.FluentWinUI3`, so the
  apps in `examples/native-windows-apps-comparison` build but don't start. They need a
  Qt from elsewhere. `examples/roc-and-cpp` needs Qt Graphs, which isn't in the image.
- Seeing the app. Not tried, but with Docker Desktop on WSL 2 this should
  show it on the Windows desktop through WSLg: add
  `-v /run/desktop/mnt/host/wslg/.X11-unix:/tmp/.X11-unix -e DISPLAY=:0 -e QT_QUICK_BACKEND=software`
  to `docker run`, then `roc-qt run <app>`.

How it links: Roc's linker (lld) adds nothing by itself, so `x64glibc` in
`platform/main.roc` lists the C startup files, `libhost.a`, the app and each shared
library. The host's CMake build copies them into `platform/targets/x64glibc`. The app then
needs the same Qt 6 and a glibc at least as new on the computer it runs on.

## Editor support

`run`, `dev` and `types` write `<app>/build/roc.qmltypes`, which describes the
app's Roc objects to the QML tools (`qmlls`, `qmllint`): props with their
types, signals and `send`. Editors then complete `Todos.` and report
`Todos.drafft`. `dev` updates the file when an object changes shape. After a
fresh clone, run `types` once.

`build`, `run` and `dev` also check the QML with `qmllint` against the current
Roc types. Problems fail `build`; `run` and `dev` only print them (`dev` after
every reload). Plain `roc build` compiles the Roc code only.

The `qmldir` next to the app's main QML file points the tools at that file, and
its `import Roc` line gives the QML the row types, also at runtime. The host
creates it if it's missing; commit it. Only QML files in that folder see the
types.

The tools can't check slot names in `send("...")` (use the slot methods), the
arguments of slot methods, signal payloads, or the row fields behind `model.` in
a delegate (use `modelData`, see below).

The slot methods and row types come from the app's Roc types, which roc-qt reads
with `roc docs` on every build and saves in `build/roc.types.json`. Ship that file
next to the exe. Objects have to be written as `qt_todos = QtObject.create(todos, ...)`,
with `todos = QtObject.address(Todos)`, at the top level of `main.roc` for this; others only have `send`. Plain
`roc build` doesn't update the file.

## UI tests

`roc-qt ui-test <app>` runs the tests in `<app>/tests/*.scm`. The app really runs, but
without a window, and without using the mouse or keyboard. `host/src/UiScript.h`
lists the steps; the format is that of roc-native-windows.

```scheme
(test "adding a todo"
  (steps
    (fill (text-field "new todo") "Docs")
    (click (button "Add"))
    (expect-visible (checkbox "Docs"))))
```

## Writing an app

An object is a `QtObject(state, props, slots, signals, errors)`. They
are inferred, so the object needs no annotation: the slots are the tags `with_slots`
matches on, and QML that uses a slot or prop the Roc code doesn't have fails
`roc-qt build`. Roc makes a bare `0` a `Dec`, which is a `double` in QML; for an
integer write `0.I64`, or annotate the state (`initial : Model`).

A `Dec` stays exact in Roc, also across a hot reload and in messages between
objects. QML only gets a `double`, so do the arithmetic in Roc, and for long
results give QML a text prop: `display: state.value.to_str()`.

To lock the types in, annotate them. The signals then include `NoSignals`:
`QtObject(Model, _, Slots, [NoSignals, Saved(U64)], _)`.

- **state**: any record (or nominal type) the object keeps. It must be
  encodable and parseable. Nominal types opt in with `encoder_for : _`,
  `parser_for : _` and `is_eq : _`.
- **props** (`with_public_props`): what QML sees. By default this is the state
  itself. Fields become properties, typed by their first value:

  | Roc | Qt property |
  | --- | --- |
  | `Bool` | `bool` |
  | integers | `qlonglong` |
  | `F32`/`F64`/`Dec` | `double` |
  | `Str` | `QString` |
  | `List(_)` | a list model: `count`, `get(i)`, `values` (a JS array that stays up to date), and a `ListView` model whose roles are the record fields, plus `modelData` (the whole row) |
  | records, tags | `QVariant`: a JS object, or a tag (`"Name"` / `{ Name: payload }`) |

- **list rows**: the records of a list prop get a QML type named after the Roc
  type, so rows of `Todo` have the type `todo`. (Records without a name, and
  names QML already uses, are named after the object and the prop:
  `todosItemsRow`.) A delegate declares one property and has every Roc field,
  typed:

  ```qml
  required property todo modelData   // modelData.title, modelData.done
  ```

  Without `build/roc.types.json` the fields come from the first row, and a list
  that can start empty needs `QtObject.with_example`.
- **slots** (`with_slots`): a tag union of messages. Each is a method in QML:
  `Toggle(U64)` is `Todos.toggle(id)`. Roc checks the arguments. QML can also call
  `Obj.send("Tag")`, `Obj.send("Tag", payload)` or
  `Obj.send("Tag", payload1, payload2)`. Roc parses the message into the
  union; anything else is a `BadMessage` error.
- **signals** (`with_signals([Example, ...])`): one example per signal tag
  declares a QML signal with a lower-camel name and one `payload` parameter
  (or `payload0`, `payload1`, ...). A slot returns the signals to emit. Tags
  that aren't known arrive as `rocSignal(name, payload)`. `roc-qt` finds the
  signals in the Roc types, so declaring them is optional.
- **writable props**: a slot `SetDraft(Str)` makes the prop `draft : Str` writable
  in QML (`max_count` goes with `SetMaxCount`). `Todos.draft = text` runs the slot
  with the value, synchronously, so validation on every
  keystroke works: Roc can keep, change or reject the value. If the prop then
  differs from what QML wrote, the host emits `<prop>Changed()` anyway, and a
  binding such as `text: Todos.draft` shows Roc's value. List props can't be
  writable. For a slot with another name, use
  `with_writable([("draft", EditDraft(""))])`. See `examples/todos`.
- **effects**: slots run effects directly. `SQLite.query!` runs a query with typed values
  and parameters, on the app's own database (`roc_qt.sqlite` next to the app, made when it is first
  used, after running `schema.sql` if present) or read-only on any other file. `SQLite.start!` does
  it in the background: the answer is a message `QueryDone`, and `SQLite.cancel!` stops it.
  `Files.write!` writes a text file. See `examples/native-windows-apps-comparison/database-browser`.
  `Host.wait!` and `logger.log_error!` are also available.
- **messages between objects**: `slots.send!(todos, Remove(3))` sends to the object
  made from that address, and Roc checks that it has the slot. `slots.trigger!`
  sends to the object itself. Messages are queued.
- **many objects of a kind**: `todo_items = QtObject.group(TodoItem)` with
  `QtObject.create_many(todo_items, ...)`. Objects come and go with
  `slots.create!(todo_items, 3, state)` and `slots.remove!(todo_items, 3)`, and
  `todo_items.at(3)` is the address of one. Each is a QObject: in QML, `TodoItem`
  is their type and `TodoItemModel` a list model of all. See `examples/todos`.
- **errors** (`handle_errors`): per object, then app-wide. The app-wide
  handler's `match` without a wildcard makes every new error a compile error
  until it's handled.

The app's QML file comes from `.load_qml("qml/Main.qml")`, relative to the app
folder.
