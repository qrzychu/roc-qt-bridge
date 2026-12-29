import pf.QtObject
import pf.Slots

## One todo: an object of its own. It knows the list that owns it and the
## details pane only by the messages it sends them.
TodoItem := [].{
	## What a todo is.
	Item : { title : Str, description : Str, done : Bool }

	## A todo's messages and what it tells its listeners: its address.
	Msg : [SetDone(Bool), SetDescription(Str), ToggleDetails, Shown(Bool), Delete]
	Signal : [Changed({ title : Str, description : Str, done : Bool, showing : Bool }), NoSignals]
	Address : Slots.Address(TodoItem.Msg, TodoItem.Signal)

	## The list, as a todo sees it: the two messages it sends there.
	Owner : Slots.Address([Changed({ id : U64, done : Bool }), Remove(U64)], [])

	## The details pane, as a todo sees it: what it sends there, and the
	## pane's state, which it listens to.
	Details : Slots.Address([Show(TodoItem.Address), Close], [Changed(QtObject.Whole({ todo : [None, Display(TodoItem.Address)] })), NoSignals])

	State : { title : Str, description : Str, done : Bool, owner : TodoItem.Owner, details : TodoItem.Details, showing : Bool }

	new_item = |title| { title, description: "", done: Bool.False }

	## One todo to make, for `objects.create!`.
	new : TodoItem.Item, TodoItem.Owner, TodoItem.Details -> Slots.New(TodoItem.State, TodoItem.Msg, TodoItem.Signal)
	new = |item, owner, details| TodoItem.qt.new({ title: item.title, description: item.description, done: item.done, owner, details, showing: Bool.False })

	# The builder's type, written out: without it Roc's nightlies (stock of 2026-12-28 and the reify fork)
	# crashes while it works out the slots from the `match` below.
	qt : QtObject(TodoItem.State, _, TodoItem.Msg, TodoItem.Signal, _, _)
	qt = QtObject.create_many(TodoItem, "/todo-item")
		.with_public_props(|todo| { title: todo.title, description: todo.description, done: todo.done, showing: todo.showing })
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
					# The list decides: it removes the entry, and then this object.
					Delete => {
						outbox.send!(state.owner, Remove(id))
						Ok((state, []))
					}
				},
		)
}
