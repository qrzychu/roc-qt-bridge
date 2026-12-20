import QtValue
import Service
import Slots

## What is on the system's clipboard.
Clipboard := [].{
	read! : {} => Str
	read! = |{}| {
		parsed : Try(Str, [InvalidQtValue])
		parsed = QtValue.parse(Service.call!("clipboard", [QtValue.str("read")]))
		parsed ?? ""
	}

	write! : Str => {}
	write! = |text| {
		_ = Service.call!("clipboard", [QtValue.tag("write", 1), QtValue.str(text)])
		{}
	}

	## From now on, send the object at `address` a message
	## `ClipboardChanged({ id, answer })` with every new text.
	watch! : Slots.Address([ClipboardChanged({ id : U64, answer : Str }), ..others], _), U64 => {}
	watch! = |address, id|
		Service.start!({ service: "clipboard", object: address.object, path: address.path, tag: "ClipboardChanged", id, request: [] })

	## Something that was copied.
	##
	## - `Image` is a `data:` URL, which QML's `Image` can show.
	## - `Private`: the app it comes from asked clipboard histories to skip it,
	##   as password managers do.
	## - `TooLarge`: text over 1 MiB, or an image over 32 MiB.
	## - `source` is the app it comes from (`"notepad.exe"`), `""` if not known.
	## - `html`: it has formatting. `own`: this app put it there with `write!`.
	Copied : {
		content : [Text(Str), Image(Str), Private, TooLarge, Other],
		html : Bool,
		own : Bool,
		source : Str,
	}

	## Like `watch!`, but for images too: a message `Copied({ id, answer })`
	## each time.
	watch_all! : Slots.Address([Copied({ id : U64, answer : Clipboard.Copied }), ..others], _), U64 => {}
	watch_all! = |address, id|
		Service.start!({ service: "clipboard", object: address.object, path: address.path, tag: "Copied", id, request: [QtValue.str("all")] })

	## Stops either kind.
	unwatch! : U64 => {}
	unwatch! = |id| Service.stop!("clipboard", id)
}
