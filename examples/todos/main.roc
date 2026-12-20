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

# Where the objects get their messages. There is one `Todos`, any number of
# `TodoItem`s (`todo_items.at(id)` is the address of one), and one
# `TodoDetails`, which `Todos` makes and hands to each todo. Roc checks every
# message against the slots of the object it goes to.
todos = QtObject.address(Todos)

todo_items = QtObject.kind(TodoItem)

todo_details = QtObject.kind(TodoDetails)

# max_title : U64
max_title = 40

## What `Todos` knows about each todo. The rest, like its details, is the
## todo's own business. `item` keeps the todo's object: when the entry goes,
## the object goes too. `id` is the object's.
# Entry : { id : U64, item : Slots.Owned(_, _), title : Str, done : Bool }

# TodosModel : { entries : QtList(Entry), draft : Str, details : [NotYet, Made(Slots.Owned(_, _))] }
#
# `details` is `NotYet` only in `initial`: `start!` makes the details object
# before any todo, as a state can't hold a handle before the app runs.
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
initial = { entries: QtList.from_list([]), draft: "", details: NotYet }

## The todos there are at the start, made by `start!`.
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
# of the details, so it can ask to be shown there.
add! = |slots, model, item|
	match model.details {
		Made(details) => {
			made = Slots.create!(slots, qt_todo_item.new({ title: item.title, description: item.description, done: item.done, details: details.address(), showing: Bool.False }))
			{ ..model, entries: model.entries.append({ id: made.id(), item: made, title: item.title, done: item.done }) }
		}
		NotYet => model
	}

## Runs once, when the app starts: the details first, then the first todos.
start! = |{ state, slots, .. }| {
	var $model = { ..state, details: Made(Slots.create!(slots, qt_details.new({ todo: None }))) }
	for item in first_items {
		$model = add!(slots, $model, item)
	}
	$model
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
			details: match model.details {
				Made(details) => Some(details.address())
				NotYet => None
			},
		},
	)
	.with_slots(
		|{ state, slots, .. }, slot| {
			next =
				match slot {
					Add => if can_add(state) {
						add!(slots, { ..state, draft: "" }, new_item(state.draft.trim()))
					} else {
						state
					}
					# One object talking to many.
					MarkAllDone => {
						state.entries.items().for_each!(|entry| todo_items.at(entry.id).send!(SetDone(Bool.True)))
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
## details' address and whether the details show this todo.
# ItemModel : { title : Str, description : Str, done : Bool }

# new_item : Str -> ItemModel
new_item = |title| { title, description: "", done: Bool.False }

# `id` is the number the platform gave this todo. `SetDone` and `SetDescription`
# make `done` and `description` writable from QML: the host finds them by their names.
# `showing` says whether the details show this todo: the todo listens to the
# details (`with_subscriptions`), and Main.qml highlights the row. The details
# don't know who listens.
qt_todo_item = QtObject.create_many(todo_items, "/todo-item")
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
		|{ state, id, slots, .. }, slot|
			match slot {
				SetDone(done) => {
					todos.send!(Changed({ id, done }))
					Ok(({ ..state, done }, []))
				}
				SetDescription(description) => Ok(({ ..state, description }, []))
				ToggleDetails => {
					state.details.send!(if state.showing { Close } else { Show(slots.me()) })
					Ok((state, []))
				}
				Shown(showing) => Ok(({ ..state, showing }, []))
				# The list decides: it removes the entry, and then this object. The
				# details hear that it went.
				Delete => {
					todos.send!(Remove(id))
					Ok((state, []))
				}
			},
	)

## The details: one object, not a singleton. `Todos` keeps it and QML reaches it
## as `Todos.details`; `todo` is the todo shown, or null in QML.
# DetailsModel : { todo : [None, Display(Slots.Address(_, _))] }

# The details only know the todo they show. They listen to it, only to hear
# when it goes (its own changes reach QML by its props).
qt_details = QtObject.create_many(todo_details, "/todo-details")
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
		.register(qt_todos.init!(QtSingleton(initial), start!))
		.load_qml("qml/Main.qml")
		.run()

# A model with two todos, as `start!` makes them. `item` holds nothing here.
test_model = {
	entries: QtList.from_list([
		{ id: 1.U64, item: {}, title: "Write the Qt platform", done: Bool.True },
		{ id: 2, item: {}, title: "Hot reload", done: Bool.False },
	]),
	draft: "",
	details: NotYet,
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
