app [main] { pf: platform "../../platform/main.roc" }

import pf.QtObject
import pf.QtValue
import pf.QApp
import Lock

# The state of `Door` holds a `Lock`, an opaque type from Lock.roc. This file
# only calls its functions: `model.lock.pin` would not compile here, and
# neither would building a `Lock` that is already open. So the rules in
# Lock.roc are the only way the door opens, whatever a slot does.
door = QtObject.address(Door)

# DoorModel : { lock : Lock, note : Str }

## What the props say about the lock: QML gets text and a count, never the PIN.
status_text = |lock|
	match lock.status() {
		Open => "Open"
		Closed(_) => "Closed"
		Blocked => "Blocked"
	}

tries_left = |lock|
	match lock.status() {
		Closed(tries) => tries
		Open | Blocked => 0
	}

update = |model, slot|
	match slot {
		TryPin(pin) => {
			lock = model.lock.enter(pin)
			note = match lock.status() {
				Open => ""
				Closed(_) => "Wrong PIN"
				Blocked => "Too many wrong PINs"
			}
			{ lock, note }
		}
		Close => { lock: model.lock.close(), note: "" }
		ChangePin(pin) =>
			match model.lock.change_pin(pin) {
				Ok(lock) => { lock, note: "PIN changed" }
				Err(Closed) => { ..model, note: "Open the lock first" }
				Err(BadPin) => { ..model, note: "A PIN is 4 to 8 digits" }
			}
	}

qt_door = QtObject.create(door, "/door")
	.with_public_props(|model| { status: status_text(model.lock), tries_left: tries_left(model.lock), note: model.note })
	.with_update(update)

initial = { lock: Lock.new("1234"), note: "" }

main = |{}|
	QApp.new({})
		.register(qt_door.init(QtSingleton(initial)))
		.load_qml("qml/Main.qml")
		.run()

expect status_text(update(initial, TryPin("1234")).lock) == "Open"
expect update(initial, TryPin("0000")).note == "Wrong PIN"
expect tries_left(update(initial, TryPin("0000")).lock) == 2
expect update(initial, ChangePin("5678")).note == "Open the lock first"

# What hot reload does with the state: the platform encodes it for a snapshot
# and parses it back in the new build. The derived codecs of `Lock` carry its
# hidden fields across, so a lock that had a wrong try still has two left.
expect {
	model = update(initial, TryPin("0000"))
	QtValue.parse(QtValue.encode_state(QtValue.Format.Snapshot, model)) == Ok(model)
}
