import Entity
import Logger
import QtTypes
import QtValue
import Reads
import Slots

## Builder for one QObject. Its types are inferred; annotate them to lock them
## in. Roc makes a bare `0` a `Dec`, which is a `double` in QML: write `0.I64` or
## annotate the state for an integer.
##
##
## - `state`  : the model; from the handler and the value given to `init`
## - `props`  : what QML sees; the whole `state` unless `with_public_props` is used.
##              `(props, more)` after `with_computed`
## - `msg`    : the object's slots, one tag per slot carrying its message
##              (`[Update([Inc, Dec]), Save]`); from the `match` in `with_slots`
## - `signal` : every signal the handler emits, and `NoSignals`, which is never
##              sent: it gives the type a tag when there are no signals
## - `err`    : every error the handler returns, plus `BadMessage`
QtObject(state, props, msg, signal, err) := {
	object : Str,
	uri : Str,
	public : state -> props,

	# What `with_computed` makes of `public` and itself. `[]` without one.
	parts : List(state -> Part(state)),
	signal_specs : List(Entity.SignalSpec),
	write_specs : List(Entity.WriteSpec),
	examples : List(state),

	## The slot, signal and prop types as JSON (`QtTypes`); `init` fills it in.
	types : Str,
	run! : { state : state, logger : Logger, slots : Slots(msg), id : U64 }, List(QtValue.Node) => Try((state, List(signal)), err),
	on_error! : { state : state, logger : Logger, slots : Slots(msg), id : U64 }, err => Try({}, err),
}.{

	## Some of the props, for one state. `next` makes them for another state, and
	## says whether any may be different: if not, nothing was calculated.
	Part(state) := {
		# One record.
		nodes : List(QtValue.Node),
		count : U64,
		next : state -> { part : Part(state), changed : Bool },
	}.{
		public : (state -> props), state -> Part(state)
			where [props.QtValue.Encodable([])]
		public = |project, state| {
			nodes = QtValue.encode(project(state))
			{
				nodes,
				count: QtValue.field_spans(nodes).len(),
				next: |new| { part: Part.public(project, new), changed: Bool.True },
			}
		}

		computed : (state -> key), (state, key -> props), state, key -> Part(state)
			where [key.is_eq : key, key -> Bool, props.QtValue.Encodable([])]
		computed = |key_of, compute, state, key| {
			nodes = QtValue.encode(compute(state, key))
			Part.kept(key_of, compute, key, nodes, QtValue.field_spans(nodes).len())
		}

		kept : (state -> key), (state, key -> props), key, List(QtValue.Node), U64 -> Part(state)
			where [key.is_eq : key, key -> Bool, props.QtValue.Encodable([])]
		kept = |key_of, compute, key, nodes, count| {
			nodes,
			count,
			next: |new| {
				new_key = key_of(new)
				if new_key == key {
					{ part: Part.kept(key_of, compute, key, nodes, count), changed: Bool.False }
				} else {
					{ part: Part.computed(key_of, compute, new, new_key), changed: Bool.True }
				}
			},
		}

		## Like `computed`, with the parts of the state that `reads` says as the key.
		tracked : Reads, (state -> props), state -> Part(state)
			where [state.Reads.Walkable, props.QtValue.Encodable([])]
		tracked = |reads, compute, state| {
			nodes = QtValue.encode(compute(state))
			Part.tracked_kept(reads, compute, Reads.keep(reads, state), nodes, QtValue.field_spans(nodes).len())
		}

		tracked_kept : Reads, (state -> props), Reads.Walk, List(QtValue.Node), U64 -> Part(state)
			where [state.Reads.Walkable, props.QtValue.Encodable([])]
		tracked_kept = |reads, compute, walked, nodes, count| {
			nodes,
			count,
			next: |new|
				if Reads.unchanged(reads, walked, new) {
					{ part: Part.tracked_kept(reads, compute, walked, nodes, count), changed: Bool.False }
				} else {
					{ part: Part.tracked(reads, compute, new), changed: Bool.True }
				},
		}

		## All parts as one record.
		merge : List(Part(state)) -> List(QtValue.Node)
		merge = |parts| parts.fold([QtValue.record_start], |nodes, part| nodes.concat(part.nodes.drop_first(1).drop_last(1))).append(QtValue.end)

		## The parts for a new state, and the changed props with their indexes.
		advance : List(Part(state)), state -> { parts : List(Part(state)), changes : List(QtValue.Node) }
		advance = |parts, state| {
			done = parts.fold(
				{ parts: [], changes: [], first: 0 },
				|so_far, part| {
					{ part: new, changed } = (part.next)(state)
					{
						parts: so_far.parts.append(new),
						changes: if changed { so_far.changes.concat(QtValue.changed_fields_from(so_far.first, part.nodes, new.nodes)) } else { so_far.changes },
						first: so_far.first + new.count,
					}
				},
			)
			{ parts: done.parts, changes: done.changes }
		}
	}

	## A registered object with its state captured in closures. `err` is shared
	## by every object in the app, so it accumulates all their unhandled errors
	## for `QApp.handle_errors`. `QApp.run` erases it into an `Entity`.
	Registration(err) := {
		object : Str,
		uri : Str,
		properties : {} -> List(QtValue.Node),
		signals : List(Entity.SignalSpec),
		writes : List(Entity.WriteSpec),

		## Whether this is a group of objects; see `registration_many`.
		many : Bool,

		## The slot, signal and prop types as JSON, from the types alone (`QtTypes`).
		types : Str,

		## The public props of the `with_example` state; `[]` without one.
		example : {} -> List(QtValue.Node),
		invoke! : List(QtValue.Node) => { registration : Registration(err), changes : List(QtValue.Node), signals : List(QtValue.Node), unhandled : List(err) },

		## The whole state (not just the public props), for hot reload.
		snapshot : {} -> List(QtValue.Node),

		## The same object with a state parsed from another build's snapshot.
		restore : List(QtValue.Node) -> Try(Registration(err), [InvalidQtValue]),
	}

	## Where the object named `tag` gets its messages. Create the object from it,
	## and Roc knows which messages it takes:
	##
	##     todos = QtObject.address(Todos)
	##     qt_todos = QtObject.create(todos, "/todos")
	##     slots.send!(todos, ClearDone)
	## The requirement on `msg` is needed since Roc nightly 2026-11-30: a top-level
	## constant is polymorphic there unless something is asked of its type, and
	## then messages to `todos` are not checked against its slots.
	address : tag -> Slots.Address(msg)
		where [tag.QtValue.Encodable([]), msg.QtValue.Encodable([])]
	address = |tag| { object: Slots.tag_name(tag), path: [] }

	## The same for any number of objects of one kind, which can come and go:
	##
	##     todo_items = QtObject.group(TodoItem)
	##     qt_todo_item = QtObject.create_many(todo_items, "/todo-item")
	##     slots.create!(todo_items, 3, new_todo("Docs"))
	##     slots.send!(todo_items.at(3), Toggle)
	##
	## In QML, `TodoItem` is the type of one and `TodoItemModel` the list of all.
	##
	## (Not `state.QtValue.Encodable` too, which would also check the states given
	## to `create!`: the fork's dev builds then mix up strings.)
	group : tag -> Slots.Group(state, msg)
		where [tag.QtValue.Encodable([]), msg.QtValue.Encodable([])]
	group = |tag| { object: Slots.tag_name(tag) }

	create : Slots.Address(msg), Str -> QtObject(state, state, msg, [NoSignals, ..signal], [BadMessage(Str), ..err])
	create = |target, uri| QtObject.named(target.object, uri)

	create_many : Slots.Group(state, msg), Str -> QtObject(state, state, msg, [NoSignals, ..signal], [BadMessage(Str), ..err])
	create_many = |target, uri| QtObject.named(target.object, uri)

	named : Str, Str -> QtObject(state, state, msg, signal, [BadMessage(Str), ..err])
	named = |object, uri| {
		object,
		uri,
		public: |state| state,
		parts: [],
		signal_specs: [],
		write_specs: [],
		examples: [],
		types: "",
		run!: |_, message| Err(BadMessage(QtValue.render(message))),
		on_error!: |_, e| Err(e),
	}

	## Choose what QML sees. Every top-level field of the result becomes a
	## Q_PROPERTY with a NOTIFY signal; anything not returned stays private.
	with_public_props : QtObject(state, _old, msg, signal, err), (state -> props) -> QtObject(state, props, msg, signal, err)
	with_public_props = |builder, project| {
		object: builder.object,
		uri: builder.uri,
		public: project,
		parts: [],
		signal_specs: builder.signal_specs,
		write_specs: builder.write_specs,
		examples: builder.examples,
		types: builder.types,
		run!: builder.run!,
		on_error!: builder.on_error!,
	}

	## More props, for what takes long to work out or is a long list. They are only
	## calculated, compared and sent again when their key changed:
	##
	##     .with_computed(
	##         |{ country, duration, .. }| (country, duration),
	##         |_model, (country, duration)| { price: base(country) * months(duration) },
	##     )
	##
	## The first function picks the key from the state: one value, a tuple or a
	## record. The second gets the state and the key. What it reads from the state
	## must be covered by the key, or the props go stale; nothing checks that, so
	## prefer the key. Use it after `with_public_props`, and more than once if
	## parts change separately.
	with_computed : QtObject(state, props, msg, signal, err), (state -> key), (state, key -> more) -> QtObject(state, (props, more), msg, signal, err)
		where [props.QtValue.Encodable([]), key.is_eq : key, key -> Bool, more.QtValue.Encodable([])]
	with_computed = |builder, key_of, compute| {
		object: builder.object,
		uri: builder.uri,
		public: |state| ((builder.public)(state), compute(state, key_of(state))),
		parts: builder.makers().append(|state| Part.computed(key_of, compute, state, key_of(state))),
		signal_specs: builder.signal_specs,
		write_specs: builder.write_specs,
		examples: builder.examples,
		types: builder.types,
		run!: builder.run!,
		on_error!: builder.on_error!,
	}

	## Like `with_computed`, but the compiler finds what it depends on (reify
	## fork). The calculation is the method `props` of a type, with its type
	## written down:
	##
	##     Price := [Calc].{
	##         props : Model -> { price : U64 }
	##         props = |{ country, duration, .. }| { price: base(country) * months(duration) }
	##     }
	##     ...
	##     .with_tracked(Price.Calc)
	##
	## It is done again when a field that it reads changed, here `country` or
	## `duration`. What the functions it calls read counts too, so they can take
	## the whole model. `Reads` says what counts as read.
	with_tracked : QtObject(state, props, msg, signal, err), calc -> QtObject(state, (props, more), msg, signal, err)
		where [props.QtValue.Encodable([]), state.Reads.Walkable, calc.props : state -> more, more.QtValue.Encodable([])]
	with_tracked = |builder, _| {
		Calc : calc
		reads = Reads.of(|state| Calc.props(state))
		compute = |state| Calc.props(state)
		{
			object: builder.object,
			uri: builder.uri,
			public: |state| ((builder.public)(state), compute(state)),
			parts: builder.makers().append(|state| Part.tracked(reads, compute, state)),
			signal_specs: builder.signal_specs,
			write_specs: builder.write_specs,
			examples: builder.examples,
			types: builder.types,
			run!: builder.run!,
			on_error!: builder.on_error!,
		}
	}

	## A state whose lists have at least one row, for objects whose lists can
	## start empty: `.with_example({ items: [Todo.new(0, "")], ..initial })`.
	## QML delegates get a type made from a row's fields (`todosItemsRow`), and
	## an empty list has no row to take them from. The example never reaches
	## QML as data.
	with_example : QtObject(state, props, msg, signal, err), state -> QtObject(state, props, msg, signal, err)
	with_example = |builder, state| { ..builder, examples: [state] }

	## Declare the object's QML signals with one example value per tag:
	## `.with_signals([CounterAtZero, Saved({ count: 0 })])`. Roc can't list a
	## union's tags, but it can encode values, so the examples give the host
	## each signal's name and payload count (`counterAtZero()`,
	## `saved(payload)`). They also fix the signal type: the handler can only
	## emit these tags. Without this, every signal is emitted through the
	## generic `rocSignal(name, payload)`.
	with_signals : QtObject(state, props, msg, signal, err), List(signal) -> QtObject(state, props, msg, signal, err)
		where [signal.QtValue.Encodable([])]
	with_signals = |builder, examples| {
		..builder,
		signal_specs: examples.keep_oks(
			|example|
				match QtValue.encode(example).first() {
					Ok(first) if first.kind == QtValue.kind_tag => Ok({ name: first.text, payloads: first.int.to_u64_wrap() })
					_ => Err(NotATag)
				},
		),
	}

	## Let QML assign public props through slots with names of their own. Usually
	## this isn't needed: a slot `SetDraft(Str)` makes the prop `draft : Str`
	## writable by itself. For two-way bindings (validate as you type, sliders,
	## checkboxes): `.with_writable([("draft", EditDraft(""))])`.
	## Each pair is a prop name and an example of the one-payload slot a write
	## becomes, so `Todos.draft = text` in QML runs `EditDraft(text)` through
	## the handler synchronously, before the assignment returns.
	##
	## The handler decides what the prop becomes: keep the value, change it
	## (trim, clamp) or reject it by leaving the state alone. When the prop
	## then differs from what QML wrote, the host emits `<prop>Changed()`
	## anyway, so bindings like `text: Todos.draft` show Roc's value.
	with_writable : QtObject(state, props, msg, signal, err), List((Str, msg)) -> QtObject(state, props, msg, signal, err)
		where [msg.QtValue.Encodable([])]
	with_writable = |builder, pairs| {
		..builder,
		write_specs: pairs.keep_oks(
			|(prop, example)|
				match QtValue.encode(example).first() {
					Ok(first) if first.kind == QtValue.kind_tag and first.int == 1 => Ok({ prop, slot: first.text })
					_ => Err(NotAOnePayloadTag)
				},
		),
	}

	## All slots in one handler, Elm-style: `|ctx, slot| match slot { ... }`.
	## The `match` defines the slot union, each tag's payload is that slot's
	## message, and it returns `Ok((new_state, signals))` or `Err(error)`.
	## A message QML sends that doesn't parse into `msg` is `BadMessage(text)`,
	## with the message rendered as JSON-like text.
	with_slots :
		QtObject(state, props, msg, signal, [BadMessage(Str), ..err]), ({ state : state, logger : Logger, slots : Slots(msg), id : U64 }, msg => Try((state, List(signal)), [BadMessage(Str), ..err])) -> QtObject(state, props, msg, signal, [BadMessage(Str), ..err])
			where [msg.QtValue.Parseable]
	with_slots = |builder, handler| {
		run! = |ctx, nodes| {
			parsed : Try(msg, [InvalidQtValue])
			parsed = QtValue.parse(nodes)
			match parsed {
				Ok(message) => handler(ctx, message)
				Err(_) => Err(BadMessage(QtValue.render(nodes)))
			}
		}

		{ ..builder, run!: run! }
	}

	## Runs when the handler returns `Err`. Return `Err(e)` for errors you don't
	## handle; the app's `QApp.handle_errors` gets them.
	handle_errors :
		QtObject(state, props, msg, signal, err), ({ state : state, logger : Logger, slots : Slots(msg), id : U64 }, err => Try({}, err)) -> QtObject(state, props, msg, signal, err)
	handle_errors = |builder, handler| { ..builder, on_error!: handler }

	## The state must derive `encoder_for` and `parser_for`: records and tag
	## unions do; a nominal type opts in with `encoder_for : _` and
	## `parser_for : _` in its body. Hot reload uses them to carry the state
	## into the new build.
	init : QtObject(state, props, msg, signal, err), [QtSingleton(state)] -> Registration(err)
		where [props.QtValue.Encodable([]), signal.QtValue.Encodable([]), state.QtValue.Encodable([]), state.QtValue.Parseable]
	init = |builder, QtSingleton(initial)| QtObject.registration(builder.with_types(), initial)

	## The objects a group (`create_many`) starts with. Like a list that can be
	## empty, a group that starts empty needs `with_example` for QML to know the
	## type of its objects.
	init_many : QtObject(state, props, msg, signal, err), List({ id : U64, state : state }) -> Registration(err)
		where [props.QtValue.Encodable([]), signal.QtValue.Encodable([]), state.QtValue.Encodable([]), state.QtValue.Parseable]
	init_many = |builder, initial| QtObject.registration_many(builder.with_types(), initial)

	## The compiler describes the types where the app calls `init`, which fixes
	## them: no value of any of them is needed.
	with_types : QtObject(state, props, msg, signal, err) -> QtObject(state, props, msg, signal, err)
	with_types = |builder| {
		slots_proxy : Code.Proxy(msg)
		slots_proxy = Code.proxy()
		signals_proxy : Code.Proxy(signal)
		signals_proxy = Code.proxy()
		props_proxy : Code.Proxy(props)
		props_proxy = Code.proxy()
		types = QtTypes.describe(
			builder.object,
			{ slots: Code.ty_of(slots_proxy), signals: Code.ty_of(signals_proxy), props: Code.ty_of(props_proxy) },
		)
		{ ..builder, types }
	}

	makers : QtObject(state, props, msg, signal, err) -> List(state -> Part(state))
		where [props.QtValue.Encodable([])]
	makers = |builder| if builder.parts.is_empty() { [|state| Part.public(builder.public, state)] } else { builder.parts }

	parts_of : QtObject(state, props, msg, signal, err), state -> List(Part(state))
		where [props.QtValue.Encodable([])]
	parts_of = |builder, state| builder.makers().map(|make| make(state))

	registration : QtObject(state, props, msg, signal, err), state -> Registration(err)
		where [props.QtValue.Encodable([]), signal.QtValue.Encodable([]), state.QtValue.Encodable([]), state.QtValue.Parseable]
	registration = |builder, state| QtObject.registered(builder, state, builder.parts_of(state))

	## `parts`: the props of `state`.
	registered : QtObject(state, props, msg, signal, err), state, List(Part(state)) -> Registration(err)
		where [props.QtValue.Encodable([]), signal.QtValue.Encodable([]), state.QtValue.Encodable([]), state.QtValue.Parseable]
	registered = |builder, state, parts| {
		object: builder.object,
		uri: builder.uri,
		properties: |{}| Part.merge(parts),
		signals: builder.signal_specs,
		writes: builder.write_specs,
		many: Bool.False,
		types: builder.types,
		example: |{}| builder.example_properties(),
		snapshot: |{}| QtValue.encode(state),
		restore: |nodes| {
			parsed : Try(state, [InvalidQtValue])
			parsed = QtValue.parse(nodes)
			parsed.map_ok(|restored| QtObject.registration(builder, restored))
		},
		invoke!: |message| {
			result = builder.call!({ object: builder.object, path: [] }, 0, state, message)
			next = Part.advance(parts, result.state)
			{
				registration: QtObject.registered(builder, result.state, next.parts),
				changes: next.changes,
				signals: result.signals,
				unhandled: result.unhandled,
			}
		},
	}

	example_properties : QtObject(state, props, msg, signal, err) -> List(QtValue.Node)
		where [props.QtValue.Encodable([])]
	example_properties = |builder|
		match builder.examples.first() {
			Ok(example) => Part.merge(builder.parts_of(example))
			Err(_) => []
		}

	## Run the handlers of one object for one message.
	call! : QtObject(state, props, msg, signal, err), Slots.Address(msg), U64, state, List(QtValue.Node) => { state : state, signals : List(QtValue.Node), unhandled : List(err) }
		where [signal.QtValue.Encodable([])]
	call! = |builder, target, id, state, message| {
		ctx = { state, id, logger: Logger.for_object(builder.object), slots: Slots.for_address(target) }
		match (builder.run!)(ctx, message) {
			Ok((new_state, signals)) => {
				state: new_state,
				signals: signals.fold([], |nodes, signal| QtValue.encode_into(nodes, signal)),
				unhandled: [],
			}
			Err(e) =>
				match (builder.on_error!)(ctx, e) {
					Ok({}) => { state, signals: [], unhandled: [] }
					Err(rest) => { state, signals: [], unhandled: [rest] }
				}
		}
	}

	## A group: one registration that holds the states of all its objects.
	##
	## - `properties` is `List (Int id, Record props)... End`
	## - messages are `At id message`, `Create id state` or `Remove id`
	## - the signals of a call come after the id of the object that sent them
	registration_many : QtObject(state, props, msg, signal, err), List({ id : U64, state : state }) -> Registration(err)
		where [props.QtValue.Encodable([]), signal.QtValue.Encodable([]), state.QtValue.Encodable([]), state.QtValue.Parseable]
	registration_many = |builder, members|
		QtObject.registered_many(builder, members.map(|{ id, state }| { id, state, parts: builder.parts_of(state) }))

	## `parts`: the props of each state.
	registered_many : QtObject(state, props, msg, signal, err), List({ id : U64, state : state, parts : List(Part(state)) }) -> Registration(err)
		where [props.QtValue.Encodable([]), signal.QtValue.Encodable([]), state.QtValue.Encodable([]), state.QtValue.Parseable]
	registered_many = |builder, members| {
		object: builder.object,
		uri: builder.uri,
		properties: |{}| QtObject.by_id(members, |member| Part.merge(member.parts)),
		signals: builder.signal_specs,
		writes: builder.write_specs,
		many: Bool.True,
		types: builder.types,
		example: |{}| builder.example_properties(),
		snapshot: |{}| QtObject.by_id(members, |member| QtValue.encode(member.state)),
		restore: |nodes| QtObject.parse_members(nodes, 1, []).map_ok(|restored| QtObject.registration_many(builder, restored)),
		invoke!: |message| {
			same = { registration: QtObject.registered_many(builder, members), changes: [], signals: [], unhandled: [] }
			# All of the group goes: the host compares it object by object.
			changed = |now| {
				new = QtObject.registered_many(builder, now)
				{ ..same, registration: new, changes: (new.properties)({}) }
			}
			head = message.first() ?? QtValue.null
			id = (message.get(1) ?? QtValue.null).int.to_u64_wrap()
			body = message.drop_first(2)
			match members.find_first(|member| member.id == id) {
				Ok(member) =>
					if head.text == "At" {
						result = builder.call!({ object: builder.object, path: Slots.path_to(id) }, id, member.state, body)
						next = Part.advance(member.parts, result.state)
						now = members.map(|m| if m.id == id { { id, state: result.state, parts: next.parts } } else { m })
						{
							..if next.changes.is_empty() { { ..same, registration: QtObject.registered_many(builder, now) } } else { changed(now) },
							signals: [QtValue.int(id.to_i64_wrap())].concat(result.signals),
							unhandled: result.unhandled,
						}
					} else if head.text == "Remove" {
						changed(members.drop_if(|m| m.id == id))
					} else {
						same
					}
				Err(_) =>
					if head.text == "Create" {
						parsed : Try(state, [InvalidQtValue])
						parsed = QtValue.parse(body)
						match parsed {
							Ok(state) => changed(members.append({ id, state, parts: builder.parts_of(state) }))
							Err(_) => same
						}
					} else {
						same
					}
			}
		},
	}

	by_id : List({ id : U64, ..rest }), ({ id : U64, ..rest } -> List(QtValue.Node)) -> List(QtValue.Node)
	by_id = |members, encode|
		members.fold([QtValue.list_start], |nodes, member| nodes.append(QtValue.int(member.id.to_i64_wrap())).concat(encode(member))).append(QtValue.end)

	## The states in a group's snapshot, from `pos` on.
	parse_members : List(QtValue.Node), U64, List({ id : U64, state : state }) -> Try(List({ id : U64, state : state }), [InvalidQtValue])
		where [state.QtValue.Parseable]
	parse_members = |nodes, pos, members| {
		n = nodes.get(pos) ?? QtValue.null
		if n.kind == QtValue.kind_end {
			Ok(members)
		} else if n.kind == QtValue.kind_int {
			after = QtValue.skip_value(nodes, pos + 1)
			parsed : Try(state, [InvalidQtValue])
			parsed = QtValue.parse(nodes.sublist({ start: pos + 1, len: after - pos - 1 }))
			QtObject.parse_members(nodes, after, members.append({ id: n.int.to_u64_wrap(), state: parsed? }))
		} else {
			Err(InvalidQtValue)
		}
	}
}

# `with_computed`: `next` of a part after one change. The total gets the state
# as well as the key, so a kept result is recognisable by the old `unit`.
test_parts = |state| {
	parts : List(QtObject.Part({ draft : Str, items : List(I64), unit : Str }))
	parts = [
		QtObject.Part.public(|model| { draft: model.draft }, state),
		QtObject.Part.computed(|model| model.items, |model, items| { total: "${items.sum().to_str()} ${model.unit}", count: items.len() }, state, state.items),
	]
	parts
}

test_start = { draft: "", items: [1.I64, 2], unit: "kg" }

test_changes = |state| QtObject.Part.advance(test_parts(test_start), state).changes

expect QtValue.render(QtObject.Part.merge(test_parts(test_start))) == "{\"draft\":\"\",\"count\":2,\"total\":\"3 kg\"}"

# Same key: kept, although the result would be different now.
expect test_changes({ ..test_start, unit: "g" }) == []

# Only the changed part, and its fields count on from the part before.
expect test_changes({ ..test_start, draft: "a" }) == [QtValue.node(QtValue.kind_field, "", 0)].concat(QtValue.encode("a"))

expect test_changes({ ..test_start, items: [1, 3] }) == [QtValue.node(QtValue.kind_field, "", 2)].concat(QtValue.encode("4 kg"))

# The new result is what the next change is compared with.
expect {
	later = QtObject.Part.advance(test_parts(test_start), { ..test_start, items: [4] })
	QtValue.render(QtObject.Part.merge(later.parts)) == "{\"draft\":\"\",\"count\":1,\"total\":\"4 kg\"}" and QtObject.Part.advance(later.parts, { ..test_start, items: [4] }).changes == []
}

# `with_tracked`: the same, but nothing says what the total depends on.
TestModel : { draft : Str, items : List(I64), unit : { name : Str, rate : I64 } }

test_sum : TestModel -> I64
test_sum = |model| model.items.sum() * model.unit.rate

TestTotal := [Calc].{
	props : TestModel -> { total : Str, count : U64 }
	props = |model| { total: "${test_sum(model).to_str()} ${model.unit.name}", count: model.items.len() }
}

test_tracked : TestModel -> List(QtObject.Part(TestModel))
test_tracked = |model| QtObject.named("T", "/t").with_public_props(|{ draft, .. }| { draft: draft }).with_tracked(TestTotal.Calc).parts_of(model)

test_model : TestModel
test_model = { draft: "", items: [1, 2], unit: { name: "kg", rate: 1 } }

## The numbers of the changed props (0: draft, 1: count, 2: total), and
## whether the total was calculated again.
test_after : TestModel -> { changed : List(I64), calculated : Bool, right : Bool }
test_after = |model| {
	{ parts, changes } = QtObject.Part.advance(test_tracked(test_model), model)
	total = test_tracked(test_model).last().map_ok(|part| (part.next)(model).changed) ?? Bool.False
	{
		changed: changes.keep_if(|node| node.kind == QtValue.kind_field).map(|node| node.int),
		calculated: total,
		# Never stale: what is kept is what a new calculation gives.
		right: QtObject.Part.merge(parts) == QtObject.Part.merge(test_tracked(model)),
	}
}

expect test_after(test_model) == { changed: [], calculated: Bool.False, right: Bool.True }
expect test_after({ ..test_model, draft: "a" }) == { changed: [0], calculated: Bool.False, right: Bool.True }
expect test_after({ ..test_model, items: [1, 3] }) == { changed: [2], calculated: Bool.True, right: Bool.True }
expect test_after({ ..test_model, items: [3] }) == { changed: [1], calculated: Bool.True, right: Bool.True }
expect test_after({ ..test_model, unit: { name: "g", rate: 1 } }) == { changed: [2], calculated: Bool.True, right: Bool.True }
expect test_after({ ..test_model, unit: { name: "kg", rate: 2 } }) == { changed: [2], calculated: Bool.True, right: Bool.True }
