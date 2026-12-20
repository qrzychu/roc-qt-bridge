app [main] { pf: platform "../../platform/main.roc" }

import pf.QtList
import pf.QtObject
import pf.QApp

# The commented-out type annotations in this file are completely optional: Roc
# infers every one of them. Uncomment any of them to lock that type in, so a
# mistake is reported where it is made instead of where it is used.
#
# Without them, the values say what they are where it matters: `3.U64` is an
# integer and not a decimal.

# Where the objects get their messages. There is one `Todos`, and any number of
# `TodoItem`s: `todo_items.at(id)` is the address of one. Roc checks every
# message against the slots of the object it goes to.
todos = QtObject.address(Todos)

todo_items = QtObject.kind(TodoItem)

# max_title : U64
max_title = 40

## What `Todos` knows about each todo. The rest, like its details, is the
## todo's own business. `item` keeps the todo's object: when the entry goes,
## the object goes too. `id` is the object's.
# Entry : { id : U64, item : Slots.Owned(_), title : Str, done : Bool }

# TodosModel : { entries : QtList(Entry), draft : Str }
#
# A `QtList`, not a `List`: a row it removes is freed at once, and with it the
# strong handle (roc-qt stops on handles in a plain `List`).

## Why the draft can't be added yet; "" when it can.
# draft_error : TodosModel -> Str
draft_error = |model| {
	title = model.draft.trim()
	if title.is_empty() {
		""
	} else if model.entries.find_first_index(|entry| entry.title == title).is_ok() {
		"Already on the"
	} else {
		""
	}
}

# can_add : TodosModel -> Bool
can_add = |model| !model.draft.trim().is_empty() and draft_error(model).is_empty()

# initial : TodosModel
initial = { entries: QtList.from_list([]), draft: "" }

## The todos there are at the start, made by `start!`.
# first_items : List(ItemModel)
first_items = [
	{ ..new_item("Write the Qt platform"), details: "C++ host, Roc platform, QML", done: Bool.True },
	new_item("Hot reload"),
]

## The slots of `Todos` that only change its state: each tag here is a method
## in QML (`Todos.clearDone()`). The others make objects or talk to them, in
## the handler below.
# update : TodosModel, _ -> TodosModel
update = |model, slot|
	match slot {
		# Makes the prop `draft` writable: QML's `Todos.draft = text` runs this, so
		# the draft is validated on every keystroke. Over-long drafts are
		# rejected: the state stays, and the text field snaps back.
		SetDraft(text) => if text.to_utf8().len() > max_title {
			model
		} else { ..model, draft: text }
		Remove(id) =>
			match model.entries.find_first_index(|entry| entry.id == id) {
				Ok(at) => { ..model, entries: model.entries.remove(at) }
				Err(_) => model
			}
		ClearDone => { ..model, entries: model.entries.replace(model.entries.items().drop_if(|entry| entry.done)) }
		# Made in the handler.
		Add => model
		# The todos answer these with `Changed`, so the model waits for that.
		MarkAllDone => model
		Opened(_) => model
		# Sent by a todo when it was ticked or unticked.
		Changed({ id, done }) =>
			match model.entries.find_first_index(|entry| entry.id == id) {
				Ok(at) => { ..model, entries: model.entries.update(at, |entry| { ..entry, done }) ?? model.entries }
				Err(_) => model
			}
	}

# A new todo is an object, and its entry keeps it.
add! = |slots, model, item| {
	made = slots.create!(qt_todo_item.new(item))
	{ ..model, entries: model.entries.append({ id: made.id(), item: made, title: item.title, done: item.done }) }
}

## Runs once, when the app starts: the first todos are objects too.
start! = |{ state, slots, .. }| {
	var $model = state
	for item in first_items {
		$model = add!(slots, $model, item)
	}
	$model
}

qt_todos = QtObject.create(todos, "/todos")
	.creates(qt_todo_item)
	.with_public_props(
		|model| {
			remaining: model.entries.fold(0.U64, |count, entry| if entry.done { count } else { count + 1 }),
			draft: model.draft,
			draft_error: draft_error(model),
			can_add: can_add(model),
		},
	)
	.with_slots(
		|{ state, slots, .. }, slot| {
			next =
				match slot {
					Add => if can_add(state) { add!(slots, { ..state, draft: "" }, new_item(state.draft.trim())) } else { state }
					# One object talking to many.
					MarkAllDone => {
						state.entries.items().for_each!(|entry| todo_items.at(entry.id).send!(SetDone(Bool.True)))
						state
					}
					Opened(id) => {
						state.entries.items().drop_if(|entry| entry.id == id).for_each!(|entry| todo_items.at(entry.id).send!(CloseDetails))
						state
					}
					_ => update(state, slot)
				}

			Ok((next, []))
		},
	)

## One todo: each is a QObject of its own, with this state.
# ItemModel : { title : Str, details : Str, open : Bool, done : Bool }

# new_item : Str -> ItemModel
new_item = |title| { title, details: "", open: Bool.False, done: Bool.False }

# `id` is the number the platform gave this todo. `details` is writable through
# `EditDetails`: a slot called `SetDetails` would be found by its name, like
# `SetDone` is; any other name has to be mapped with `with_writable`.
qt_todo_item = QtObject.create_many(todo_items, "/todo-item")
	.with_writable([("details", EditDetails(""))])
	.with_slots(
		|{ state, id, .. }, slot|
			match slot {
				SetDone(done) => {
					todos.send!(Changed({ id, done }))
					Ok(({ ..state, done }, []))
				}
				EditDetails(details) => Ok(({ ..state, details }, []))
				ToggleDetails => {
					if !state.open {
						todos.send!(Opened(id))
					}
					Ok(({ ..state, open: !state.open }, []))
				}
				CloseDetails => Ok(({ ..state, open: Bool.False }, []))
				# The list decides: it removes the entry, and then this object.
				Delete => {
					todos.send!(Remove(id))
					Ok((state, []))
				}
			},
	)

main = |{}|
	QApp.new({})
		.register(qt_todos.init!(QtSingleton(initial), start!))
		.load_qml("qml/Main.qml")
		.handle_errors(
			|{ object, message, logger, .. }, err|
				match err {
					BadMessage(text) => logger.log_error!("${object} ${message}: bad message ${text}")
				},
		)
		.run()

# A model with two todos, as `start!` makes them. `item` holds nothing here.
test_model = {
	entries: QtList.from_list(
		[
			{ id: 1.U64, item: {}, title: "Write the Qt platform", done: Bool.True },
			{ id: 2, item: {}, title: "Hot reload", done: Bool.False },
		],
	),
	draft: "",
}

expect {
	model = test_model |> update(SetDraft(" Docs ")) |> update(Changed({ id: 2, done: Bool.True }))
	model.entries.items().map(|entry| (entry.id, entry.done)) == [(1, Bool.True), (2, Bool.True)] and can_add(model)
}

expect {
	model = test_model |> update(ClearDone)
	model.entries.items().map(|entry| entry.id) == [2]
}

expect {
	model = test_model |> update(Remove(1))
	model.entries.items().map(|entry| entry.id) == [2]
}

expect !can_add(test_model)

# A duplicate can't be added, and says why.
expect {
	model = test_model |> update(SetDraft("Hot reload"))
	draft_error(model) == "Already on the list" and !can_add(model)
}

# Too long: rejected, the draft stays as it was.
expect {
	model = test_model |> update(SetDraft("ok")) |> update(SetDraft(Str.repeat("x", 41)))
	model.draft == "ok"
}
