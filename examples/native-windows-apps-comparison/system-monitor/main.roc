app [main] { pf: platform "../../../platform/main.roc" }

import pf.QtObject
import pf.QApp
import pf.Telemetry
import Monitor

# roc-native-windows' system monitor on Qt. The host measures in another thread
# and sends a message, `Measured`, for every sample.

computer = QtObject.address(Computer)

watch = 1.U64

# Model : {
# 	live : Bool,
# 	every_ms : U64,
# 	page : [Performance, Processes],
# 	history : List(Telemetry.System),
# 	processes : List(Telemetry.Process),
# 	query : Str,
# 	column : Monitor.Column,
# 	descending : Bool,
# }
initial = {
	live: Bool.True,
	every_ms: 1000.U64,
	page: Performance,
	history: [],
	processes: [],
	query: "",
	column: Cpu,
	descending: Bool.True,
}

## Measure as the model says: from now on, or not at all.
follow! = |model| {
	if model.live {
		Telemetry.watch!(computer, watch, { every_ms: model.every_ms, processes: model.page == Processes })
	} else {
		Telemetry.stop!(watch)
	}
	model
}

qt_computer = QtObject.create(computer, "/computer")
	.with_public_props(
		|model| {
			line = |value| model.history.map(value)
			disk_read = line(|s| Monitor.mib(s.disk_read))
			disk_write = line(|s| Monitor.mib(s.disk_write))
			net_in = line(|s| Monitor.mib(s.net_in))
			net_out = line(|s| Monitor.mib(s.net_out))
			now = model.history.last()
			# The heading of a chart: its name, and the newest values if there are any.
			heading = |name, values|
				match now {
					Ok(sample) => "${name} · ${values(sample)}"
					Err(_) => name
				}
			of = |used, total| "${Monitor.bytes(used)} of ${Monitor.bytes(total)}"
			cores = now.map_ok(|s| s.cores) ?? []
			{
				live: model.live,
				every_ms: model.every_ms,
				page: match model.page {
					Performance => "performance"
					Processes => "processes"
				},
				status: match now {
					Ok(sample) => "Samples · ${model.history.len().to_str()} of 60    Uptime · ${Monitor.duration(sample.uptime_ms)}"
					Err(_) => "Taking first sample…"
				},
				cpu: line(|s| s.cpu),
				cpu_heading: heading("CPU", |s| Monitor.percent(s.cpu)),
				cores,
				core_names: cores.map_with_index(|_, i| i.to_str()),
				cores_heading: "${cores.len().to_str()} logical processors",
				memory: line(|s| Monitor.gib(s.memory_used)),
				memory_total: now.map_ok(|s| Monitor.gib(s.memory_total)) ?? 1,
				memory_heading: heading("Memory", |s| of(s.memory_used, s.memory_total)),
				commit: line(|s| Monitor.gib(s.commit_used)),
				commit_limit: now.map_ok(|s| Monitor.gib(s.commit_limit)) ?? 1,
				commit_heading: heading("Commit", |s| of(s.commit_used, s.commit_limit)),
				disk_end: Monitor.axis_end(disk_read.concat(disk_write)),
				disk_read,
				disk_write,
				disk_heading: heading("Disk", |s| "Read ${Monitor.bytes(s.disk_read)}/s · Write ${Monitor.bytes(s.disk_write)}/s"),
				net_end: Monitor.axis_end(net_in.concat(net_out)),
				net_in,
				net_out,
				net_heading: heading("Network", |s| "In ${Monitor.bytes(s.net_in)}/s · Out ${Monitor.bytes(s.net_out)}/s"),
				gpus: (now.map_ok(|s| s.gpus) ?? []).map_with_index(
					|gpu, i| {
						name: gpu.name,
						memory: "Dedicated memory · ${Monitor.bytes(gpu.used)} in use · ${Monitor.bytes(gpu.budget)} app budget",
						used: model.history.keep_oks(
							|sample|
								match sample.gpus.get(i) {
									Ok(before) if before.name == gpu.name => Ok(Monitor.gib(before.used))
									_ => Err(OtherCard)
								},
						),
					},
				),
				query: model.query,
				column: model.column,
				descending: model.descending,
				process_count: "${model.processes.len().to_str()} processes sampled",
				processes: Monitor.sorted(model.processes.keep_if(|p| Monitor.matches(p, model.query)), model.column, model.descending).map(
					|p| {
						name: p.name,
						pid: p.pid,
						cpu: Monitor.percent(p.cpu),
						working_set: Monitor.bytes(p.working_set),
						private_bytes: Monitor.bytes(p.private_bytes),
						threads: p.threads,
						handles: p.handles,
					},
				),
			}
		},
	)
	.with_slots(
		|{ state, .. }, slot|
			match slot {
				Start => Ok((follow!(state), []))
				TogglePause => Ok((follow!({ ..state, live: !state.live }), []))
				SetEveryMs(every_ms) => Ok((follow!({ ..state, every_ms }), []))
				SampleOnce => {
					Telemetry.watch!(computer, watch, { every_ms: 0, processes: state.page == Processes })
					Ok((state, []))
				}
				# Processes are only listed while they are on screen.
				Show(page) => Ok((if page == state.page { state } else { follow!({ ..state, page }) }, []))

				Measured({ answer, .. }) =>
					Ok(
						(
							{
								..state,
								history: Monitor.append_sample(state.history, answer.system),
								processes: if state.page == Processes { answer.processes } else { state.processes },
							},
							[],
						),
					)

				SetQuery(query) => Ok(({ ..state, query }, []))
				# The same column again turns the order around.
				SortBy(column) => Ok(({ ..state, column, descending: if column == state.column { !state.descending } else { Bool.True } }, []))
			},
	)

main = |{}|
	QApp.new({})
		.register(qt_computer.init(QtSingleton(initial)))
		.load_qml("qml/Main.qml")
		.handle_errors(
			|{ logger, .. }, err|
				match err {
					BadMessage(text) => logger.log_error!("bad message ${text}")
				},
		)
		.run()
