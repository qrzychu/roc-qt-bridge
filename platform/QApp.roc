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
	## (rendered as JSON-like text, only when there is an error), a logger, and
	## `slots.send!` to pass things back to any object. It has no
	## slots of its own, so `slots.trigger!` can't be called.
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
		entities: qapp.registrations.map(|registration| QApp.erase(registration, qapp.on_error!)),
	}

	erase : QtObject.Registration(err), (ErrorContext, err => {}) -> Entity
	erase = |registration, on_error!| {
		object: registration.object,
		uri: registration.uri,
		properties: registration.properties,
		signals: registration.signals,
		writes: registration.writes,
		many: registration.many,
		types: registration.types,
		example: registration.example,
		snapshot: registration.snapshot,
		restore: |nodes| (registration.restore)(nodes).map_ok(|restored| QApp.erase(restored, on_error!)),
		invoke!: |message| {
			result = (registration.invoke!)(message)
			if !result.unhandled.is_empty() {
				ctx = {
					object: registration.object,
					message: QtValue.render(message),
					logger: Logger.for_object(registration.object),
					slots: Slots.for_address({ object: registration.object, path: [] }),
				}
				result.unhandled.for_each!(|error| on_error!(ctx, error))
			}
			{ entity: QApp.erase(result.registration, on_error!), changes: result.changes, signals: result.signals }
		},
	}
}
