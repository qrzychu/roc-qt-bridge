import Entity
import Logger
import QtObject
import QtValue
import Slots

## The application: registered objects, the root QML file and the global
## error handler.
##
## `err` is every error any object registered since the last `handle_errors`
## leaves unhandled. `run` takes the app only when that is none, so an error a
## slot can return is a compile error until a handler handles it. An app whose
## slots return no errors needs no `handle_errors`.
QApp(err) := {
	qml : Str,

	# Erased by a `handle_errors`, with its handler.
	entities : List(Entity),
	registrations : List(QtObject.Registration(err)),
}.{

	## What the global handler gets: the object and the message that failed
	## (rendered as JSON-like text, only when there is an error) and a logger.
	## It can pass things back to any object with `outbox.send!(address, message)`.
	ErrorContext : { object : Str, message : Str, logger : Logger, outbox : Slots.Outbox }

	new : {} -> QApp(err)
	new = |{}| { qml: "", entities: [], registrations: [] }

	register : QApp(err), QtObject.Registration(err) -> QApp(err)
	register = |qapp, registration| { ..qapp, registrations: qapp.registrations.append(registration) }

	load_qml : QApp(err), Str -> QApp(err)
	load_qml = |qapp, path| { ..qapp, qml: path }

	## Last stop for errors no object's `handle_errors` or `recover` handled, of the objects
	## registered before it and the kinds they make (`QtObject.creates`). `err`
	## is the union of all of them, so a `match` without a wildcard must cover
	## every error any slot can return, and the platform's own: `Undelivered`, a
	## message to an object of a kind that was gone (`QtObject.Undelivered`).
	handle_errors : QApp([Undelivered(QtObject.Undelivered), ..others]), (ErrorContext, [Undelivered(QtObject.Undelivered), ..others] => {}) -> QApp(after)
	handle_errors = |qapp, handler| {
		qml: qapp.qml,
		entities: QApp.erased(qapp, handler, |ctx, lost| handler(ctx, Undelivered(lost))),
		registrations: [],
	}

	## Erase the types; this is what the platform hands to the host. With no
	## `handle_errors`, a message to an object of a kind that is gone
	## (`QtObject.Undelivered`) is logged (`log_undelivered!`).
	run : QApp([]) -> { qml : Str, entities : List(Entity) }
	run = |qapp| {
		qml: qapp.qml,
		entities: QApp.erased(qapp, |_, _| {}, QApp.log_undelivered!),
	}

	## What `run` does with an `Undelivered`, for the objects no `handle_errors`
	## covers. A `handle_errors` can do the same: `Undelivered(lost) => QApp.log_undelivered!(ctx, lost)`.
	log_undelivered! : ErrorContext, QtObject.Undelivered => {}
	log_undelivered! = |{ logger, .. }, { to, message }|
		logger.log_error!("a message to ${to}, which is gone, was dropped: ${message}")

	## The entities so far, then the objects registered since, erased with
	## `on_error!`, and the kinds they make. A kind that is there already (made
	## by an object registered before an earlier `handle_errors`) stays as it is.
	erased : QApp(err), (ErrorContext, err => {}), (ErrorContext, QtObject.Undelivered => {}) -> List(Entity)
	erased = |qapp, on_error!, on_undelivered!| {
		known = qapp.entities.map(|entity| entity.object)
		qapp.entities.concat(QApp.with_kinds(qapp.registrations).drop_if(|registration| known.contains(registration.object)).map(|registration| QApp.erase(registration, on_error!, on_undelivered!)))
	}

	## The registrations, then the kinds they make (`QtObject.creates`), and the
	## kinds those make, each name once.
	with_kinds : List(QtObject.Registration(err)) -> List(QtObject.Registration(err))
	with_kinds = |registrations| {
		var $all = registrations
		var $at = 0
		while $at < $all.len() {
			match $all.get($at) {
				Ok(registration) =>
					for made in registration.kinds {
						if !$all.any(|known| known.object == made.object) {
							$all = $all.append(made)
						}
					}
				Err(OutOfBounds) => {}
			}
			$at = $at + 1
		}
		$all
	}

	erase : QtObject.Registration(err), (ErrorContext, err => {}), (ErrorContext, QtObject.Undelivered => {}) -> Entity
	erase = |registration, on_error!, on_undelivered!| {
		# The entity's `invoke!` has only the registration's `invoke!`, not the whole
		# registration: its other functions hold the state too, and what holds the
		# state during a call makes the handler change a copy of it.
		object = registration.object
		run! = registration.invoke!
		restore = registration.restore
		start! = registration.start!
		{
			object,
			uri: registration.uri,
			properties: registration.properties,
			writes: registration.writes,
			parts: registration.parts,
			problems: registration.problems,
			many: registration.many,
			creatable: registration.creatable,
			snapshot: registration.snapshot,
			listens: registration.listens,
			restore: |nodes| restore(nodes).map_ok(|restored| QApp.erase(restored, on_error!, on_undelivered!)),
			start!: |services| QApp.erase(start!(if services { Everything } else { ObjectsOnly }), on_error!, on_undelivered!),
			invoke!: |message, told| {
				result = run!(message, told)
				if !result.unhandled.is_empty() or !result.undelivered.is_empty() {
					ctx = {
						object,
						message: QtValue.render(message),
						logger: Logger.for_object(object),
						outbox: Slots.outbox,
					}
					result.unhandled.for_each!(|error| on_error!(ctx, error))
					result.undelivered.for_each!(|lost| on_undelivered!(ctx, lost))
				}
				{ entity: QApp.erase(result.registration, on_error!, on_undelivered!), changes: result.changes, signals: result.signals, changed: result.changed, listens: result.listens }
			},
		}
	}
}

# Kinds: an object that makes objects of a kind says so with `creates`; the app
# then has the kind as well, once, after the objects in `main`, and the kinds
# that kind makes after it.
test_leaf = QtObject.create_many(TestLeaf, "/leaf")
	.with_slots(|{ state, .. }, slot| match slot { Grow => Ok(({ ..state, size: state.size + 1.U64 }, [])) })

test_branch = QtObject.create_many(TestBranch, "/branch")
	.creates(test_leaf)
	.with_slots(|{ state, .. }, slot| match slot { Rename => Ok(({ ..state, name: "renamed" }, [])) })

test_tree = QtObject.create(QtObject.address(TestTree), "/tree")
	.creates(test_branch)
	.creates(test_leaf)
	.with_slots(|{ state, .. }, slot| match slot { Count => Ok(({ ..state, count: state.count + 1.U64 }, [])) })

test_garden = QtObject.create(QtObject.address(TestGarden), "/garden")
	.creates(test_leaf)
	.with_slots(|{ state, .. }, slot| match slot { Water => Ok((state, [])) })

test_app = |{}|
	QApp.new({})
		.register(test_tree.init(QtSingleton({ count: 0.U64 })))
		.register(test_garden.init(QtSingleton({ wet: Bool.False })))
		.load_qml("qml/Main.qml")
		.handle_errors(|_, _| {})
		.run()

expect test_app({}).entities.map(|entity| (entity.object, entity.many)) == [("TestTree", Bool.False), ("TestGarden", Bool.False), ("TestBranch", Bool.True), ("TestLeaf", Bool.True)]

# A kind starts without objects.
expect test_app({}).entities.map(|entity| QtValue.render((entity.properties)({}))) == ["{\"count\":0}", "{\"wet\":false}", "[]", "[]"]

# What `new` gives `create!`: the kind's name and the first state.
expect {
	made = test_leaf.new({ size: 2.U64 })
	made.object == "TestLeaf" and made.state.size == 2
}

# `init!`: until the platform runs its function at the start, the object has
# the first state, which is also where a hot reload takes new fields from.
expect {
	garden = QApp.new({}).register(test_garden.init!(QtSingleton({ wet: Bool.False }), |{ state, .. }| { ..state, wet: Bool.True })).handle_errors(|_, _| {}).run()
	garden.entities.map(|entity| QtValue.render((entity.properties)({}))) == ["{\"wet\":false}", "[]"] and garden.entities.map(|entity| QtValue.render((entity.snapshot)({}))) == ["{\"wet\":false}", "[]"]
}

# `init_with!`: no state until the platform runs its function at the start.
# A hot reload that keeps the state restores it from a snapshot without it.
expect {
	garden = QApp.new({}).register(test_garden.init_with!(|_| { wet: Bool.False })).handle_errors(|_, _| {}).run()
	snapshot = QtValue.encode_state(QtValue.Format.Snapshot, { wet: Bool.True })
	restored = garden.entities.map(|entity| (entity.restore)(snapshot).map_ok(|kept| QtValue.render((kept.properties)({}))))
	garden.entities.map(|entity| QtValue.render((entity.properties)({}))) == ["", "[]"] and restored.first() == Ok(Ok("{\"wet\":true}"))
}

# Objects registered after a `handle_errors`: their kinds come after them, and
# a kind that is there already stays as it is.
expect {
	both = QApp.new({})
		.register(test_tree.init(QtSingleton({ count: 0.U64 })))
		.handle_errors(|_, _| {})
		.register(test_garden.init(QtSingleton({ wet: Bool.False })))
		.handle_errors(|_, _| {})
		.run()
	both.entities.map(|entity| entity.object) == ["TestTree", "TestBranch", "TestLeaf", "TestGarden"]
}

# A kind QML may make objects of: registered by itself (`init_kind`), once
# even when an object `creates` it too, and the host hears that it is one.
test_sprout = QtObject.create_many(TestSprout, "/sprout")
	.creatable_in_qml({ size: 1.U64 })
	.with_slots(|{ state, .. }, slot| match slot { Grow => Ok(({ size: state.size + 1 }, [])) })

test_bed = QtObject.create(QtObject.address(TestBed), "/bed")
	.creates(test_sprout)
	.with_slots(|{ state, .. }, slot| match slot { Dig => Ok((state, [])) })

expect {
	alone = QApp.new({}).register(test_sprout.init_kind()).handle_errors(|_, _| {}).run()
	both = QApp.new({}).register(test_sprout.init_kind()).register(test_bed.init(QtSingleton({ deep: Bool.False }))).handle_errors(|_, _| {}).run()
	alone.entities.map(|entity| (entity.object, entity.many, entity.creatable)) == [("TestSprout", Bool.True, Bool.True)]
	and both.entities.map(|entity| (entity.object, entity.creatable)) == [("TestSprout", Bool.True), ("TestBed", Bool.False)]
}
