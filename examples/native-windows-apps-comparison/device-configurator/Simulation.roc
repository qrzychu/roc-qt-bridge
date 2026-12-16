import pf.Devices
import Protocol

## Devices that aren't there. Each is a recording: what the app sends, and what
## the device answered. It takes the commands of the platform's `Devices` and
## gives the same answers, so the rest of the app doesn't know the difference.
Simulation := [].{
	## `Echo` sends back what it gets, and remembers one feature report.
	State : [Echo(List(U8)), Recording(List(Simulation.Step))]

	Step : [Open({ dtr : Bool, rts : Bool }), Sent(List(U8)), Came(List(U8)), Silence, Flushed, FeatureSet(List(U8)), FeatureWas(List(U8)), Unplugged]

	echo : Simulation.State
	echo = Echo([1, 0, 0, 0])

	## A serial adapter and a HID device. The recordings are those of the
	## original's specs (tests/fixtures).
	devices : List({ device : Devices.Device, recording : Str })
	devices = [
		{
			device: { address: "COM7", bus: Serial, name: "Simulated adapter (COM7)", vendor: 0, product: 0, usage_page: 0, usage: 0 },
			recording:
				\\lines 0102
				\\write 50494E47
				\\read 504F4E47
				\\flush
				\\timeout
				\\read 414243
				\\disconnect
			,
		},
		{
			device: { address: "controller", bus: Hid, name: "Simulated controller", vendor: 0x1209, product: 1, usage_page: 0xFF00, usage: 1 },
			recording:
				\\get 01010203
				\\set 01000102
				\\write 0052
				\\read 0053
			,
		},
		{
			device: { address: "other", bus: Hid, name: "Simulated stranger", vendor: 0x1209, product: 2, usage_page: 0xFF00, usage: 1 },
			recording: "",
		},
	]

	open : Str, { dtr : Bool, rts : Bool } -> Try(Simulation.State, Devices.Problem)
	open = |address, lines|
		match Simulation.devices.find_first(|d| d.device.address == address) {
			Err(_) => Err(NotFound)
			Ok({ recording, .. }) =>
				match steps(recording) {
					[Open(recorded), .. as rest] =>
						if recorded == lines {
							Ok(Recording(rest))
						} else {
							Err(Other("the recording was made with other settings for DTR and RTS"))
						}
					all => Ok(Recording(all))
				}
		}

	run : Simulation.State, Devices.Command -> { state : Simulation.State, answer : Devices.Answer }
	run = |state, command|
		match state {
			Echo(report) =>
				match command {
					Exchange(bytes) => { state, answer: Received(bytes) }
					SetFeature(bytes) => { state: Echo(bytes), answer: Done }
					GetFeature(id) => { state, answer: if report.first() == Ok(id) { Received(report) } else { Failed(InvalidSettings) } }
					Read => { state, answer: TimedOut }
					Write(_) | Flush => { state, answer: Done }
				}
			Recording([Unplugged, ..]) | Recording([]) => { state, answer: Failed(Disconnected) }
			Recording([step, .. as rest]) => {
				next = Recording(rest)
				match (command, step) {
					(Exchange(bytes), Sent(expected)) if bytes == expected => Simulation.run(next, Read)
					(Write(bytes), Sent(expected)) if bytes == expected => { state: next, answer: Done }
					(Read, Came(bytes)) => { state: next, answer: Received(bytes) }
					(Read, Silence) => { state: next, answer: TimedOut }
					(Flush, Flushed) => { state: next, answer: Done }
					(SetFeature(bytes), FeatureSet(expected)) if bytes == expected => { state: next, answer: Done }
					(GetFeature(id), FeatureWas(bytes)) if bytes.first() == Ok(id) => { state: next, answer: Received(bytes) }
					# Not what was recorded: the device says nothing.
					(GetFeature(_), _) | (SetFeature(_), _) => { state, answer: Failed(WrongReportSize) }
					_ => { state, answer: TimedOut }
				}
			}
		}
}

steps : Str -> List(Simulation.Step)
steps = |recording|
	recording.split_on("\n").keep_oks(
		|line| {
			(word, hex) = match line.split_first(" ") {
				Ok({ before, after }) => (before, after)
				Err(_) => (line, "")
			}
			bytes = Protocol.parse_hex(hex) ?? []
			match word {
				# DTR and RTS: 1 is on, 2 is off.
				"lines" => Ok(Open({ dtr: bytes.first() == Ok(1), rts: bytes.get(1) == Ok(1) }))
				"write" => Ok(Sent(bytes))
				"read" => Ok(Came(bytes))
				"timeout" => Ok(Silence)
				"flush" => Ok(Flushed)
				"set" => Ok(FeatureSet(bytes))
				"get" => Ok(FeatureWas(bytes))
				"disconnect" => Ok(Unplugged)
				_ => Err(NotAStep)
			}
		},
	)

# The answers to these commands, one after the other.
answers : Simulation.State, List(Devices.Command) -> List(Devices.Answer)
answers = |start, commands|
	commands.fold(
		{ state: start, all: [] },
		|{ state, all }, command| {
			result = Simulation.run(state, command)
			{ state: result.state, all: all.append(result.answer) }
		},
	).all

expect answers(Simulation.echo, [Exchange([0, 255]), GetFeature(1), SetFeature([2, 3]), GetFeature(2), GetFeature(1)]) == [Received([0, 255]), Received([1, 0, 0, 0]), Done, Received([2, 3]), Failed(InvalidSettings)]

expect {
	opened = Simulation.open("COM7", { dtr: Bool.True, rts: Bool.False })?
	answers(opened, [Exchange("PONG".to_utf8()), Exchange("PING".to_utf8()), Flush, Read, Read, Read]) == [TimedOut, Received("PONG".to_utf8()), Done, TimedOut, Received("ABC".to_utf8()), Failed(Disconnected)]
}

expect Simulation.open("COM8", { dtr: Bool.True, rts: Bool.False }) == Err(NotFound)
