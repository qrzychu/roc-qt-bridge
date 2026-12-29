import QtValue
import Entity
import Logger

## The platform's entry points, shared by the two platform headers:
## `main.roc` (a static exe for `roc-qt build/run`) and `dev.roc` (a DLL the
## hot-reload dev host loads and swaps). The headers only differ in their
## target, so everything they provide lives here.
Bridge := [].{
	App : { qml : Str, entities : List(Entity) }

	## Static description the host turns into one QMetaObject per object: the
	## properties (a `QtValue` record; its fields name the Q_PROPERTYs, its
	## values type them), the writable props, and `send(...)` invokables. The
	## signals and the row types come from the app's types (`roc.types.json`).
	ObjectInfo : { object : Str, uri : Str, properties : List(QtValue.Node), writes : List(Entity.WriteSpec), parts : List(Str), problems : List(Str), many : Bool, creatable : Bool, listens : List(QtValue.Node) }

	Invoked : {
		qapp : Box(Bridge.App),
		changes : List(QtValue.Node),
		signals : List(QtValue.Node),
		changed : List(QtValue.Node),
		listens : List(QtValue.Node),
	}

	Snapshot : { object : Str, state : List(QtValue.Node) }

	describe : Box(Bridge.App) -> { qml : Str, objects : List(Bridge.ObjectInfo) }
	describe = |boxed| {
		qapp = Box.unbox(boxed)
		{
			qml: qapp.qml,
			objects: qapp.entities.map(
				|entity| {
					object: entity.object,
					uri: entity.uri,
					properties: (entity.properties)({}),
					writes: entity.writes,
					parts: entity.parts,
					problems: entity.problems,
					many: entity.many,
					creatable: entity.creatable,
					listens: (entity.listens)({}),
				},
			),
		}
	}

	## Run one `send(...)` call on object `index`. The message is `QtValue`
	## nodes: built by the host from the QML arguments, or queued by `Host.post!`.
	## Unhandled errors have already gone to the app's `QApp.handle_errors`.
	##
	## `changes` holds only the props that changed, as `PropAt` nodes with
	## the property index, each followed by the new value; the host writes
	## them into its typed properties and emits their NOTIFY signals. Of a list
	## only the rows that changed are there, and of a group only the object that
	## changed. `signals` are the emitted signal values, one after another, in
	## order. `told`: the object the message is for has subscribers, so its
	## `Changed` comes back in `changed` if its props changed.
	invoke! : Box(Bridge.App), U64, List(QtValue.Node), Bool => Bridge.Invoked
	invoke! = |boxed, index, message, told| {
		# The entity is taken out of the app, and of it only `invoke!` is kept, so
		# that nothing but the call names the object's state. The handler can then
		# change the state where it is.
		{ qml, entities } = Box.unbox(boxed)
		match entities.replace(index, Entity.away({})) {
			Ok({ list, prev }) => {
				{ invoke!: run!, .. } = prev
				result = run!(message, told)
				{
					qapp: Box.box({ qml, entities: Bridge.put_back(list, index, result.entity) }),
					changes: result.changes,
					signals: result.signals,
					changed: result.changed,
					listens: result.listens,
				}
			}
			Err(OutOfBounds) => {
				# A host bug, not an app error: the host only knows registered indices.
				Logger.for_object("").log_error!("unknown object index ${index.to_str()}")
				{
					qapp: Box.box({ qml, entities }),
					changes: [],
					signals: [],
					changed: [],
					listens: [],
				}
			}
		}
	}

	## The functions of `QtObject.init_with!` and `init!`, in the order of the
	## registrations, before the host reads the props, so QML sees what they
	## return. `services`: when the app starts, or a hot reload starts the state
	## fresh. Without it only those of `init_with!` run, which only make objects:
	## for the new fields of a hot reload (the fresh build's state), and for the
	## types-only run. An object that has started gives itself back.
	start! : Box(Bridge.App), Bool => Box(Bridge.App)
	start! = |boxed, services| {
		{ qml, entities } = Box.unbox(boxed)
		var $started = []
		for entity in entities {
			$started = $started.append((entity.start!)(services))
		}
		Box.box({ qml, entities: $started })
	}

	put_back : List(Entity), U64, Entity -> List(Entity)
	put_back = |entities, index, entity|
		match entities.set(index, entity) {
			Ok(all) => all
			Err(OutOfBounds) => entities
		}

	## Hot reload, step 1 (old build): every object's whole state.
	snapshot : Box(Bridge.App) -> List(Bridge.Snapshot)
	snapshot = |boxed| Box.unbox(boxed).entities.map(|entity| { object: entity.object, state: (entity.snapshot)({}) })

	## Hot reload, the last step (old build): frees the app, with all its state and
	## functions, so that nothing points into the old build any more.
	drop : Box(Bridge.App) -> {}
	drop = |_| {}

	## Hot reload, step 2 (new build, freshly initialised): parse the old build's
	## snapshots into the new state types. All or nothing: if every object has a
	## snapshot and every snapshot parses, the state survives (`restored`);
	## otherwise the fresh app is kept, as after a restart.
	restore : Box(Bridge.App), List(Bridge.Snapshot) -> { qapp : Box(Bridge.App), restored : Bool }
	restore = |boxed, snapshots| {
		qapp = Box.unbox(boxed)
		attempt = qapp.entities.map_try(
			|entity| {
				old = snapshots.find_first(|s| s.object == entity.object)?
				(entity.restore)(old.state)
			},
		)
		match attempt {
			Ok(entities) => { qapp: Box.box({ ..qapp, entities }), restored: Bool.True }
			Err(_) => { qapp: Box.box(qapp), restored: Bool.False }
		}
	}
}
