import QtValue
import Service
import Slots

## Programs in a Windows pseudoconsole, like a shell in a terminal. They run as
## the user, with all the rights of the user. Only on Windows so far: elsewhere
## `start!` answers `Failed`.
##
## What such a program starts ends with it: when it ends itself, with `stop!`,
## and with the app, also if the app crashes.
Pty := [].{
	## A `program` without a folder is looked up on PATH. `folder` is where it
	## starts; `""` is the user's own folder.
	Start : { program : Str, arguments : List(Str), folder : Str, columns : U64, rows : U64 }

	## `Output` is what the program shows: text with escape sequences in it, which
	## can be cut off anywhere and go on in the next one. After `Exited` (with the
	## exit code), `NotFound` and `Failed` nothing more comes.
	Event : [Started, Output(Str), Exited(I64), NotFound, Failed(Str)]

	## Start a program. What happens comes as messages `PtyEvent({ id, answer })`
	## to the object at `address`. One with the same `id` is stopped first.
	start! : Slots.Address([PtyEvent({ id : U64, answer : Pty.Event }), ..others], _), U64, Pty.Start => {}
	start! = |address, id, request|
		Service.start!({ service: "pty", object: address.object, path: address.path, tag: "PtyEvent", id, request: QtValue.encode(request) })

	## What the keyboard would send: `"\r"` is Enter, `"\u(3)"` Ctrl+C.
	write! : U64, Str => {}
	write! = |id, text| Service.tell!("pty", id, [QtValue.tag("Write", 1), QtValue.str(text)])

	## Tell the program that its window has another size.
	resize! : U64, { columns : U64, rows : U64 } => {}
	resize! = |id, size| Service.tell!("pty", id, [QtValue.tag("Resize", 1)].concat(QtValue.encode(size)))

	## End the program at once. Its last output and `Exited` still come.
	kill! : U64 => {}
	kill! = |id| Service.tell!("pty", id, [QtValue.tag("Kill", 0)])

	## End it at once, and send no more messages.
	stop! : U64 => {}
	stop! = |id| Service.stop!("pty", id)
}
