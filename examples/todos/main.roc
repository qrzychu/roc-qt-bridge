app [main] { pf: platform "../../platform/main.roc" }

import pf.QtObject
import pf.QApp
import pf.QtValue

## A todo list: `items` reaches QML as a native list model whose rows have
## `todo_id`, `title` and `done` roles (QML reserves the name `id`). Each
## change updates only the rows that changed, so a ListView keeps its
## delegates, scroll position and animations.
Todo := { todo_id : U64, title : Str, done : Bool }.{
	# Rows go to QML and through hot reload, and tests compare them.
	encoder_for : _
	parser_for : _
	is_eq : _

	new : U64, Str -> Todo
	new = |todo_id, title| { todo_id, title, done: Bool.False }

	toggle : Todo -> Todo
	toggle = |todo| { ..todo, done: !todo.done }
}

## `EditDraft` is what QML's `Todos.draft = text` turns into (see
## `with_writable`), so the draft is validated on every keystroke.
TodoSlots : [EditDraft(Str), Add, Toggle(U64), Remove(U64), ClearDone]

Objects : [Todos(TodoSlots)]

TodosModel : { items : List(Todo), next_id : U64, draft : Str }

max_title : U64
max_title = 40

## Why the draft can't be added yet; "" when it can.
draft_error : TodosModel -> Str
draft_error = |model| {
	title = model.draft.trim()
	if title.is_empty() {
		""
	} else if model.items.any(|todo| todo.title == title) {
		"Already on the"
	} else {
		""
	}
}

can_add : TodosModel -> Bool
can_add = |model| !model.draft.trim().is_empty() and draft_error(model).is_empty()

initial : TodosModel
initial = {
	items: [
		{ todo_id: 1, title: "Write the Qt platform", done: Bool.True },
		{ todo_id: 2, title: "Hot reload", done: Bool.False },
	],
	next_id: 3,
	draft: "",
}

update : TodosModel, TodoSlots -> TodosModel
update = |model, slot|
	match slot {
		# Over-long drafts are rejected: the state stays, and QML's text field
		# snaps back to the last accepted draft.
		EditDraft(text) => if text.to_utf8().len() > max_title { model } else { ..model, draft: text }
		Add =>
			if can_add(model) {
				{ items: model.items.append(Todo.new(model.next_id, model.draft.trim())), next_id: model.next_id + 1, draft: "" }
			} else {
				model
			}
		Toggle(id) => { ..model, items: model.items.map(|todo| if todo.todo_id == id { todo.toggle() } else { todo }) }
		Remove(id) => { ..model, items: model.items.drop_if(|todo| todo.todo_id == id) }
		ClearDone => { ..model, items: model.items.drop_if(|todo| todo.done) }
	}

# No signals: a tag that is never sent fixes the signal type.
qt_todos : QtObject(TodosModel, _, TodoSlots, Objects, [NoSignals], _)
qt_todos = QtObject.create(Todos, "/todos")
	.with_public_props(
		|model| {
			items: model.items,
			remaining: model.items.count_if(|todo| !todo.done),
			draft: model.draft,
			draft_error: draft_error(model),
			can_add: can_add(model),
		},
	)
	.with_writable([("draft", EditDraft(""))])
	.with_slots(|{ state, .. }, slot| Ok((update(state, slot), [])))

main = |{}|
	QApp.new({})
		.register(qt_todos.init(QtSingleton(initial)))
		.load_qml("qml/Main.qml")
		.handle_errors(
			|{ object, message, logger, .. }, err|
				match err {
					BadMessage(text) => logger.log_error!("${object} ${message}: bad message ${text}")
				},
		)
		.run()

parse_slot : List(QtValue.Node) -> Try(TodoSlots, [InvalidQtValue])
parse_slot = |nodes| QtValue.parse(nodes)

# `Todos.send("Toggle", 2)` from QML: a tag with one Int payload.
expect parse_slot([QtValue.tag("Toggle", 1), QtValue.int(2)]) == Ok(Toggle(2))
expect parse_slot([QtValue.str("ClearDone")]) == Ok(ClearDone)

expect {
	model = update(update(update(initial, EditDraft(" Docs ")), Add), Toggle(2))
	model.items.map(|todo| (todo.todo_id, todo.done)) == [(1, Bool.True), (2, Bool.True), (3, Bool.False)]
}

expect Todo.new(1, "Docs").toggle().done
expect Todo.new(1, "Docs").toggle().toggle() == Todo.new(1, "Docs")

expect update(initial, ClearDone).items.map(|todo| todo.todo_id) == [2]
expect update(initial, Add) == initial
expect update(update(initial, EditDraft("Docs")), Add).draft == ""

# A duplicate can't be added, and says why.
expect {
	model = update(initial, EditDraft("Hot reload"))
	draft_error(model) == "Already on the list" and update(model, Add).items == model.items
}

# Too long: rejected, the draft stays as it was.
expect update(update(initial, EditDraft("ok")), EditDraft(Str.repeat("x", 41))).draft == "ok"
