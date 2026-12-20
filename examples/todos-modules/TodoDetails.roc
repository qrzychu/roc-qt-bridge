import pf.QtObject
import pf.Slots
import TodoItem

## The details pane: shows one todo, or none.
TodoDetails := [].{
	State : { todo : [None, Display(TodoItem.Address)] }

	## The pane to make, showing nothing.
	new : {} -> Slots.New(TodoDetails.State, _, _)
	new = |{}| TodoDetails.qt.new({ todo: None })

	qt = QtObject.create_many(TodoDetails, "/todo-details")
		.with_update(
			|_, slot|
				match slot {
					Show(todo) => { todo: Display(todo) }
					Close => { todo: None }
				},
		)
		# Closes when the todo it shows goes.
		.with_subscriptions(
			|details| details.todo,
			|todo, _|
				match todo {
					Display(shown) => [shown.on(|_| {}, |_| Skip, Send(Close))]
					None => []
				},
		)
}
