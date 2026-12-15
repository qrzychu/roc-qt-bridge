import Host
import QtValue

## Typed handle for queuing slot calls, given to every handler as `ctx.slots`.
##
## `msg` is this object's slot union (`[Update([Inc, Dec]), Save]`) and `objs`
## every object with its slots (`[Counter([...]), Snackbar([...])]`). A slot
## call is one value: the tag picks the slot, its payload is the message, so
## both are type-checked.
Slots(_msg, _objs) := { object : Str }.{
	for_object : Str -> Slots(msg, objs)
	for_object = |object| { object: object }

	## Queue another call of one of this object's own slots: `slots.trigger!(Save)`.
	trigger! : Slots(msg, objs), msg => {}
		where [msg.QtValue.Encodable([])]
	trigger! = |slots, message| Host.post!(slots.object, QtValue.encode(message))

	## Queue a call on another object:
	## `slots.trigger_other!(Snackbar(ShowInformation({ title: "..." })))`.
	trigger_other! : Slots(msg, objs), objs => {}
		where [objs.QtValue.Encodable([])]
	trigger_other! = |_, target|
		match Slots.route(target) {
			Ok({ object, message }) => Host.post!(object, message)
			Err(NotAnObjectTag) => {}
		}

	## Split `Snackbar(ShowInformation({ title: "hi" }))` into the object name
	## and the message its handler parses. Encoded, the target is
	## `[Tag "Snackbar" 1, Tag "ShowInformation" 1, Record, ...]`: the first
	## node names the object, the rest is the message.
	route : objs -> Try({ object : Str, message : List(QtValue.Node) }, [NotAnObjectTag])
		where [objs.QtValue.Encodable([])]
	route = |target| {
		nodes = QtValue.encode(target)
		match nodes.first() {
			Ok(first) =>
				if first.kind == QtValue.kind_tag and first.int == 1 {
					Ok({ object: first.text, message: nodes.drop_first(1) })
				} else {
					Err(NotAnObjectTag)
				}
			Err(_) => Err(NotAnObjectTag)
		}
	}

	## `Counter` encodes as `[Tag "Counter" 0]`; its name is the Qt name.
	tag_name : tag -> Str where [tag.QtValue.Encodable([])]
	tag_name = |tag|
		match QtValue.encode(tag).first() {
			Ok(first) => first.text
			Err(_) => ""
		}
}
