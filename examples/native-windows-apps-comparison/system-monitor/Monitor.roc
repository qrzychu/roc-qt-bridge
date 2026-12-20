import pf.Telemetry
import pf.Text

## What the system monitor knows about its measurements. `append_sample`,
## `matches` and the sorting are like the original's logic/Monitor.roc.
Monitor := [].{
	## The newest 60, oldest first.
	append_sample : List(a), a -> List(a)
	append_sample = |history, sample| history.take_last(59).append(sample)

	## Part of the name, in any case, or the whole number.
	matches : Telemetry.Process, Str -> Bool
	matches = |process, query| {
		wanted = query.trim().with_ascii_lowercased()
		wanted.is_empty() or process.name.with_ascii_lowercased().contains(wanted) or process.pid.to_str() == wanted
	}

	Column : [Pid, Cpu, Working, Private, Threads, Handles]

	## Equal ones in the order of their number, so that rows stay where they are.
	sorted : List(Telemetry.Process), Monitor.Column, Bool -> List(Telemetry.Process)
	sorted = |processes, column, descending| {
		# Two decimals are enough to tell loads apart.
		key = |p|
			match column {
				Pid => p.pid.to_u64()
				Cpu => hundredths(p.cpu)
				Working => p.working_set
				Private => p.private_bytes
				Threads => p.threads.to_u64()
				Handles => p.handles.to_u64()
			}
		processes.sort_with(
			|a, b| {
				(first, second) = if descending { (key(b), key(a)) } else { (key(a), key(b)) }
				if first < second {
					Before
				} else if first > second {
					After
				} else {
					a.pid.order_relative_to(b.pid)
				}
			},
		)
	}

	percent : F64 -> Str
	percent = |value| "${Text.rounded(value, 1)}%"

	gib : U64 -> F64
	gib = |count| count.to_f64() / 1073741824

	mib : U64 -> F64
	mib = |count| count.to_f64() / 1048576

	duration : U64 -> Str
	duration = |ms| {
		minutes = ms // 60000
		"${(minutes // 60).to_str()} h ${(minutes % 60).to_str()} min"
	}

	## The end of an axis: 1, 2 or 5 times a power of ten, so that it doesn't
	## move with every sample.
	axis_end : List(F64) -> F64
	axis_end = |values| {
		highest = values.max() ?? 0
		grow = |end|
			if highest <= end {
				end
			} else if highest <= end * 2 {
				end * 2
			} else if highest <= end * 5 {
				end * 5
			} else {
				grow(end * 10)
			}
		grow(1)
	}
}

hundredths : F64 -> U64
hundredths = |value| (value * 100).round_to_u64_try() ?? 0

# The 61st sample pushes out the oldest.
expect Monitor.append_sample([0.I64].concat(List.repeat(1, 59)), 2) == List.repeat(1, 59).append(2)

roc_exe : Telemetry.Process
roc_exe = { pid: 23, name: "Roc.EXE", cpu: 2.5, working_set: 20, private_bytes: 40, threads: 2, handles: 17 }

expect Monitor.matches(roc_exe, "  rOc ")
expect Monitor.matches(roc_exe, "23")
expect !Monitor.matches(roc_exe, "2")
expect !Monitor.matches(roc_exe, "missing")
expect Monitor.matches(roc_exe, "")

expect {
	rows = [{ ..roc_exe, pid: 3 }, { ..roc_exe, pid: 2, cpu: 9 }, { ..roc_exe, pid: 1 }]
	pids = |column, descending| Monitor.sorted(rows, column, descending).map(|p| p.pid)
	pids(Cpu, Bool.True) == [2, 1, 3] and pids(Cpu, Bool.False) == [1, 3, 2] and pids(Pid, Bool.True) == [3, 2, 1]
}

expect [0, 25, 12.54, 99.96].map(Monitor.percent) == ["0%", "25%", "12.5%", "100%"]
expect [[], [1.5], [4.9], [5.1], [130]].map(Monitor.axis_end).map(|end| end.to_i64_wrap()) == [1, 2, 5, 10, 200]
expect Monitor.duration(90 * 60000) == "1 h 30 min"
