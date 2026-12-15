app [main] { pf: platform "../../platform/main.roc" }

import pf.QtObject
import pf.QApp

# The commented-out type annotations in this file are completely optional: Roc
# infers every one of them. Uncomment any of them to lock that type in, so a
# mistake is reported where it is made instead of where it is used.
#
# Without them, the values say what they are where it matters: `Todo.({ ... })`
# makes a `Todo` and not just a record, and `3.U64` an integer and not a decimal.

## A todo list: `items` reaches QML as a native list model whose rows have
## `todo_id`, `title`, `details` and `done` roles (QML reserves the name `id`). Each
## change updates only the rows that changed, so a ListView keeps its
## delegates, scroll position and animations.
Todo := { todo_id : U64, title : Str, details : Str, done : Bool }.{
	# Not annotations: these ask Roc to write the functions. Rows go to QML and
	# through hot reload, and tests compare them.
	encoder_for : _
	parser_for : _
	is_eq : _

	# new : U64, Str -> Todo
	new = |todo_id, title| Todo.({ todo_id, title, details: "", done: Bool.False })

	# toggle : Todo -> Todo
	toggle = |todo| { ..todo, done: !todo.done }
}

# TodosModel : { items : List(Todo), next_id : U64, draft : Str }

# max_title : U64
max_title = 40

## Why the draft can't be added yet; "" when it can.
# draft_error : TodosModel -> Str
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

# can_add : TodosModel -> Bool
can_add = |model| !model.draft.trim().is_empty() and draft_error(model).is_empty()

# initial : TodosModel
initial = {
	items: [
		Todo.({ todo_id: 1, title: "Write the Qt platform", details: "C++ host, Roc platform, QML", done: Bool.True }),
		Todo.({ todo_id: 2, title: "Hot reload", details: "", done: Bool.False }),
	],
	next_id: 3.U64,
	draft: "",
}

## The slots: each tag here is a method in QML (`Todos.toggle(id)`).
# update : TodosModel, _ -> TodosModel
update = |model, slot|
	match slot {
		# Makes the prop `draft` writable: QML's `Todos.draft = text` runs this, so
		# the draft is validated on every keystroke. Over-long drafts are
		# rejected: the state stays, and the text field snaps back.
		SetDraft(text) => if text.to_utf8().len() > max_title { model } else { ..model, draft: text }
		Add =>
			if can_add(model) {
				{ items: model.items.append(Todo.new(model.next_id, model.draft.trim())), next_id: model.next_id + 1, draft: "" }
			} else {
				model
			}
		Toggle(id) => { ..model, items: model.items.map(|todo| if todo.todo_id == id { todo.toggle() } else { todo }) }
		Remove(id) => { ..model, items: model.items.drop_if(|todo| todo.todo_id == id) }
		ClearDone => { ..model, items: model.items.drop_if(|todo| todo.done) }
		# Sent by `TodoDetails`, not by QML.
		UpdateDetails({ todo_id, details }) => { ..model, items: model.items.map(|todo| if todo.todo_id == todo_id { { ..todo, details } } else { todo }) }
	}

## The todos that are in the first model but no longer in the second.
# removed : TodosModel, TodosModel -> List(U64)
removed = |before, after|
	before.items.map(|todo| todo.todo_id).drop_if(|id| after.items.any(|todo| todo.todo_id == id))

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
	.with_slots(
		|{ state, slots, .. }, slot| {
			next = update(state, slot)
			gone = removed(state, next)
			if !gone.is_empty() {
				slots.trigger_other!(TodoDetails(Forget(gone)))
			}
			Ok((next, []))
		},
	)

## The todo whose details are being edited; `todo_id` is 0 when none is. This is
## a copy for the editor: `Todos` owns the todos, and gets every edit.
# DetailsModel : { todo_id : U64, title : Str, text : Str }

# nothing_open : DetailsModel
nothing_open = { todo_id: 0.U64, title: "", text: "" }

# `text` is writable through `Edit`. A slot called `SetText` would be found by
# its name; any other name has to be mapped with `with_writable`.
qt_details = QtObject.create(TodoDetails, "/todos/details")
	.with_public_props(|model| { open: model.todo_id != 0, title: model.title, text: model.text })
	.with_writable([("text", Edit(""))])
	.with_slots(
		|{ state, slots, .. }, slot|
			match slot {
				Show(todo) => Ok(({ todo_id: todo.todo_id, title: todo.title, text: todo.details }, []))
				Edit(text) => {
					slots.trigger_other!(Todos(UpdateDetails({ todo_id: state.todo_id, details: text })))
					Ok(({ ..state, text }, []))
				}
				# `List.contains`, so Roc knows `ids` is a list without an annotation.
				Forget(ids) => Ok((if List.contains(ids, state.todo_id) { nothing_open } else { state }, []))
				Close => Ok((nothing_open, []))
			},
	)

main = |{}|
	QApp.new({})
		.register(qt_todos.init(QtSingleton(initial)))
		.register(qt_details.init(QtSingleton(nothing_open)))
		.load_qml("qml/Main.qml")
		.handle_errors(
			|{ object, message, logger, .. }, err|
				match err {
					BadMessage(text) => logger.log_error!("${object} ${message}: bad message ${text}")
				},
		)
		.run()

expect {
	model = initial |> update(SetDraft(" Docs ")) |> update(Add) |> update(Toggle(2))
	model.items.map(|todo| (todo.todo_id, todo.done)) == [(1, Bool.True), (2, Bool.True), (3, Bool.False)]
}

expect (Todo.new(1, "Docs") |> Todo.toggle).done
expect (Todo.new(1, "Docs") |> Todo.toggle |> Todo.toggle) == Todo.new(1, "Docs")

expect {
	model = initial |> update(ClearDone)
	model.items.map(|todo| todo.todo_id) == [2]
}

expect (initial |> update(Add)) == initial

expect {
	model = initial |> update(SetDraft("Docs")) |> update(Add)
	model.draft == ""
}

# A duplicate can't be added, and says why.
expect {
	model = initial |> update(SetDraft("Hot reload"))
	draft_error(model) == "Already on the list" and (model |> update(Add)).items == model.items
}

# Too long: rejected, the draft stays as it was.
expect {
	model = initial |> update(SetDraft("ok")) |> update(SetDraft(Str.repeat("x", 41)))
	model.draft == "ok"
}

# Details change one todo only.
expect {
	model = initial |> update(UpdateDetails({ todo_id: 2, details: "Roc and QML" }))
	model.items.map(|todo| todo.details) == ["C++ host, Roc platform, QML", "Roc and QML"]
}

expect (initial |> removed(initial |> update(ClearDone))) == [1]
