import Entity
import Logger
import QtList
import QtValue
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

	# An error comes with the state the object keeps.
	run! : { state : state, logger : Logger, slots : Slots(msg), id : U64 }, List(QtValue.Node) => Try((state, List(signal)), (state, err)),
	on_error! : { state : state, logger : Logger, slots : Slots(msg), id : U64 }, err => Try({}, err),
}.{

	## Some of the props, for one state.
	Part(state) := {
		# One record, for the state the part was made for or advanced to. Asked for
		# at the start and for a hot reload. A part must not hold the state, or a
		# long list of it: what holds it makes the handler change a copy.
		nodes : state -> List(QtValue.Node),
		count : U64,

		# The part for another state, and what changed (see `QtValue.changed_fields`).
		# The number is the index of this part's first prop.
		next : state, U64 -> { part : Part(state), changes : List(QtValue.Node) },
	}.{
		public : (state -> props), state -> Part(state)
			where [props.QtValue.Encodable([])]
		public = |project, state| {
			nodes = QtValue.encode_with(QtValue.Format.Brief, project(state))
			Part.encoded(project, nodes, QtValue.layout(nodes))
		}

		## `nodes`: the props with each `QtList` in short, as its version. So a
		## long list is neither kept here nor gone over: when its version is
		## another one, the list is asked for its changes since the old one.
		encoded : (state -> props), List(QtValue.Node), QtValue.Layout -> Part(state)
			where [props.QtValue.Encodable([])]
		encoded = |project, nodes, layout| {
			nodes: |state| if QtValue.has_logs(nodes, layout) { QtValue.encode(project(state)) } else { nodes },
			count: layout.len(),
			next: |new, first| {
				new_nodes = QtValue.encode_with(QtValue.Format.Brief, project(new))
				new_layout = QtValue.layout(new_nodes)
				changes = QtValue.changes_between(first, nodes, layout, new_nodes, new_layout)
				wanted = QtValue.asked(first, nodes, layout, new_nodes, new_layout)
				{
					part: Part.encoded(project, new_nodes, new_layout),
					changes: if wanted.is_empty() { changes } else { QtValue.with_asked(changes, first, wanted, QtValue.encode_with(QtValue.Format.Since(wanted), project(new))) },
				}
			},
		}

		computed : (state -> key), (state, key -> props), state, key -> Part(state)
			where [key.is_eq : key, key -> Bool, props.QtValue.Encodable([])]
		computed = |key_of, compute, state, key| {
			nodes = QtValue.encode(compute(state, key))
			Part.kept(key_of, compute, key, nodes, QtValue.layout(nodes))
		}

		kept : (state -> key), (state, key -> props), key, List(QtValue.Node), QtValue.Layout -> Part(state)
			where [key.is_eq : key, key -> Bool, props.QtValue.Encodable([])]
		kept = |key_of, compute, key, nodes, layout| {
			nodes: |_| nodes,
			count: layout.len(),
			next: |new, first| {
				new_key = key_of(new)
				if new_key == key {
					{ part: Part.kept(key_of, compute, key, nodes, layout), changes: [] }
				} else {
					new_nodes = QtValue.encode(compute(new, new_key))
					new_layout = QtValue.layout(new_nodes)
					{ part: Part.kept(key_of, compute, new_key, new_nodes, new_layout), changes: QtValue.changes_between(first, nodes, layout, new_nodes, new_layout) }
				}
			},
		}

		## A list whose rows are compared as they are in the state, before anything
		## is encoded: only the rows that changed are.
		rows : (state -> List(row)), (List(row) -> props), state -> Part(state)
			where [row.is_eq : row, row -> Bool, props.QtValue.Encodable([])]
		rows = |list_of, wrap, state| Part.rows_of(list_of, wrap, list_of(state), QtValue.layout(QtValue.encode(wrap([]))).len())

		rows_of : (state -> List(row)), (List(row) -> props), List(row), U64 -> Part(state)
			where [row.is_eq : row, row -> Bool, props.QtValue.Encodable([])]
		rows_of = |list_of, wrap, list, count| {
			nodes: |_| QtValue.encode(wrap(list)),
			count,
			next: |state, first| {
				new = list_of(state)
				splices = QtValue.splices(list.len(), new.len(), |i, j, len| list.sublist({ start: i, len }) == new.sublist({ start: j, len }))
				{ part: Part.rows_of(list_of, wrap, new, count), changes: Part.row_changes(wrap, new, first, splices) }
			},
		}

		## The splices with their rows. If `wrap` makes anything but one list with a
		## row for each row it gets, all it makes of the whole list is sent.
		row_changes : (List(row) -> props), List(row), U64, List(QtValue.Splice) -> List(QtValue.Node)
			where [props.QtValue.Encodable([])]
		row_changes = |wrap, new, first, splices| {
			done = splices.fold_until(
				Ok([]),
				|so_far, splice| {
					nodes = QtValue.encode(wrap(new.sublist({ start: splice.from, len: splice.count })))
					match (so_far, QtValue.layout(nodes)) {
						(Ok(changes), [only]) if only.rows.len() == splice.count + 1 =>
							Continue(Ok(changes.concat(QtValue.splice_start(first, splice)).append_sublist(nodes, { start: only.start, len: only.len })))
						_ => Break(Err(NotRows))
					}
				},
			)
			match done {
				Ok(changes) => changes
				Err(NotRows) => {
					nodes = QtValue.encode(wrap(new))
					QtValue.all_fields(first, nodes, QtValue.layout(nodes))
				}
			}
		}

		## All parts as one record.
		merge : List(Part(state)), state -> List(QtValue.Node)
		merge = |parts, state| parts.fold([QtValue.record_start], |nodes, part| nodes.concat((part.nodes)(state).drop_first(1).drop_last(1))).append(QtValue.end)

		## The parts for a new state, and the changed props with their indexes.
		advance : List(Part(state)), state -> { parts : List(Part(state)), changes : List(QtValue.Node) }
		advance = |parts, state| {
			done = parts.fold(
				{ parts: [], changes: [], first: 0 },
				|so_far, part| {
					next = (part.next)(state, so_far.first)
					{
						parts: so_far.parts.append(next.part),
						changes: if so_far.changes.is_empty() { next.changes } else { so_far.changes.concat(next.changes) },
						first: so_far.first + part.count,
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
	address : tag -> Slots.Address(msg)
		where [tag.QtValue.Encodable([])]
	address = |tag| { object: Slots.tag_name(tag), path: [] }

	## The same for any number of objects of one kind, which can come and go:
	##
	##     todo_items = QtObject.group(TodoItem)
	##     qt_todo_item = QtObject.create_many(todo_items, "/todo-item")
	##     slots.create!(todo_items, 3, new_todo("Docs"))
	##     slots.send!(todo_items.at(3), Toggle)
	##
	## In QML, `TodoItem` is the type of one and `TodoItemModel` the list of all.
	group : tag -> Slots.Group(state, msg)
		where [tag.QtValue.Encodable([])]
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
		run!: |ctx, message| Err((ctx.state, BadMessage(QtValue.render(message)))),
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
		run!: builder.run!,
		on_error!: builder.on_error!,
	}

	## A list prop of which only the rows that changed are encoded and sent:
	##
	##     .with_rows(|model| model.contacts, |contacts| { items: contacts })
	##
	## The first function picks the list from the state. Its rows are compared with
	## `==` as they are, which takes a few ns for a row, so a change to one of 10,000
	## rows costs little. The second function names the prop and may make each row
	## what QML sees, row by row:
	##
	##     |todos| { items: todos.map(|todo| { title: todo.title, done: todo.done }) }
	##
	## It gets only the rows that changed, so it must not sort, filter or count
	## them, and has to return this one list. Use it after `with_public_props`.
	with_rows : QtObject(state, props, msg, signal, err), (state -> List(row)), (List(row) -> more) -> QtObject(state, (props, more), msg, signal, err)
		where [props.QtValue.Encodable([]), row.is_eq : row, row -> Bool, more.QtValue.Encodable([])]
	with_rows = |builder, list_of, wrap| {
		object: builder.object,
		uri: builder.uri,
		public: |state| ((builder.public)(state), wrap(list_of(state))),
		parts: builder.makers().append(|state| Part.rows(list_of, wrap, state)),
		signal_specs: builder.signal_specs,
		write_specs: builder.write_specs,
		examples: builder.examples,
		run!: builder.run!,
		on_error!: builder.on_error!,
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
				Ok(message) => {
					# After an error the state is the one from before the call. Keeping
					# it for that means the handler changes a copy of what it changes.
					before = ctx.state
					match handler(ctx, message) {
						Ok(done) => Ok(done)
						Err(e) => Err((before, e))
					}
				}
				Err(_) => Err((ctx.state, BadMessage(QtValue.render(nodes))))
			}
		}

		{ ..builder, run!: run! }
	}

	## `with_slots` for a state with long lists. Nothing but the handler holds the
	## state during a call, so `List.set`, `append` and the like change a list
	## where it is instead of a copy of it:
	##
	##     .with_owned_slots(|{ state, .. }, slot| Ok((update(state, slot), [])))
	##
	## The platform has no other state to go back to, so an error comes with the
	## state the object is to have: `Err((state, NotFound))`.
	##
	## Whatever else holds the list makes the change a copy again: `with_rows`
	## and `with_computed` with that list do, as they keep it to compare the next
	## one with.
	with_owned_slots :
		QtObject(state, props, msg, signal, [BadMessage(Str), ..err]), ({ state : state, logger : Logger, slots : Slots(msg), id : U64 }, msg => Try((state, List(signal)), (state, [BadMessage(Str), ..err]))) -> QtObject(state, props, msg, signal, [BadMessage(Str), ..err])
			where [msg.QtValue.Parseable]
	with_owned_slots = |builder, handler| {
		run! = |ctx, nodes| {
			parsed : Try(msg, [InvalidQtValue])
			parsed = QtValue.parse(nodes)
			match parsed {
				Ok(message) => handler(ctx, message)
				Err(_) => Err((ctx.state, BadMessage(QtValue.render(nodes))))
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
	init = |builder, QtSingleton(initial)| QtObject.registration(builder, initial)

	## The objects a group (`create_many`) starts with. Like a list that can be
	## empty, a group that starts empty needs `with_example` for QML to know the
	## type of its objects.
	init_many : QtObject(state, props, msg, signal, err), List({ id : U64, state : state }) -> Registration(err)
		where [props.QtValue.Encodable([]), signal.QtValue.Encodable([]), state.QtValue.Encodable([]), state.QtValue.Parseable]
	init_many = |builder, initial| QtObject.registration_many(builder, initial)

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
		properties: |{}| Part.merge(parts, state),
		signals: builder.signal_specs,
		writes: builder.write_specs,
		many: Bool.False,
		example: |{}| builder.example_properties(),
		snapshot: |{}| QtValue.encode_with(QtValue.Format.Snapshot, state),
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
			Ok(example) => Part.merge(builder.parts_of(example), example)
			Err(_) => []
		}

	## Run the handlers of one object for one message.
	call! : QtObject(state, props, msg, signal, err), Slots.Address(msg), U64, state, List(QtValue.Node) => { state : state, signals : List(QtValue.Node), unhandled : List(err) }
		where [signal.QtValue.Encodable([])]
	call! = |builder, target, id, state, message| {
		# The state goes to the handler and is not named here again: what the
		# handler returns is the state from then on, also after an error.
		logger = Logger.for_object(builder.object)
		slots = Slots.for_address(target)
		match (builder.run!)({ state, id, logger, slots }, message) {
			Ok((new_state, signals)) => {
				state: new_state,
				signals: signals.fold([], |nodes, signal| QtValue.encode_into(nodes, signal)),
				unhandled: [],
			}
			Err((kept, e)) =>
				match (builder.on_error!)({ state: kept, id, logger, slots }, e) {
					Ok({}) => { state: kept, signals: [], unhandled: [] }
					Err(rest) => { state: kept, signals: [], unhandled: [rest] }
				}
		}
	}

	## A group: one registration that holds the states of all its objects.
	##
	## - `properties` is `List (Int id, Record props)... End`
	## - messages are `At id message`, `Create id state` or `Remove id`
	## - `changes` are about one object: `Changed`, its id and its changed props
	##   as for a single object; `Created`, its id and its props; or `Removed`
	##   and its id
	## - the signals of a call come after the id of the object that sent them
	registration_many : QtObject(state, props, msg, signal, err), List({ id : U64, state : state }) -> Registration(err)
		where [props.QtValue.Encodable([]), signal.QtValue.Encodable([]), state.QtValue.Encodable([]), state.QtValue.Parseable]
	registration_many = |builder, members|
		QtObject.registered_many(builder, members.map(|{ id, state }| { id, live: Live({ state, parts: builder.parts_of(state) }) }))

	## One object of a group. `parts`: the props of its state. `Away` while its
	## handler runs: the group must not hold the state then, or the handler could
	## only change a copy of it.
	Member(state) : { id : U64, live : [Live({ state : state, parts : List(Part(state)) }), Away] }

	registered_many : QtObject(state, props, msg, signal, err), List(Member(state)) -> Registration(err)
		where [props.QtValue.Encodable([]), signal.QtValue.Encodable([]), state.QtValue.Encodable([]), state.QtValue.Parseable]
	registered_many = |builder, members| {
		object: builder.object,
		uri: builder.uri,
		properties: |{}| QtObject.by_id(members, |live| Part.merge(live.parts, live.state)),
		signals: builder.signal_specs,
		writes: builder.write_specs,
		many: Bool.True,
		example: |{}| builder.example_properties(),
		snapshot: |{}| QtObject.by_id(members, |live| QtValue.encode_with(QtValue.Format.Snapshot, live.state)),
		restore: |nodes| QtObject.parse_members(nodes, 1, []).map_ok(|restored| QtObject.registration_many(builder, restored)),
		invoke!: |message| {
			head = message.first() ?? QtValue.null
			id = (message.get(1) ?? QtValue.null).int.to_u64_wrap()
			about = |what| [QtValue.tag(what, 0), QtValue.int(id.to_i64_wrap())]
			body = message.drop_first(2)

			# Made where it is needed, not up here: it would hold `members`, and the
			# list could then not be changed where it is.
			same = |all| { registration: QtObject.registered_many(builder, all), changes: [], signals: [], unhandled: [] }
			match members.find_first_index(|member| member.id == id) {
				Ok(row) =>
					if head.text == "At" {
						match members.replace(row, { id, live: Away }) {
							Ok({ list, prev }) =>
								match prev.live {
									Live({ state, parts }) => {
										result = builder.call!({ object: builder.object, path: Slots.path_to(id) }, id, state, body)
										next = Part.advance(parts, result.state)
										{
											registration: QtObject.registered_many(builder, QtObject.put_member(list, row, { id, live: Live({ state: result.state, parts: next.parts }) })),
											changes: if next.changes.is_empty() { [] } else { about("Changed").concat(next.changes) },
											signals: [QtValue.int(id.to_i64_wrap())].concat(result.signals),
											unhandled: result.unhandled,
										}
									}
									Away => same(list)
								}
							Err(OutOfBounds) => same(members)
						}
					} else if head.text == "Remove" {
						{ registration: QtObject.registered_many(builder, members.drop_at(row)), changes: about("Removed"), signals: [], unhandled: [] }
					} else {
						same(members)
					}
				Err(_) =>
					if head.text == "Create" {
						parsed : Try(state, [InvalidQtValue])
						parsed = QtValue.parse(body)
						match parsed {
							Ok(state) => {
								parts = builder.parts_of(state)
								changes = about("Created").concat(Part.merge(parts, state))
								{ registration: QtObject.registered_many(builder, members.append({ id, live: Live({ state, parts }) })), changes, signals: [], unhandled: [] }
							}
							Err(_) => same(members)
						}
					} else {
						same(members)
					}
			}
		},
	}

	put_member : List(Member(state)), U64, Member(state) -> List(Member(state))
	put_member = |members, row, member|
		match members.set(row, member) {
			Ok(all) => all
			Err(OutOfBounds) => members.append(member)
		}

	by_id : List(Member(state)), ({ state : state, parts : List(Part(state)) } -> List(QtValue.Node)) -> List(QtValue.Node)
	by_id = |members, encode|
		members.fold(
			[QtValue.list_start],
			|nodes, member|
				match member.live {
					Live(live) => nodes.append(QtValue.int(member.id.to_i64_wrap())).concat(encode(live))
					Away => nodes
				},
		).append(QtValue.end)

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

expect QtValue.render(QtObject.Part.merge(test_parts(test_start), test_start)) == "{\"draft\":\"\",\"count\":2,\"total\":\"3 kg\"}"

# Same key: kept, although the result would be different now.
expect test_changes({ ..test_start, unit: "g" }).is_empty()

# Only the changed part, and its fields count on from the part before.
expect test_changes({ ..test_start, draft: "a" }) == [QtValue.node(QtValue.kind_field, "", 0)].concat(QtValue.encode("a"))

expect test_changes({ ..test_start, items: [1, 3] }) == [QtValue.node(QtValue.kind_field, "", 2)].concat(QtValue.encode("4 kg"))

# The new result is what the next change is compared with.
expect {
	later = QtObject.Part.advance(test_parts(test_start), { ..test_start, items: [4] })
	QtValue.render(QtObject.Part.merge(later.parts, test_start)) == "{\"draft\":\"\",\"count\":1,\"total\":\"4 kg\"}" and QtObject.Part.advance(later.parts, { ..test_start, items: [4] }).changes.is_empty()
}

# `with_rows`: only the rows that changed, as the rows QML sees.
test_todos_of : { todos : List({ id : U64, title : Str }) } -> List({ id : U64, title : Str })
test_todos_of = |model| model.todos

test_shown : List({ id : U64, title : Str }) -> { items : List({ title : Str }) }
test_shown = |todos| { items: todos.map(|todo| { title: todo.title }) }

test_rows_part = |todos| QtObject.Part.rows(test_todos_of, test_shown, { todos: todos })

test_todos = [{ id: 1.U64, title: "a" }, { id: 2, title: "b" }, { id: 3, title: "c" }]

expect QtValue.render((test_rows_part(test_todos).nodes)({ todos: [] })) == "{\"items\":[{\"title\":\"a\"},{\"title\":\"b\"},{\"title\":\"c\"}]}"

expect ((test_rows_part(test_todos).next)({ todos: test_todos }, 0)).changes.is_empty()

expect {
	next = (test_rows_part(test_todos).next)({ todos: [{ id: 1, title: "A" }, { id: 2, title: "b" }, { id: 3, title: "C" }] }, 5)
	next.changes
	== QtValue.splice_start(5, { at: 0, remove: 1, from: 0, count: 1 })
		.concat(QtValue.encode([{ title: "A" }]))
		.concat(QtValue.splice_start(5, { at: 2, remove: 1, from: 2, count: 1 }))
		.concat(QtValue.encode([{ title: "C" }]))
	and QtValue.render((next.part.nodes)({ todos: [] })) == "{\"items\":[{\"title\":\"A\"},{\"title\":\"b\"},{\"title\":\"C\"}]}"
}

# A function that doesn't keep to rows still shows the right thing: all of it goes.
expect {
	titles_of : { todos : List(Str) } -> List(Str)
	titles_of = |model| model.todos
	counted : List(Str) -> { count : U64, items : List(Str) }
	counted = |todos| { items: todos, count: todos.len() }
	part = QtObject.Part.rows(titles_of, counted, { todos: ["a", "b"] })
	(part.next)({ todos: ["a", "b", "c"] }, 0).changes
	== [QtValue.node(QtValue.kind_field, "", 0), QtValue.int(3), QtValue.node(QtValue.kind_field, "", 1)].concat(QtValue.encode(["a", "b", "c"]))
}

# A `QtList` in the props: the part keeps its version, not its rows, and the
# list itself says what changed.
test_listed : { names : QtList(Str), draft : Str } -> QtObject.Part({ names : QtList(Str), draft : Str })
test_listed = |state| QtObject.Part.public(|model| { draft: model.draft, items: model.names }, state)

test_model = { names: QtList.from_list(["a", "b", "c"]), draft: "" }

expect QtValue.render((test_listed(test_model).nodes)(test_model)) == "{\"draft\":\"\",\"items\":[\"a\",\"b\",\"c\"]}"

expect (test_listed(test_model).next)({ ..test_model, draft: "" }, 0).changes.is_empty()

# Typing next to a long list costs nothing for the list.
expect (test_listed(test_model).next)({ ..test_model, draft: "x" }, 0).changes == [QtValue.node(QtValue.kind_field, "", 0), QtValue.str("x")]

expect {
	next = (test_listed(test_model).next)({ draft: "x", names: test_model.names.move(2, 0).set(1, "A") }, 3)
	next.changes
	== [
		QtValue.node(QtValue.kind_field, "", 3),
		QtValue.str("x"),
		QtValue.node(QtValue.kind_field, "", 4),
		QtValue.node(QtValue.kind_move, "", 2),
		QtValue.int(0),
		QtValue.node(QtValue.kind_field, "", 4),
		QtValue.node(QtValue.kind_splice, "", 1),
		QtValue.int(1),
		QtValue.list_start,
		QtValue.str("A"),
		QtValue.end,
	]
}

# The new version is what the next call is compared with. A state that was
# thrown away (a handler that failed) was never sent, so nothing is taken back.
expect {
	changed = { ..test_model, names: test_model.names.remove(0) }
	later = (test_listed(test_model).next)(changed, 0)
	(later.part.next)(changed, 0).changes.is_empty() and (test_listed(test_model).next)(test_model, 0).changes.is_empty()
}

# Its snapshot for a hot reload has the threshold, and a plain list is taken too.
expect {
	parsed : Try({ names : QtList(Str), draft : Str }, [InvalidQtValue])
	parsed = QtValue.parse(QtValue.encode_with(QtValue.Format.Snapshot, { ..test_model, names: test_model.names.change_threshold_for_full_reset(2).remove(1) }))
	match parsed {
		Ok(model) => model.names.items() == ["a", "c"] and (test_listed(model).next)({ ..model, names: model.names.remove(0).remove(0).append("z") }, 0).changes.len() == 4
		Err(_) => Bool.False
	}
}

expect {
	parsed : Try({ names : QtList(Str), draft : Str }, [InvalidQtValue])
	parsed = QtValue.parse(QtValue.encode({ names: ["a", "b"], draft: "d" }))
	match parsed {
		Ok(model) => model.names.items() == ["a", "b"] and model.draft == "d"
		Err(_) => Bool.False
	}
}
