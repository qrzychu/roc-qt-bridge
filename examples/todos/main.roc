app [main] { pf: platform "../../platform/main.roc" }

import pf.QtList
import pf.QtObject
import pf.QApp
import pf.Slots

# The commented-out type annotations in this file are completely optional: Roc
# infers every one of them. Uncomment any of them to lock that type in, so a
# mistake is reported where it is made instead of where it is used.
#
# Without them, the values say what they are where it matters: `3.U64` is an
# integer and not a decimal.

# Where `Todos` gets its messages: there is one. The todos and the details are
# objects of a kind, any number of them; each has its own address, which
# `Todos` hands out. Roc checks every message against the slots of the object
# it goes to.
todos = QtObject.address(Todos)

# max_title : U64
max_title = 40

## What `Todos` knows about each todo. The rest, like its details, is the
## todo's own business. `item` keeps the todo's object: when the entry goes,
## the object goes too. `id` is the object's.
# Entry : { id : U64, item : Slots.Owned(_, _), title : Str, done : Bool }

# TodosModel : { entries : QtList(Entry), draft : Str, details : Slots.Owned(_, _) }
#
# `details` keeps the details object, made with the first state (see `main`).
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
		"Already on the list"
	} else {
		""
	}
}

# can_add : TodosModel -> Bool
can_add = |model| !model.draft.trim().is_empty() and draft_error(model).is_empty()

## The todos there are at the start.
# first_items : List(ItemModel)
first_items = [
	{ ..new_item("Write the Qt platform"), description: "C++ host, Roc platform, QML", done: Bool.True },
	new_item("Hot reload"),
]

## The slots of `Todos` that only change its state: each tag here is a method
## in QML (`Todos.clearDone()`). The others make objects or talk to them, in
## the handler below. It is pure so that the expects at the bottom can do their testing
# update : TodosModel, _ -> TodosModel
pure_update = |model, slot|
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
		# Sent by a todo when it was ticked or unticked.
		Changed({ id, done }) =>
			match model.entries.find_first_index(|entry| entry.id == id) {
				Ok(at) => { ..model, entries: model.entries.update(at, |entry| { ..entry, done }) ?? model.entries }
				Err(_) => model
			}
	}

# A new todo is an object, and its entry keeps it. Each todo gets the address
# of the details, so it can ask to be shown there, and `owner`: the list's own
# address, narrowed to the two messages a todo sends it.
add! = |objects, me, model, item| {
	owner = me.only(|msg| match msg { Changed(change) => Changed(change), Remove(id) => Remove(id) })
	made = objects.create!(qt_todo_item.new({ title: item.title, description: item.description, done: item.done, details: model.details.address(), owner, showing: Bool.False }))
	{ ..model, entries: model.entries.append({ id: made.id(), item: made, title: item.title, done: item.done }) }
}

qt_todos = QtObject.create(todos, "/todos")
	.creates(qt_todo_item)
	.creates(qt_details)
	.with_public_props(
		|model| {
			remaining: model.entries.fold(
				0.U64,
				|count, entry| if entry.done {
					count
				} else {
					count + 1
				},
			),
			draft: model.draft,
			draft_error: draft_error(model),
			can_add: can_add(model),
			# The details object, for the pane in Main.qml.
			details: model.details.address(),
		},
	)
	.with_slots(
		|{ state, objects, me, outbox, .. }, slot| {
			next =
				match slot {
					Add => if can_add(state) {
						add!(objects, me, { ..state, draft: "" }, new_item(state.draft.trim()))
					} else {
						state
					}
					# One object talking to many.
					MarkAllDone => {
						state.entries.items().for_each!(|entry| outbox.send!(entry.item.address(), SetDone(Bool.True)))
						state
					}
					# Roc 0.1.0 doesn't narrow `other => update(state, other)` to the tags left,
					# so each pure slot is passed on by name.
					SetDraft(text) => pure_update(state, SetDraft(text))
					Remove(id) => pure_update(state, Remove(id))
					ClearDone => pure_update(state, ClearDone)
					Changed(change) => pure_update(state, Changed(change))
				}

			Ok((next, []))
		},
	)

## One todo: each is a QObject of its own. What `new_item` gives, plus the
## details' address, the list's (`owner`), and whether the details show it.
# ItemModel : { title : Str, description : Str, done : Bool }

# new_item : Str -> ItemModel
new_item = |title| { title, description: "", done: Bool.False }

# `id` is the number the platform gave this todo. `SetDone` and `SetDescription`
# make `done` and `description` writable from QML: the host finds them by their names.
# `showing` says whether the details show this todo: the todo listens to the
# details (`with_subscriptions`), and Main.qml highlights the row. The details
# don't know who listens.
# Its state, written out: with the reify fork a top-level value stays
# polymorphic while its type is open, so `.creates(qt_todo_item)` and
# `qt_todo_item.new(...)` would each get a state type of their own, and a hot
# reload would restore states into the old one.
qt_todo_item : QtObject({ title : Str, description : Str, done : Bool, details : _, owner : _, showing : Bool }, _, _, _, _, _)
qt_todo_item = QtObject.create_many(TodoItem, "/todo-item")
	# Not `details`: QML doesn't need it, and a todo's props would hold the
	# details' address while the details' props hold the todo's. Each object's
	# `Changed` carries its props, so Roc would see a type that holds itself.
	.with_public_props(|todo| { title: todo.title, description: todo.description, done: todo.done, showing: todo.showing })
	# The details live as long as the app: nothing to do if they go.
	.with_subscriptions(
		|todo| todo.details,
		|details, me| [details.on(|shown| shown.state.todo, |todo| Send(Shown(todo == Display(me))), Skip)],
	)
	.with_slots(
		|{ state, id, me, outbox, .. }, slot|
			match slot {
				SetDone(done) => {
					outbox.send!(state.owner, Changed({ id, done }))
					Ok(({ ..state, done }, []))
				}
				SetDescription(description) => Ok(({ ..state, description }, []))
				ToggleDetails => {
					outbox.send!(state.details, if state.showing { Close } else { Show(me) })
					Ok((state, []))
				}
				Shown(showing) => Ok(({ ..state, showing }, []))
				# The list decides: it removes the entry, and then this object. The
				# details hear that it went.
				Delete => {
					outbox.send!(state.owner, Remove(id))
					Ok((state, []))
				}
			},
	)

## The details: one object, not a singleton. `Todos` keeps it and QML reaches it
## as `Todos.details`; `todo` is the todo shown, or null in QML.
# DetailsModel : { todo : [None, Display(Slots.Address(_, _))] }

# The details only know the todo they show. They listen to it, only to hear
# when it goes (its own changes reach QML by its props).
qt_details = QtObject.create_many(TodoDetails, "/todo-details")
	.with_update(
		|_, slot|
			match slot {
				Show(todo) => { todo: Display(todo) }
				Close => { todo: None }
			},
	)
	.with_subscriptions(
		|details| details.todo,
		|todo, _|
			match todo {
				Display(shown) => [shown.on(|_| {}, |_| Skip, Send(Close))]
				None => []
			},
	)

main = |{}|
	QApp.new({})
		# The first state holds objects, so a function makes it, once. The details
		# first: each todo gets their address.
		.register(qt_todos.init_with!(|{ objects, me }| {
			details = objects.create!(qt_details.new({ todo: None }))
			var $model = { entries: QtList.from_list([]), draft: "", details }
			for item in first_items {
				$model = add!(objects, me, $model, item)
			}
			$model
		}))
		.load_qml("qml/Main.qml")
		.run()

# A model with two todos, as `main` makes them. `item` and `details` hold
# nothing here.
test_model = {
	entries: QtList.from_list([
		{ id: 1.U64, item: {}, title: "Write the Qt platform", done: Bool.True },
		{ id: 2, item: {}, title: "Hot reload", done: Bool.False },
	]),
	draft: "",
	details: {},
}

expect {
	model = test_model |> pure_update(SetDraft(" Docs ")) |> pure_update(Changed({ id: 2, done: Bool.True }))
	model.entries.items().map(|entry| (entry.id, entry.done)) == [(1, Bool.True), (2, Bool.True)] and can_add(model)
}

expect {
	model = test_model |> pure_update(ClearDone)
	model.entries.items().map(|entry| entry.id) == [2]
}

expect {
	model = test_model |> pure_update(Remove(1))
	model.entries.items().map(|entry| entry.id) == [2]
}

expect !can_add(test_model)

# A duplicate can't be added, and says why.
expect {
	model = test_model |> pure_update(SetDraft("Hot reload"))
	draft_error(model) == "Already on the list" and !can_add(model)
}

# Too long: rejected, the draft stays as it was.
expect {
	model = test_model |> pure_update(SetDraft("ok")) |> pure_update(SetDraft(Str.repeat("x", 41)))
	model.draft == "ok"
}
