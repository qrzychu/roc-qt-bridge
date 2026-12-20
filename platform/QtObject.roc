import Entity
import Host
import Logger
import QtCache
import QtList
import QtValue
import QtView
import Slots

## Builder for one QObject. Its types are inferred; annotate them to lock them
## in. Roc makes a bare `0` a `Dec`, which is a `double` in QML: write `0.I64` or
## annotate the state for an integer.
##
##
## - `state`  : the model; from the handler and the value given to `init`
## - `props`  : what QML sees; `Whole(state)`, the whole state, unless
##              `with_public_props` or a `with_*` that adds props is used;
##              `(AllFields(state), more)` after `with_more_props`.
##              `(props, more)` after `with_computed`, `(props, Writable(fields))`
##              after `with_setters_for`
## - `msg`    : the object's slots, one tag per slot carrying its message
##              (`[Update([Inc, Dec]), Save]`); from the `match` in `with_update`
##              or `with_slots`
## - `signal` : every signal the handler emits; `NoSignals`, which is never
##              sent: it gives the type a tag when there are no signals; and
##              `Changed(props)`, which the platform sends to subscribers
##              (`with_subscriptions`) after the props changed. The address
##              (`QtObject.address`, `kind`) has the same type, so a
##              subscriber can match on them. `init`, `new` and `creates`
##              tie `Changed` to the final props
## - `err`    : every error the handler returns. A message QML sends that isn't
##              one of `msg` is not one of them: the platform logs it (see
##              `on_bad_message`)
## - `left`   : the errors `handle_errors` or `recover` leaves for the app's handler; `err`
##              without one
QtObject(state, props, msg, signal, err, left) := {
	object : Str,
	uri : Str,
	public : state -> props,

	# The props, a part for each builder that adds some. `[]` for the whole
	# state (`Whole`), which `makers` makes the only part.
	parts : List(state -> Part(state)),

	# The builder each part comes from (`with_computed`), for the host's
	# messages; and mistakes in the order of the builders, which stop the app.
	labels : List(Str),
	problems : List(Str),

	# The kinds of objects the handler makes (`creates`), each as a registration
	# without objects.
	kinds : List(Registration(left)),

	# What `with_setters_for` made, in order: see `Setter`.
	setters : List(Setter(state)),

	# An error, and a message that isn't one of `msg`, come with the state the
	# object keeps. `run!` calls the effects after a slot changed the state.
	# `on_error!` gives the state from then on, or the error it leaves for the
	# app's handler.
	run! : Context(state, msg, signal), List(QtValue.Node), Bool, (Effects(state, msg, signal), msg => {}) => Ran(state, signal, err),
	effects! : Effects(state, msg, signal), msg => {},
	has_effects : Bool,

	# The signals the handler returned, encoded: `with_slots` knows how.
	encode_signals : List(signal) -> List(QtValue.Node),

	# What `with_subscriptions` made: for the object's address and a state, what
	# it listens to. Empty for an object that listens to nothing.
	listening : List({ me : Slots.Address(msg, signal), state : state } -> Listening(state)),
	on_error! : Context(state, msg, signal), err => Try(state, left),
	on_bad_message! : Context(state, msg, signal), Str => {},
}.{

	## What the handlers get.
	Context(state, msg, signal) : { state : state, logger : Logger, slots : Slots(msg, signal), id : U64 }

	## What `with_effects` gets: the state before and after the slot.
	Effects(state, msg, signal) : { before : state, after : state, logger : Logger, slots : Slots(msg, signal), id : U64 }

	## A write from QML into the state: the prop's name and the value QML wrote.
	## The state comes back unchanged for a prop of another setter, or a value
	## of the wrong type.
	Setter(state) : state, Str, List(QtValue.Node) -> [Wrote(state), NotMine(state), WrongType(state)]

	## The props of an object made with `create`: the whole state, until
	## `with_public_props` or a `with_*` that adds props names them. The host
	## knows them by this name in the type.
	Whole(state) := { state : state }.{
		encoder_for : QtValue.Format -> (Whole(state), List(QtValue.Node) -> Try(List(QtValue.Node), err))
			where [state.encoder_for : QtValue.Format -> (state, List(QtValue.Node) -> Try(List(QtValue.Node), err))]
		encoder_for = |format| {
			State : state
			encode_state = State.encoder_for(format)
			|self, nodes| encode_state(self.state, nodes)
		}

		## For a subscriber that gets the props in `Changed`.
		parser_for : QtValue.Format -> (QtValue.Cursor -> Try({ value : Whole(state), rest : QtValue.Cursor }, [InvalidQtValue]))
			where [state.parser_for : QtValue.Format -> (QtValue.Cursor -> Try({ value : state, rest : QtValue.Cursor }, [InvalidQtValue]))]
		parser_for = |format| {
			StateType : state
			parse = StateType.parser_for(format)
			|cursor| parse(cursor).map_ok(|{ value, rest }| { value: { state: value }, rest })
		}
	}

	## The props of `with_more_props`: every field of the state. Unlike
	## `Whole`, they stay when more props are added. The host knows them by
	## this name in the type.
	AllFields(state) := { state : state }.{
		encoder_for : QtValue.Format -> (AllFields(state), List(QtValue.Node) -> Try(List(QtValue.Node), err))
			where [state.encoder_for : QtValue.Format -> (state, List(QtValue.Node) -> Try(List(QtValue.Node), err))]
		encoder_for = |format| {
			State : state
			encode_state = State.encoder_for(format)
			|self, nodes| encode_state(self.state, nodes)
		}

		## For a subscriber that gets the props in `Changed`.
		parser_for : QtValue.Format -> (QtValue.Cursor -> Try({ value : AllFields(state), rest : QtValue.Cursor }, [InvalidQtValue]))
			where [state.parser_for : QtValue.Format -> (QtValue.Cursor -> Try({ value : state, rest : QtValue.Cursor }, [InvalidQtValue]))]
		parser_for = |format| {
			StateType : state
			parse = StateType.parser_for(format)
			|cursor| parse(cursor).map_ok(|{ value, rest }| { value: { state: value }, rest })
		}
	}

	## The props `with_setters_for` adds, each top-level field of `fields` one
	## that QML may assign. The host knows them by this name in the type.
	Writable(fields) := { fields : fields }.{
		encoder_for : QtValue.Format -> (Writable(fields), List(QtValue.Node) -> Try(List(QtValue.Node), err))
			where [fields.encoder_for : QtValue.Format -> (fields, List(QtValue.Node) -> Try(List(QtValue.Node), err))]
		encoder_for = |format| {
			Fields : fields
			encode_fields = Fields.encoder_for(format)
			|self, nodes| encode_fields(self.fields, nodes)
		}

		## For a subscriber that gets the props in `Changed`.
		parser_for : QtValue.Format -> (QtValue.Cursor -> Try({ value : Writable(fields), rest : QtValue.Cursor }, [InvalidQtValue]))
			where [fields.parser_for : QtValue.Format -> (QtValue.Cursor -> Try({ value : fields, rest : QtValue.Cursor }, [InvalidQtValue]))]
		parser_for = |format| {
			FieldsType : fields
			parse = FieldsType.parser_for(format)
			|cursor| parse(cursor).map_ok(|{ value, rest }| { value: { fields: value }, rest })
		}
	}

	## What came of one message.
	Ran(state, signal, err) : [Done(state, List(signal)), Failed(state, err), Bad(state, Str)]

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
			next: |later, first| {
				new_nodes = QtValue.encode_with(QtValue.Format.Brief, project(later))
				new_layout = QtValue.layout(new_nodes)
				changes = QtValue.changes_between(first, nodes, layout, new_nodes, new_layout)
				wanted = QtValue.asked(first, nodes, layout, new_nodes, new_layout)
				{
					part: Part.encoded(project, new_nodes, new_layout),
					changes: if wanted.is_empty() { changes } else { QtValue.with_asked(changes, first, wanted, QtValue.encode_with(QtValue.Format.Since(wanted), project(later))) },
				}
			},
		}

		computed : (state -> key), (key -> props), key -> Part(state)
			where [key.is_eq : key, key -> Bool, props.QtValue.Encodable([])]
		computed = |key_of, compute, key| {
			nodes = QtValue.encode_with(QtValue.Format.Computed, compute(key))
			Part.kept(key_of, compute, key, nodes, QtValue.layout(nodes))
		}

		kept : (state -> key), (key -> props), key, List(QtValue.Node), QtValue.Layout -> Part(state)
			where [key.is_eq : key, key -> Bool, props.QtValue.Encodable([])]
		kept = |key_of, compute, key, nodes, layout| {
			nodes: |_| nodes,
			count: layout.len(),
			next: |later, first| {
				new_key = key_of(later)
				if new_key == key {
					{ part: Part.kept(key_of, compute, key, nodes, layout), changes: [] }
				} else {
					new_nodes = QtValue.encode_with(QtValue.Format.Computed, compute(new_key))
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
				later = list_of(state)
				splices = QtValue.splices(list.len(), later.len(), |i, j, len| list.sublist({ start: i, len }) == later.sublist({ start: j, len }))
				{ part: Part.rows_of(list_of, wrap, later, count), changes: Part.row_changes(wrap, later, first, splices) }
			},
		}

		## The splices with their rows. If `wrap` makes anything but one list with a
		## row for each row it gets, all it makes of the whole list is sent.
		row_changes : (List(row) -> props), List(row), U64, List(QtValue.Splice) -> List(QtValue.Node)
			where [props.QtValue.Encodable([])]
		row_changes = |wrap, later, first, splices| {
			done = splices.fold_until(
				Ok([]),
				|so_far, splice| {
					nodes = QtValue.encode(wrap(later.sublist({ start: splice.from, len: splice.count })))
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
					nodes = QtValue.encode(wrap(later))
					QtValue.all_fields(first, nodes, QtValue.layout(nodes))
				}
			}
		}

		## A view of a `QtCache`: see `QtObject.with_view`. The part keeps what
		## the view remembers (the order of its rows, as their slots in the cache,
		## and the version of the cache that is for), not the cache. Only `next`
		## has it, so that a call can change it where it is; at the start and
		## for a hot reload the view is worked out from all rows.
		viewed : (state -> QtCache.View(key, row, out, on)), (List(out), QtCache.Info -> more), state -> Part(state)
			where [on.is_eq : on, on -> Bool, out.QtValue.Encodable([]), more.QtValue.Encodable([])]
		viewed = |make, wrap, state| {
			seen = QtCache.View.begin(make(state))
			about = QtValue.encode(wrap([], QtCache.View.info(seen)))
			Part.viewing(make, wrap, seen, about, QtValue.layout(about))
		}

		## `about`: the props with no rows, to see which of the others changed.
		viewing : (state -> QtCache.View(key, row, out, on)), (List(out), QtCache.Info -> more), QtCache.Seen(on), List(QtValue.Node), QtValue.Layout -> Part(state)
			where [on.is_eq : on, on -> Bool, out.QtValue.Encodable([]), more.QtValue.Encodable([])]
		viewing = |make, wrap, seen, about, layout| {
			nodes: |state| {
				view = make(state)
				fresh = QtCache.View.begin(view)
				QtValue.encode(wrap(QtCache.View.shown_rows(view, fresh), QtCache.View.info(fresh)))
			},
			count: layout.len(),
			next: |later, first| {
				view = make(later)
				done = QtCache.View.follow(view, seen)
				now = QtValue.encode(wrap([], QtCache.View.info(done.seen)))
				new_layout = QtValue.layout(now)
				others = QtValue.changes_between(first, about, layout, now, new_layout)
				field = QtValue.node(QtValue.kind_field, "", (first + Part.list_field(now, new_layout)).to_i64_wrap())
				changes =
					match done.step {
						Ops(ops) => Part.op_nodes(ops, field, others)
						Whole => QtCache.View.shown_rows(view, done.seen).fold(others.append(field).append(QtValue.list_start), |nodes, row| QtValue.encode_into(nodes, row)).append(QtValue.end)
					}
				{ part: Part.viewing(make, wrap, done.seen, now, new_layout), changes }
			},
		}

		## Which of the fields is the list of rows: the first list.
		list_field : List(QtValue.Node), QtValue.Layout -> U64
		list_field = |nodes, layout| layout.find_first_index(|value| QtValue.kind_at(nodes, value.start) == QtValue.kind_list) ?? 0

		## The changes to the rows of a view's page as the host takes them, like
		## those of a `QtList` (`QtList.changes_since`).
		op_nodes : List(QtCache.Op(out)), QtValue.Node, List(QtValue.Node) -> List(QtValue.Node)
			where [out.QtValue.Encodable([])]
		op_nodes = |ops, field, nodes| {
			var $out = nodes
			for op in ops {
				$out =
					match op {
						Set(at, row) => QtValue.encode_into($out.append(field).append(QtValue.node(QtValue.kind_splice, "", at.to_i64_wrap())).append(QtValue.int(1)).append(QtValue.list_start), row).append(QtValue.end)
						Insert(at, row) => QtValue.encode_into($out.append(field).append(QtValue.node(QtValue.kind_splice, "", at.to_i64_wrap())).append(QtValue.int(0)).append(QtValue.list_start), row).append(QtValue.end)
						Remove(at) => $out.append(field).append(QtValue.node(QtValue.kind_splice, "", at.to_i64_wrap())).append(QtValue.int(1)).append(QtValue.list_start).append(QtValue.end)
						Move(from, to) => $out.append(field).append(QtValue.node(QtValue.kind_move, "", from.to_i64_wrap())).append(QtValue.int(to.to_i64_wrap()))
					}
			}
			$out
		}

		## Stands in the list of parts for the one that is asked for the next
		## state: see `advance`.
		away : {} -> Part(state)
		away = |{}| { nodes: |_| [], count: 0, next: |_, _| { part: Part.away({}), changes: [] } }

		## All parts as one record.
		merge : List(Part(state)), state -> List(QtValue.Node)
		merge = |parts, state| parts.fold([QtValue.record_start], |nodes, part| nodes.concat((part.nodes)(state).drop_first(1).drop_last(1))).append(QtValue.end)

		## The parts for a new state, and the changed props with their indexes.
		advance : List(Part(state)), state -> { parts : List(Part(state)), changes : List(QtValue.Node) }
		advance = |parts, state| {
			# A part is taken out of the list, and of it only `next` is kept, so
			# that nothing but the call holds what the part remembers: a view can
			# then change the order of its rows where it is.
			var $parts = parts
			var $changes = []
			var $first = 0
			var $at = 0
			while $at < $parts.len() {
				match $parts.replace($at, Part.away({})) {
					Ok({ list, prev }) => {
						{ next, count, .. } = prev
						done = next(state, $first)
						$parts = Part.put_back(list, $at, done.part)
						$changes = if $changes.is_empty() { done.changes } else { $changes.concat(done.changes) }
						$first = $first + count
					}
					Err(OutOfBounds) => {}
				}
				$at = $at + 1
			}
			{ parts: $parts, changes: $changes }
		}

		put_back : List(Part(state)), U64, Part(state) -> List(Part(state))
		put_back = |parts, at, part|
			match parts.set(at, part) {
				Ok(all) => all
				Err(OutOfBounds) => []
			}
	}

	## A registered object with its state captured in closures. `err` is shared
	## by every object in the app, so it accumulates all their unhandled errors
	## for `QApp.handle_errors`. `QApp.run` erases it into an `Entity`.
	Registration(err) := {
		object : Str,
		uri : Str,
		properties : {} -> List(QtValue.Node),
		writes : List(Entity.WriteSpec),

		## What `QtObject.labels` and `QtObject.problems` were.
		parts : List(Str),
		problems : List(Str),

		## Whether this is a kind of objects; see `registration_many`.
		many : Bool,

		## Whether the object that makes these hears of them (`creates_with`).
		watched : Bool,

		## The kinds of objects this one makes (`creates`), without objects.
		## `QApp.run` registers them, and the kinds they make, once each.
		kinds : List(Registration(err)),

		## One message. `told`: the object it is for has subscribers, so it
		## gives its `Changed` (in `changed`) when its props changed. `listens`:
		## nothing, or what that object listens to now: its id (-1 for an object
		## of its own) and a list of `Object` nodes.
		invoke! : List(QtValue.Node), Bool => { registration : Registration(err), changes : List(QtValue.Node), signals : List(QtValue.Node), changed : List(QtValue.Node), listens : List(QtValue.Node), unhandled : List(err) },

		## What each object listens to now, as in `invoke!`, in a list; for the
		## start and a hot reload.
		listens : {} -> List(QtValue.Node),

		## The whole state (not just the public props), for hot reload.
		snapshot : {} -> List(QtValue.Node),

		## The same object with a state parsed from another build's snapshot.
		restore : List(QtValue.Node) -> Try(Registration(err), [InvalidQtValue]),

		## Runs once when the app starts, not after a hot reload: the function
		## given to `init!`. The others give themselves back.
		start! : {} => Registration(err),
	}

	## The rows of a `QtList` as something else for QML, made row by row when
	## they are sent:
	##
	##     .with_public_props(|model| { todos: QtObject.shown(model.todos, |row| row.item.address()) })
	##
	## Only the rows that changed are made and sent, and a move is a move, as for
	## the list itself. So a row may hold what can't be a prop (a strong handle)
	## while QML gets what can: its address, which QML gets as the object. Only
	## as a prop of its own, like a `QtList`.
	shown : QtList(a), (a -> b) -> Shown(a, b)
	shown = |list, show| { list, show }

	Shown(a, b) := { list : QtList(a), show : a -> b }.{
		encoder_for : QtValue.Format -> (Shown(a, b), List(QtValue.Node) -> Try(List(QtValue.Node), err))
			where [b.encoder_for : QtValue.Format -> (b, List(QtValue.Node) -> Try(List(QtValue.Node), err))]
		encoder_for = |format| {
			Item : b
			encode_item = Item.encoder_for(QtValue.Format.Default)
			mode = QtValue.Format.mode(format)
			|value, nodes| {
				show = value.show
				QtList.encode_as(value.list, mode, |row, so_far| encode_item(show(row), so_far), nodes)
			}
		}
	}

	## Where the object named `tag` gets its messages. Create the object from it,
	## and Roc knows which messages it takes:
	##
	##     todos = QtObject.address(Todos)
	##     qt_todos = QtObject.create(todos, "/todos")
	##     todos.send!(ClearDone)
	address : tag -> Slots.Address(msg, signal)
		where [tag.QtValue.Encodable([])]
	address = |tag| { object: Slots.tag_name(tag), path: [], never: [] }

	## The same for a kind of objects, any number of them, which come and go:
	##
	##     todo_items = QtObject.kind(TodoItem)
	##     qt_todo_item = QtObject.create_many(todo_items, "/todo-item")
	##
	##     # in the handler of an object built with `.creates(qt_todo_item)`:
	##     todo = slots.create!(qt_todo_item.new(new_todo("Docs")))
	##     todo.address().send!(Toggle)
	##
	## In QML, `TodoItem` is the type of one and `TodoItemModel` the list of all.
	kind : tag -> Slots.Kind(state, msg, signal)
		where [tag.QtValue.Encodable([])]
	kind = |tag| { object: Slots.tag_name(tag) }

	create : Slots.Address(msg, [Changed(final), NoSignals, ..signal]), Str -> QtObject(state, Whole(state), msg, [Changed(final), NoSignals, ..signal], err, err)
	create = |target, uri| QtObject.named(target.object, uri)

	create_many : Slots.Kind(state, msg, [Changed(final), NoSignals, ..signal]), Str -> QtObject(state, Whole(state), msg, [Changed(final), NoSignals, ..signal], err, err)
	create_many = |target, uri| QtObject.named(target.object, uri)

	named : Str, Str -> QtObject(state, Whole(state), msg, signal, err, err)
	named = |object, uri| {
		object,
		uri,
		public: |state| { state: state },
		parts: [],
		kinds: [],
		labels: [],
		problems: [],
		setters: [],
		run!: |ctx, message, _, _| Bad(ctx.state, QtValue.render(message)),
		effects!: |_, _| {},
		has_effects: Bool.False,
		encode_signals: |_| [],
		listening: [],
		on_error!: |_, e| Err(e),
		on_bad_message!: |{ logger, .. }, text| logger.log_error!("bad message ${text}"),
	}

	## One object of this kind to make, with its first state: give it to
	## `slots.create!`, which makes it.
	new : QtObject(state, props, msg, [Changed(props), ..signal], err, left), state -> Slots.New(state, msg, [Changed(props), ..signal])
	new = |builder, state| { object: builder.object, state }

	## Say that the handler makes objects of a kind (`slots.create!`). The
	## platform knows the kinds from this, before any of their objects exist,
	## and after a hot reload: Roc can't find them in the handler.
	##
	##     qt_todos = QtObject.create(todos, "/todos")
	##         .creates(qt_todo_item)
	##         .with_slots(...)
	##
	## What their objects' own `handle_errors` or `recover` leaves goes to
	## `QApp.handle_errors` too. Use it after this object's `handle_errors` or
	## `recover` (they set which errors are left, and the kinds share that
	## type): before one, the app stops at start and says so.
	creates : QtObject(state, props, msg, signal, err, left), QtObject(made, made_props, made_msg, [Changed(made_props), ..made_signal], made_err, left) -> QtObject(state, props, msg, signal, err, left)
		where [made_props.QtValue.Encodable([]), made.QtValue.Encodable([StrongHandle]), made.QtValue.Parseable]
	creates = |builder, made| { ..builder, kinds: builder.kinds.append(QtObject.registration_many(made, [], [])) }

	## The same, and the object hears from each one it makes, like a C++ object
	## that connects to the signals of the objects it makes:
	##
	##     qt_todos = QtObject.create(todos, "/todos")
	##         .creates_with(
	##             qt_todo_item,
	##             [
	##                 QtObject.when_changed(|t| t.done, |done, t| Send(TodoDone(t, done))),
	##                 QtObject.listening(|signal, t| match signal { Deleted => Send(Remove(t)), _ => Skip }),
	##             ],
	##         )
	##
	## The messages are this object's slots (Roc checks them against its
	## handler), and are queued like `address.send!(...)`. They come only from
	## the objects this one made, until they are gone. Hot reload keeps them:
	## they are part of the builder, not of a call.
	##
	## Only one object can hear a kind this way: of two `creates_with` of one
	## kind, the first one the platform finds is used (the objects in `main` in
	## their order, then the kinds they make).
	creates_with : QtObject(state, props, msg, signal, err, left), QtObject(made, made_props, made_msg, [Changed(made_props), ..made_signal], made_err, left), List(Watch(made, made_msg, [Changed(made_props), ..made_signal], msg)) -> QtObject(state, props, msg, signal, err, left)
		where [msg.QtValue.Encodable([]), made_props.QtValue.Encodable([]), made.QtValue.Encodable([StrongHandle]), made.QtValue.Parseable]
	creates_with = |builder, made, watches| {
		watchers = watches.map(|watch| QtObject.erased(builder.object, watch))
		{ ..builder, kinds: builder.kinds.append(QtObject.registration_many(made, watchers, [])) }
	}

	## What the maker of an object hears of it: see `creates_with`. `by` is the
	## maker's slot union.
	Watch(state, msg, signal, by) := {
		key : state -> List(QtValue.Node),
		changed : state, Slots.Address(msg, signal) -> [Send(by), Skip],
		heard : signal, Slots.Address(msg, signal) -> [Send(by), Skip],
	}

	## After every change of the object's state, `key_of` picks a value from the
	## new state. Only when it is another one than after the change before
	## (`==` of its encoding) does `messages_of` run, with the value and the
	## object's address. Nothing for the first state: the maker made it.
	when_changed : (state -> key), (key, Slots.Address(msg, signal) -> [Send(by), Skip]) -> Watch(state, msg, signal, by)
		where [key.QtValue.Encodable([])]
	when_changed = |key_of, messages_of| {
		key: |state| QtValue.encode(key_of(state)),
		changed: |state, sender| messages_of(key_of(state), sender),
		heard: |_, _| Skip,
	}

	## Every signal the object's handler returns, after it has gone to QML.
	listening : (signal, Slots.Address(msg, signal) -> [Send(by), Skip]) -> Watch(state, msg, signal, by)
	listening = |messages_of| { key: |_| [], changed: |_, _| Skip, heard: messages_of }

	## A watch without the maker's slot union: messages as nodes, none for `Skip`.
	Watcher(state, msg, signal) : {
		creator : Str,
		key : state -> List(QtValue.Node),
		changed : state, Slots.Address(msg, signal) -> List(QtValue.Node),
		heard : signal, Slots.Address(msg, signal) -> List(QtValue.Node),
	}

	erased : Str, Watch(state, msg, signal, by) -> Watcher(state, msg, signal)
		where [by.QtValue.Encodable([])]
	erased = |creator, watch| {
		sent = |what|
			match what {
				Send(message) => QtValue.encode(message)
				Skip => []
			}
		changed = watch.changed
		heard = watch.heard
		{
			creator,
			key: watch.key,
			changed: |state, sender| sent(changed(state, sender)),
			heard: |signal, sender| sent(heard(signal, sender)),
		}
	}

	## What one object hears from others, worked out from its state, like its
	## props (Elm's `subscriptions`):
	##
	##     qt_todo_item = QtObject.create_many(todo_items, "/todo-item")
	##         .with_subscriptions(
	##             |todo| todo.details,
	##             |details, me| [
	##                 QtObject.on(details, |shown| shown.state.todo, |todo| Send(Shown(todo == Display(me)))),
	##             ],
	##         )
	##
	## The first function picks a key from the state; the second makes the
	## subscriptions from the key and this object's own address. It runs again
	## only when the key is another one (`==`), as for `with_computed`. Each
	## subscription lasts for as long as the list has it: one that is new gets
	## the object's `Changed` with its props at once, so this object starts out
	## right; one that is gone ends. An object that goes sends nothing more.
	##
	## The messages are this object's slots (Roc checks them against its
	## handler), queued like `address.send!(...)`. A hot reload keeps them: the
	## platform works them out again from the restored states, as it does the
	## props, and sends the current `Changed` again.
	##
	## The other way to talk is to send (`address.send!`), when the one that
	## changes knows who to tell: many children and one parent.
	with_subscriptions : QtObject(state, props, msg, signal, err, left), (state -> key), (key, Slots.Address(msg, signal) -> List(Subscription(msg))) -> QtObject(state, props, msg, signal, err, left)
		where [key.is_eq : key, key -> Bool]
	with_subscriptions = |builder, key_of, subscriptions_of| {
		..builder,
		listening: builder.listening.append(|{ me, state }| Listening.kept(key_of, |key| subscriptions_of(key, me), key_of(state))),
	}

	## Hear when a part of another object's props changes: `key_of` picks it
	## from the props of each `Changed`, and only when it is another one than
	## the last time (`==` of its encoding) does `messages_of` run with it. The
	## first `Changed`, at once when the subscription starts, always does.
	##
	##     QtObject.on(details, |shown| shown.state.todo, |todo| Send(Shown(todo == Display(me))))
	##
	## `Changed` comes after a call or a write from QML that changed the
	## props, before that call's own signals. The last key is kept encoded by
	## the object that listens, not as a part of the other object's state.
	on : Slots.Address(to, [Changed(props), ..others]), (props -> key), (key -> [Send(by), Skip]) -> Subscription(by)
		where [props.QtValue.Parseable, key.QtValue.Encodable([]), by.QtValue.Encodable([])]
	on = |target, key_of, messages_of| {
		object: target.object,
		id: QtObject.id_of(target),
		kind: Keyed,
		hear: |nodes| {
			# `Changed` and its payload.
			parsed : Try(props, [InvalidQtValue])
			parsed = QtValue.parse(nodes.drop_first(1))
			match parsed {
				Ok(props) => {
					key = key_of(props)
					{ key: QtValue.encode(key), message: |{}| QtObject.sent_of(messages_of(key)) }
				}
				Err(_) => { key: [], message: |{}| [] }
			}
		},
	}

	## Hear the other object's own signals, the ones its handler returns, in
	## order. (`Changed` comes through `on`.)
	on_signal : Slots.Address(to, signal), (signal -> [Send(by), Skip]) -> Subscription(by)
		where [signal.QtValue.Parseable, by.QtValue.Encodable([])]
	on_signal = |target, messages_of| {
		object: target.object,
		id: QtObject.id_of(target),
		kind: Signals,
		hear: |nodes| {
			parsed : Try(signal, [InvalidQtValue])
			parsed = QtValue.parse(nodes)
			match parsed {
				Ok(heard) => { key: [], message: |{}| QtObject.sent_of(messages_of(heard)) }
				Err(_) => { key: [], message: |{}| [] }
			}
		},
	}

	## Get `message` when the other object goes (its maker let go of it, or
	## removed it). After that it sends nothing more; a message to it is dropped.
	on_gone : Slots.Address(to, signal), by -> Subscription(by)
		where [by.QtValue.Encodable([])]
	on_gone = |target, message| {
		encoded = QtValue.encode(message)
		{ object: target.object, id: QtObject.id_of(target), kind: Gone, hear: |_| { key: [], message: |{}| encoded } }
	}

	id_of : Slots.Address(to, signal) -> I64
	id_of = |target| if target.path.is_empty() { -1 } else { target.id().to_i64_wrap() }

	sent_of : [Send(by), Skip] -> List(QtValue.Node)
		where [by.QtValue.Encodable([])]
	sent_of = |what|
		match what {
			Send(message) => QtValue.encode(message)
			Skip => []
		}

	## One subscription (`on`, `on_signal`, `on_gone`). `by`: the slots of the
	## object that hears; the other object's types are erased, so one object
	## can hear objects of several kinds. `hear` gets the value the other
	## object sent, and gives the key (for `on`) and the message.
	Subscription(_by) := { object : Str, id : I64, kind : [Keyed, Signals, Gone], hear : List(QtValue.Node) -> Heard }

	Heard : { key : List(QtValue.Node), message : {} -> List(QtValue.Node) }

	## What one subscription keeps: `last` is the key of the last `Changed`
	## (encoded; empty before the first).
	Entry : { object : Str, id : I64, kind : [Keyed, Signals, Gone], last : List(QtValue.Node), hear : List(QtValue.Node) -> Heard }

	## What one `with_subscriptions` gave for a state, and how to get it for the
	## next one: again only when the key is another one.
	Listening(state) := {
		entries : List(Entry),
		next : state -> [Same, Now(Listening(state))],
	}.{
		kept : (state -> key), (key -> List(Subscription(by))), key -> Listening(state)
			where [key.is_eq : key, key -> Bool]
		kept = |key_of, subscriptions_of, key| {
			entries: subscriptions_of(key).map(|sub| { object: sub.object, id: sub.id, kind: sub.kind, last: [], hear: sub.hear }),
			next: |later| {
				new_key = key_of(later)
				if new_key == key { Same } else { Now(Listening.kept(key_of, subscriptions_of, new_key)) }
			},
		}

		## For a new state. `changed`: what an object listens to is another
		## list. An entry that was there before keeps its last key.
		advance : List(Listening(state)), state -> { listening : List(Listening(state)), changed : Bool }
		advance = |all, state|
			all.fold(
				{ listening: [], changed: Bool.False },
				|so_far, one|
					match (one.next)(state) {
						Same => { ..so_far, listening: so_far.listening.append(one) }
						Now(other) => { listening: so_far.listening.append({ ..other, entries: Listening.carry(one.entries, other.entries) }), changed: Bool.True }
					},
			)

		## The last keys of the old entries in the new ones: the n-th entry for
		## an object and kind takes the n-th old one's.
		carry : List(Entry), List(Entry) -> List(Entry)
		carry = |old, now|
			now.map_with_index(
				|entry, at| {
					same = |other| other.object == entry.object and other.id == entry.id and other.kind == entry.kind
					nth = now.take_first(at).count_if(same)
					match old.keep_if(same).get(nth) {
						Ok(before) => { ..entry, last: before.last }
						Err(_) => entry
					}
				},
			)

		## What the host gets: the objects listened to, as `Object` nodes in a list.
		watched : List(Listening(state)) -> List(QtValue.Node)
		watched = |all|
			all.fold([QtValue.list_start], |nodes, one| one.entries.fold(nodes, |so_far, entry| so_far.append(QtValue.node(QtValue.kind_object, entry.object, entry.id)))).append(QtValue.end)

		## The object at `object` and `path` heard `message`: `~heard`, the
		## `Object` node of the object that sent it, and the value: `Changed`,
		## `~gone` or one of its signals. Its messages are queued for it.
		hear! : List(Listening(state)), Str, List(QtValue.Node), List(QtValue.Node) => List(Listening(state))
		hear! = |all, object, path, message| {
			from = message.get(1) ?? QtValue.null
			value = message.drop_first(2)
			head = value.first() ?? QtValue.null
			value_kind = if head.kind == QtValue.kind_tag and head.text == "Changed" { Keyed } else if head.kind == QtValue.kind_tag and head.text == "~gone" { Gone } else { Signals }
			var $all = []
			for one in all {
				var $entries = []
				for entry in one.entries {
					if entry.object == from.text and entry.id == from.int and entry.kind == value_kind {
						heard = (entry.hear)(value)
						if value_kind != Keyed or heard.key != entry.last {
							nodes = (heard.message)({})
							if !nodes.is_empty() {
								Host.post!(object, path.concat(nodes))
							}
						}
						$entries = $entries.append({ ..entry, last: heard.key })
					} else {
						$entries = $entries.append(entry)
					}
				}
				$all = $all.append({ ..one, entries: $entries })
			}
			$all
		}
	}

	## The signal `Changed` with the props, as a subscriber parses it.
	changed_of : props -> List(QtValue.Node)
		where [props.QtValue.Encodable([])]
	changed_of = |props| [QtValue.tag("Changed", 1)].concat(QtValue.encode(props))

	## A message from the host, not a slot: `~changed` asks for the object's
	## `Changed`, `~heard` brings what it listens to. No slot can have the name.
	host_message : List(QtValue.Node) -> [Ask, Heard, Slot]
	host_message = |message|
		match message.first() {
			Ok(head) if head.kind == QtValue.kind_tag and head.text == "~changed" => Ask
			Ok(head) if head.kind == QtValue.kind_tag and head.text == "~heard" => Heard
			_ => Slot
		}

	## Choose what QML sees. Every top-level field of the result becomes a
	## Q_PROPERTY with a NOTIFY signal; anything not returned stays private.
	with_public_props : QtObject(state, _old, msg, signal, err, left), (state -> props) -> QtObject(state, props, msg, signal, err, left)
		where [props.QtValue.Encodable([])]
	with_public_props = |builder, project| {
		object: builder.object,
		uri: builder.uri,
		public: project,
		parts: [|state| Part.public(project, state)],
		labels: ["with_public_props"],
		problems: builder.problems.concat(QtObject.public_too_late(builder.labels, "with_public_props")),
		kinds: builder.kinds,
		setters: builder.setters,
		run!: builder.run!,
		effects!: builder.effects!,
		has_effects: builder.has_effects,
		encode_signals: builder.encode_signals,
		listening: builder.listening,
		on_error!: builder.on_error!,
		on_bad_message!: builder.on_bad_message!,
	}

	## Every field of the state as a prop, private ones too, plus the props
	## the function makes:
	##
	##     .with_more_props(|model| { valid: is_valid(model) })
	##
	## For a state that is mostly what QML shows: a record update can't add a
	## field, so `with_public_props` would name every field again. Each field
	## is encoded and compared after every message, so leave large ones (a
	## `QtCache`, long text) to a state that names its props. In place of
	## `with_public_props`: first, once.
	with_more_props : QtObject(state, _old, msg, signal, err, left), (state -> more) -> QtObject(state, (AllFields(state), more), msg, signal, err, left)
		where [state.QtValue.Encodable([]), more.QtValue.Encodable([])]
	with_more_props = |builder, extra| {
		fields : state -> AllFields(state)
		fields = |state| { state: state }
		{
			object: builder.object,
			uri: builder.uri,
			public: |state| (fields(state), extra(state)),
			parts: [|state| Part.public(fields, state), |state| Part.public(extra, state)],
			labels: ["with_more_props"],
			problems: builder.problems.concat(QtObject.public_too_late(builder.labels, "with_more_props")),
			kinds: builder.kinds,
			setters: builder.setters,
			run!: builder.run!,
			effects!: builder.effects!,
			has_effects: builder.has_effects,
			encode_signals: builder.encode_signals,
			listening: builder.listening,
			on_error!: builder.on_error!,
			on_bad_message!: builder.on_bad_message!,
		}
	}

	## `with_public_props` (or `with_more_props`) after another builder that
	## adds props would drop them: it has to come first, once.
	public_too_late : List(Str), Str -> List(Str)
	public_too_late = |labels, name|
		match labels.last() {
			Ok(before) => ["${before} comes before ${name}, which drops its props: use ${name} first, once"]
			Err(ListWasEmpty) => []
		}

	## More props, for what takes long to work out or is a long list. They are only
	## calculated, compared and sent again when their key changed:
	##
	##     .with_computed(
	##         |{ country, duration, .. }| (country, duration),
	##         |(country, duration)| { price: base(country) * months(duration) },
	##     )
	##
	## The first function picks the key from the state: one value, a tuple or a
	## record. The second gets only the key, so all it can read is in the key and
	## the props can't go stale: a field left out of the key is a compile error.
	## Use it after `with_public_props`, and more than once if parts change
	## separately.
	with_computed : QtObject(state, props, msg, signal, err, left), (state -> key), (key -> more) -> QtObject(state, (props, more), msg, signal, err, left)
		where [props.QtValue.Encodable([]), key.is_eq : key, key -> Bool, more.QtValue.Encodable([])]
	with_computed = |builder, key_of, compute| {
		object: builder.object,
		uri: builder.uri,
		public: |state| ((builder.public)(state), compute(key_of(state))),
		parts: builder.parts.append(|state| Part.computed(key_of, compute, key_of(state))),
		labels: builder.labels.append("with_computed"),
		problems: builder.problems,
		kinds: builder.kinds,
		setters: builder.setters,
		run!: builder.run!,
		effects!: builder.effects!,
		has_effects: builder.has_effects,
		encode_signals: builder.encode_signals,
		listening: builder.listening,
		on_error!: builder.on_error!,
		on_bad_message!: builder.on_bad_message!,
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
	with_rows : QtObject(state, props, msg, signal, err, left), (state -> List(row)), (List(row) -> more) -> QtObject(state, (props, more), msg, signal, err, left)
		where [props.QtValue.Encodable([]), row.is_eq : row, row -> Bool, more.QtValue.Encodable([])]
	with_rows = |builder, list_of, wrap| {
		object: builder.object,
		uri: builder.uri,
		public: |state| ((builder.public)(state), wrap(list_of(state))),
		parts: builder.parts.append(|state| Part.rows(list_of, wrap, state)),
		labels: builder.labels.append("with_rows"),
		problems: builder.problems,
		kinds: builder.kinds,
		setters: builder.setters,
		run!: builder.run!,
		effects!: builder.effects!,
		has_effects: builder.has_effects,
		encode_signals: builder.encode_signals,
		listening: builder.listening,
		on_error!: builder.on_error!,
		on_bad_message!: builder.on_bad_message!,
	}

	## A table that QML shows filtered and sorted, from a `QtCache` in the state,
	## through a view defined once (see `QtView`):
	##
	##     .with_view(people_view, |rows, info| { rows, total: info.total })
	##
	## The second function names the props: the rows are one list prop, a list
	## model in QML like any other, and `info` says how many rows pass the filter,
	## and with `QtView.page` which page is shown and how many there are.
	##
	## The platform remembers the order of the rows between calls. A call that
	## changes rows of the cache moves just those rows to their places, and QML
	## hears of the rows that changed (`dataChanged`), came or went
	## (`rowsInserted`, `rowsRemoved`) or moved (`rowsMoved`, and the row keeps its
	## delegate). When the key of a filter or of the order is another one, all
	## rows are filtered and sorted again first.
	##
	## Use it after `with_public_props`, and more than once for several views.
	with_view : QtObject(state, props, msg, signal, err, left), QtView(state, key, row, out, on), (List(out), QtCache.Info -> more) -> QtObject(state, (props, more), msg, signal, err, left)
		where [props.QtValue.Encodable([]), on.is_eq : on, on -> Bool, out.QtValue.Encodable([]), more.QtValue.Encodable([])]
	with_view = |builder, defined, wrap| {
		object: builder.object,
		uri: builder.uri,
		public: |state| {
			view = QtView.at(defined, state)
			seen = QtCache.View.begin(view)
			((builder.public)(state), wrap(QtCache.View.shown_rows(view, seen), QtCache.View.info(seen)))
		},
		parts: builder.parts.append(|state| Part.viewed(|now| QtView.at(defined, now), wrap, state)),
		labels: builder.labels.append("with_view"),
		problems: builder.problems,
		kinds: builder.kinds,
		setters: builder.setters,
		run!: builder.run!,
		effects!: builder.effects!,
		has_effects: builder.has_effects,
		encode_signals: builder.encode_signals,
		listening: builder.listening,
		on_error!: builder.on_error!,
		on_bad_message!: builder.on_bad_message!,
	}

	## Props for fields that are only stored, which QML may assign, without a
	## slot for each:
	##
	##     .with_setters_for(|model| model.settings, |model, settings| { ..model, settings })
	##
	## The first function picks a record from the state; each of its top-level
	## fields becomes a prop with NOTIFY. `Device.baud = 9600` in QML puts the
	## value into that field of the record, and the second function puts the
	## record back into the state, before the assignment returns. A value of
	## the wrong type changes nothing: the platform logs it as a bad message,
	## and QML's bindings read the prop again.
	##
	## A field that is a record is written as a whole: for setters on its own
	## fields, use `with_setters_for` on it too. A list field is a list model
	## that QML can only read; a `QtList` there is made again from its rows at
	## every write, so keep long lists out of the record. A field that is an
	## object prop, `[None, Some(address)]`, takes an object or `null`. For an object whose
	## whole state is stored:
	## `.with_setters_for(|todo| todo, |_, todo| todo)`.
	##
	## Use it after `with_public_props`, and more than once.
	with_setters_for : QtObject(state, props, msg, signal, err, left), (state -> fields), (state, fields -> state) -> QtObject(state, (props, Writable(fields)), msg, signal, err, left)
		where [props.QtValue.Encodable([]), fields.QtValue.Encodable([]), fields.QtValue.Parseable]
	with_setters_for = |builder, get, put| {
		object: builder.object,
		uri: builder.uri,
		public: |state| ((builder.public)(state), { fields: get(state) }),
		parts: builder.parts.append(|state| Part.public(get, state)),
		labels: builder.labels.append("with_setters_for"),
		problems: builder.problems,
		kinds: builder.kinds,
		setters: builder.setters.append(
			|state, prop, value| {
				encoded = QtValue.encode(get(state))
				match QtValue.with_field(encoded, prop, value) {
					Ok(written) => {
						parsed : Try(fields, [InvalidQtValue])
						parsed = QtValue.parse(written)
						match parsed {
							Ok(record) => Wrote(put(state, record))
							Err(InvalidQtValue) => {
								# An object prop that may be none, `[None, Some(address)]`.
								match QtObject.object_or_none(value) {
									Ok(option) => {
										again : Try(fields, [InvalidQtValue])
										again = QtValue.parse(QtValue.with_field(encoded, prop, option) ?? [])
										match again {
											Ok(record) => Wrote(put(state, record))
											Err(InvalidQtValue) => WrongType(state)
										}
									}
									Err(InvalidQtValue) => WrongType(state)
								}
							}
						}
					}
					Err(NoSuchField) => NotMine(state)
				}
			},
		),
		run!: builder.run!,
		effects!: builder.effects!,
		has_effects: builder.has_effects,
		encode_signals: builder.encode_signals,
		listening: builder.listening,
		on_error!: builder.on_error!,
		on_bad_message!: builder.on_bad_message!,
	}

	## What QML writes to an object prop, as the `[None, Some(address)]` it is
	## in Roc: an object is `Some` of its address, `null` is `None`.
	object_or_none : List(QtValue.Node) -> Try(List(QtValue.Node), [InvalidQtValue])
	object_or_none = |value|
		match value {
			[only] if only.kind == QtValue.kind_object => Ok([QtValue.tag("Some", 1), only])
			[only] if only.kind == QtValue.kind_null => Ok([QtValue.tag("None", 0)])
			_ => Err(InvalidQtValue)
		}

	## All slots in one pure function, for an object whose slots only change the
	## state: no signals, no errors. Effects go next to it in `with_effects`.
	##
	##     .with_update(update)
	##
	##     update = |model, slot|
	##         match slot {
	##             Increment => { ..model, count: model.count + 1 }
	##             SetName(name) => { ..model, name }
	##         }
	##
	## The `match` defines the slot union, as in `with_slots`, which is the
	## general form. A pure `update` is easy to test with `expect`.
	with_update :
		QtObject(state, props, msg, signal, err, left), (state, msg -> state) -> QtObject(state, props, msg, signal, err, left)
			where [msg.QtValue.Parseable, signal.QtValue.Encodable([])]
	with_update = |builder, update| builder.with_slots(|{ state, .. }, slot| Ok((update(state, slot), [])))

	## All slots in one handler, Elm-style: `|ctx, slot| match slot { ... }`.
	## The `match` defines the slot union, each tag's payload is that slot's
	## message, and it returns `Ok((new_state, signals))` or `Err(error)`.
	## A message QML sends that doesn't parse into `msg` never gets to the
	## handler: the platform logs it (see `on_bad_message`).
	with_slots :
		QtObject(state, props, msg, signal, err, left), (Context(state, msg, signal), msg => Try((state, List(signal)), err)) -> QtObject(state, props, msg, signal, err, left)
			where [msg.QtValue.Parseable, signal.QtValue.Encodable([])]
	with_slots = |builder, handler| {
		run! = |ctx, nodes, has_effects, effects!| {
			parsed : Try(msg, [InvalidQtValue])
			parsed = QtValue.parse(nodes)
			match parsed {
				Ok(message) =>
					if has_effects {
						# The effects get the state from before too.
						before = ctx.state
						match handler(ctx, message) {
							Ok((state, signals)) => {
								effects!({ before, after: state, logger: ctx.logger, slots: ctx.slots, id: ctx.id }, message)
								Done(state, signals)
							}
							Err(e) => Failed(before, e)
						}
					} else {
						# After an error the state is the one from before the call. Keeping
						# it for that means the handler changes a copy of what it changes,
						# unless it can't fail: then Roc drops it.
						before = ctx.state
						match handler(ctx, message) {
							Ok((state, signals)) => Done(state, signals)
							Err(e) => Failed(before, e)
						}
					}
				Err(_) => Bad(ctx.state, QtValue.render(nodes))
			}
		}

		{ ..builder, run!: run!, encode_signals: |signals| signals.fold([], |nodes, signal| QtValue.encode_into(nodes, signal)) }
	}

	## Effects next to a pure `update`, for slots that also tell other objects,
	## start something or write somewhere. They run after the slot changed the
	## state, and get the state from before and after it:
	##
	##     .with_update(change_pickers)
	##     .with_effects(
	##         |_, slot|
	##             match slot {
	##                 Copy(text) => Clipboard.write!(text)
	##                 _ => {}
	##             },
	##     )
	##
	##     # only when it changed
	##     .with_effects(
	##         |{ before, after, .. }, _| {
	##             if taskbar(after) != taskbar(before) {
	##                 Taskbar.show!(taskbar(after))
	##             }
	##         },
	##     )
	##
	## Effects can't change the state or fail: what should change the state
	## goes to a slot (`slots.trigger!`). They don't run after an error, a bad
	## message or a write from `with_setters_for`. Use it after `with_update`
	## or `with_slots`, and more than once if wanted: they run in order.
	##
	## The state from before is kept until the effects ran, so the slot changes
	## a copy of a long list in the state (see `expect-allocations-below` in
	## the UI tests); an object without effects keeps nothing it needn't.
	with_effects : QtObject(state, props, msg, signal, err, left), (Effects(state, msg, signal), msg => {}) -> QtObject(state, props, msg, signal, err, left)
	with_effects = |builder, effects!| {
		earlier! = builder.effects!
		{
			..builder,
			has_effects: Bool.True,
			effects!: |about, message| {
				earlier!(about, message)
				effects!(about, message)
			},
		}
	}

	## Runs when the handler returns `Err`. Return `Err(e)` for errors you don't
	## handle; the app's `QApp.handle_errors` gets them. When it returns `Err`
	## for none, the app needs no handler for this object.
	handle_errors :
		QtObject(state, props, msg, signal, err, _left), (Context(state, msg, signal), err => Try({}, left)) -> QtObject(state, props, msg, signal, err, left)
	handle_errors = |builder, handler| {
		object: builder.object,
		uri: builder.uri,
		public: builder.public,
		parts: builder.parts,
		labels: builder.labels,
		problems: builder.problems.concat(QtObject.creates_too_early(builder.kinds.is_empty(), "handle_errors")),
		kinds: [],
		setters: builder.setters,
		run!: builder.run!,
		effects!: builder.effects!,
		has_effects: builder.has_effects,
		encode_signals: builder.encode_signals,
		listening: builder.listening,
		on_error!: |ctx, e| handler(ctx, e).map_ok(|{}| ctx.state),
		on_bad_message!: builder.on_bad_message!,
	}

	## Like `handle_errors`, for an error that only changes the state: it gets
	## the state from before the failed call and returns `Ok(new_state)`, or
	## `Err(e)` for errors it leaves to the app's handler. Pure, so it can't
	## log or send; use `handle_errors` for that. One of the two per object.
	##
	##     .recover(|state, err| match err {
	##         QueryFailed(message) => Ok({ ..state, problem: message })
	##     })
	recover :
		QtObject(state, props, msg, signal, err, _left), (state, err -> Try(state, left)) -> QtObject(state, props, msg, signal, err, left)
	recover = |builder, handler| {
		object: builder.object,
		uri: builder.uri,
		public: builder.public,
		parts: builder.parts,
		labels: builder.labels,
		problems: builder.problems.concat(QtObject.creates_too_early(builder.kinds.is_empty(), "recover")),
		kinds: [],
		setters: builder.setters,
		run!: builder.run!,
		effects!: builder.effects!,
		has_effects: builder.has_effects,
		encode_signals: builder.encode_signals,
		listening: builder.listening,
		on_error!: |{ state, .. }, e| handler(state, e),
		on_bad_message!: builder.on_bad_message!,
	}

	## `handle_errors` and `recover` set the errors that are left, and the kinds
	## of `creates` have that type: one that came before can't be kept.
	creates_too_early : Bool, Str -> List(Str)
	creates_too_early = |no_kinds, name|
		if no_kinds { [] } else { ["creates comes before ${name}, which drops the kinds: use creates and creates_with after ${name}"] }

	## What to do with a message QML sends that isn't one of the slots, instead
	## of logging `bad message <text>` (`text` is the message as JSON-like
	## text). Such a message is always a bug in the QML, so the default is
	## usually right. The state stays as it is:
	##
	##     .on_bad_message(|{ logger, slots, .. }, text| {
	##         logger.log_error!("bad message ${text}")
	##         slots.trigger!(ShowProblem("Something went wrong"))
	##     })
	on_bad_message : QtObject(state, props, msg, signal, err, left), (Context(state, msg, signal), Str => {}) -> QtObject(state, props, msg, signal, err, left)
	on_bad_message = |builder, handler| { ..builder, on_bad_message!: handler }

	## The state must derive `encoder_for` and `parser_for`: records and tag
	## unions do; a nominal type opts in with `encoder_for : _` and
	## `parser_for : _` in its body. Hot reload uses them to carry the state
	## into the new build.
	init : QtObject(state, props, msg, [Changed(props), ..signal], err, left), [QtSingleton(state)] -> Registration(left)
		where [props.QtValue.Encodable([]), state.QtValue.Encodable([StrongHandle]), state.QtValue.Parseable]
	init = |builder, QtSingleton(initial)| QtObject.registration(builder, initial)

	## The same, and `start!` runs once when the app starts, before the QML
	## loads. It gets what a handler gets, with the first state, and returns the
	## state to start with. It can make objects and start services:
	##
	##     qt_todos.init!(QtSingleton(initial), |{ state, slots, .. }| {
	##         first = slots.create!(qt_todo_item.new(new_todo("Buy milk")))
	##         { ..state, todos: state.todos.append(first) }
	##     })
	##
	## Not after a hot reload: the state comes from the snapshot then. Only if
	## the snapshot doesn't fit the new state (a fresh state) does it run again.
	## The first state is what QML sees until then, and where a hot reload takes
	## the value of a new field from.
	init! : QtObject(state, props, msg, [Changed(props), ..signal], err, left), [QtSingleton(state)], (Context(state, msg, [Changed(props), ..signal]) => state) -> Registration(left)
		where [props.QtValue.Encodable([]), state.QtValue.Encodable([StrongHandle]), state.QtValue.Parseable]
	init! = |builder, QtSingleton(initial), start!| {
		first = QtObject.registration(builder, initial)
		{
			..first,
			start!: |{}| {
				slots = Slots.for_address({ object: builder.object, path: [], never: [] })
				started = start!({ state: initial, logger: Logger.for_object(builder.object), slots, id: 0 })
				QtObject.registration(builder, started)
			},
		}
	}

	makers : QtObject(state, props, msg, signal, err, left) -> List(state -> Part(state))
		where [props.QtValue.Encodable([])]
	makers = |builder| if builder.parts.is_empty() { [|state| Part.public(builder.public, state)] } else { builder.parts }

	parts_of : QtObject(state, props, msg, signal, err, left), state -> List(Part(state))
		where [props.QtValue.Encodable([])]
	parts_of = |builder, state| builder.makers().map(|make| make(state))

	registration : QtObject(state, props, msg, signal, err, left), state -> Registration(left)
		where [props.QtValue.Encodable([]), state.QtValue.Encodable([StrongHandle]), state.QtValue.Parseable]
	registration = |builder, state| QtObject.registered(builder, state, builder.parts_of(state), builder.listening.map(|make| make({ me: { object: builder.object, path: [], never: [] }, state })))

	## `parts`: the props of `state`; `listening`: what it listens to.
	registered : QtObject(state, props, msg, signal, err, left), state, List(Part(state)), List(Listening(state)) -> Registration(left)
		where [props.QtValue.Encodable([]), state.QtValue.Encodable([StrongHandle]), state.QtValue.Parseable]
	registered = |builder, state, parts, listened| {
		object: builder.object,
		uri: builder.uri,
		properties: |{}| Part.merge(parts, state),
		writes: [],
		parts: builder.labels,
		problems: builder.problems,
		many: Bool.False,
		watched: Bool.False,
		kinds: builder.kinds,
		snapshot: |{}| QtValue.encode_state(QtValue.Format.Snapshot, state),
		restore: |nodes| {
			parsed : Try(state, [InvalidQtValue])
			parsed = QtValue.parse(nodes)
			parsed.map_ok(|restored| QtObject.registration(builder, restored))
		},
		start!: |{}| QtObject.registered(builder, state, parts, listened),
		listens: |{}| if listened.is_empty() { [] } else { [QtValue.list_start, QtValue.int(-1)].concat(Listening.watched(listened)).append(QtValue.end) },
		invoke!: |message, told|
			match QtObject.host_message(message) {
				Ask => { registration: QtObject.registered(builder, state, parts, listened), changes: [], signals: [], changed: QtObject.changed_of((builder.public)(state)), listens: [], unhandled: [] }
				Heard => {
					now = Listening.hear!(listened, builder.object, [], message)
					{ registration: QtObject.registered(builder, state, parts, now), changes: [], signals: [], changed: [], listens: [], unhandled: [] }
				}
				Slot => {
					result = builder.call!({ object: builder.object, path: [], never: [] }, 0, state, message)
					next = Part.advance(parts, result.state)
					heard = Listening.advance(listened, result.state)
					{
						registration: QtObject.registered(builder, result.state, next.parts, heard.listening),
						changes: next.changes,
						signals: result.signals,
						changed: if told and !next.changes.is_empty() { QtObject.changed_of((builder.public)(result.state)) } else { [] },
						listens: if heard.changed { [QtValue.int(-1)].concat(Listening.watched(heard.listening)) } else { [] },
						unhandled: result.unhandled,
					}
				}
			},
	}

	## Run the handlers of one object for one message. `typed`: the signals
	## before they are encoded, for the watches of its maker.
	call! : QtObject(state, props, msg, signal, err, left), Slots.Address(msg, signal), U64, state, List(QtValue.Node) => { state : state, signals : List(QtValue.Node), typed : List(signal), unhandled : List(left) }
	call! = |builder, target, id, state, message| {
		# The state goes to the handler and is not named here again: what the
		# handler returns is the state from then on, also after an error.
		logger = Logger.for_object(builder.object)
		slots = Slots.for_address(target)
		ran =
			match QtObject.written_prop(message) {
				Ok(prop) => QtObject.write(builder.setters, state, prop, message.drop_first(1), message)
				Err(NotAWrite) => (builder.run!)({ state, id, logger, slots }, message, builder.has_effects, builder.effects!)
			}
		match ran {
			Done(new_state, signals) => {
				state: new_state,
				signals: (builder.encode_signals)(signals),
				typed: signals,
				unhandled: [],
			}
			Bad(kept, text) => {
				(builder.on_bad_message!)({ state: kept, id, logger, slots }, text)
				{ state: kept, signals: [], typed: [], unhandled: [] }
			}
			Failed(kept, e) =>
				match (builder.on_error!)({ state: kept, id, logger, slots }, e) {
					Ok(recovered) => { state: recovered, signals: [], typed: [], unhandled: [] }
					Err(rest) => { state: kept, signals: [], typed: [], unhandled: [rest] }
				}
		}
	}

	## The host sends a write to a prop of `with_setters_for` as the tag
	## `=<prop>` with the value, a name no slot can have.
	written_prop : List(QtValue.Node) -> Try(Str, [NotAWrite])
	written_prop = |message|
		match message.first() {
			Ok(head) if head.kind == QtValue.kind_tag and head.int == 1 and head.text.starts_with("=") => Ok(head.text.drop_prefix("="))
			_ => Err(NotAWrite)
		}

	## The first setter that has the prop takes the write. A value of the wrong
	## type, or a prop none has, is a bad message.
	write : List(Setter(state)), state, Str, List(QtValue.Node), List(QtValue.Node) -> Ran(state, signal, err)
	write = |setters, state, prop, value, message|
		match setters.first() {
			Ok(set) =>
				match set(state, prop, value) {
					Wrote(new_state) => Done(new_state, [])
					WrongType(kept) => Bad(kept, QtValue.render(message))
					NotMine(kept) => QtObject.write(setters.drop_first(1), kept, prop, value, message)
				}
			Err(ListWasEmpty) => Bad(state, QtValue.render(message))
		}

	## A group: one registration that holds the states of all its objects.
	##
	## - `properties` is `List (Int id, Record props)... End`
	## - messages are `At id message`, `Create id state` or `Remove id`; the id
	##   of `Create` has the address of the object that made it as its text
	## - `changes` are about one object: `Changed`, its id and its changed props
	##   as for a single object; `Created`, its id and its props; or `Removed`
	##   and its id
	## - the signals of a call come after the id of the object that sent them
	## - `watchers`: what the objects that make them hear (`creates_with`)
	registration_many : QtObject(state, props, msg, signal, err, left), List(Watcher(state, msg, signal)), List({ id : U64, by : Str, state : state }) -> Registration(left)
		where [props.QtValue.Encodable([]), state.QtValue.Encodable([StrongHandle]), state.QtValue.Parseable]
	registration_many = |builder, watchers, members|
		QtObject.registered_many(builder, watchers, members.map(|{ id, by, state }| { id, by, live: Live(QtObject.alive(builder, watchers, by, id, state)) }))

	## One object of a group. `by`: the address of the object that made it, as
	## text (`Slots.text_of`). `parts`: the props of its state. `keys`: what
	## the watches of its maker picked from the state, encoded. `listening`:
	## what it listens to (`with_subscriptions`). `Away` while
	## its handler runs: the group must not hold the state then, or the handler
	## could only change a copy of it.
	Member(state) : { id : U64, by : Str, live : [Live(Live(state)), Away] }

	Live(state) : { state : state, parts : List(Part(state)), keys : List(List(QtValue.Node)), listening : List(Listening(state)) }

	alive : QtObject(state, props, msg, signal, err, left), List(Watcher(state, msg, signal)), Str, U64, state -> Live(state)
		where [props.QtValue.Encodable([])]
	alive = |builder, watchers, by, id, state| {
		state,
		parts: builder.parts_of(state),
		keys: QtObject.watchers_of(watchers, by).map(|watcher| (watcher.key)(state)),
		listening: builder.listening.map(|make| make({ me: { object: builder.object, path: Slots.path_to(id), never: [] }, state })),
	}

	## The watches of the object that made a member.
	watchers_of : List(Watcher(state, msg, signal)), Str -> List(Watcher(state, msg, signal))
	watchers_of = |watchers, by|
		if watchers.is_empty() {
			[]
		} else {
			maker = Slots.from_text(by).object
			watchers.keep_if(|watcher| watcher.creator == maker)
		}

	## After a call of a member: its maker's watches, each with the key it
	## picked before, the new state and the signals. Posts what they say, and
	## gives the new keys.
	tell! : List(Watcher(state, msg, signal)), Str, Slots.Address(msg, signal), List(List(QtValue.Node)), state, List(signal) => List(List(QtValue.Node))
	tell! = |watchers, by, sender, keys, state, signals| {
		mine = QtObject.watchers_of(watchers, by)
		if mine.is_empty() {
			keys
		} else {
			maker = Slots.from_text(by)
			post! = |nodes| if !nodes.is_empty() { Host.post!(maker.object, maker.path.concat(nodes)) }
			var $keys = []
			for watcher in mine {
				key = (watcher.key)(state)
				if key != (keys.get($keys.len()) ?? key) {
					post!((watcher.changed)(state, sender))
				}
				$keys = $keys.append(key)
			}
			for watcher in mine {
				for signal in signals {
					post!((watcher.heard)(signal, sender))
				}
			}
			$keys
		}
	}

	registered_many : QtObject(state, props, msg, signal, err, left), List(Watcher(state, msg, signal)), List(Member(state)) -> Registration(left)
		where [props.QtValue.Encodable([]), state.QtValue.Encodable([StrongHandle]), state.QtValue.Parseable]
	registered_many = |builder, watchers, members| {
		object: builder.object,
		uri: builder.uri,
		properties: |{}| QtObject.by_id(members, Bool.False, |live| Part.merge(live.parts, live.state)),
		writes: [],
		parts: builder.labels,
		problems: builder.problems,
		many: Bool.True,
		watched: !watchers.is_empty(),
		kinds: builder.kinds,
		snapshot: |{}| QtObject.by_id(members, Bool.True, |live| QtValue.encode_state(QtValue.Format.Snapshot, live.state)),
		restore: |nodes| QtObject.parse_members(nodes, 1, []).map_ok(|restored| QtObject.registration_many(builder, watchers, restored)),
		start!: |{}| QtObject.registered_many(builder, watchers, members),
		listens: |{}|
			if builder.listening.is_empty() {
				[]
			} else {
				members.fold(
					[QtValue.list_start],
					|nodes, member|
						match member.live {
							Live(live) => nodes.append(QtValue.int(member.id.to_i64_wrap())).concat(Listening.watched(live.listening))
							Away => nodes
						},
				).append(QtValue.end)
			},
		invoke!: |message, told| {
			head = message.first() ?? QtValue.null
			made_by = message.get(1) ?? QtValue.null
			id = made_by.int.to_u64_wrap()
			about = |what| [QtValue.tag(what, 0), QtValue.int(id.to_i64_wrap())]
			body = message.drop_first(2)

			# Made where it is needed, not up here: it would hold `members`, and the
			# list could then not be changed where it is.
			same = |all| { registration: QtObject.registered_many(builder, watchers, all), changes: [], signals: [], changed: [], listens: [], unhandled: [] }
			match members.find_first_index(|member| member.id == id) {
				Ok(row) =>
					if head.text == "At" and QtObject.host_message(body) != Slot {
						match members.get(row) {
							Ok({ live: Live(live), by, .. }) =>
								if QtObject.host_message(body) == Ask {
									{ ..same(members), changed: QtObject.changed_of((builder.public)(live.state)) }
								} else {
									now = Listening.hear!(live.listening, builder.object, Slots.path_to(id), body)
									same(QtObject.put_member(members, row, { id, by, live: Live({ ..live, listening: now }) }))
								}
							_ => same(members)
						}
					} else if head.text == "At" {
						match members.replace(row, { id, by: "", live: Away }) {
							Ok({ list, prev }) =>
								match prev.live {
									Live({ state, parts, keys, listening: listened }) => {
										sender = { object: builder.object, path: Slots.path_to(id), never: [] }
										result = builder.call!(sender, id, state, body)
										next = Part.advance(parts, result.state)
										keys_now = QtObject.tell!(watchers, prev.by, sender, keys, result.state, result.typed)
										heard = Listening.advance(listened, result.state)
										{
											registration: QtObject.registered_many(builder, watchers, QtObject.put_member(list, row, { id, by: prev.by, live: Live({ state: result.state, parts: next.parts, keys: keys_now, listening: heard.listening }) })),
											changes: if next.changes.is_empty() { [] } else { about("Changed").concat(next.changes) },
											signals: [QtValue.int(id.to_i64_wrap())].concat(result.signals),
											changed: if told and !next.changes.is_empty() { QtObject.changed_of((builder.public)(result.state)) } else { [] },
											listens: if heard.changed { [QtValue.int(id.to_i64_wrap())].concat(Listening.watched(heard.listening)) } else { [] },
											unhandled: result.unhandled,
										}
									}
									Away => same(list)
								}
							Err(OutOfBounds) => same(members)
						}
					} else if head.text == "Remove" {
						{ registration: QtObject.registered_many(builder, watchers, members.drop_at(row)), changes: about("Removed"), signals: [], changed: [], listens: [], unhandled: [] }
					} else {
						same(members)
					}
				Err(_) =>
					if head.text == "Create" {
						parsed : Try(state, [InvalidQtValue])
						parsed = QtValue.parse(body)
						match parsed {
							Ok(state) => {
								first = QtObject.alive(builder, watchers, made_by.text, id, state)
								changes = about("Created").concat(Part.merge(first.parts, state))
								{ registration: QtObject.registered_many(builder, watchers, members.append({ id, by: made_by.text, live: Live(first) })), changes, signals: [], changed: [], listens: if builder.listening.is_empty() { [] } else { [QtValue.int(id.to_i64_wrap())].concat(Listening.watched(first.listening)) }, unhandled: [] }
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

	## `with_makers`: the id of each has the address of its maker as its text,
	## as in a snapshot.
	by_id : List(Member(state)), Bool, (Live(state) -> List(QtValue.Node)) -> List(QtValue.Node)
	by_id = |members, with_makers, encode|
		members.fold(
			[QtValue.list_start],
			|nodes, member|
				match member.live {
					Live(live) => nodes.append(QtValue.node(QtValue.kind_int, if with_makers { member.by } else { "" }, member.id.to_i64_wrap())).concat(encode(live))
					Away => nodes
				},
		).append(QtValue.end)

	## The states in a group's snapshot, from `pos` on.
	parse_members : List(QtValue.Node), U64, List({ id : U64, by : Str, state : state }) -> Try(List({ id : U64, by : Str, state : state }), [InvalidQtValue])
		where [state.QtValue.Parseable]
	parse_members = |nodes, pos, members| {
		n = nodes.get(pos) ?? QtValue.null
		if n.kind == QtValue.kind_end {
			Ok(members)
		} else if n.kind == QtValue.kind_int {
			after = QtValue.skip_value(nodes, pos + 1)
			parsed : Try(state, [InvalidQtValue])
			parsed = QtValue.parse(nodes.sublist({ start: pos + 1, len: after - pos - 1 }))
			QtObject.parse_members(nodes, after, members.append({ id: n.int.to_u64_wrap(), by: n.text, state: parsed? }))
		} else {
			Err(InvalidQtValue)
		}
	}
}

# `with_computed`: `next` of a part after one change. `unit` is in the state but
# not in the key, so a change to it alone sends nothing.
test_parts = |state| {
	parts : List(QtObject.Part({ draft : Str, items : List(I64), unit : Str }))
	parts = [
		QtObject.Part.public(|model| { draft: model.draft }, state),
		QtObject.Part.computed(|model| model.items, |items| { total: "${items.sum().to_str()} kg", count: items.len() }, state.items),
	]
	parts
}

test_start = { draft: "", items: [1.I64, 2], unit: "kg" }

test_changes = |state| QtObject.Part.advance(test_parts(test_start), state).changes

expect QtValue.render(QtObject.Part.merge(test_parts(test_start), test_start)) == "{\"draft\":\"\",\"count\":2,\"total\":\"3 kg\"}"

# Same key: kept.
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
	next = (test_listed(test_model).next)({ draft: "x", names: (test_model.names.move(2, 0) ?? test_model.names).set(1, "A") ?? test_model.names }, 3)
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
	parsed = QtValue.parse(QtValue.encode_state(QtValue.Format.Snapshot, { ..test_model, names: test_model.names.change_threshold_for_full_reset(2).remove(1) }))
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

# `with_view`: the page of a view of a `QtCache`, and what the view tells about
# itself, as props.
TestContact : { id : U64, name : Str, age : U64 }

TestBook : { contacts : QtCache(U64, TestContact), search : Str, page : U64 }

test_book : TestBook
test_book = {
	contacts: QtCache.from_list([{ id: 1, name: "Dora", age: 40 }, { id: 2, name: "Abe", age: 30 }, { id: 3, name: "Cy", age: 20 }, { id: 4, name: "Bo", age: 50 }], |c| c.id),
	search: "",
	page: 0,
}

test_viewed : TestBook -> QtObject.Part(TestBook)
test_viewed = |state|
	QtObject.Part.viewed(
		|model| model.contacts.view().filter_with(model.search, |c, text| c.name.contains(text)).sort_by(|c| Text(c.name)).page(model.page, 2).map(|c| { name: c.name, age: c.age }),
		|rows, info| { total: info.total, visible: rows, pages: info.pages },
		state,
	)

expect QtValue.render((test_viewed(test_book).nodes)(test_book)) == "{\"pages\":2,\"total\":4,\"visible\":[{\"age\":30,\"name\":\"Abe\"},{\"age\":50,\"name\":\"Bo\"}]}"

expect (test_viewed(test_book).next)(test_book, 3).changes.is_empty()

# A row of the page that changes where it is: that row.
expect
	(test_viewed(test_book).next)({ ..test_book, contacts: test_book.contacts.update(4, |c| { ..c, age: 51 }) }, 3).changes
	== [QtValue.node(QtValue.kind_field, "", 5), QtValue.node(QtValue.kind_splice, "", 1), QtValue.int(1)]
		.concat(QtValue.encode([{ name: "Bo", age: 51.U64 }]))

# A row that is not on the page: nothing.
expect (test_viewed(test_book).next)({ ..test_book, contacts: test_book.contacts.update(1, |c| { ..c, age: 41 }) }, 3).changes.is_empty()

# A row that goes: the next one comes in, and the count is another one.
expect
	(test_viewed(test_book).next)({ ..test_book, contacts: test_book.contacts.remove(2) }, 3).changes
	== [QtValue.node(QtValue.kind_field, "", 4), QtValue.int(3), QtValue.node(QtValue.kind_field, "", 5), QtValue.node(QtValue.kind_splice, "", 0), QtValue.int(1), QtValue.list_start, QtValue.end, QtValue.node(QtValue.kind_field, "", 5), QtValue.node(QtValue.kind_splice, "", 1), QtValue.int(0)]
		.concat(QtValue.encode([{ name: "Cy", age: 20.U64 }]))

# A row that moves within the page: a move, and the row as it is now.
expect
	(test_viewed(test_book).next)({ ..test_book, contacts: test_book.contacts.update(4, |c| { ..c, name: "Aaron" }) }, 3).changes
	== [QtValue.node(QtValue.kind_field, "", 5), QtValue.node(QtValue.kind_move, "", 1), QtValue.int(0), QtValue.node(QtValue.kind_field, "", 5), QtValue.node(QtValue.kind_splice, "", 0), QtValue.int(1)]
		.concat(QtValue.encode([{ name: "Aaron", age: 50.U64 }]))

# Another page, or another text to search for: the whole page.
expect
	(test_viewed(test_book).next)({ ..test_book, page: 1 }, 3).changes
	== [QtValue.node(QtValue.kind_field, "", 5)].concat(QtValue.encode([{ name: "Cy", age: 20.U64 }, { name: "Dora", age: 40.U64 }]))

expect
	(test_viewed(test_book).next)({ ..test_book, search: "o" }, 3).changes
	== [QtValue.node(QtValue.kind_field, "", 3), QtValue.int(1), QtValue.node(QtValue.kind_field, "", 4), QtValue.int(2), QtValue.node(QtValue.kind_field, "", 5)].concat(QtValue.encode([{ name: "Bo", age: 50.U64 }, { name: "Dora", age: 40.U64 }]))

# What the part has seen is what the next call starts from.
expect {
	changed = { ..test_book, contacts: test_book.contacts.remove(2) }
	later = (test_viewed(test_book).next)(changed, 3)
	(later.part.next)(changed, 3).changes.is_empty() and QtValue.render((later.part.nodes)(changed)) == "{\"pages\":2,\"total\":3,\"visible\":[{\"age\":50,\"name\":\"Bo\"},{\"age\":20,\"name\":\"Cy\"}]}"
}

# Parts are advanced one after another, each with the index of its first prop.
expect {
	parts = [QtObject.Part.public(|model| { search: model.search, page: model.page }, test_book), test_viewed(test_book)]
	next = QtObject.Part.advance(parts, { ..test_book, search: "o", page: 1 })
	next.changes.first() == Ok(QtValue.node(QtValue.kind_field, "", 0)) and next.changes.len() == 23 and next.parts.len() == 2 and QtObject.Part.advance(next.parts, { ..test_book, search: "o", page: 1 }).changes.is_empty()
}

# `creates_with`: a watch picks its key from the state, encoded, and says what
# the maker gets, encoded too. `Skip` is nothing.
TestItem : { done : Bool, title : Str }

test_sender : Slots.Address([Toggle], _)
test_sender = { object: "Item", path: Slots.path_to(5), never: [] }

test_done_watch : QtObject.Watcher(TestItem, [Toggle], [Deleted, Pinged])
test_done_watch = QtObject.erased("Board", QtObject.when_changed(|item| item.done, |done, item| if done { Send(Done(item.id(), done)) } else { Skip }))

expect (test_done_watch.key)({ done: Bool.True, title: "a" }) == (test_done_watch.key)({ done: Bool.True, title: "b" })

expect (test_done_watch.key)({ done: Bool.True, title: "a" }) != (test_done_watch.key)({ done: Bool.False, title: "a" })

expect (test_done_watch.changed)({ done: Bool.True, title: "a" }, test_sender) == QtValue.encode(Done(5.U64, Bool.True))

expect (test_done_watch.changed)({ done: Bool.False, title: "a" }, test_sender).is_empty() and (test_done_watch.heard)(Deleted, test_sender).is_empty()

expect {
	listened : QtObject.Watcher(TestItem, [Toggle], [Deleted, Pinged])
	listened = QtObject.erased(
		"Board",
		QtObject.listening(
			|signal, item|
				match signal {
					Deleted => Send(Remove(item))
					Pinged => Skip
				},
		),
	)
	(listened.heard)(Deleted, test_sender) == QtValue.encode(Remove(test_sender)) and (listened.heard)(Pinged, test_sender).is_empty() and (listened.key)({ done: Bool.True, title: "a" }).is_empty()
}

# Only the watches of the object that made it, and their keys for its first state.
expect {
	other : QtObject.Watcher(TestItem, [Toggle], [Deleted, Pinged])
	other = { ..test_done_watch, creator: "Shelf" }
	QtObject.watchers_of([test_done_watch, other], "Shelf#1000003").len() == 1 and QtObject.watchers_of([test_done_watch, other], "Board").map(|w| w.creator) == ["Board"] and QtObject.watchers_of([], "Board").is_empty()
}

# `with_setters_for`: a write from QML into one field of the record.
TestSettings : { baud : U64, parity : [NoParity, Even, Odd], stops : U8, name : Str, level : F64, dtr : Bool, serial : { port : Str, speed : U64 }, log : List(Str) }

TestDevice : { settings : TestSettings, open : Bool }

test_device : TestDevice
test_device = {
	settings: { baud: 9600, parity: NoParity, stops: 1, name: "COM1", level: 0.5, dtr: Bool.False, serial: { port: "COM1", speed: 1 }, log: ["a"] },
	open: Bool.False,
}

test_setters = |{}| {
	builder = QtObject.named("Device", "/device").with_public_props(|model| { open: model.open }).with_setters_for(|model| model.settings, |model, settings| { ..model, settings })
	builder
}

# The new state, or the text of the bad message.
test_write : Str, List(QtValue.Node) -> Try(TestSettings, Str)
test_write = |prop, value| {
	message = [QtValue.tag("=${prop}", 1)].concat(value)
	prop_name = QtObject.written_prop(message) ?? "?"
	ran : QtObject.Ran(TestDevice, [NoSignals], [])
	ran = QtObject.write(test_setters({}).setters, test_device, prop_name, value, message)
	match ran {
		Done(state, _) => Ok(state.settings)
		Bad(_, text) => Err(text)
	}
}

expect QtValue.render(QtObject.Part.merge(test_setters({}).parts_of(test_device), test_device)) == "{\"open\":false,\"baud\":9600,\"dtr\":false,\"level\":0.5,\"log\":[\"a\"],\"name\":\"COM1\",\"parity\":\"NoParity\",\"serial\":{\"port\":\"COM1\",\"speed\":1},\"stops\":1}"

expect test_write("baud", [QtValue.int(115200)]).map_ok(|s| s.baud) == Ok(115200)

expect test_write("parity", [QtValue.str("Even")]).map_ok(|s| s.parity) == Ok(Even)

expect test_write("stops", [QtValue.int(2)]).map_ok(|s| s.stops) == Ok(2)

expect test_write("name", [QtValue.str("COM2")]).map_ok(|s| s.name) == Ok("COM2")

# QML sends a whole number as an Int.
expect test_write("level", [QtValue.int(1)]).map_ok(|s| s.level) == Ok(1.0)

expect test_write("level", [QtValue.float(0.25)]).map_ok(|s| s.level) == Ok(0.25)

expect test_write("dtr", [QtValue.bool(Bool.True)]).map_ok(|s| (s.dtr, s.baud)) == Ok((Bool.True, 9600))

# A record as a whole, its fields in any order.
expect test_write("serial", [QtValue.record_start, QtValue.field("speed"), QtValue.int(2), QtValue.field("port"), QtValue.str("COM3"), QtValue.end]).map_ok(|s| s.serial) == Ok({ port: "COM3", speed: 2 })

# The wrong type, a number too big, a record without a field, a prop no setter has.
expect test_write("baud", [QtValue.str("fast")]) == Err("{\"=baud\":\"fast\"}")

expect test_write("stops", [QtValue.int(300)]).is_err()

expect test_write("parity", [QtValue.str("Mark")]).is_err()

expect test_write("serial", [QtValue.record_start, QtValue.field("port"), QtValue.str("COM3"), QtValue.end]).is_err()

expect test_write("open", [QtValue.bool(Bool.True)]).is_err()

# Several setters: each takes its own props.
expect {
	builder = test_setters({}).with_setters_for(|model| { open: model.open }, |model, { open }| { ..model, open })
	ran : QtObject.Ran(TestDevice, [NoSignals], [])
	ran = QtObject.write(builder.setters, test_device, "open", [QtValue.bool(Bool.True)], [])
	match ran {
		Done(state, _) => state.open
		_ => Bool.False
	}
}

# The whole state stored: an identity lens.
expect {
	builder = QtObject.named("Todo", "/todo").with_setters_for(|todo| todo, |_, todo| todo)
	ran : QtObject.Ran({ title : Str, done : Bool }, [NoSignals], [])
	ran = QtObject.write(builder.setters, { title: "a", done: Bool.False }, "done", [QtValue.bool(Bool.True)], [])
	match ran {
		Done(todo, _) => todo == { title: "a", done: Bool.True } and QtValue.render(QtObject.Part.merge(builder.parts_of(todo), todo)) == "{\"done\":true,\"title\":\"a\"}"
		_ => Bool.False
	}
}

# `with_public_props` first, once: after a builder that adds props it would drop
# them, and the app stops at start with this.
TestForm : { name : Str, items : List(I64) }

test_form : {} -> QtObject(TestForm, QtObject.Whole(TestForm), [NoSlots], [NoSignals], [], [])
test_form = |{}| QtObject.named("Form", "/form")

expect {
	first = test_form({}).with_public_props(|m| { name: m.name }).with_computed(|m| m.items, |items| { count: items.len() })
	late = test_form({}).with_computed(|m| m.items, |items| { count: items.len() }).with_public_props(|m| { name: m.name })
	twice = test_form({}).with_public_props(|m| { name: m.name }).with_public_props(|m| { name: m.name })
	first.problems.is_empty()
	and first.labels == ["with_public_props", "with_computed"]
	and late.problems == ["with_computed comes before with_public_props, which drops its props: use with_public_props first, once"]
	and twice.problems.len() == 1
}

# The whole state is the props until a builder names some.
expect {
	state = { name: "a", items: [] }
	whole = test_form({})
	whole.labels.is_empty() and QtValue.render(QtObject.Part.merge(whole.parts_of(state), state)) == "{\"items\":[],\"name\":\"a\"}"
}

# `with_more_props`: every field of the state, plus the extras, and more parts
# after it.
expect {
	state = { name: "a", items: [1, 2] }
	more = test_form({}).with_more_props(|m| { count: m.items.len() }).with_computed(|m| m.name, |name| { shout: "${name}!" })
	parts = more.parts_of(state)
	QtValue.render(QtObject.Part.merge(parts, state)) == "{\"items\":[1,2],\"name\":\"a\",\"count\":2,\"shout\":\"a!\"}"
	and more.labels == ["with_more_props", "with_computed"]
	and more.problems.is_empty()
	and QtObject.Part.advance(parts, { ..state, items: [1, 2, 3] }).changes == [QtValue.node(QtValue.kind_field, "", 0), QtValue.node(QtValue.kind_splice, "", 2), QtValue.int(0), QtValue.list_start, QtValue.int(3), QtValue.end, QtValue.node(QtValue.kind_field, "", 2), QtValue.int(3)]
}

# `with_more_props` first, once, like `with_public_props`.
expect {
	late = test_form({}).with_computed(|m| m.items, |items| { count: items.len() }).with_more_props(|m| { size: m.items.len() })
	late.problems == ["with_computed comes before with_more_props, which drops its props: use with_more_props first, once"]
}


# `creates` after `handle_errors` or `recover`: those set the errors that are
# left, which is the kinds' type too. Before one the kinds would be dropped,
# and the app stops at start with this.
test_made_kind = QtObject.create_many(QtObject.kind(Made), "/made").with_slots(|{ state, .. }, slot| match slot { Grow => Ok(({ size: state.size + 1.U64 }, [])) })

test_maker_object =
	QtObject.create(QtObject.address(Maker), "/maker").with_slots(
		|{ state, .. }, slot|
			match slot {
				Count => if state.count > 9.U64 { Err(Full) } else { Ok(({ count: state.count + 1 }, [])) }
			},
	)

# A builder that is never registered or made has no props for its `Changed`
# (`init`, `new` and `creates` give it them): `new` does it here.
test_maker_new = QtObject.new(test_maker_object, { count: 0 })

expect {
	early = test_maker_object.creates(test_made_kind).recover(|state, err| match err { Full => Ok(state) })
	late = test_maker_object.handle_errors(|_, err| match err { Full => Ok({}) }).creates(test_made_kind)
	early.problems == ["creates comes before recover, which drops the kinds: use creates and creates_with after recover"]
	and early.kinds.is_empty()
	and late.problems.is_empty()
	and late.kinds.map(|kind| kind.object) == ["Made"]
}

# An object prop that may be none takes what QML writes: an object, or null.
expect {
	builder = QtObject.named("Shelf", "/shelf").with_setters_for(|shelf| shelf, |_, shelf| shelf)
	book : Slots.Address([Toggle], _)
	book = { object: "Book", path: Slots.path_to(7), never: [] }
	chosen : QtObject.Ran({ selected : [None, Some(Slots.Address([Toggle], _))] }, [NoSignals], [])
	chosen = QtObject.write(builder.setters, { selected: None }, "selected", QtValue.encode(book), [])
	cleared : QtObject.Ran({ selected : [None, Some(Slots.Address([Toggle], _))] }, [NoSignals], [])
	cleared = QtObject.write(builder.setters, { selected: Some(book) }, "selected", [QtValue.null], [])
	wrong : QtObject.Ran({ selected : [None, Some(Slots.Address([Toggle], _))] }, [NoSignals], [])
	wrong = QtObject.write(builder.setters, { selected: None }, "selected", [QtValue.int(3)], [])
	match (chosen, cleared, wrong) {
		(Done(a, _), Done(b, _), Bad(c, _)) => a.selected == Some(book) and b.selected == None and c.selected == None
		_ => Bool.False
	}
}
