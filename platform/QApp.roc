import Entity
import Logger
import QtObject
import QtValue
import Slots

## The application: registered objects, the root QML file and the global
## error handler.
##
## - `objs`    : every object's `trigger_other!` targets
## - `err`     : every error any object leaves unhandled, accumulated
## - `handler` : `[NoErrorHandler]` until `handle_errors` is called;
##                 `run` only accepts `[ErrorHandler]`, so it's mandatory
QApp(objs, err, _handler) := {
	qml : Str,
	registrations : List(QtObject.Registration(objs, err)),
	on_error! : ErrorContext(objs), err => {},
}.{

	## What the global handler gets: the object and the message that failed
	## (rendered as JSON-like text, only when there is an error), a logger, and
	## `slots.trigger_other!` to pass things back to any object. It has no
	## slots of its own, so `slots.trigger!` can't be called.
	ErrorContext(objs) : { object : Str, message : Str, logger : Logger, slots : Slots([], objs) }

	new : {} -> QApp(objs, err, [NoErrorHandler])
	new = |{}| { qml: "", registrations: [], on_error!: |_, _| {} }

	register : QApp(objs, err, handler), QtObject.Registration(objs, err) -> QApp(objs, err, handler)
	register = |qapp, registration| { ..qapp, registrations: qapp.registrations.append(registration) }

	load_qml : QApp(objs, err, handler), Str -> QApp(objs, err, handler)
	load_qml = |qapp, path| { ..qapp, qml: path }

	## Last stop for errors no object's `handle_errors` handled. `err` is the
	## union of all of them, so a `match` without a wildcard must cover every
	## error any slot can return.
	handle_errors : QApp(objs, err, _any), (ErrorContext(objs), err => {}) -> QApp(objs, err, [ErrorHandler])
	handle_errors = |qapp, handler| {
		qml: qapp.qml,
		registrations: qapp.registrations,
		on_error!: handler,
	}

	## Erase the types; this is what the platform hands to the host.
	run : QApp(objs, err, [ErrorHandler]) -> { qml : Str, entities : List(Entity) }
	run = |qapp| {
		qml: qapp.qml,
		entities: qapp.registrations.map(|registration| QApp.erase(registration, qapp.on_error!)),
	}

	erase : QtObject.Registration(objs, err), (ErrorContext(objs), err => {}) -> Entity
	erase = |registration, on_error!| {
		object: registration.object,
		uri: registration.uri,
		properties: registration.properties,
		signals: registration.signals,
		writes: registration.writes,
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
					slots: Slots.for_object(registration.object),
				}
				result.unhandled.for_each!(|error| on_error!(ctx, error))
			}
			{ entity: QApp.erase(result.registration, on_error!), signals: result.signals }
		},
	}
}
