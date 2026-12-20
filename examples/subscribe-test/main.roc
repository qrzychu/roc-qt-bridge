app [main] { pf: platform "../../platform/main.roc" }

import pf.QtList
import pf.QtObject
import pf.QApp
import pf.Slots

# The board hears from the items it makes, as a C++ object connects to the
# signals of the objects it makes: `creates_with` says what it hears.
#
# - `done` changed: `Done`, with the item's address and the new value
# - `title` changed: `Renamed`, unless the new title is "quiet" (`Skip`)
# - `count` changed: nothing, no watch picks it
# - the signal `Deleted`: `Remove`; `Pinged`: nothing

board = QtObject.address(Board)

items = QtObject.kind(Item)

qt_item : QtObject(Item, ItemProps, ItemMsg, ItemSignal, [], [])
qt_item = QtObject.create_many(items, "/item")
	.with_public_props(|item| { title: item.title, done: item.done, count: item.count })
	.with_slots(
		|{ state, .. }, slot|
			match slot {
				Toggle => Ok(({ ..state, done: !state.done }, []))
				Rename(title) => Ok(({ ..state, title }, []))
				Bump => Ok(({ ..state, count: state.count + 1 }, []))
				Delete => Ok((state, [Deleted]))
				Ping => Ok((state, [Pinged]))
			},
	)

Item : { title : Str, done : Bool, count : U64 }

ItemMsg : [Toggle, Rename(Str), Bump, Delete, Ping]

ItemProps : { title : Str, done : Bool, count : U64 }

# `Changed` with the props, and the signals of its own.
ItemSignal : [Changed(ItemProps), Deleted, Pinged, NoSignals]

Row : { item : Slots.Owned(ItemMsg, ItemSignal) }

# The ids the platform picks start at 1000000; the log shows them from 0.
short : Slots.Address(ItemMsg, ItemSignal) -> Str
short = |address| (address.id() % 1000000).to_str()

send_first! : QtList(Row), ItemMsg => {}
send_first! = |rows, message|
	match rows.get(0) {
		Ok(row) => row.item.address().send!(message)
		Err(_) => {}
	}

qt_board = QtObject.create(board, "/board")
	.creates_with(
		qt_item,
		[
			QtObject.when_changed(|item| item.done, |done, item| Send(Done(item, done))),
			QtObject.when_changed(|item| item.title, |title, item| if title == "quiet" { Skip } else { Send(Renamed(item, title)) }),
			QtObject.listening(
				|signal, item|
					match signal {
						Deleted => Send(Remove(item))
						_ => Skip
					},
			),
		],
	)
	.with_public_props(
		|model| {
			log: Str.join_with(model.log, " "),
			rows: model.rows.len(),
		},
	)
	.with_slots(
		|{ state, slots, .. }, slot| {
			next =
				match slot {
					Add => {
						made = slots.create!(qt_item.new({ title: "item", done: Bool.False, count: 0 }))
						{ ..state, rows: state.rows.append({ item: made }) }
					}
					ToggleFirst => {
						send_first!(state.rows, Toggle)
						state
					}
					RenameFirst(title) => {
						send_first!(state.rows, Rename(title))
						state
					}
					BumpFirst => {
						send_first!(state.rows, Bump)
						state
					}
					PingFirst => {
						send_first!(state.rows, Ping)
						state
					}
					DeleteFirst => {
						send_first!(state.rows, Delete)
						state
					}
					# The board lets go of the item, and keeps its address: an
					# address keeps nothing, so the item goes.
					DropFirst =>
						match state.rows.get(0) {
							Ok(row) => { ..state, rows: state.rows.remove(0), dropped: Dropped(row.item.address()) }
							Err(_) => state
						}
					# A message to an item that is gone is dropped: it changes
					# nothing, and nothing comes back.
					ToggleDropped => {
						match state.dropped {
							Dropped(item) => item.send!(Toggle)
							NoneDropped => {}
						}
						state
					}
					Done(item, done) => { ..state, log: state.log.append("done${short(item)}=${if done { "yes" } else { "no" }}") }
					Renamed(item, title) => { ..state, log: state.log.append("title${short(item)}=${title}") }
					Remove(item) => {
						logged = { ..state, log: state.log.append("removed${short(item)}") }
						match state.rows.find_first_index(|row| row.item.address() == item) {
							Ok(at) => { ..logged, rows: logged.rows.remove(at) }
							Err(_) => logged
						}
					}
				}
			Ok((next, []))
		},
	)

main = |{}|
	QApp.new({})
		.register(qt_board.init(QtSingleton({ rows: QtList.from_list([]), log: [], dropped: NoneDropped })))
		.load_qml("qml/Main.qml")
		.run()
