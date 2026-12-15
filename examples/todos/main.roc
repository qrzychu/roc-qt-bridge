app [main] { pf: platform "../../platform/main.roc" }

import pf.QtObject
import pf.QApp

# The commented-out type annotations in this file are completely optional: Roc
# infers every one of them. Uncomment any of them to lock that type in, so a
# mistake is reported where it is made instead of where it is used.
#
# Without them, the values say what they are where it matters: `3.U64` is an
# integer and not a decimal.

# Where the objects get their messages. There is one `Todos`, and any number of
# `TodoItem`s: `todo_items.at(3)` is the address of number 3. Roc checks every
# message against the slots of the object it goes to.
todos = QtObject.address(Todos)

todo_items = QtObject.group(TodoItem)

# max_title : U64
max_title = 40

## What `Todos` knows about each todo. The rest, like its details, is the
## todo's own business.
# Entry : { id : U64, title : Str, done : Bool }

# TodosModel : { entries : List(Entry), next_id : U64, draft : Str }

## Why the draft can't be added yet; "" when it can.
# draft_error : TodosModel -> Str
draft_error = |model| {
	title = model.draft.trim()
	if title.is_empty() {
		""
	} else if model.entries.any(|entry| entry.title == title) {
		"Already on the"
	} else {
		""
	}
}

# can_add : TodosModel -> Bool
can_add = |model| !model.draft.trim().is_empty() and draft_error(model).is_empty()

# initial : TodosModel
initial = {
	entries: [
		{ id: 1.U64, title: "Write the Qt platform", done: Bool.True },
		{ id: 2, title: "Hot reload", done: Bool.False },
	],
	next_id: 3.U64,
	draft: "",
}

## The slots of `Todos`: each tag here is a method in QML (`Todos.add()`).
# update : TodosModel, _ -> TodosModel
update = |model, slot|
	match slot {
		# Makes the prop `draft` writable: QML's `Todos.draft = text` runs this, so
		# the draft is validated on every keystroke. Over-long drafts are
		# rejected: the state stays, and the text field snaps back.
		SetDraft(text) => if text.to_utf8().len() > max_title {
			model
		} else { ..model, draft: text }
		Add =>
			if can_add(model) {
				{
					entries: model.entries.append({ id: model.next_id, title: model.draft.trim(), done: Bool.False }),
					next_id: model.next_id + 1,
					draft: "",
				}
			} else {
				model
			}
		Remove(id) => { ..model, entries: model.entries.drop_if(|entry| entry.id == id) }
		ClearDone => { ..model, entries: model.entries.drop_if(|entry| entry.done) }
		# The todos answer these with `Changed`, so the model waits for that.
		MarkAllDone => model
		Opened(_) => model
		# Sent by a todo when it was ticked or unticked.
		Changed({ id, done }) => {
			..model,
			entries: model.entries.map(
				|entry| if entry.id == id {
					{ ..entry, done }
				} else {
					entry
				},
			),
		}
	}

## The todos in the first model that are not in the second.
# missing_from : TodosModel, TodosModel -> List(Entry)
missing_from = |model, other|
	model.entries.drop_if(|entry| other.entries.any(|o| o.id == entry.id))

qt_todos = QtObject.create(todos, "/todos")
	.with_public_props(
		|model| {
			remaining: model.entries.count_if(|entry| !entry.done),
			draft: model.draft,
			draft_error: draft_error(model),
			can_add: can_add(model),
		},
	)
	.with_slots(
		|{ state, slots, .. }, slot| {
			next = update(state, slot)

			# The objects follow the list: one is made for each new entry, and
			# deleted with its entry.
			(next |> missing_from(state)).for_each!(|entry| slots.create!(todo_items, entry.id, new_item(entry.title)))
			(state |> missing_from(next)).for_each!(|entry| slots.remove!(todo_items, entry.id))

			# One object talking to many.
			match slot {
				MarkAllDone => next.entries.for_each!(|entry| slots.send!(todo_items.at(entry.id), SetDone(Bool.True)))
				Opened(id) => next.entries.drop_if(|entry| entry.id == id).for_each!(|entry| slots.send!(todo_items.at(entry.id), CloseDetails))
				_ => {}
			}

			Ok((next, []))
		},
	)

## One todo: each is a QObject of its own, with this state.
# ItemModel : { title : Str, details : Str, open : Bool, done : Bool }

# new_item : Str -> ItemModel
new_item = |title| { title, details: "", open: Bool.False, done: Bool.False }

# `id` is the number this todo has in the group. `details` is writable through
# `EditDetails`: a slot called `SetDetails` would be found by its name, like
# `SetDone` is; any other name has to be mapped with `with_writable`.
qt_todo_item = QtObject.create_many(todo_items, "/todo-item")
	.with_writable([("details", EditDetails(""))])
	.with_slots(
		|{ state, id, slots, .. }, slot|
			match slot {
				SetDone(done) => {
					slots.send!(todos, Changed({ id, done }))
					Ok(({ ..state, done }, []))
				}
				EditDetails(details) => Ok(({ ..state, details }, []))
				ToggleDetails => {
					if !state.open {
						slots.send!(todos, Opened(id))
					}
					Ok(({ ..state, open: !state.open }, []))
				}
				CloseDetails => Ok(({ ..state, open: Bool.False }, []))
				# The list decides: it removes the entry, and then this object.
				Delete => {
					slots.send!(todos, Remove(id))
					Ok((state, []))
				}
			},
	)

main = |{}|
	QApp.new({})
		.register(qt_todos.init(QtSingleton(initial)))
		.register(
			qt_todo_item.init_many(
				[
					{ id: 1, state: { ..new_item("Write the Qt platform"), details: "C++ host, Roc platform, QML", done: Bool.True } },
					{ id: 2, state: new_item("Hot reload") },
				],
			),
		)
		.load_qml("qml/Main.qml")
		.handle_errors(
			|{ object, message, logger, .. }, err|
				match err {
					BadMessage(text) => logger.log_error!("${object} ${message}: bad message ${text}")
				},
		)
		.run()

expect {
	model = initial |> update(SetDraft(" Docs ")) |> update(Add) |> update(Changed({ id: 2, done: Bool.True }))
	model.entries.map(|entry| (entry.id, entry.done)) == [(1, Bool.True), (2, Bool.True), (3, Bool.False)]
}

expect {
	model = initial |> update(ClearDone)
	model.entries.map(|entry| entry.id) == [2]
}

expect (initial |> update(Add)) == initial

expect {
	model = initial |> update(SetDraft("Docs")) |> update(Add)
	model.draft == ""
}

# A duplicate can't be added, and says why.
expect {
	model = initial |> update(SetDraft("Hot reload"))
	draft_error(model) == "Already on the list" and (model |> update(Add)).entries == model.entries
}

# Too long: rejected, the draft stays as it was.
expect {
	model = initial |> update(SetDraft("ok")) |> update(SetDraft(Str.repeat("x", 41)))
	model.draft == "ok"
}

# Which objects to make and to delete.
expect {
	model = initial |> update(SetDraft("Docs")) |> update(Add) |> update(Remove(1))
	made = model |> missing_from(initial)
	deleted = initial |> missing_from(model)
	made.map(|entry| entry.title) == ["Docs"] and deleted.map(|entry| entry.id) == [1]
}
