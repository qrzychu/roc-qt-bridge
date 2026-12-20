app [main] { pf: platform "../../platform/main.roc" }

import pf.QtList
import pf.QtObject
import pf.QApp

# Objects that listen to others with `with_subscriptions`, and others that
# don't know who listens:
#
# - the watcher listens to the clock all the time, and to one lamp, the one
#   the board tells it to watch: what it hears goes into its log
# - each lamp listens to the clock's `Ticked`, and blinks
# - nobody listens to `Lonely`, so it never works out a `Changed`

board = QtObject.address(Board)

watcher = QtObject.address(Watcher)

clock = QtObject.address(Clock)

lonely = QtObject.address(Lonely)

lamps = QtObject.kind(Lamp)

# The ids the platform picks start at 1000000; the log shows them from 0.
qt_clock = QtObject.create(clock, "/clock")
	.with_slots(
		|{ state, .. }, slot|
			match slot {
				Tick => Ok(({ ticks: state.ticks + 1 }, [Ticked(state.ticks + 1)]))
			},
	)

qt_lonely = QtObject.create(lonely, "/lonely")
	.with_update(|state, slot| match slot { Bump => { count: state.count + 1 } })

# A lamp's props are its name, `on` and `blinks`, and `level`, which QML may
# write: `Changed` carries both parts, `(shown, written)`.
qt_lamp = QtObject.create_many(lamps, "/lamp")
	.with_public_props(|lamp| { name: lamp.name, on: lamp.on, blinks: lamp.blinks })
	.with_setters_for(|lamp| { level: lamp.level }, |lamp, { level }| { ..lamp, level })
	.with_slots(
		|{ state, .. }, slot|
			match slot {
				Toggle => Ok(({ ..state, on: !state.on }, []))
				ToggleAndFlash => Ok(({ ..state, on: !state.on }, [Flashed]))
				Blink => Ok(({ ..state, blinks: state.blinks + 1 }, []))
			},
	)
	# Every lamp hears the clock from the moment it is made.
	.with_subscriptions(|_| {}, |_, _| [clock.on_signal(|signal| match signal { Ticked(_) => Send(Blink), _ => Skip })])

## What the watcher writes down of a lamp. `blinks` is not in it: a blink
## changes the lamp's props, but not this, so the watcher hears nothing.
lamp_text = |(shown, written)| "${shown.name}:${if shown.on { "on" } else { "off" }}:${written.fields.level.to_str()}"

qt_watcher = QtObject.create(watcher, "/watcher")
	.with_public_props(|model| { log: Str.join_with(model.log, " ") })
	.with_update(
		|state, slot|
			match slot {
				Watch(lamp) => { ..state, lamp: Watching(lamp) }
				Saw(text) => { ..state, log: state.log.append(text) }
			},
	)
	.with_subscriptions(
		|model| model.lamp,
		|lamp, _| {
			from_clock = [
				clock.on(|time| time.state.ticks, |ticks| Send(Saw("ticks=${ticks.to_str()}")), Skip),
				clock.on_signal(|signal| match signal { Ticked(n) => Send(Saw("tick${n.to_str()}")), _ => Skip }),
			]
			match lamp {
				Watching(address) =>
					from_clock.concat(
						[
							# An address: the lamp may go, and the watcher says what then.
							address.on(lamp_text, |text| Send(Saw(text)), Send(Saw("gone"))),
							address.on_signal(|signal| match signal { Flashed => Send(Saw("flash")), _ => Skip }),
						],
					)
				NotYet => from_clock
			}
		},
	)

qt_board = QtObject.create(board, "/board")
	.creates(qt_lamp)
	.with_public_props(
		|model| {
			count: model.rows.len(),
			heard: Str.join_with(model.heard, " "),
			first: match model.rows.get(0) {
				Ok(row) => Some(row.lamp.address())
				Err(_) => None
			},
		},
	)
	.with_slots(
		|{ state, objects, outbox, .. }, slot| {
			# The address of the lamp in row `at`.
			send_to! = |at, message|
				match state.rows.get(at) {
					Ok(row) => outbox.send!(row.lamp.address(), message)
					Err(_) => {}
				}
			next =
				match slot {
					Add => {
						name = if state.rows.len() == 0 { "a" } else { "b" }
						made = objects.create!(qt_lamp.new({ name, on: Bool.False, level: 0.U64, blinks: 0.U64 }))
						{ ..state, rows: state.rows.append({ lamp: made }) }
					}
					RemoveFirst => { ..state, rows: state.rows.remove(0) }
					Watch(at) => {
						match state.rows.get(at) {
							Ok(row) => outbox.send!(watcher, Watch(row.lamp.address()))
							Err(_) => {}
						}
						state
					}
					Toggle(at) => {
						send_to!(at, Toggle)
						state
					}
					ToggleAndFlash(at) => {
						send_to!(at, ToggleAndFlash)
						state
					}
					Lit(name, on) => { ..state, heard: state.heard.append("${name}=${if on { "on" } else { "off" }}") }
				}
			Ok((next, []))
		},
	)
	# The board listens to the lamps it holds: a lamp can't go while it is held,
	# so there is nothing to say for that.
	.with_subscriptions(
		|model| model.rows.items().map(|row| row.lamp),
		|held, _| held.map(|lamp| lamp.on(|(shown, _)| (shown.name, shown.on), |(name, on)| Send(Lit(name, on)))),
	)

main = |{}|
	QApp.new({})
		.register(qt_board.init(QtSingleton({ rows: QtList.from_list([]), heard: [] })))
		.register(qt_watcher.init(QtSingleton({ lamp: NotYet, log: [] })))
		.register(qt_clock.init(QtSingleton({ ticks: 0.U64 })))
		.register(qt_lonely.init(QtSingleton({ count: 0.U64 })))
		.load_qml("qml/Main.qml")
		.run()
