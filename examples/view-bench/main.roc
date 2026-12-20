app [main] { pf: platform "../../platform/main.roc" }

import pf.Host
import pf.Files
import pf.QtCache
import pf.QtObject
import pf.QApp

# EXPERIMENT (owning-research, ideas/owning.md): what a view of a `QtCache`
# costs to follow a change, timed inside Roc with the host's clock. Run with
# --opt=speed; the numbers are written to the log.

bench = QtObject.address(Bench)

Row : { id : U64, name : Str, n : I64 }

Model : { done : U64 }

make : U64 -> QtCache(U64, Row)
make = |count| {
	var $rows = List.with_capacity(count)
	var $id = 0
	while $id < count {
		# Names in an order that is not the order of the ids.
		$rows = $rows.append({ id: $id, name: "name ${(($id * 7919) % count).to_str()} of a person", n: ($id % 100).to_i64_wrap() })
		$id = $id + 1
	}
	QtCache.from_list($rows, |row| row.id)
}

by_name = |cache| cache.view().sort_by(|row| Text(row.name)).page(0, 50).map(|row| row.name)

# A tenth of the rows pass.
filtered = |cache| cache.view().filter(|row| row.n < 10).sort_by(|row| Text(row.name)).page(0, 50).map(|row| row.name)

# `rounds` times: `change` the cache (round number given), then follow it with
# the view. Nanoseconds for one round, and the total of the views, so that
# nothing is optimised away.
run! = |view_of, count, rounds, change| {
	var $cache = make(count)
	var $seen = view_of($cache).begin()
	var $ops = 0
	var $round = 0
	start = Host.token_stat!(21)
	while $round < rounds {
		$cache = change($cache, $round)
		done = view_of($cache).follow($seen)
		$seen = done.seen
		$ops =
			match done.step {
				Whole => $ops + 1000000
				Ops(ops) => $ops + ops.len()
			}
		$round = $round + 1
	}
	stop = Host.token_stat!(21)
	((stop - start) // rounds, $ops + $seen.shown.len())
}

pick : U64, U64 -> U64
pick = |round, count| (round * 104729 + 17) % count

qt_bench = QtObject.create(bench, "/bench")
	.with_slots(
		|{ state, .. }, slot|
			match slot {
				Run(count) => {
					rounds = 2000
					(stay, a) = run!(by_name, count, rounds, |cache, round| cache.update(pick(round, count), |row| { ..row, n: row.n + 1 }))
					(moves, b) = run!(by_name, count, rounds, |cache, round| cache.update(pick(round, count), |row| { ..row, name: "name ${((round * 31) % count).to_str()} moved" }))
					(removes, c) = run!(by_name, count, rounds, |cache, round| cache.remove(pick(round, count)))
					(adds, d) = run!(by_name, count, rounds, |cache, round| cache.insert(count + round, { id: count + round, name: "name ${((round * 31) % count).to_str()} new", n: 0 }))
					(both, e) = run!(by_name, count, rounds, |cache, round| cache.remove(pick(round, count)).insert(count + round, { id: count + round, name: "name ${((round * 31) % count).to_str()} new", n: 0 }))
					(out, h) = run!(filtered, count, rounds, |cache, round| cache.update(pick(round, count) // 10 * 10 + 5, |row| { ..row, name: "x${row.name}" }))
					(into, i) = run!(filtered, count, rounds, |cache, round| cache.update(pick(round, count), |row| { ..row, n: (row.n + 7) % 100 }))
					(many, f) = run!(
						by_name,
						count,
						200,
						|cache, round| {
							var $cache = cache
							var $i = 0
							while $i < 60 {
								$cache = $cache.update(pick(round * 60 + $i, count), |row| { ..row, n: row.n + 1 })
								$i = $i + 1
							}
							$cache
						},
					)
					(many_gone, g) = run!(
						by_name,
						count,
						100,
						|cache, round| {
							var $cache = cache
							var $i = 0
							while $i < 60 {
								$cache = $cache.remove(pick(round * 60 + $i, count))
								$i = $i + 1
							}
							$cache
						},
					)
					line = "VIEW-BENCH rows=${count.to_str()} ns: stays=${stay.to_str()} moves=${moves.to_str()} remove=${removes.to_str()} add=${adds.to_str()} remove+add=${both.to_str()} 60-updates=${many.to_str()} 60-removes=${many_gone.to_str()} filtered-out=${out.to_str()} filter-changes=${into.to_str()} (check ${(a + b + c + d + e + f + g + h + i).to_str()})"
					_ = Files.write!("bench-${count.to_str()}.txt", line)
					Ok(({ done: state.done + 1 }, []))
				}
			},
	)

initial : Model
initial = { done: 0 }

main = |{}|
	QApp.new({})
		.register(qt_bench.init(QtSingleton(initial)))
		.load_qml("qml/Main.qml")
		.handle_errors(
			|{ logger, .. }, err|
				match err {
					BadMessage(text) => logger.log_error!("bad message ${text}")
				},
		)
		.run()
