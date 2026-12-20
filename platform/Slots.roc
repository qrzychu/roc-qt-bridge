import Host
import QtValue
import Token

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
	Address(_to) := { object : Str, path : List(QtValue.Node) }.{
		## A text, so an address can be in a state (snapshots) or a message:
		## `Board` for an object of its own, `Item#5` for one of a group.
		encoder_for : QtValue.Format -> (Slots.Address(to), List(QtValue.Node) -> Try(List(QtValue.Node), err))
		encoder_for = |_|
			|address, nodes| {
				text =
					match address.path.get(1) {
						Ok(n) => "${address.object}#${n.int.to_str()}"
						Err(_) => address.object
					}
				Ok(nodes.append(QtValue.str(text)))
			}

		parser_for : QtValue.Format -> (QtValue.Cursor -> Try({ value : Slots.Address(to), rest : QtValue.Cursor }, [InvalidQtValue]))
		parser_for = |_|
			|cursor| {
				n = QtValue.current(cursor)?
				if n.kind != QtValue.kind_str {
					return Err(InvalidQtValue)
				}
				value =
					match n.text.split_first("#") {
						Ok({ before, after }) =>
							match I64.from_str(after) {
								Ok(id) => { object: before, path: Slots.path_to(id.to_u64_wrap()) }
								Err(_) => { object: n.text, path: [] }
							}
						Err(_) => { object: n.text, path: [] }
					}
				Ok({ value, rest: QtValue.advance(cursor) })
			}
	}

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

	## This object's own address, to hand to another object, e.g. to an object it
	## makes, which keeps it in its state to report to its owner.
	me : Slots(msg) -> Slots.Address(msg)
	me = |slots| { object: slots.object, path: slots.path }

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

	## EXPERIMENT (owning-research, ideas/owning.md). An object of a group that
	## lives for as long as this value does, in any copy of it: in a row of a
	## `QtList` or `QtCache`, anywhere else in a state, or in a message that
	## waits. After the call in which the last copy goes, the platform removes
	## the object, before the next message is handled: a message to it that
	## waits is dropped.
	##
	## Only `create_owned!` makes one. `address` gives where the object gets
	## its messages, which holds nothing: give that to whoever only talks to
	## the object. For QML it is the object's id.
	Owned := { token : Token }.{
		id : Owned -> U64
		id = |owned| owned.token.id()

		## Where the object gets its messages. It does not keep the object.
		address : Owned, Slots.Group(state, to) -> Slots.Address(to)
		address = |owned, group| { object: group.object, path: Slots.path_to(owned.token.id()) }

		is_eq : Owned, Owned -> Bool
		is_eq = |a, b| a.token == b.token

		## One node, as a `Token`: the id for QML, with the token's block as the
		## node's text, so a message or a snapshot holds the object too.
		encoder_for : QtValue.Format -> (Owned, List(QtValue.Node) -> Try(List(QtValue.Node), err))
		encoder_for = |_| |owned, nodes| Ok(nodes.append(Token.to_node(owned.token)))

		parser_for : QtValue.Format -> (QtValue.Cursor -> Try({ value : Owned, rest : QtValue.Cursor }, [InvalidQtValue]))
		parser_for = |_|
			|cursor| {
				n = QtValue.current(cursor)?
				if n.kind == QtValue.kind_int {
					Ok({ value: { token: Token.from_node(n) }, rest: QtValue.advance(cursor) })
				} else {
					Err(InvalidQtValue)
				}
			}
	}

	## The kind of the tokens of a group's objects: the host makes the same
	## number of the group's name (`roc::tokens::kindOfGroup`).
	kind_of : Str -> U64
	kind_of = |object| object.to_utf8().fold(7, |hash, byte| hash.times_wrap(31).plus_wrap(byte.to_u64())) % 9223372036854775808 + 9223372036854775808

	## EXPERIMENT (owning-research). Add an object to a group, with an id the
	## platform picks, and get the value that keeps it: see `Owned`. If the
	## handler fails, or drops the value, the object is never there.
	create_owned! : Slots(msg), Slots.Group(state, to), state => Slots.Owned
		where [state.QtValue.Encodable([])]
	create_owned! = |_, group, state| {
		id = Host.token_stat!(20)
		token = Token.new!(Slots.kind_of(group.object), id)
		Host.post!(group.object, [QtValue.tag("Create", 2), QtValue.int(id.to_i64_wrap())].concat(QtValue.encode(state)))
		{ token }
	}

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
