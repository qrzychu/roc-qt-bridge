import pf.QtList
import pf.QtObject
import pf.Slots
import TodoItem
import TodoDetails

## The list: owns the todos and the details pane.
Todos := [].{

	max_title = 40

	## Why the draft can't be added yet; "" when it can.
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

	can_add = |model| !model.draft.trim().is_empty() and Todos.draft_error(model).is_empty()

	first_items = [
		{ ..TodoItem.new_item("Write the Qt platform"), description: "C++ host, Roc platform, QML", done: Bool.True },
		TodoItem.new_item("Hot reload"),
	]

	## The slots that only change the state.
	pure_update = |model, slot|
		match slot {
			SetDraft(text) => if text.to_utf8().len() > Todos.max_title {
				model
			} else { ..model, draft: text }
			Remove(id) =>
				match model.entries.find_first_index(|entry| entry.id == id) {
					Ok(at) => { ..model, entries: model.entries.remove(at) }
					Err(_) => model
				}
			ClearDone => { ..model, entries: model.entries.replace(model.entries.items().drop_if(|entry| entry.done)) }
			Changed({ id, done }) =>
				match model.entries.find_first_index(|entry| entry.id == id) {
					Ok(at) => { ..model, entries: model.entries.update(at, |entry| { ..entry, done }) ?? model.entries }
					Err(_) => model
				}
		}

	## A new todo, and its entry, which keeps it. It gets the address of the
	## details, and `owner`: this object's, narrowed to what a todo sends.
	## `objects` is annotated: `add!` makes todos and is used from two places,
	## and without it Roc 0.1.0 sees "two different create! methods".
	add! : Slots.Objects, _, _, _ => _
	add! = |objects, me, model, item| {
		owner = me.only(|msg| match msg { Changed(change) => Changed(change), Remove(id) => Remove(id) })
		made = objects.create!(TodoItem.new(item, owner, model.details.address()))
		{ ..model, entries: model.entries.append({ id: made.id(), item: made, title: item.title, done: item.done }) }
	}

	qt = QtObject.create(QtObject.address(Todos), "/todos")
		.creates(TodoItem.qt)
		.creates(TodoDetails.qt)
		.with_public_props(
			|model| {
				remaining: model.entries.fold(0.U64, |count, entry| if entry.done { count } else { count + 1 }),
				draft: model.draft,
				draft_error: Todos.draft_error(model),
				can_add: Todos.can_add(model),
				details: model.details.address(),
			},
		)
		.with_slots(
			|{ state, objects, me, outbox, .. }, slot| {
				next =
					match slot {
						Add => if Todos.can_add(state) {
							Todos.add!(objects, me, { ..state, draft: "" }, TodoItem.new_item(state.draft.trim()))
						} else {
							state
						}
						MarkAllDone => {
							state.entries.items().for_each!(|entry| outbox.send!(entry.item.address(), SetDone(Bool.True)))
							state
						}
						SetDraft(text) => Todos.pure_update(state, SetDraft(text))
						Remove(id) => Todos.pure_update(state, Remove(id))
						ClearDone => Todos.pure_update(state, ClearDone)
						Changed(change) => Todos.pure_update(state, Changed(change))
					}

				Ok((next, []))
			},
		)

	## The first state: the details pane, then the first todos.
	start! = |{ objects, me }| {
		details = objects.create!(TodoDetails.new({}))
		var $model = { entries: QtList.from_list([]), draft: "", details }
		for item in Todos.first_items {
			$model = Todos.add!(objects, me, $model, item)
		}
		$model
	}

	## What `main` registers.
	registration = Todos.qt.init_with!(Todos.start!)
}

# A model with two todos, as `start!` makes them. `item` and `details` hold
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
	model = test_model |> Todos.pure_update(SetDraft(" Docs ")) |> Todos.pure_update(Changed({ id: 2, done: Bool.True }))
	model.entries.items().map(|entry| (entry.id, entry.done)) == [(1, Bool.True), (2, Bool.True)] and Todos.can_add(model)
}

expect {
	model = test_model |> Todos.pure_update(ClearDone)
	model.entries.items().map(|entry| entry.id) == [2]
}

expect {
	model = test_model |> Todos.pure_update(Remove(1))
	model.entries.items().map(|entry| entry.id) == [2]
}

expect !Todos.can_add(test_model)

# A duplicate can't be added, and says why.
expect {
	model = test_model |> Todos.pure_update(SetDraft("Hot reload"))
	Todos.draft_error(model) == "Already on the list" and !Todos.can_add(model)
}

# Too long: rejected, the draft stays as it was.
expect {
	model = test_model |> Todos.pure_update(SetDraft("ok")) |> Todos.pure_update(SetDraft(Str.repeat("x", 41)))
	model.draft == "ok"
}
