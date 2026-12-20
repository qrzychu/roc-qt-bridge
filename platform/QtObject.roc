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
	write_specs : List(Entity.WriteSpec),

	# The kinds of objects the handler makes (`creates`), each as a registration
	# without objects.
	kinds : List(Registration(err)),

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

		computed : (state -> key), (state, key -> props), state, key -> Part(state)
			where [key.is_eq : key, key -> Bool, props.QtValue.Encodable([])]
		computed = |key_of, compute, state, key| {
			nodes = QtValue.encode_with(QtValue.Format.Computed, compute(state, key))
			Part.kept(key_of, compute, key, nodes, QtValue.layout(nodes))
		}

		kept : (state -> key), (state, key -> props), key, List(QtValue.Node), QtValue.Layout -> Part(state)
			where [key.is_eq : key, key -> Bool, props.QtValue.Encodable([])]
		kept = |key_of, compute, key, nodes, layout| {
			nodes: |_| nodes,
			count: layout.len(),
			next: |later, first| {
				new_key = key_of(later)
				if new_key == key {
					{ part: Part.kept(key_of, compute, key, nodes, layout), changes: [] }
				} else {
					new_nodes = QtValue.encode_with(QtValue.Format.Computed, compute(later, new_key))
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

		## Whether this is a kind of objects; see `registration_many`.
		many : Bool,

		## Whether the object that makes these hears of them (`creates_with`).
		watched : Bool,

		## The kinds of objects this one makes (`creates`), without objects.
		## `QApp.run` registers them, and the kinds they make, once each.
		kinds : List(Registration(err)),

		invoke! : List(QtValue.Node) => { registration : Registration(err), changes : List(QtValue.Node), signals : List(QtValue.Node), unhandled : List(err) },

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
	address : tag -> Slots.Address(msg)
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
	kind : tag -> Slots.Kind(state, msg)
		where [tag.QtValue.Encodable([])]
	kind = |tag| { object: Slots.tag_name(tag) }

	create : Slots.Address(msg), Str -> QtObject(state, state, msg, [NoSignals, ..signal], [BadMessage(Str), ..err])
	create = |target, uri| QtObject.named(target.object, uri)

	create_many : Slots.Kind(state, msg), Str -> QtObject(state, state, msg, [NoSignals, ..signal], [BadMessage(Str), ..err])
	create_many = |target, uri| QtObject.named(target.object, uri)

	named : Str, Str -> QtObject(state, state, msg, signal, [BadMessage(Str), ..err])
	named = |object, uri| {
		object,
		uri,
		public: |state| state,
		parts: [],
		kinds: [],
		write_specs: [],
		run!: |ctx, message| Err((ctx.state, BadMessage(QtValue.render(message)))),
		on_error!: |_, e| Err(e),
	}

	## One object of this kind to make, with its first state: give it to
	## `slots.create!`, which makes it.
	new : QtObject(state, props, msg, signal, err), state -> Slots.New(state, msg)
	new = |builder, state| { object: builder.object, state }

	## Say that the handler makes objects of a kind (`slots.create!`). The
	## platform knows the kinds from this, before any of their objects exist,
	## and after a hot reload: Roc can't find them in the handler.
	##
	##     qt_todos = QtObject.create(todos, "/todos")
	##         .creates(qt_todo_item)
	##         .with_slots(...)
	##
	## Unhandled errors of their objects go to `QApp.handle_errors` too.
	creates : QtObject(state, props, msg, signal, err), QtObject(made, made_props, made_msg, made_signal, err) -> QtObject(state, props, msg, signal, err)
		where [made_props.QtValue.Encodable([]), made_signal.QtValue.Encodable([]), made.QtValue.Encodable([StrongHandle]), made.QtValue.Parseable]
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
	creates_with : QtObject(state, props, msg, signal, err), QtObject(made, made_props, made_msg, made_signal, err), List(Watch(made, made_msg, made_signal, msg)) -> QtObject(state, props, msg, signal, err)
		where [msg.QtValue.Encodable([]), made_props.QtValue.Encodable([]), made_signal.QtValue.Encodable([]), made.QtValue.Encodable([StrongHandle]), made.QtValue.Parseable]
	creates_with = |builder, made, watches| {
		watchers = watches.map(|watch| QtObject.erased(builder.object, watch))
		{ ..builder, kinds: builder.kinds.append(QtObject.registration_many(made, watchers, [])) }
	}

	## What the maker of an object hears of it: see `creates_with`. `by` is the
	## maker's slot union.
	Watch(state, msg, signal, by) := {
		key : state -> List(QtValue.Node),
		changed : state, Slots.Address(msg) -> [Send(by), Skip],
		heard : signal, Slots.Address(msg) -> [Send(by), Skip],
	}

	## After every change of the object's state, `key_of` picks a value from the
	## new state. Only when it is another one than after the change before
	## (`==` of its encoding) does `messages_of` run, with the value and the
	## object's address. Nothing for the first state: the maker made it.
	when_changed : (state -> key), (key, Slots.Address(msg) -> [Send(by), Skip]) -> Watch(state, msg, signal, by)
		where [key.QtValue.Encodable([])]
	when_changed = |key_of, messages_of| {
		key: |state| QtValue.encode(key_of(state)),
		changed: |state, sender| messages_of(key_of(state), sender),
		heard: |_, _| Skip,
	}

	## Every signal the object's handler returns, after it has gone to QML.
	listening : (signal, Slots.Address(msg) -> [Send(by), Skip]) -> Watch(state, msg, signal, by)
	listening = |messages_of| { key: |_| [], changed: |_, _| Skip, heard: messages_of }

	## A watch without the maker's slot union: messages as nodes, none for `Skip`.
	Watcher(state, msg, signal) : {
		creator : Str,
		key : state -> List(QtValue.Node),
		changed : state, Slots.Address(msg) -> List(QtValue.Node),
		heard : signal, Slots.Address(msg) -> List(QtValue.Node),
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

	## Choose what QML sees. Every top-level field of the result becomes a
	## Q_PROPERTY with a NOTIFY signal; anything not returned stays private.
	with_public_props : QtObject(state, _old, msg, signal, err), (state -> props) -> QtObject(state, props, msg, signal, err)
	with_public_props = |builder, project| {
		object: builder.object,
		uri: builder.uri,
		public: project,
		parts: [],
		kinds: builder.kinds,
		write_specs: builder.write_specs,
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
		kinds: builder.kinds,
		parts: builder.makers().append(|state| Part.computed(key_of, compute, state, key_of(state))),
		write_specs: builder.write_specs,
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
		kinds: builder.kinds,
		parts: builder.makers().append(|state| Part.rows(list_of, wrap, state)),
		write_specs: builder.write_specs,
		run!: builder.run!,
		on_error!: builder.on_error!,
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
	with_view : QtObject(state, props, msg, signal, err), QtView(state, key, row, out, on), (List(out), QtCache.Info -> more) -> QtObject(state, (props, more), msg, signal, err)
		where [props.QtValue.Encodable([]), on.is_eq : on, on -> Bool, out.QtValue.Encodable([]), more.QtValue.Encodable([])]
	with_view = |builder, defined, wrap| {
		object: builder.object,
		uri: builder.uri,
		public: |state| {
			view = QtView.at(defined, state)
			seen = QtCache.View.begin(view)
			((builder.public)(state), wrap(QtCache.View.shown_rows(view, seen), QtCache.View.info(seen)))
		},
		kinds: builder.kinds,
		parts: builder.makers().append(|state| Part.viewed(|now| QtView.at(defined, now), wrap, state)),
		write_specs: builder.write_specs,
		run!: builder.run!,
		on_error!: builder.on_error!,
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
		where [props.QtValue.Encodable([]), signal.QtValue.Encodable([]), state.QtValue.Encodable([StrongHandle]), state.QtValue.Parseable]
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
	init! : QtObject(state, props, msg, signal, err), [QtSingleton(state)], ({ state : state, logger : Logger, slots : Slots(msg), id : U64 } => state) -> Registration(err)
		where [props.QtValue.Encodable([]), signal.QtValue.Encodable([]), state.QtValue.Encodable([StrongHandle]), state.QtValue.Parseable]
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

	makers : QtObject(state, props, msg, signal, err) -> List(state -> Part(state))
		where [props.QtValue.Encodable([])]
	makers = |builder| if builder.parts.is_empty() { [|state| Part.public(builder.public, state)] } else { builder.parts }

	parts_of : QtObject(state, props, msg, signal, err), state -> List(Part(state))
		where [props.QtValue.Encodable([])]
	parts_of = |builder, state| builder.makers().map(|make| make(state))

	registration : QtObject(state, props, msg, signal, err), state -> Registration(err)
		where [props.QtValue.Encodable([]), signal.QtValue.Encodable([]), state.QtValue.Encodable([StrongHandle]), state.QtValue.Parseable]
	registration = |builder, state| QtObject.registered(builder, state, builder.parts_of(state))

	## `parts`: the props of `state`.
	registered : QtObject(state, props, msg, signal, err), state, List(Part(state)) -> Registration(err)
		where [props.QtValue.Encodable([]), signal.QtValue.Encodable([]), state.QtValue.Encodable([StrongHandle]), state.QtValue.Parseable]
	registered = |builder, state, parts| {
		object: builder.object,
		uri: builder.uri,
		properties: |{}| Part.merge(parts, state),
		writes: builder.write_specs,
		many: Bool.False,
		watched: Bool.False,
		kinds: builder.kinds,
		snapshot: |{}| QtValue.encode_state(QtValue.Format.Snapshot, state),
		restore: |nodes| {
			parsed : Try(state, [InvalidQtValue])
			parsed = QtValue.parse(nodes)
			parsed.map_ok(|restored| QtObject.registration(builder, restored))
		},
		start!: |{}| QtObject.registered(builder, state, parts),
		invoke!: |message| {
			result = builder.call!({ object: builder.object, path: [], never: [] }, 0, state, message)
			next = Part.advance(parts, result.state)
			{
				registration: QtObject.registered(builder, result.state, next.parts),
				changes: next.changes,
				signals: result.signals,
				unhandled: result.unhandled,
			}
		},
	}

	## Run the handlers of one object for one message. `typed`: the signals
	## before they are encoded, for the watches of its maker.
	call! : QtObject(state, props, msg, signal, err), Slots.Address(msg), U64, state, List(QtValue.Node) => { state : state, signals : List(QtValue.Node), typed : List(signal), unhandled : List(err) }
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
				typed: signals,
				unhandled: [],
			}
			Err((kept, e)) =>
				match (builder.on_error!)({ state: kept, id, logger, slots }, e) {
					Ok({}) => { state: kept, signals: [], typed: [], unhandled: [] }
					Err(rest) => { state: kept, signals: [], typed: [], unhandled: [rest] }
				}
		}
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
	registration_many : QtObject(state, props, msg, signal, err), List(Watcher(state, msg, signal)), List({ id : U64, by : Str, state : state }) -> Registration(err)
		where [props.QtValue.Encodable([]), signal.QtValue.Encodable([]), state.QtValue.Encodable([StrongHandle]), state.QtValue.Parseable]
	registration_many = |builder, watchers, members|
		QtObject.registered_many(builder, watchers, members.map(|{ id, by, state }| { id, by, live: Live(QtObject.alive(builder, watchers, by, state)) }))

	## One object of a group. `by`: the address of the object that made it, as
	## text (`Slots.text_of`). `parts`: the props of its state. `keys`: what
	## the watches of its maker picked from the state, encoded. `Away` while
	## its handler runs: the group must not hold the state then, or the handler
	## could only change a copy of it.
	Member(state) : { id : U64, by : Str, live : [Live(Live(state)), Away] }

	Live(state) : { state : state, parts : List(Part(state)), keys : List(List(QtValue.Node)) }

	alive : QtObject(state, props, msg, signal, err), List(Watcher(state, msg, signal)), Str, state -> Live(state)
		where [props.QtValue.Encodable([])]
	alive = |builder, watchers, by, state| {
		state,
		parts: builder.parts_of(state),
		keys: QtObject.watchers_of(watchers, by).map(|watcher| (watcher.key)(state)),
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
	tell! : List(Watcher(state, msg, signal)), Str, Slots.Address(msg), List(List(QtValue.Node)), state, List(signal) => List(List(QtValue.Node))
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

	registered_many : QtObject(state, props, msg, signal, err), List(Watcher(state, msg, signal)), List(Member(state)) -> Registration(err)
		where [props.QtValue.Encodable([]), signal.QtValue.Encodable([]), state.QtValue.Encodable([StrongHandle]), state.QtValue.Parseable]
	registered_many = |builder, watchers, members| {
		object: builder.object,
		uri: builder.uri,
		properties: |{}| QtObject.by_id(members, Bool.False, |live| Part.merge(live.parts, live.state)),
		writes: builder.write_specs,
		many: Bool.True,
		watched: !watchers.is_empty(),
		kinds: builder.kinds,
		snapshot: |{}| QtObject.by_id(members, Bool.True, |live| QtValue.encode_state(QtValue.Format.Snapshot, live.state)),
		restore: |nodes| QtObject.parse_members(nodes, 1, []).map_ok(|restored| QtObject.registration_many(builder, watchers, restored)),
		start!: |{}| QtObject.registered_many(builder, watchers, members),
		invoke!: |message| {
			head = message.first() ?? QtValue.null
			made_by = message.get(1) ?? QtValue.null
			id = made_by.int.to_u64_wrap()
			about = |what| [QtValue.tag(what, 0), QtValue.int(id.to_i64_wrap())]
			body = message.drop_first(2)

			# Made where it is needed, not up here: it would hold `members`, and the
			# list could then not be changed where it is.
			same = |all| { registration: QtObject.registered_many(builder, watchers, all), changes: [], signals: [], unhandled: [] }
			match members.find_first_index(|member| member.id == id) {
				Ok(row) =>
					if head.text == "At" {
						match members.replace(row, { id, by: "", live: Away }) {
							Ok({ list, prev }) =>
								match prev.live {
									Live({ state, parts, keys }) => {
										sender = { object: builder.object, path: Slots.path_to(id), never: [] }
										result = builder.call!(sender, id, state, body)
										next = Part.advance(parts, result.state)
										told = QtObject.tell!(watchers, prev.by, sender, keys, result.state, result.typed)
										{
											registration: QtObject.registered_many(builder, watchers, QtObject.put_member(list, row, { id, by: prev.by, live: Live({ state: result.state, parts: next.parts, keys: told }) })),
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
						{ registration: QtObject.registered_many(builder, watchers, members.drop_at(row)), changes: about("Removed"), signals: [], unhandled: [] }
					} else {
						same(members)
					}
				Err(_) =>
					if head.text == "Create" {
						parsed : Try(state, [InvalidQtValue])
						parsed = QtValue.parse(body)
						match parsed {
							Ok(state) => {
								first = QtObject.alive(builder, watchers, made_by.text, state)
								changes = about("Created").concat(Part.merge(first.parts, state))
								{ registration: QtObject.registered_many(builder, watchers, members.append({ id, by: made_by.text, live: Live(first) })), changes, signals: [], unhandled: [] }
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

test_sender : Slots.Address([Toggle])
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
