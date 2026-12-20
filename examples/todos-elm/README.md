# Todos, one object (Elm style)

The same app as [`examples/todos`](../todos/README.md), with the same features and the same UI
tests, written as one object. `Todos` holds everything: the todos as plain records in a list, the
draft, and which todo the details show. There are no other objects, no messages between objects
and no subscriptions. See [the three styles side by side](../todos-styles.md).

The state is a value, so the app starts with `init(QtSingleton(initial))`:

```roc
initial = {
	entries: [
		todo(1.U64, "Write the Qt platform", "C++ host, Roc platform, QML", Bool.True),
		todo(2, "Hot reload", "", Bool.False),
	],
	next_id: 3.U64,
	draft: "",
	shown: Nothing,
}
```

Every slot is one case of a pure `update`, so all of it can be tested with `expect`:

```roc
update = |model, slot|
	match slot {
		SetDone(id, done) => change(model, id, |entry| { ..entry, done })
		Remove(id) => { ..model, entries: model.entries.drop_if(|entry| entry.id == id) }
		ToggleDetails(id) => if model.shown == Shown(id) {
			{ ..model, shown: Nothing }
		} else { ..model, shown: Shown(id) }
		...
	}
```

What QML sees is worked out from the state. `with_computed` only works the list out again when the
todos or the shown one change, not on every key typed into the draft. Each row gets `showing`, so
QML can highlight it. The details pane has nothing to show once its todo is gone, so removing the
shown todo closes it without a line of code for that:

```roc
.with_computed(
	|model| shown_todo(model),
	|shown| {
		details_shown: shown.is_ok(),
		description: match shown {
			Ok(entry) => entry.description
			Err(_) => ""
		},
	},
)
```

`SetDraft(Str)` makes the prop `draft` writable, and `SetDescription(Str)` the prop `description`,
the shown todo's: `Todos.description = text` in QML.

## What differs in the QML

The rows are records, not objects, so QML can't call a row or assign to it. It calls `Todos` with
the row's `id`:

| `examples/todos` | here |
| --- | --- |
| `model: TodoItemModel` | `model: Todos.items` |
| `required property TodoItem modelData` | `required property todosItemsRow modelData` |
| `row.modelData.done = checked` | `Todos.setDone(row.modelData.id, checked)` |
| `row.modelData.toggleDetails()` | `Todos.toggleDetails(row.modelData.id)` |
| `row.modelData.delete()` | `Todos.remove(row.modelData.id)` |
| the pane: `Todos.details.todo`, `todo.description = text` | `Todos.details_shown`, `Todos.description = text` |

The rest of the QML, the accessible names included, is the same.

## The tests

`tests/todos.scm` has the five tests of `examples/todos` that don't reload, with the same steps.
Two are renamed, as there are no objects here. One line differs: the error for a duplicate is
"Already on the list", as in `examples/todos-modules`; `examples/todos` has "Already on the" (an
experiment of its own, kept as it is). Three more tests reload the code: one adds a field to the
state, which takes its value from `initial` while the rest is kept; one changes the code only; one
adds a field to every todo, after which the state starts again from `initial`.

## Running it

    roc cli/roc-qt.roc -- ui-test examples/todos-elm
    roc cli/roc-qt.roc -- dev examples/todos-elm
    roc cli/roc-qt.roc -- package examples/todos-elm

`package` makes `examples\todos-elm\build\package\todos-elm\`, a folder that runs on a Windows
computer without Qt; see [the main README](../../README.md#giving-an-app-to-someone-package).
