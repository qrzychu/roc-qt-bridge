import QtValue
import Service
import Slots

## Serial ports and HID devices (USB devices that need no driver of their own).
##
## The part that opens and uses a device was written from the documentation of
## the Windows API and has never been tried with hardware. Only on Windows so far:
## elsewhere `watch!` finds nothing and logs a warning, and `open!` answers
## `Failed(Other(..))`.
Devices := [].{
	## `address` is what `open!` needs: `COM3`, or the path of a HID collection.
	## A number is 0 if Windows doesn't know it; a serial port has no `usage`.
	Device : { address : Str, bus : [Serial, Hid], name : Str, vendor : U16, product : U16, usage_page : U16, usage : U16 }

	## 1.5 stop bits only go with 5 data bits, and 2 only with more.
	SerialSettings : {
		port : Str,
		baud : U32,
		data_bits : U8,
		parity : [NoParity, Odd, Even],
		stop_bits : [One, OnePointFive, Two],
		flow : [NoFlow, RtsCts, XonXoff],
		dtr : Bool,
		rts : Bool,
	}

	Target : [SerialPort(Devices.SerialSettings), HidDevice(Str)]

	## A HID report always starts with the number of the report, 0 if the device
	## has only one, and has the full length the device wants.
	##
	## `Exchange` is `Write` and then `Read`. `Read` waits half a second for a
	## report, or for bytes of a serial port until it is silent for a moment.
	## `Flush` waits until a serial port has sent everything.
	Command : [Exchange(List(U8)), Write(List(U8)), Read, Flush, GetFeature(U8), SetFeature(List(U8))]

	Problem : [NotFound, Busy, Disconnected, InvalidSettings, WrongReportSize, Unsupported, Other(Str)]

	Answer : [Opened, Done, Received(List(U8)), TimedOut, Failed(Devices.Problem)]

	## Send the object at `address` a message `DevicesFound({ id, answer })` with
	## all devices, now and each time one is plugged in or out. This only lists
	## them, and opens none.
	watch! : Slots.Address([DevicesFound({ id : U64, answer : List(Devices.Device) }), ..others], _), U64 => {}
	watch! = |address, id|
		Service.start!({ service: "devices", object: address.object, path: address.path, tag: "DevicesFound", id, request: [QtValue.str("Watch")] })

	## Have `watch!` list them again.
	refresh! : U64 => {}
	refresh! = |id| Service.tell!("devices", id, [QtValue.tag("Refresh", 0)])

	## Open a device, and close what was open with this `id`. The answer is a
	## message `DeviceAnswer({ id, answer })`: `Opened` or `Failed`. Opening a port can
	## restart what is connected to it.
	open! : Slots.Address([DeviceAnswer({ id : U64, answer : Devices.Answer }), ..others], _), U64, Devices.Target => {}
	open! = |address, id, target|
		Service.start!({ service: "devices", object: address.object, path: address.path, tag: "DeviceAnswer", id, request: QtValue.encode(target) })

	## Each command gets one answer, in order. It stays open after a `Failed`.
	run! : U64, Devices.Command => {}
	run! = |id, command| Service.tell!("devices", id, QtValue.encode(command))

	## Close it, or stop `watch!`.
	close! : U64 => {}
	close! = |id| Service.stop!("devices", id)
}
