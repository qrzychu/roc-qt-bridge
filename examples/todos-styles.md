# The todos in three styles

One todo app, written three ways. All three have the same features: add a todo (the draft is checked
as it is typed: not empty, not a duplicate, at most 40 characters), tick it, delete it, mark all
done, clear the done ones, and a details pane that shows one todo, highlights its row, lets you edit
its description, and closes when its todo goes. They pass the same five UI tests, with the same
steps and the same accessible names.

| | [`todos-elm`](todos-elm/README.md) | [`todos`](todos/README.md) | [`todos-modules`](todos-modules/README.md) |
| --- | --- | --- | --- |
| Style | one object, Elm style | an object per todo, all in one file | an object per todo, a file per object |
| Lines of Roc | 77 | 138 | 159 (8 + 88 + 39 + 24) |
| Type annotations | 0 | 0 | 11 |
| Files of Roc | 1 | 1 | 4 |
| QObjects at the start | 1 | 4 (the list, the details, 2 todos) | 4 |
| `expect` tests | 9, of every slot | 6, of the slots that only change the list | 6, the same |
| Lines of QML (`Main.qml` + `TodoRow.qml`) | 58 + 30 | 59 + 30 | 59 + 30 |

Lines are counted the same way for all three: without blank lines, comment lines, and the tests at
the end of the file (from `test_model` or `after` on). `todos` has type annotations in comments, to
show where they would go; they aren't counted, and Roc needs none of them. The annotations of
`todos-modules` are 7 type aliases and a constructor's type in `TodoItem.roc`, a state type and a
constructor's type in `TodoDetails.roc`, and the type of `add!` in `Todos.roc`.

## One object, Elm style (`todos-elm`)

The state is a value: a list of records, the draft, and the id of the todo shown. Every slot is one
case of a pure `update`, and the props are worked out from the state.

Good for: most apps. It is the shortest, has no annotations, and all of its logic is in one pure
function that `expect` can test, slot by slot. Things that span the list, such as "mark all done"
or the count, are one line each. Nothing has to be kept in step: each fact is in the state once.

What it costs:
- The list is a prop of plain records. When the todos or the shown one change, the platform encodes
  every row and compares it with what QML has, to send only the rows that changed (`with_computed`
  skips this when only the draft changes). That is nothing for a few hundred todos; for a thousand
  rows a change took 290 to 440 µs in the contact list ([performance.md](../docs/performance.md#with-a-plain-list)),
  and `with_rows` or a `QtList` makes it cheaper.
- Which row the details show is a prop of every row (`showing`), so showing another todo changes two
  rows' props, found by comparing all of them.
- QML can't talk to a row: it calls `Todos` with the row's id (`Todos.setDone(id, checked)`), and
  the row has no methods or writable props of its own.
- One object knows everything: a part of the app with its own life (loading, a timer) has to live
  in the same state and the same `update`.

## Objects, one file (`todos`)

The list, each todo and the details pane are objects of their own. A todo tells the list when it is
ticked (`outbox.send!`, a push) and listens to the details to know whether it is shown
(`with_subscriptions`, a pull); the details listen to the todo they show, to close when it goes.

Good for: rows with a life of their own, such as one that loads something or has a timer, and QML
that binds to an object: `modelData.done = checked`, `todo.description = text`, like a C++ model of
`QObject`s.

What it costs:
- A QObject per todo, and the wiring between them: the list's address narrowed with `only` for
  each todo, the details' address, two subscriptions, a first state made by `init_with!` because
  it holds objects.
- Objects can't read each other's state, so the list keeps `title` and `done` of every todo too,
  and a message (`Changed`) keeps them in step.
- The slots that send messages or make objects are in a handler with effects, so `expect` tests
  only the part of the list that is pure. The rest is tested by the UI tests.

## Objects, a file per object (`todos-modules`)

The same objects, each in a module of its own: `Todos.roc`, `TodoItem.roc`, `TodoDetails.roc`, and a
`main.roc` that only registers the list.

Good for: an app that grows, where each object should be read, changed and reviewed on its own,
and where the messages one object may send another are written down where they are sent.

What it costs: Roc checks one module at a time, so each module annotates what the others see of it:
a todo's messages, signals and state, the two messages it sends the list (closed, with `only`), and
what it sends and hears from the details. That is 11 annotations, and 21 lines more than one file.
See [its README](todos-modules/README.md) for each of them and why.

## What differs in the QML

`todos` and `todos-modules` have the same QML, but for a comment. `todos-elm` differs only where a
row is a record and not an object: the list's model is `Todos.items`, not `TodoItemModel`; the row
calls `Todos.setDone(id, checked)`, `Todos.toggleDetails(id)` and `Todos.remove(id)` in place of
`modelData.done = checked`, `modelData.toggleDetails()` and `modelData.delete()`; and the details
pane binds `Todos.details_shown` and `Todos.description` in place of `Todos.details.todo` and its
`description`.

## The tests

The five UI tests that don't reload have the same steps in all three. The test of a duplicate
expects "Already on the list" in `todos-elm` and `todos-modules`, and "Already on the" in `todos`,
whose text is an experiment of its own. Each app also has hot reload tests of its own: the object
versions check which objects are kept and made (by their ids); the Elm version checks that a new
field in the state takes its value from `initial` while the rest is kept, and that a new field in
every todo starts the state again.

    roc cli/roc-qt.roc -- ui-test examples/todos-elm
    roc cli/roc-qt.roc -- ui-test examples/todos
    roc cli/roc-qt.roc -- ui-test examples/todos-modules
