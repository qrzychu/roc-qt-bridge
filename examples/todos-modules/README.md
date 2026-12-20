# Todos, one file per object

The same app as [`examples/todos`](../todos/README.md), with the same QML and the same UI tests, but
each object is in a module of its own. Read that README first: this one only says what changes.

| File | What is in it |
| --- | --- |
| `main.roc` | Registers `Todos.registration` and loads the QML. Nothing else. |
| `TodoItem.roc` | One todo: its builder `TodoItem.qt`, its constructor `TodoItem.new`, and its types. |
| `TodoDetails.roc` | The details pane: `TodoDetails.qt`, `TodoDetails.new`, its state's type. |
| `Todos.roc` | The list: `Todos.qt`, its first state (`start!`), and `registration`. The `expect` tests. |

## The rule

In one file Roc infers everything. Here it can't: Roc checks one module at a time, in the order of
the imports (`TodoItem`, then `TodoDetails`, then `Todos`), and a module can't import one that
imports it. A type that is still open when its module is done becomes `[]`. So:

- **Each object's module annotates its own state, through its constructor.** `TodoItem.new` and
  `TodoDetails.new` call `qt.new(...)` and have a type, which ties the builder's state (and, for
  the todo, its messages and signals) to what is written.
- **An object names only the messages it sends to others, closed.** A todo sends the list
  `Changed` and `Remove`, and the pane `Show` and `Close`:

  ```roc
  Owner : Slots.Address([Changed({ id : U64, done : Bool }), Remove(U64)], [])
  Details : Slots.Address([Show(TodoItem.Address), Close], [Changed(QtObject.Whole({ todo : [None, Display(TodoItem.Address)] })), NoSignals])
  ```

  `Details` also has the pane's `Changed`, because a todo listens to the pane. `Owner` has no
  signals: the list makes it with `only`, and nobody can listen through it:

  ```roc
  owner = me.only(|msg| match msg { Changed(change) => Changed(change), Remove(id) => Remove(id) })
  made = objects.create!(TodoItem.new(item, owner, model.details.address()))
  ```

- **Only the module that wires two objects together sees both**, so that is where Roc checks
  that they fit. `Todos` gives each todo `owner` and the pane's address: if the list had no
  `Remove`, the `only` above doesn't compile; if the pane's slots were not `Show` and `Close`,
  `TodoItem.new(..., model.details.address())` doesn't compile. A todo that sends `owner` anything
  but those two doesn't compile in `TodoItem.roc`.

No `Types.roc` is needed: the pane's module imports `TodoItem.Address`, and the list's module needs
no type of its own. Its state is inferred.

## What it costs

Annotations, against none in the one-file todos:

| Module | Annotations |
| --- | --- |
| `TodoItem.roc` | 7 type aliases (`Item`, `Msg`, `Signal`, `Address`, `Owner`, `Details`, `State`) and `new`'s type |
| `TodoDetails.roc` | `State`, and `new : {} -> Slots.New(TodoDetails.State, _, _)` |
| `Todos.roc` | `add! : Slots.Objects, _, _, _ => _` |

`TodoItem` writes its messages and props out because it sends its own address (`Show(me)`): the
pane's state holds it, so the pane's module needs its type by name. `add!`'s `objects` is
annotated because `add!` is used from two places, and without it Roc 0.1.0 reports "two different
create! methods" (the one-file todos gets away without it).

Lines of code, without comments, blank lines and the `expect` tests: 159 in the four modules,
138 in the one-file `main.roc`, 77 in the one-object [`examples/todos-elm`](../todos-elm/README.md)
(see [the three styles compared](../todos-styles.md)).

The one-file todos uses `only` for `owner` too, so the todos send the list only those two messages
in both versions.

## What can't be done yet

- An open union for another object's address (`[Changed(...), Remove(U64), ..others]`) would let
  a module name the messages it sends without closing them. It type-checks, but `outbox.send!` needs
  the message type to be encodable, and `..others` isn't; `where [others.QtValue.Encodable([])]`
  crashes the type checker of Roc 0.1.0.
- Two objects whose props hold each other's addresses make a type that holds itself, here as in one
  file: the todos' props leave out `details`.

## Running it

    roc cli/roc-qt.roc -- ui-test examples/todos-modules
    roc cli/roc-qt.roc -- dev examples/todos-modules

A hot reload takes a change in any of the modules. The reload tests edit `Todos.roc` and
`TodoItem.roc`; a new field in a todo's state changes `State` and `new` both.
