import QtValue

## What the host sees of a registered object: no type parameters, so objects
## with different state, slot, signal and error types fit in one list.
## Errors never reach the host; `QApp.handle_errors` consumed them.
##
## Props, messages and signals are `QtValue` nodes: raw values the host reads
## and writes directly, never JSON text.
Entity := {
	object : Str,
	uri : Str,

	## Public props, one record; each top-level field is a Q_PROPERTY with
	## NOTIFY, typed from its first value (bool, int, double, string, list
	## model, or a JS value).
	properties : {} -> List(QtValue.Node),


	## Props QML may assign, each sent to the object as the slot `slot(value)`.
	## Always empty from the platform today: the host finds `SetX` slots and
	## `with_setters_for` fields in the types file itself.
	writes : List(Entity.WriteSpec),

	## The builder each part of the props comes from (`with_public_props`,
	## `with_computed`, ...; none for the whole state), and mistakes in the order
	## of the builders: the host names them in its messages, and stops.
	parts : List(Str),
	problems : List(Str),

	## A group of objects (`QtObject.create_many`) instead of one. `properties`
	## and the messages then say which object they are about; see
	## `QtObject.registration_many`.
	many : Bool,

	## Handle one slot call; the argument is the message (`Update(Inc)`, or
	## `{ Update: "Inc" }` / `send("Update", "Inc")` as QML sends it).
	invoke! : List(QtValue.Node) => Invoked,

	## Hot reload: the whole state, and the same object with a state parsed
	## from a snapshot another build of the app took.
	snapshot : {} -> List(QtValue.Node),
	restore : List(QtValue.Node) -> Try(Entity, [InvalidQtValue]),

	## Once when the app starts, not after a hot reload: `QtObject.init!`.
	start! : {} => Entity,
}.{
	## A writable prop and the one-payload slot tag a write is sent as.
	WriteSpec : { prop : Str, slot : Str }

	Invoked : {
		entity : Entity,

		## What changed in `properties`: `Field(index)` nodes, each with its new
		## value, or for a list with the rows that changed (`QtValue.changed_fields`).
		## For a group, which object it is about comes first
		## (`QtObject.registration_many`).
		changes : List(QtValue.Node),

		## The signals, one value after another (`CounterAtZero`, `Saved({...})`).
		signals : List(QtValue.Node),
	}

	## Stands in the app's list for the entity that is handling a call. While it
	## does, the list must not hold that entity: it would hold its state too, and
	## the handler could then only change a copy of it.
	away : {} -> Entity
	away = |{}| {
		object: "",
		uri: "",
		properties: |{}| [],
		writes: [],
		parts: [],
		problems: [],
		many: Bool.False,
		invoke!: |_| { entity: Entity.away({}), changes: [], signals: [] },
		snapshot: |{}| [],
		restore: |_| Err(InvalidQtValue),
		start!: |{}| Entity.away({}),
	}
}
