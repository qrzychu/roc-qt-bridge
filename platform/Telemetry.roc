import QtValue
import Service
import Slots

## What the computer is doing, measured in another thread. It only reads, and
## needs no administrator rights. Only on Windows so far: elsewhere `watch!` logs a
## warning, and no `Measured` comes.
Telemetry := [].{
	## Loads are percentages since the sample before, the cores' per logical
	## processor. Memory is in bytes; disks and network in bytes per second, over
	## all disks and network cards. What Windows doesn't tell is 0.
	System : {
		cpu : F64,
		cores : List(F64),
		memory_used : U64,
		memory_total : U64,
		commit_used : U64,
		commit_limit : U64,
		disk_read : U64,
		disk_write : U64,
		net_in : U64,
		net_out : U64,
		gpus : List({ name : Str, used : U64, budget : U64 }),
		uptime_ms : U64,
	}

	## `cpu` is a percentage of the whole computer, 0 the first time a process
	## is seen. Windows keeps protected processes to itself: their `cpu`, memory
	## and handles are 0.
	Process : { pid : U32, name : Str, cpu : F64, working_set : U64, private_bytes : U64, threads : U32, handles : U32 }

	## `processes` is empty if they weren't asked for, and has at most 2048.
	Sample : { system : Telemetry.System, processes : List(Telemetry.Process) }

	## Send the object at `address` a message `Measured({ id, answer })` now, and
	## then every `every_ms` (250 or more) until `stop!`. 0 is only once.
	## Watching again with the same `id` replaces the watch before.
	watch! : Slots.Address([Measured({ id : U64, answer : Telemetry.Sample }), ..others], _), U64, { every_ms : U64, processes : Bool } => {}
	watch! = |address, id, { every_ms, processes }|
		Service.start!({
			service: "telemetry",
			object: address.object,
			path: address.path,
			tag: "Measured",
			id,
			request: [QtValue.tag("Watch", 2), QtValue.int(every_ms.to_i64_wrap()), QtValue.bool(processes)],
		})

	stop! : U64 => {}
	stop! = |id| Service.stop!("telemetry", id)
}
