import Entity
import Logger
import QtValue
import Slots

## Builder for one QObject. Its types are inferred; annotate them to lock them
## in. Only the state should have a type of its own (`initial : Model`), because
## Roc makes a bare `0` a `Dec`, which the state can't hold:
##
## - `state`  : the model; from the handler and the value given to `init`
## - `props`  : what QML sees; the whole `state` unless `with_public_props` is used
## - `msg`    : the object's slots, one tag per slot carrying its message
##              (`[Update([Inc, Dec]), Save]`); from the `match` in `with_slots`
## - `objs`   : the objects and messages sent with `slots.trigger_other!`. When
##              it is inferred, the compiler can't tell a misspelled object from
##              a real one; `roc-qt` checks it on every build.
## - `signal` : every signal the handler emits, and `NoSignals`, which is never
##              sent: it gives the type a tag when there are no signals
## - `err`    : every error the handler returns, plus `BadMessage`
QtObject(state, props, msg, objs, signal, err) := {
	object : Str,
	uri : Str,
	public : state -> props,
	signal_specs : List(Entity.SignalSpec),
	write_specs : List(Entity.WriteSpec),
	examples : List(state),
	run! : { state : state, logger : Logger, slots : Slots(msg, objs) }, List(QtValue.Node) => Try((state, List(signal)), err),
	on_error! : { state : state, logger : Logger, slots : Slots(msg, objs) }, err => Try({}, err),
}.{

	## A registered object with its state captured in closures. `err` is shared
	## by every object in the app, so it accumulates all their unhandled errors
	## for `QApp.handle_errors`. `QApp.run` erases it into an `Entity`.
	Registration(objs, err) := {
		object : Str,
		uri : Str,
		properties : List(QtValue.Node),
		signals : List(Entity.SignalSpec),
		writes : List(Entity.WriteSpec),

		## The public props of the `with_example` state; `[]` without one.
		example : {} -> List(QtValue.Node),
		invoke! : List(QtValue.Node) => { registration : Registration(objs, err), signals : List(QtValue.Node), unhandled : List(err) },

		## The whole state (not just the public props), for hot reload.
		snapshot : {} -> List(QtValue.Node),

		## The same object with a state parsed from another build's snapshot.
		restore : List(QtValue.Node) -> Try(Registration(objs, err), [InvalidQtValue]),
	}

	create : self, Str -> QtObject(state, state, msg, objs, [NoSignals, ..signal], [BadMessage(Str), ..err])
		where [self.QtValue.Encodable([])]
	create = |object, uri| {
		object: Slots.tag_name(object),
		uri: uri,
		public: |state| state,
		signal_specs: [],
		write_specs: [],
		examples: [],
		run!: |_, message| Err(BadMessage(QtValue.render(message))),
		on_error!: |_, e| Err(e),
	}

	## Choose what QML sees. Every top-level field of the result becomes a
	## Q_PROPERTY with a NOTIFY signal; anything not returned stays private.
	with_public_props : QtObject(state, _old, msg, objs, signal, err), (state -> props) -> QtObject(state, props, msg, objs, signal, err)
	with_public_props = |builder, project| {
		object: builder.object,
		uri: builder.uri,
		public: project,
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
	with_example : QtObject(state, props, msg, objs, signal, err), state -> QtObject(state, props, msg, objs, signal, err)
	with_example = |builder, state| { ..builder, examples: [state] }

	## Declare the object's QML signals with one example value per tag:
	## `.with_signals([CounterAtZero, Saved({ count: 0 })])`. Roc can't list a
	## union's tags, but it can encode values, so the examples give the host
	## each signal's name and payload count (`counterAtZero()`,
	## `saved(payload)`). They also fix the signal type: the handler can only
	## emit these tags. Without this, every signal is emitted through the
	## generic `rocSignal(name, payload)`.
	with_signals : QtObject(state, props, msg, objs, signal, err), List(signal) -> QtObject(state, props, msg, objs, signal, err)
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
	with_writable : QtObject(state, props, msg, objs, signal, err), List((Str, msg)) -> QtObject(state, props, msg, objs, signal, err)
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
		QtObject(state, props, msg, objs, signal, [BadMessage(Str), ..err]), ({ state : state, logger : Logger, slots : Slots(msg, objs) }, msg => Try((state, List(signal)), [BadMessage(Str), ..err])) -> QtObject(state, props, msg, objs, signal, [BadMessage(Str), ..err])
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
		QtObject(state, props, msg, objs, signal, err), ({ state : state, logger : Logger, slots : Slots(msg, objs) }, err => Try({}, err)) -> QtObject(state, props, msg, objs, signal, err)
	handle_errors = |builder, handler| { ..builder, on_error!: handler }

	## The state must derive `encoder_for` and `parser_for`: records and tag
	## unions do; a nominal type opts in with `encoder_for : _` and
	## `parser_for : _` in its body. Hot reload uses them to carry the state
	## into the new build.
	init : QtObject(state, props, msg, objs, signal, err), [QtSingleton(state)] -> Registration(objs, err)
		where [props.QtValue.Encodable([]), signal.QtValue.Encodable([]), state.QtValue.Encodable([]), state.QtValue.Parseable]
	init = |builder, QtSingleton(initial)| QtObject.registration(builder, initial)

	## What the host sees of `state`: the public projection only, as raw
	## values. The platform diffs it per top-level field after each call and
	## sends the host only the fields that changed.
	properties : QtObject(state, props, msg, objs, signal, err), state -> List(QtValue.Node)
		where [props.QtValue.Encodable([])]
	properties = |builder, state| QtValue.encode((builder.public)(state))

	registration : QtObject(state, props, msg, objs, signal, err), state -> Registration(objs, err)
		where [props.QtValue.Encodable([]), signal.QtValue.Encodable([]), state.QtValue.Encodable([]), state.QtValue.Parseable]
	registration = |builder, state| {
		object: builder.object,
		uri: builder.uri,
		properties: builder.properties(state),
		signals: builder.signal_specs,
		writes: builder.write_specs,
		example: |{}|
			match builder.examples.first() {
				Ok(example) => builder.properties(example)
				Err(_) => []
			},
		snapshot: |{}| QtValue.encode(state),
		restore: |nodes| {
			parsed : Try(state, [InvalidQtValue])
			parsed = QtValue.parse(nodes)
			parsed.map_ok(|restored| QtObject.registration(builder, restored))
		},
		invoke!: |message| {
			ctx = {
				state: state,
				logger: Logger.for_object(builder.object),
				slots: Slots.for_object(builder.object),
			}
			match (builder.run!)(ctx, message) {
				Ok((new_state, signals)) => {
					registration: QtObject.registration(builder, new_state),
					signals: signals.fold([], |nodes, signal| QtValue.encode_into(nodes, signal)),
					unhandled: [],
				}
				Err(e) => {
					unchanged = QtObject.registration(builder, state)
					match (builder.on_error!)(ctx, e) {
						Ok({}) => { registration: unchanged, signals: [], unhandled: [] }
						Err(rest) => { registration: unchanged, signals: [], unhandled: [rest] }
					}
				}
			}
		},
	}
}
