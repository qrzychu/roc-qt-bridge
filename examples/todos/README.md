# Todos

A todo list where every todo is a Roc object, and so a QObject, of its own.

It shows how objects talk to each other, and isn't the simplest way to write a todo app. Each
todo is split between two objects:

| | `Todos`: an entry per todo | `TodoItem`: an object per todo |
| --- | --- | --- |
| Knows | `id`, `title`, `done`, and `item`, which keeps the object | `title`, `details`, `open`, `done` |
| For | the count, finding duplicates, "Clear done" | its own row |

Objects can't read each other's state; they send messages. So the list keeps what it needs about
every todo, and a todo that is ticked tells the list:

```roc
todos.send!(Changed({ id, done }))
```

The list makes each todo with `slots.create!(qt_todo_item.new(...))` and keeps what that returns in
the entry: when the entry goes, so does the object. The first two todos are made by `start!`, which
the platform runs once when the app starts (`init!`).

The price is that `title` and `done` exist twice and have to be kept in step. One object with a list
of records is simpler, and enough for most apps: see `examples/qt-comparison/contactlist`. Objects
of their own are worth it when rows have a life of their own, such as loading or a timer.

## Running it

    roc cli/roc-qt.roc -- dev examples/todos
    roc cli/roc-qt.roc -- package examples/todos

`package` makes `examples\todos\build\package\todos\`, a folder that runs on a Windows computer
without Qt; see [the main README](../../README.md#giving-an-app-to-someone-package).

## Building from scratch

Set up Roc, the Visual Studio 2022 Build Tools and Qt 6.8.3 as in [the main README](../../README.md#building-from-scratch)
(steps 1 to 3; step 4, the Roc source, is for `glue` only), and run `roc cli/roc-qt.roc -- host` once. From the
`roc-qt-bridge` folder:

    roc cli/roc-qt.roc -- ui-test examples/todos
    roc cli/roc-qt.roc -- dev examples/todos
    roc cli/roc-qt.roc -- build examples/todos
    roc cli/roc-qt.roc -- package examples/todos

`ui-test` runs the tests in `tests/` without a window; `build` makes `build\todos.exe`.
It needs nothing beyond `qt6-main`.
