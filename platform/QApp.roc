import Entity
import Logger
import QtObject
import QtValue
import Slots

## The application: registered objects, the root QML file and the global
## error handler.
##
## - `err`     : every error any object leaves unhandled, accumulated
## - `handler` : `[NoErrorHandler]` until `handle_errors` is called;
##                 `run` only accepts `[ErrorHandler]`, so it's mandatory
QApp(err, _handler) := {
	qml : Str,
	registrations : List(QtObject.Registration(err)),
	on_error! : ErrorContext, err => {},
}.{

	## What the global handler gets: the object and the message that failed
	## (rendered as JSON-like text, only when there is an error) and a logger.
	## It can pass things back to any object with `address.send!(message)`. Its
	## `slots` are of no object, so `slots.trigger!` can't be called.
	ErrorContext : { object : Str, message : Str, logger : Logger, slots : Slots([]) }

	new : {} -> QApp(err, [NoErrorHandler])
	new = |{}| { qml: "", registrations: [], on_error!: |_, _| {} }

	register : QApp(err, handler), QtObject.Registration(err) -> QApp(err, handler)
	register = |qapp, registration| { ..qapp, registrations: qapp.registrations.append(registration) }

	load_qml : QApp(err, handler), Str -> QApp(err, handler)
	load_qml = |qapp, path| { ..qapp, qml: path }

	## Last stop for errors no object's `handle_errors` handled. `err` is the
	## union of all of them, so a `match` without a wildcard must cover every
	## error any slot can return.
	handle_errors : QApp(err, _any), (ErrorContext, err => {}) -> QApp(err, [ErrorHandler])
	handle_errors = |qapp, handler| {
		qml: qapp.qml,
		registrations: qapp.registrations,
		on_error!: handler,
	}

	## Erase the types; this is what the platform hands to the host.
	run : QApp(err, [ErrorHandler]) -> { qml : Str, entities : List(Entity) }
	run = |qapp| {
		qml: qapp.qml,
		entities: QApp.with_kinds(qapp.registrations).map(|registration| QApp.erase(registration, qapp.on_error!)),
	}

	## The registrations, then the kinds they make (`QtObject.creates`), and the
	## kinds those make, each name once. Of a kind made in several places, the
	## first one whose maker hears of its objects (`creates_with`) is kept.
	with_kinds : List(QtObject.Registration(err)) -> List(QtObject.Registration(err))
	with_kinds = |registrations| {
		var $all = registrations
		var $at = 0
		while $at < $all.len() {
			match $all.get($at) {
				Ok(registration) =>
					for made in registration.kinds {
						match $all.find_first_index(|known| known.object == made.object) {
							Ok(index) =>
								if made.watched and !($all.get(index).map_ok(|known| known.watched) ?? Bool.True) {
									$all = $all.set(index, made) ?? $all
								}
							Err(_) => {
								$all = $all.append(made)
							}
						}
					}
				Err(OutOfBounds) => {}
			}
			$at = $at + 1
		}
		$all
	}

	erase : QtObject.Registration(err), (ErrorContext, err => {}) -> Entity
	erase = |registration, on_error!| {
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
			many: registration.many,
			snapshot: registration.snapshot,
			restore: |nodes| restore(nodes).map_ok(|restored| QApp.erase(restored, on_error!)),
			start!: |{}| QApp.erase(start!({}), on_error!),
			invoke!: |message| {
				result = run!(message)
				if !result.unhandled.is_empty() {
					ctx = {
						object,
						message: QtValue.render(message),
						logger: Logger.for_object(object),
						slots: Slots.for_address({ object, path: [], never: [] }),
					}
					result.unhandled.for_each!(|error| on_error!(ctx, error))
				}
				{ entity: QApp.erase(result.registration, on_error!), changes: result.changes, signals: result.signals }
			},
		}
	}
}

# Kinds: an object that makes objects of a kind says so with `creates`; the app
# then has the kind as well, once, after the objects in `main`, and the kinds
# that kind makes after it.
test_leaf = QtObject.create_many(QtObject.kind(TestLeaf), "/leaf")
	.with_slots(|{ state, .. }, slot| match slot { Grow => Ok(({ ..state, size: state.size + 1.U64 }, [])) })

test_branch = QtObject.create_many(QtObject.kind(TestBranch), "/branch")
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

# A kind made in several places: the one whose maker hears of its objects is
# kept, though it comes later.
expect {
	watching = QtObject.create(QtObject.address(TestWatcher), "/watcher")
		.creates_with(test_leaf, [QtObject.when_changed(|leaf| leaf.size, |size, _| Send(Grew(size)))])
		.with_slots(|{ state, .. }, slot| match slot { Grew(_) => Ok((state, [])) })
	kinds = QApp.with_kinds([test_tree.init(QtSingleton({ count: 0.U64 })), watching.init(QtSingleton({}))])
	kinds.map(|registration| (registration.object, registration.watched)) == [("TestTree", Bool.False), ("TestWatcher", Bool.False), ("TestBranch", Bool.False), ("TestLeaf", Bool.True)]
}
