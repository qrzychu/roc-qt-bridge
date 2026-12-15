app [main] { pf: platform "../../../platform/main.roc" }

import pf.Devices
import pf.QApp
import pf.QtObject
import Protocol
import Simulation

# roc-native-windows' device configurator on Qt. It finds serial ports and HID
# devices, and talks to one of them. Unless the user asks for the real ones, all
# devices are simulated (Simulation.roc).

configurator = QtObject.address(Configurator)

# What `Devices` runs for this app.
watch_id = 1.U64

connection_id = 2.U64

## The only HID devices this app opens. Put the numbers of your own device
## here. This protects against picking a wrong one, like the keyboard.
allowed_hid = { vendor: 0x1209, product: 0x0001, usage_page: 0xFF00 }

allowed : Devices.Device -> Bool
allowed = |device| device.bus == Serial or (device.vendor == allowed_hid.vendor and device.product == allowed_hid.product and device.usage_page == allowed_hid.usage_page)

Target : [NoTarget, EchoDevice, Picked(Devices.Device)]

Connection : [Offline, Simulated(Simulation.State), Real]

Busy : [Idle, Opening, Running(Devices.Command)]

Traffic : { number : U64, side : Str, count : U64, hex : Str, ascii : Str }

Model : {
	# The real devices, if they are listed, and the simulated ones that are
	# not plugged in.
	real : Bool,
	found : List(Devices.Device),
	unplugged : List(Str),
	badge : Str,
	target : Target,
	connection : Connection,
	busy : Busy,
	listening : Bool,
	status : Str,
	problem : Str,
	saved : Str,
	baud : Str,
	bits : Str,
	parity : Str,
	stops : Str,
	flow : Str,
	dtr : Bool,
	rts : Bool,
	format : Str,
	payload : Str,
	feature : Str,
	# The newest row first. `frames` counts all there were.
	frames : U64,
	rows : List(Traffic),
	selected : U64,
}

initial : Model
initial = {
	real: Bool.False,
	found: [],
	unplugged: [],
	badge: "Ready",
	target: EchoDevice,
	connection: Offline,
	busy: Idle,
	listening: Bool.False,
	status: "Apply the settings to connect. The echo device needs no hardware.",
	problem: "",
	saved: "",
	baud: "115200",
	bits: "8",
	parity: "None",
	stops: "1",
	flow: "None",
	dtr: Bool.True,
	rts: Bool.False,
	format: "ASCII",
	payload: "PING",
	feature: "01 00 00 00",
	frames: 0,
	rows: [],
	selected: 0,
}

## The simulated devices, or the real ones.
available : Model -> List(Devices.Device)
available = |model| {
	if model.real { model.found } else { Simulation.devices.map(|d| d.device).drop_if(|d| List.contains(model.unplugged, d.address)) }
}

find_device : Model, Str -> Try(Devices.Device, [NotFound])
find_device = |model, address| available(model).find_first(|device| device.address == address)

is_online : Model -> Bool
is_online = |model| model.connection != Offline and model.busy == Idle

## After the list changed: a device that is gone is also no longer connected.
with_devices : Model, Model -> Model
with_devices = |before, after| {
	old = available(before).map(|d| d.address)
	new = available(after).map(|d| d.address)
	badge =
		if old.any(|address| !List.contains(new, address)) {
			"Removed"
		} else if new.any(|address| !List.contains(old, address)) {
			"Arrived"
		} else {
			"Ready"
		}
	match after.target {
		Picked(device) if !List.contains(new, device.address) => { ..disconnected(after, if before.connection == Offline { "" } else { "Disconnected · Device removed" }), target: NoTarget, badge }
		_ => { ..after, badge }
	}
}

disconnected : Model, Str -> Model
disconnected = |model, problem| { ..model, connection: Offline, busy: Idle, listening: Bool.False, problem, status: "Connection closed" }

explain : Devices.Problem -> Str
explain = |problem|
	match problem {
		NotFound => "Not found · It may have been unplugged."
		Busy => "Busy · Close other applications using this device."
		Disconnected => "Disconnected · Check the cable and reconnect."
		InvalidSettings => "Invalid settings · Check the report ID or framing. 1.5 stop bits need 5 data bits, 2 need more."
		WrongReportSize => "Wrong report size · Include the report ID and all padding."
		Unsupported => "Not supported · This device has no such report."
		Other(message) => message
	}

## With these the connection still works.
is_mistake : Devices.Problem -> Bool
is_mistake = |problem|
	match problem {
		InvalidSettings | WrongReportSize | Unsupported => Bool.True
		_ => Bool.False
	}

append : Model, Str, List(U8) -> Model
append = |model, side, bytes| {
	frames = model.frames + 1
	# Enough to recognise it; a report can have thousands.
	shown = bytes.take_first(32)
	more = if bytes.len() > 32 { "…" } else { "" }
	row = { number: frames, side, count: bytes.len(), hex: "${Protocol.hex(shown)}${more}", ascii: "${Protocol.ascii(shown)}${more}" }
	{ ..model, frames, rows: [row].concat(model.rows.take_first(255)), selected: frames }
}

serial_settings : Model, Str -> Devices.SerialSettings
serial_settings = |model, port| {
	port,
	baud: U32.from_str(model.baud) ?? 0,
	data_bits: U8.from_str(model.bits) ?? 0,
	parity: match model.parity {
		"Odd" => Odd
		"Even" => Even
		_ => NoParity
	},
	stop_bits: match model.stops {
		"1.5" => OnePointFive
		"2" => Two
		_ => One
	},
	flow: match model.flow {
		"RTS/CTS" => RtsCts
		"XON/XOFF" => XonXoff
		_ => NoFlow
	},
	dtr: model.dtr,
	rts: model.rts,
}

## Have the app handle the answer of a simulated device as if it came from a
## real one.
simulate! = |slots, answer| slots.trigger!(DeviceAnswer({ id: connection_id, answer }))

## The state shows that it is opening; the rest comes with the answer.
connect! = |model, slots| {
	closed = close!(model)
	opening = { ..closed, busy: Opening, status: "Connecting…", problem: "" }
	impossible = model.bits == "5" and model.stops == "2" or model.bits != "5" and model.stops == "1.5"
	match model.target {
		NoTarget => closed
		EchoDevice => {
			simulate!(slots, if impossible { Failed(InvalidSettings) } else { Opened })
			{ ..opening, connection: Simulated(Simulation.echo) }
		}
		Picked(device) if !allowed(device) => { ..closed, problem: "NotGranted · Choose a serial port or a HID device that this app allows." }
		Picked(device) if !model.real =>
			match Simulation.open(device.address, { dtr: model.dtr, rts: model.rts }) {
				Ok(state) => {
					simulate!(slots, if device.bus == Serial and impossible { Failed(InvalidSettings) } else { Opened })
					{ ..opening, connection: Simulated(state) }
				}
				Err(problem) => {
					simulate!(slots, Failed(problem))
					opening
				}
			}
		Picked(device) => {
			target = match device.bus {
				Serial => SerialPort(serial_settings(model, device.address))
				Hid => HidDevice(device.address)
			}
			Devices.open!(configurator, connection_id, target)
			{ ..opening, connection: Real }
		}
	}
}

close! = |model| {
	if model.connection == Real {
		Devices.close!(connection_id)
	}
	disconnected(model, "")
}

run! = |model, slots, command| {
	running = { ..model, busy: Running(command), status: "Working…", problem: "" }
	match model.connection {
		_ if model.busy != Idle => model
		Offline => model
		Real => {
			Devices.run!(connection_id, command)
			running
		}
		Simulated(device) => {
			{ state, answer } = Simulation.run(device, command)
			simulate!(slots, answer)
			{ ..running, connection: Simulated(state) }
		}
	}
}

on_answer! = |model, slots, answer| {
	idle = { ..model, busy: Idle }
	# What was sent belongs in the list, unless it failed.
	sent = match (model.busy, answer) {
		(_, Failed(_)) => idle
		(Running(Exchange(bytes)), _) | (Running(Write(bytes)), _) | (Running(SetFeature(bytes)), _) => append(idle, "TX", bytes)
		_ => idle
	}
	next = match answer {
		Opened => { ..sent, status: "Connected · Settings applied" }
		Done => {
			..sent,
			status: match model.busy {
				Running(Flush) => "Output flushed"
				Running(SetFeature(_)) => "Feature report written"
				_ => "Done"
			},
		}
		Received(bytes) => {
			status = "Received ${bytes.len().to_str()} bytes"
			logged = { ..append(sent, "RX", bytes), status }
			if is_get(model.busy) { { ..logged, feature: Protocol.hex(bytes) } } else { logged }
		}
		TimedOut => { ..sent, status: if model.listening { "Listening for input…" } else { "Read timed out · Connection still open" } }
		Failed(problem) =>
			if model.busy != Opening and is_mistake(problem) {
				{ ..sent, problem: explain(problem), status: "Still connected" }
			} else {
				{ ..close!(sent), problem: explain(problem) }
			}
	}
	# A simulated device answers at once, so listening to silence would keep
	# the app busy.
	silent = match (next.connection, answer) {
		(Simulated(_), TimedOut) => Bool.True
		_ => Bool.False
	}
	if next.listening and silent {
		{ ..next, listening: Bool.False, status: "Nothing more to hear" }
	} else if next.listening {
		{ ..run!(next, slots, Read), status: next.status }
	} else {
		next
	}
}

is_get : Busy -> Bool
is_get = |busy|
	match busy {
		Running(GetFeature(_)) => Bool.True
		_ => Bool.False
	}

## Bytes to send, or why they can't be.
payload : Model -> Try(List(U8), Str)
payload = |model| {
	parsed = if model.format == "Hex" { Protocol.parse_hex(model.payload) } else { Protocol.parse_ascii(model.payload) }
	match parsed {
		Ok(bytes) => Ok(bytes)
		Err(NonAscii) => Err("ASCII accepts bytes 00 through 7F. Use Hex for binary data.")
		Err(TooLong) => Err("Commands are limited to 4096 bytes.")
		Err(Empty) => Err("Enter a command first.")
		Err(_) => Err("Enter complete hex pairs such as 50 49 4E 47.")
	}
}

feature! = |model, slots, command_of|
	match Protocol.parse_hex(model.feature) {
		Ok(bytes) => run!(model, slots, command_of(bytes))
		Err(_) => { ..model, problem: "Enter a report ID followed by any data bytes in hex." }
	}

can_listen : Model -> Bool
can_listen = |model|
	match model.connection {
		Offline | Simulated(Echo(_)) => Bool.False
		_ => Bool.True
	}

describe_target : Target -> { title : Str, kind : Str, address : Str }
describe_target = |target|
	match target {
		NoTarget => { title: "Select a device", kind: "", address: "" }
		EchoDevice => { title: "Virtual Echo Device", kind: "echo", address: "" }
		Picked(device) =>
			match device.bus {
				Serial => { title: "Serial · ${device.address}", kind: "serial", address: device.address }
				Hid => { title: "HID · ${device.name}", kind: "hid", address: device.address }
			}
	}

qt_configurator = QtObject.create(configurator, "/devices")
	.with_public_props(
		|model| {
			target = describe_target(model.target)
			{
				devices: available(model).map(
					|device| {
						address: device.address,
						bus: if device.bus == Serial { "COM" } else { "HID" },
						name: if device.name.is_empty() { device.address } else { device.name },
						ids: if device.vendor == 0 { "" } else { "${Protocol.id(device.vendor)}:${Protocol.id(device.product)}" },
						allowed: allowed(device),
					},
				),
				simulated: Simulation.devices.map(|d| { address: d.device.address, name: d.device.name, plugged: !List.contains(model.unplugged, d.device.address) }),
				real: model.real,
				badge: model.badge,
				target: target.title,
				kind: target.kind,
				address: target.address,
				allowed_hid: "${Protocol.id(allowed_hid.vendor)}:${Protocol.id(allowed_hid.product)} on page ${Protocol.id(allowed_hid.usage_page)}",
				offline: model.connection == Offline,
				online: is_online(model),
				can_connect: model.busy == Idle and model.target != NoTarget,
				can_listen: can_listen(model) and (is_online(model) or model.listening),
				listening: model.listening,
				state: if model.busy != Idle { "Active" } else if model.connection == Offline { "Offline" } else { "Connected" },
				status: model.status,
				problem: model.problem,
				saved: model.saved,
				baud: model.baud,
				bits: model.bits,
				parity: model.parity,
				stops: model.stops,
				flow: model.flow,
				dtr: model.dtr,
				rts: model.rts,
				format: model.format,
				payload: model.payload,
				feature: model.feature,
				frames: model.frames,
				rows: model.rows,
				selected: model.selected,
				detail: match model.rows.find_first(|row| row.number == model.selected) {
					Ok(row) => "${row.side} · ${row.hex} · ${row.ascii}"
					Err(_) => "Send a command to see the reply here."
				},
			}
		},
	)
	.with_slots(
		|{ state, slots, .. }, slot|
			match slot {
				SetBaud(baud) => Ok(({ ..state, baud }, []))
				SetBits(bits) => Ok(({ ..state, bits }, []))
				SetParity(parity) => Ok(({ ..state, parity }, []))
				SetStops(stops) => Ok(({ ..state, stops }, []))
				SetFlow(flow) => Ok(({ ..state, flow }, []))
				SetDtr(dtr) => Ok(({ ..state, dtr }, []))
				SetRts(rts) => Ok(({ ..state, rts }, []))
				SetFormat(format) => Ok(({ ..state, format }, []))
				SetPayload(text) => Ok(({ ..state, payload: text }, []))
				SetFeature(feature) => Ok(({ ..state, feature }, []))
				SetSaved(saved) => Ok(({ ..state, saved }, []))

				ListReal(real) => {
					if real {
						Devices.watch!(configurator, watch_id)
					} else {
						Devices.close!(watch_id)
					}
					closed = if state.connection == Offline { state } else { close!(state) }
					Ok((with_devices(closed, { ..closed, real, found: [], target: EchoDevice }), []))
				}
				Refresh => {
					if state.real {
						Devices.refresh!(watch_id)
					}
					Ok(({ ..state, badge: "Ready" }, []))
				}
				DevicesFound({ answer: found, .. }) => {
					next = with_devices(state, { ..state, found })
					if state.connection == Real and next.connection == Offline {
						Devices.close!(connection_id)
					}
					Ok((next, []))
				}
				Plug(address, plugged) => {
					others = state.unplugged.drop_if(|a| a == address)
					Ok((with_devices(state, { ..state, unplugged: if plugged { others } else { others.append(address) } }), []))
				}

				UseEcho(on) => Ok(({ ..state, target: if on { EchoDevice } else { NoTarget } }, []))
				Choose(address) =>
					match find_device(state, address) {
						Ok(device) => Ok(({ ..state, target: Picked(device), status: device.name, problem: "" }, []))
						Err(_) => Ok(({ ..state, problem: "No device with the path ${address} is plugged in." }, []))
					}

				Open => Ok((connect!(state, slots), []))
				Close => Ok((close!(state), []))
				SendCommand =>
					match payload(state) {
						Ok(bytes) => Ok((run!(state, slots, Exchange(bytes)), []))
						Err(problem) => Ok(({ ..state, problem }, []))
					}
				Receive => Ok((run!(state, slots, Read), []))
				Listen(on) => Ok((if on { run!({ ..state, listening: Bool.True }, slots, Read) } else { { ..state, listening: Bool.False } }, []))
				FlushOutput => Ok((run!(state, slots, Flush), []))
				ReadFeature => Ok((feature!(state, slots, |bytes| GetFeature(bytes.first() ?? 0)), []))
				WriteFeature => Ok((feature!(state, slots, |bytes| SetFeature(bytes)), []))
				# One that comes late, after a device was unplugged, has nobody
				# waiting for it.
				DeviceAnswer({ answer, .. }) => Ok((if state.busy == Idle { state } else { on_answer!(state, slots, answer) }, []))

				SelectRow(number) => Ok(({ ..state, selected: number }, []))
				Clear => Ok(({ ..state, frames: 0, rows: [], selected: 0 }, []))
				DismissProblem => Ok(({ ..state, problem: "" }, []))
			},
	)

main = |{}|
	QApp.new({})
		.register(qt_configurator.init(QtSingleton(initial)))
		.load_qml("qml/Main.qml")
		.handle_errors(
			|{ logger, .. }, err|
				match err {
					BadMessage(text) => logger.log_error!("bad message ${text}")
				},
		)
		.run()

adapter : Devices.Device
adapter = { address: "COM7", bus: Serial, name: "", vendor: 0, product: 0, usage_page: 0, usage: 0 }

# The app never opens a HID device that isn't the allowed one.
expect allowed(adapter) and !allowed({ ..adapter, bus: Hid }) and allowed({ ..adapter, bus: Hid, vendor: 0x1209, product: 1, usage_page: 0xFF00 })

# Only the newest rows are kept, but all are counted.
expect {
	model = List.repeat([65], 300).fold(initial, |m, bytes| append(m, "RX", bytes))
	model.frames == 300 and model.rows.len() == 256 and model.rows.map(|row| row.number).first() == Ok(300)
}

# Long ones are cut.
expect append(initial, "TX", List.repeat(65, 40)).rows.map(|row| (row.count, row.ascii)) == [(40, "${Str.repeat("A", 32)}…")]

# Unplugging the device in use closes it; unplugging another doesn't.
expect {
	using = { ..initial, target: Picked(adapter), connection: Simulated(Simulation.echo) }
	without = |address| with_devices(using, { ..using, unplugged: [address] })
	without("COM7").connection == Offline and without("COM7").problem == "Disconnected · Device removed" and without("other").connection != Offline and without("other").badge == "Removed"
}
