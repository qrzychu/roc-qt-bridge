import Host
import QtValue
import Token

## What a handler gets as `ctx.slots`, to send messages to objects, its own
## included, and to make objects. `msg` is this object's slot union. Messages
## are queued: each runs after the handlers that are running now.
##
## `can` says what the context may do. A handler, `with_effects` and
## `init!`'s `start!` get `[Send]`: they may send (`send!`, `trigger!`).
## `init_with!` gets `[]`: it may only make objects, so a `send!` there is a
## type error. `create!`, `me()` and `remove!` take any `can`.
##
## A message goes to an address, which says which messages it takes, so Roc
## checks every message against the slots of the object that gets it.
Slots(_msg, _signal, _can) := { object : Str, path : List(QtValue.Node) }.{

	## Where one object gets its messages (`QtObject.address`, `slots.me()`,
	## `owned.address()`, or `at` for one object of a kind). `path` comes before
	## the message: nothing for a single object, `At(id)` for one of a kind.
	##
	## An address is weak: it keeps nothing alive. Put it anywhere: in a state,
	## a message, a prop, a `Dict` key or a `Set` (equal and hashed by the object
	## and its id). A message to an object that is gone is dropped.
	Address(to, _signal) := { object : Str, path : List(QtValue.Node), never : List(to) }.{
		## The id of one of a kind; 0 for a single object.
		id : Slots.Address(to, signal) -> U64
		id = |address|
			match address.path.get(1) {
				Ok(n) => n.int.to_u64_wrap()
				Err(_) => 0
			}

		is_eq : Slots.Address(to, signal), Slots.Address(to, signal) -> Bool
		is_eq = |a, b| a.object == b.object and a.id() == b.id()

		to_hash : Slots.Address(to, signal), Hasher -> Hasher
		to_hash = |address, hasher| Hasher.write_u64(Hasher.write_str(hasher, address.object), address.id())

		## Listen to the object (in `QtObject.with_subscriptions`): when a
		## part of its props changes, `key_of` picks it from the props of each
		## `Changed`, and only when it is another one than the last time (`==`
		## of its encoding) does `messages_of` run with it. The first `Changed`,
		## at once when the subscription starts, always does. An address keeps
		## nothing alive, so the object may go: then `gone` (`Send(message)` or
		## `Skip`), and nothing more.
		##
		##     details.on(|shown| shown.state.todo, |todo| Send(Shown(todo == Display(me))), Skip)
		on : Slots.Address(to, [Changed(props), ..others]), (props -> key), (key -> [Send(by), Skip]), [Send(by), Skip] -> Slots.Subscription(by)
			where [props.QtValue.Parseable, key.QtValue.Encodable([]), by.QtValue.Encodable([])]
		on = |address, key_of, messages_of, gone| Slots.keyed(address.object, Slots.object_id(address.path), key_of, messages_of, Slots.sent_of(gone))

		## Listen to the object's own signals, the ones its handler returns, in
		## order, after its `Changed`.
		on_signal : Slots.Address(to, signal), (signal -> [Send(by), Skip]) -> Slots.Subscription(by)
			where [signal.QtValue.Parseable, by.QtValue.Encodable([])]
		on_signal = |address, messages_of| Slots.signalled(address.object, Slots.object_id(address.path), messages_of)



		## An `Object` node (`QtValue.kind_object`): the object's name, or its
		## kind's, and its id (-1 for an object of its own). In a prop, QML gets
		## the QObject; a message from QML with one of Roc's objects in it has
		## the same node.
		encoder_for : QtValue.Format -> (Slots.Address(to, signal), List(QtValue.Node) -> Try(List(QtValue.Node), err))
		encoder_for = |_|
			|address, nodes| {
				number =
					match address.path.get(1) {
						Ok(n) => n.int
						Err(_) => -1
					}
				Ok(nodes.append(QtValue.node(QtValue.kind_object, address.object, number)))
			}

		parser_for : QtValue.Format -> (QtValue.Cursor -> Try({ value : Slots.Address(to, signal), rest : QtValue.Cursor }, [InvalidQtValue]))
		parser_for = |_|
			|cursor| {
				n = QtValue.current(cursor)?
				if n.kind == QtValue.kind_object {
					path = if n.int < 0 { [] } else { Slots.path_to(n.int.to_u64_wrap()) }
					return Ok({ value: { object: n.text, path, never: [] }, rest: QtValue.advance(cursor) })
				}
				# Also as text: `Board`, `Item#5`.
				if n.kind != QtValue.kind_str {
					return Err(InvalidQtValue)
				}
				{ object, path } = Slots.from_text(n.text)
				Ok({ value: { object, path, never: [] }, rest: QtValue.advance(cursor) })
			}
	}

	## Objects of one kind, any number of them, told apart by a number the
	## platform picks (`QtObject.kind`).
	Kind(_state, _to, _signal) := { object : Str }.{

		## The address of one of them: `todo_items.at(id)`. A message to an
		## object that is gone by the time it runs is dropped.
		at : Slots.Kind(state, to, signal), U64 -> Slots.Address(to, signal)
		at = |kind, id| { object: kind.object, path: Slots.path_to(id), never: [] }
	}

	## One object to make: `qt_todo_item.new({ title, done: Bool.False })` gives
	## it. Only a description; `slots.create!` makes it.
	New(state, _to, _signal) := { object : Str, state : state }

	path_to : U64 -> List(QtValue.Node)
	path_to = |id| [QtValue.tag("At", 2), QtValue.int(id.to_i64_wrap())]

	## An address as text: `Board` for an object of its own, `Item#5` for one
	## of a kind.
	text_of : Str, List(QtValue.Node) -> Str
	text_of = |object, path|
		match path.get(1) {
			Ok(n) => "${object}#${n.int.to_str()}"
			Err(_) => object
		}

	from_text : Str -> { object : Str, path : List(QtValue.Node) }
	from_text = |text|
		match text.split_first("#") {
			Ok({ before, after }) =>
				match I64.from_str(after) {
					Ok(number) => { object: before, path: Slots.path_to(number.to_u64_wrap()) }
					Err(_) => { object: text, path: [] }
				}
			Err(_) => { object: text, path: [] }
		}

	## This object's own address, to hand to another object, e.g. to an object it
	## makes, which keeps it in its state to report to its owner.
	me : Slots(msg, signal, can) -> Slots.Address(msg, signal)
	me = |slots| { object: slots.object, path: slots.path, never: [] }

	for_address : Slots.Address(msg, signal) -> Slots(msg, signal, can)
	for_address = |address| { object: address.object, path: address.path }

	## Send a message to an object: `slots.send!(todo, SetDone(Bool.True))`. Roc
	## checks it against the slots of the object at `address`. Only a context
	## that may send has this (`[Send]`, see `Slots`); to send to an object this
	## one holds, use `owned.address()`.
	send! : Slots(msg, signal, [Send]), Slots.Address(to, to_signal), to => {}
		where [to.QtValue.Encodable([])]
	send! = |_, address, message| Host.post!(address.object, address.path.concat(QtValue.encode(message)))

	## Queue another call of one of this object's own slots: `slots.trigger!(Save)`.
	trigger! : Slots(msg, signal, [Send]), msg => {}
		where [msg.QtValue.Encodable([])]
	trigger! = |slots, message| Host.post!(slots.object, slots.path.concat(QtValue.encode(message)))

	## An object of a kind that lives for as long as this value does, in any
	## copy of it: in a row of a `QtList` or `QtCache`, or anywhere else in a
	## state. After the call in which the last copy goes, the platform removes
	## the object, before the next message is handled: a message to it that
	## waits is dropped.
	##
	## This is the strong handle. Only `create!` makes one, and only the object
	## that made it holds it: it can't be in a message, a signal or a prop.
	## Their types must encode without the error `StrongHandle`, and this
	## encoder says it may give that (it never does: a state's snapshot and the
	## first state given to `create!` take it). So ownership is a tree, and two
	## objects can't keep each other. Give others `address()`, the weak form.
	Owned(to, _signal) := { token : Token, object : Str, never : List(to) }.{
		id : Slots.Owned(to, signal) -> U64
		id = |owned| owned.token.id()

		## Where the object gets its messages. It does not keep the object.
		address : Slots.Owned(to, signal) -> Slots.Address(to, signal)
		address = |owned| { object: owned.object, path: Slots.path_to(owned.token.id()), never: [] }

		is_eq : Slots.Owned(to, signal), Slots.Owned(to, signal) -> Bool
		is_eq = |a, b| a.object == b.object and a.token == b.token

		to_hash : Slots.Owned(to, signal), Hasher -> Hasher
		to_hash = |owned, hasher| Hasher.write_u64(Hasher.write_str(hasher, owned.object), owned.token.id())

		## The same as `Address.on`, for the object this one holds: it can't go
		## while it is held, so there is no `gone`.
		on : Slots.Owned(to, [Changed(props), ..others]), (props -> key), (key -> [Send(by), Skip]) -> Slots.Subscription(by)
			where [props.QtValue.Parseable, key.QtValue.Encodable([]), by.QtValue.Encodable([])]
		on = |owned, key_of, messages_of| Slots.keyed(owned.object, owned.token.id().to_i64_wrap(), key_of, messages_of, [])

		## The same as `Address.on_signal`.
		on_signal : Slots.Owned(to, signal), (signal -> [Send(by), Skip]) -> Slots.Subscription(by)
			where [signal.QtValue.Parseable, by.QtValue.Encodable([])]
		on_signal = |owned, messages_of| Slots.signalled(owned.object, owned.token.id().to_i64_wrap(), messages_of)


		## `Owned` with two payloads: the kind's name, and the token (an `Int`
		## node with the id, the token's block as its text), so a snapshot holds
		## the object too.
		encoder_for : QtValue.Format -> (Slots.Owned(to, signal), List(QtValue.Node) -> Try(List(QtValue.Node), [StrongHandle]))
		encoder_for = |_| |owned, nodes| Ok(nodes.append(QtValue.tag("Owned", 2)).append(QtValue.str(owned.object)).append(Token.to_node(owned.token)))

		parser_for : QtValue.Format -> (QtValue.Cursor -> Try({ value : Slots.Owned(to, signal), rest : QtValue.Cursor }, [InvalidQtValue]))
		parser_for = |_|
			|cursor| {
				head = QtValue.current(cursor)?
				if head.kind != QtValue.kind_tag or head.text != "Owned" {
					return Err(InvalidQtValue)
				}
				at_object = QtValue.advance(cursor)
				object = QtValue.current(at_object)?
				at_token = QtValue.advance(at_object)
				n = QtValue.current(at_token)?
				if object.kind == QtValue.kind_str and n.kind == QtValue.kind_int {
					Ok({ value: { token: Token.from_node(n), object: object.text, never: [] }, rest: QtValue.advance(at_token) })
				} else {
					Err(InvalidQtValue)
				}
			}
	}

	## One subscription (`address.on`, `owned.on`, `on_signal`), for
	## `QtObject.with_subscriptions`. `by`: the slots of the object that
	## listens; the other object's types are erased, so one object can listen
	## to objects of several kinds. `hear` gets the value the other object
	## sent (`Changed` or a signal), and gives the key (for `on`) and the
	## message. `gone`: the message for when the object goes, or nothing.
	Subscription(_by) := { object : Str, id : I64, kind : [Keyed, Signals], gone : List(QtValue.Node), hear : List(QtValue.Node) -> { key : List(QtValue.Node), message : {} -> List(QtValue.Node) } }

	## An `Object` node's id: -1 for an object of its own.
	object_id : List(QtValue.Node) -> I64
	object_id = |path|
		match path.get(1) {
			Ok(n) => n.int
			Err(_) => -1
		}

	keyed : Str, I64, (props -> key), (key -> [Send(by), Skip]), List(QtValue.Node) -> Slots.Subscription(by)
		where [props.QtValue.Parseable, key.QtValue.Encodable([]), by.QtValue.Encodable([])]
	keyed = |object, id, key_of, messages_of, gone| {
		object,
		id,
		kind: Keyed,
		gone,
		hear: |nodes| {
			# `Changed` and its payload.
			parsed : Try(props, [InvalidQtValue])
			parsed = QtValue.parse(nodes.drop_first(1))
			match parsed {
				Ok(props) => {
					key = key_of(props)
					{ key: QtValue.encode(key), message: |{}| Slots.sent_of(messages_of(key)) }
				}
				Err(_) => { key: [], message: |{}| [] }
			}
		},
	}

	signalled : Str, I64, (signal -> [Send(by), Skip]) -> Slots.Subscription(by)
		where [signal.QtValue.Parseable, by.QtValue.Encodable([])]
	signalled = |object, id, messages_of| {
		object,
		id,
		kind: Signals,
		gone: [],
		hear: |nodes| {
			parsed : Try(signal, [InvalidQtValue])
			parsed = QtValue.parse(nodes)
			match parsed {
				Ok(heard) => { key: [], message: |{}| Slots.sent_of(messages_of(heard)) }
				Err(_) => { key: [], message: |{}| [] }
			}
		},
	}

	sent_of : [Send(by), Skip] -> List(QtValue.Node)
		where [by.QtValue.Encodable([])]
	sent_of = |what|
		match what {
			Send(message) => QtValue.encode(message)
			Skip => []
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
	##
	## The message is `Create`, the id (an `Int` node whose text is the address
	## of the object that made it, see `text_of`) and the state.
	create! : Slots(msg, my_signal, can), Slots.New(state, to, signal) => Slots.Owned(to, signal)
		where [state.QtValue.Encodable([StrongHandle])]
	create! =|slots, new| {
		id = Host.token_stat!(20)
		token = Token.new!(Slots.kind_of(new.object), id)
		made_by = QtValue.node(QtValue.kind_int, Slots.text_of(slots.object, slots.path), id.to_i64_wrap())
		Host.post!(new.object, [QtValue.tag("Create", 2), made_by].concat(QtValue.encode_state(QtValue.Format.Default, new.state)))
		{ token, object: new.object, never: [] }
	}

	## Remove an object now, whoever still holds it: the handles left are then
	## addresses of nothing.
	remove! : Slots(msg, my_signal, can), Slots.Kind(state, to, signal), U64 => {}
	remove! = |_, kind, id| Host.post!(kind.object, [QtValue.tag("Remove", 1), QtValue.int(id.to_i64_wrap())])

	## `Counter` encodes as `[Tag "Counter" 0]`; its name is the Qt name.
	tag_name : tag -> Str where [tag.QtValue.Encodable([])]
	tag_name = |tag|
		match QtValue.encode(tag).first() {
			Ok(first) => first.text
			Err(_) => ""
		}
}


# Addresses are equal, and hash, by the object and the id: a `Dict` key.
expect {
	a : Slots.Address([Poke], [NoSignals])
	a = { object: "Item", path: Slots.path_to(5), never: [] }
	b : Slots.Address([Poke], [NoSignals])
	b = { object: "Item", path: Slots.path_to(5), never: [] }
	c : Slots.Address([Poke], [NoSignals])
	c = { object: "Item", path: Slots.path_to(6), never: [] }
	board : Slots.Address([Poke], [NoSignals])
	board = { object: "Board", path: [], never: [] }
	held = Dict.empty().insert(a, "five").insert(c, "six").insert(board, "board")
	a == b and a != c and a != board and held.get(b) == Ok("five") and held.get(board) == Ok("board") and held.len() == 3 and Set.from_list([a, b, c]).len() == 2
}

# A strong handle: equal by its token, its address is weak, and it goes through
# a state's encoding (snapshots, `create!`) and back.
expect {
	owned : Slots.Owned([Poke], [NoSignals])
	owned = { token: Token.from_node(QtValue.node(QtValue.kind_int, "roc-qt:token:1:5", 5)), object: "Item", never: [] }
	same : Slots.Owned([Poke], [NoSignals])
	same = { token: Token.from_node(QtValue.node(QtValue.kind_int, "", 5)), object: "Item", never: [] }
	nodes = QtValue.encode_state(QtValue.Format.Snapshot, { title: "x", item: owned })
	parsed : Try({ title : Str, item : Slots.Owned([Poke], [NoSignals]) }, _)
	parsed = QtValue.parse(nodes)
	owned == same and owned.id() == 5 and owned.address() == { object: "Item", path: Slots.path_to(5), never: [] } and parsed == Ok({ title: "x", item: owned }) and parsed.map_ok(|state| state.item.token.is_held()) == Ok(Bool.True)
}
