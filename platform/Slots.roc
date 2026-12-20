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
	## object of a kind). `path` comes before the message: nothing for a single
	## object, `At(id)` for one of a kind.
	Address(_to) := { object : Str, path : List(QtValue.Node) }.{
		## A text, so an address can be in a state (snapshots) or a message:
		## `Board` for an object of its own, `Item#5` for one of a kind.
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

	## Objects of one kind, any number of them, told apart by a number the
	## platform picks (`QtObject.kind`).
	Kind(_state, _to) := { object : Str }.{

		## The address of one of them: `todo_items.at(id)`. A message to an
		## object that is gone by the time it runs is dropped.
		at : Slots.Kind(state, to), U64 -> Slots.Address(to)
		at = |kind, id| { object: kind.object, path: Slots.path_to(id) }
	}

	## One object to make: `qt_todo_item.new({ title, done: Bool.False })` gives
	## it. Only a description; `slots.create!` makes it.
	New(state, _to) := { object : Str, state : state }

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

	## An object of a kind that lives for as long as this value does, in any
	## copy of it: in a row of a `QtList` or `QtCache`, anywhere else in a state,
	## or in a message that waits. After the call in which the last copy goes,
	## the platform removes the object, before the next message is handled: a
	## message to it that waits is dropped.
	##
	## Only `create!` makes one. `address` gives where the object gets its
	## messages, which holds nothing: give that to whoever only talks to the
	## object. For QML it is the object's id.
	Owned := { token : Token }.{
		id : Owned -> U64
		id = |owned| owned.token.id()

		## Where the object gets its messages. It does not keep the object.
		address : Owned, Slots.Kind(state, to) -> Slots.Address(to)
		address = |owned, kind| { object: kind.object, path: Slots.path_to(owned.token.id()) }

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

	## The kind of the tokens of a kind's objects: the host makes the same
	## number of the kind's name (`roc::tokens::kindOfGroup`).
	kind_of : Str -> U64
	kind_of = |object| object.to_utf8().fold(7, |hash, byte| hash.times_wrap(31).plus_wrap(byte.to_u64())) % 9223372036854775808 + 9223372036854775808

	## Make an object, and get the value that keeps it (see `Owned`):
	##
	##     todo = slots.create!(qt_todo_item.new({ title, done: Bool.False }))
	##
	## The platform picks its id, from 1,000,000 on. If the handler fails, or
	## drops the value, the object is never there. The object whose handler
	## calls this says that it makes objects of the kind: `.creates(qt_todo_item)`
	## on its builder.
	create! : Slots(msg), Slots.New(state, to) => Slots.Owned
		where [state.QtValue.Encodable([])]
	create! = |_, new| {
		id = Host.token_stat!(20)
		token = Token.new!(Slots.kind_of(new.object), id)
		Host.post!(new.object, [QtValue.tag("Create", 2), QtValue.int(id.to_i64_wrap())].concat(QtValue.encode(new.state)))
		{ token }
	}

	## Remove an object now, whoever still holds it: the handles left are then
	## addresses of nothing.
	remove! : Slots(msg), Slots.Kind(state, to), U64 => {}
	remove! = |_, kind, id| Host.post!(kind.object, [QtValue.tag("Remove", 1), QtValue.int(id.to_i64_wrap())])

	## `Counter` encodes as `[Tag "Counter" 0]`; its name is the Qt name.
	tag_name : tag -> Str where [tag.QtValue.Encodable([])]
	tag_name = |tag|
		match QtValue.encode(tag).first() {
			Ok(first) => first.text
			Err(_) => ""
		}
}
