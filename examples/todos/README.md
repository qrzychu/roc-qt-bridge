# Todos

A todo list where every todo is a Roc object, and so a QObject, of its own.

It shows how objects talk to each other, and isn't the simplest way to write a todo app. There
are three kinds of objects:

| | `Todos`: an entry per todo | `TodoItem`: an object per todo | `TodoDetails`: one object |
| --- | --- | --- | --- |
| Knows | `id`, `title`, `done`, `item` (keeps the object), and `details` (keeps the details) | `title`, `description`, `done`, `showing`, the details' address, and `owner`, the list's | `todo`: the todo shown, or `None` |
| For | the count, finding duplicates, "Clear done" | its own row, highlighted while shown | the details pane |

`TodoDetails` is not a singleton: `Todos` makes it with its first state, keeps it, and gives its address to
every todo it makes. A todo asks to be shown with `outbox.send!(details, Show(me))` (a push: it knows
whom to tell). The details don't know who wants to know which todo they show: each todo listens to
them instead (a pull), and hears when the shown todo is another one:

```roc
.with_subscriptions(
	|todo| todo.details,
	|details, me| [details.on(|shown| shown.state.todo, |todo| Send(Shown(todo == Display(me))), Skip)],
)
```

The details listen to the todo they show, only to hear when it goes, and close (`Send(Close)` in
place of `Skip`). See [objects talking to each other](../../README.md#objects-talking-to-each-other).
QML reaches the details as `Todos.details`, and `Todos.details.todo` is the todo object itself, or
null.

Objects can't read each other's state; they send messages. So the list keeps what it needs about
every todo, and a todo that is ticked tells the list:

```roc
outbox.send!(state.owner, Changed({ id, done }))
```

`owner` is the list's own address, narrowed with `only` to the two messages a todo sends it, so a
todo can't send the list anything else (`Add`, `ClearDone`) and Roc checks that the list has both:

```roc
owner = me.only(|msg| match msg { Changed(change) => Changed(change), Remove(id) => Remove(id) })
```

The list makes each todo with `objects.create!(qt_todo_item.new(...))` and keeps what that returns in
the entry: when the entry goes, so does the object. Its first state holds objects (the details and
the first two todos), so a function makes it, which the platform runs when the app starts:

```roc
.register(qt_todos.init_with!(|{ objects, me }| {
	details = objects.create!(qt_details.new({ todo: None }))
	var $model = { entries: QtList.from_list([]), draft: "", details }
	for item in first_items {
		$model = add!(objects, me, $model, item)
	}
	$model
}))
```

`add!` is the one the `Add` slot uses: it only makes an object, which `objects` may do here. There is
no `outbox` here, so a `send!` doesn't compile: it would send again on a hot reload. After a hot reload that adds a field to this state, the
function runs on the new build for the new field's value; the objects it made for the rest are
dropped and never made (the tests check that by the objects' ids).

The price is that `title` and `done` exist twice and have to be kept in step. One object with a list
of records is simpler, and enough for most apps: see `examples/todos-elm`, this app written so. Objects
of their own are worth it when rows have a life of their own, such as loading or a timer.

The same app with each object in a file of its own, and the annotations that takes: [`examples/todos-modules`](../todos-modules/README.md).
The same app as one object, Elm style: [`examples/todos-elm`](../todos-elm/README.md). The three compared:
[todos-styles.md](../todos-styles.md).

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
