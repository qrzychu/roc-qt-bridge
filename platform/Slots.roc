import Host
import QtValue

## What a handler gets as `ctx.slots`, to send messages to objects, its own
## included. `msg` is this object's slot union. Messages are queued: each runs
## after the handlers that are running now.
##
## A message goes to an address, which says which messages it takes, so Roc
## checks every message against the slots of the object that gets it.
Slots(_msg) := { object : Str, path : List(QtValue.Node) }.{

	## Where one object gets its messages (`QtObject.address`, or `at` for one
	## object of a group). `path` comes before the message: nothing for a single
	## object, `At(id)` for one of a group.
	Address(_to) := { object : Str, path : List(QtValue.Node) }

	## Objects of one kind, told apart by a number the app picks
	## (`QtObject.group`).
	Group(_state, _to) := { object : Str }.{

		## The address of one of them: `todo_items.at(3)`. A message to an object
		## that is gone by the time it runs is dropped.
		at : Slots.Group(state, to), U64 -> Slots.Address(to)
		at = |group, id| { object: group.object, path: Slots.path_to(id) }
	}

	path_to : U64 -> List(QtValue.Node)
	path_to = |id| [QtValue.tag("At", 2), QtValue.int(id.to_i64_wrap())]

	for_address : Slots.Address(msg) -> Slots(msg)
	for_address = |address| { object: address.object, path: address.path }

	## Send a message: `slots.send!(todos, Remove(3))`.
	send! : Slots(msg), Slots.Address(to), to => {}
		where [to.QtValue.Encodable([])]
	send! = |_, address, message| Host.post!(address.object, address.path.concat(QtValue.encode(message)))

	## Queue another call of one of this object's own slots: `slots.trigger!(Save)`.
	trigger! : Slots(msg), msg => {}
		where [msg.QtValue.Encodable([])]
	trigger! = |slots, message| Host.post!(slots.object, slots.path.concat(QtValue.encode(message)))

	## Add an object to a group: `slots.create!(todo_items, 3, Todo.new("Docs"))`.
	## If the group already has one with that id, it stays as it is.
	create! : Slots(msg), Slots.Group(state, to), U64, state => {}
		where [state.QtValue.Encodable([])]
	create! = |_, group, id, state| Host.post!(group.object, [QtValue.tag("Create", 2), QtValue.int(id.to_i64_wrap())].concat(QtValue.encode(state)))

	## Remove an object from a group.
	remove! : Slots(msg), Slots.Group(state, to), U64 => {}
	remove! = |_, group, id| Host.post!(group.object, [QtValue.tag("Remove", 1), QtValue.int(id.to_i64_wrap())])

	## `Counter` encodes as `[Tag "Counter" 0]`; its name is the Qt name.
	tag_name : tag -> Str where [tag.QtValue.Encodable([])]
	tag_name = |tag|
		match QtValue.encode(tag).first() {
			Ok(first) => first.text
			Err(_) => ""
		}
}
