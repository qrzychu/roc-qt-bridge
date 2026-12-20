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
	## (rendered as JSON-like text, only when there is an error), a logger, and
	## `slots.send!` to pass things back to any object. It has no
	## slots of its own, so `slots.trigger!` can't be called.
	ErrorContext : { object : Str, message : Str, logger : Logger, slots : Slots([]) }

	new : {} -> QApp(err)
	new = |{}| { qml: "", entities: [], registrations: [] }

	register : QApp(err), QtObject.Registration(err) -> QApp(err)
	register = |qapp, registration| { ..qapp, registrations: qapp.registrations.append(registration) }

	load_qml : QApp(err), Str -> QApp(err)
	load_qml = |qapp, path| { ..qapp, qml: path }

	## Last stop for errors no object's `handle_errors` or `recover` handled, of the objects
	## registered before it. `err` is the union of all of them, so a `match`
	## without a wildcard must cover every error any slot can return.
	handle_errors : QApp(err), (ErrorContext, err => {}) -> QApp(_none)
	handle_errors = |qapp, handler| {
		qml: qapp.qml,
		entities: qapp.entities.concat(qapp.registrations.map(|registration| QApp.erase(registration, handler))),
		registrations: [],
	}

	## Erase the types; this is what the platform hands to the host.
	run : QApp([]) -> { qml : Str, entities : List(Entity) }
	run = |qapp| {
		qml: qapp.qml,
		entities: qapp.entities.concat(qapp.registrations.map(|registration| QApp.erase(registration, |_, _| {}))),
	}

	erase : QtObject.Registration(err), (ErrorContext, err => {}) -> Entity
	erase = |registration, on_error!| {
		# The entity's `invoke!` has only the registration's `invoke!`, not the whole
		# registration: its other functions hold the state too, and what holds the
		# state during a call makes the handler change a copy of it.
		object = registration.object
		run! = registration.invoke!
		restore = registration.restore
		{
			object,
			uri: registration.uri,
			properties: registration.properties,
			writes: registration.writes,
			parts: registration.parts,
			problems: registration.problems,
			many: registration.many,
			snapshot: registration.snapshot,
			restore: |nodes| restore(nodes).map_ok(|restored| QApp.erase(restored, on_error!)),
			invoke!: |message| {
				result = run!(message)
				if !result.unhandled.is_empty() {
					ctx = {
						object,
						message: QtValue.render(message),
						logger: Logger.for_object(object),
						slots: Slots.for_address({ object, path: [] }),
					}
					result.unhandled.for_each!(|error| on_error!(ctx, error))
				}
				{ entity: QApp.erase(result.registration, on_error!), changes: result.changes, signals: result.signals }
			},
		}
	}
}
