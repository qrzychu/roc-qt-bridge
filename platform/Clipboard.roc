import QtValue
import Service
import Slots

## The text on the system's clipboard.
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
	watch! : Slots.Address([ClipboardChanged({ id : U64, answer : Str }), ..others]), U64 => {}
	watch! = |address, id|
		Service.start!({ service: "clipboard", object: address.object, path: address.path, tag: "ClipboardChanged", id, request: [] })

	unwatch! : U64 => {}
	unwatch! = |id| Service.stop!("clipboard", id)
}
