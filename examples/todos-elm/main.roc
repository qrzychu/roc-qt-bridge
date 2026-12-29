app [main] { pf: platform "../../platform/main.roc" }

import pf.QtObject
import pf.QApp

# The whole app is one object, `Todos`, in the Elm style: one state, one pure
# `update`, and props worked out from the state. The todos are plain records
# in a list, and QML calls the slots with a todo's id (`Todos.remove(id)`).

todos = QtObject.address(Todos)

max_title = 40

todo = |id, title, description, done| { id, title, description, done }

## The state. `shown` is the id of the todo the details show.
initial = {
	entries: [
		todo(1.U64, "Write the Qt platform", "C++ host, Roc platform, QML", Bool.True),
		todo(2, "Hot reload", "", Bool.False),
	],
	next_id: 3.U64,
	draft: "",
	shown: Nothing,
}

## Why the draft can't be added yet; "" when it can.
draft_error = |model| {
	title = model.draft.trim()
	if title.is_empty() {
		""
	} else if model.entries.any(|entry| entry.title == title) {
		"Already on the list"
	} else {
		""
	}
}

can_add = |model| !model.draft.trim().is_empty() and draft_error(model).is_empty()

## Changes the todo with this id; the others stay.
change : _, U64, _ -> _
change = |model, id, f| { ..model, entries: model.entries.map(|entry| if entry.id == id { f(entry) } else { entry }) }

## The todo the details show, if it is still there.
shown_todo = |model| model.entries.find_first(|entry| Shown(entry.id) == model.shown)

update = |model, slot|
	match slot {
		# Makes the prop `draft` writable (`Todos.draft = text`). Over-long
		# drafts are rejected: the state stays, and the text field snaps back.
		SetDraft(text) => if text.to_utf8().len() > max_title {
			model
		} else { ..model, draft: text }
		Add => if can_add(model) {
			added = todo(model.next_id, model.draft.trim(), "", Bool.False)
			{ ..model, entries: model.entries.append(added), next_id: model.next_id + 1, draft: "" }
		} else {
			model
		}
		SetDone(id, done) => change(model, id, |entry| { ..entry, done })
		Remove(id) => { ..model, entries: model.entries.drop_if(|entry| entry.id == id) }
		MarkAllDone => { ..model, entries: model.entries.map(|entry| { ..entry, done: Bool.True }) }
		ClearDone => { ..model, entries: model.entries.drop_if(|entry| entry.done) }
		ToggleDetails(id) => if model.shown == Shown(id) {
			{ ..model, shown: Nothing }
		} else { ..model, shown: Shown(id) }
		# Makes the prop `description` writable: the shown todo's.
		SetDescription(description) =>
			match model.shown {
				Shown(id) => change(model, id, |entry| { ..entry, description })
				Nothing => model
			}
	}

qt_todos = QtObject.create(todos, "/todos")
	.with_public_props(|model| { draft: model.draft, draft_error: draft_error(model), can_add: can_add(model) })
	# Only worked out again when the todos or the shown one change, not on
	# every key in the draft.
	.with_computed(
		|model| (model.entries, model.shown),
		|(entries, shown)| {
			items: entries.map(|entry| { id: entry.id, title: entry.title, done: entry.done, showing: shown == Shown(entry.id) }),
			remaining: entries.count_if(|entry| !entry.done),
		},
	)
	# The details: nothing to show once the shown todo is gone.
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
	.with_update(update)

main = |{}|
	QApp.new({})
		.register(qt_todos.init(QtSingleton(initial)))
		.load_qml("qml/Main.qml")
		.run()

after = |slots| slots.fold(initial, update)

done_of = |model| model.entries.map(|entry| (entry.id, entry.done))

expect {
	model = after([SetDraft(" Docs "), Add, SetDone(3, Bool.True)])
	done_of(model) == [(1, Bool.True), (2, Bool.False), (3, Bool.True)] and model.draft == ""
}

expect done_of(after([ClearDone])) == [(2, Bool.False)]

expect done_of(after([Remove(1)])) == [(2, Bool.False)]

expect done_of(after([MarkAllDone])) == [(1, Bool.True), (2, Bool.True)]

expect !can_add(initial)

# A duplicate can't be added, and says why.
expect {
	model = after([SetDraft("Hot reload")])
	draft_error(model) == "Already on the list" and !can_add(model)
}

# Too long: rejected, the draft stays as it was.
expect after([SetDraft("ok"), SetDraft(Str.repeat("x", 41))]).draft == "ok"

# The description goes to the shown todo, and the details close when it goes.
expect {
	model = after([ToggleDetails(2), SetDescription("later")])
	shown_todo(model).map_ok(|entry| entry.description) == Ok("later") and shown_todo(model |> update(Remove(2))).is_err()
}

expect after([ToggleDetails(2), ToggleDetails(2)]).shown == Nothing
