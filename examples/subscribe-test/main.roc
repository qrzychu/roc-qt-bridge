app [main] { pf: platform "../../platform/main.roc" }

import pf.QtList
import pf.QtObject
import pf.QApp
import pf.Slots

# The board hears from the items it makes: each item keeps the address of
# the board that made it (`owner`), and tells it (a push, see "Objects talking
# to each other" in the README).
#
# - `done` changed: `Done`, with the item's address and the new value
# - `title` changed: `Renamed`, unless the new title is "quiet"
# - `count` changed: nothing
# - `Delete`: `Remove`; `Ping`: nothing

board = QtObject.address(Board)

items = QtObject.kind(Item)

qt_item = QtObject.create_many(items, "/item")
	.with_public_props(|item| { title: item.title, done: item.done, count: item.count })
	.with_slots(
		|{ state, slots, .. }, slot|
			match slot {
				Toggle => {
					slots.send!(state.owner, Done(slots.me(), !state.done))
					Ok(({ ..state, done: !state.done }, []))
				}
				Rename(title) => {
					if title != state.title and title != "quiet" {
						slots.send!(state.owner, Renamed(slots.me(), title))
					}
					Ok(({ ..state, title }, []))
				}
				Bump => Ok(({ ..state, count: state.count + 1 }, []))
				Delete => {
					slots.send!(state.owner, Remove(slots.me()))
					Ok((state, []))
				}
				Ping => Ok((state, []))
			},
	)

ItemMsg : [Toggle, Rename(Str), Bump, Delete, Ping]

ItemProps : { title : Str, done : Bool, count : U64 }

# An item sends only `Changed`, with its props.
ItemSignal : [Changed(ItemProps), NoSignals]

Row : { item : Slots.Owned(ItemMsg, ItemSignal) }

# The ids the platform picks start at 1000000; the log shows them from 0.
short : Slots.Address(ItemMsg, ItemSignal) -> Str
short = |address| (address.id() % 1000000).to_str()

send_first! : Slots(msg, signal, [Send]), QtList(Row), ItemMsg => {}
send_first! = |slots, rows, message|
	match rows.get(0) {
		Ok(row) => slots.send!(row.item.address(), message)
		Err(_) => {}
	}

qt_board = QtObject.create(board, "/board")
	.creates(qt_item)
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
						made = slots.create!(qt_item.new({ title: "item", done: Bool.False, count: 0, owner: slots.me() }))
						{ ..state, rows: state.rows.append({ item: made }) }
					}
					ToggleFirst => {
						send_first!(slots, state.rows, Toggle)
						state
					}
					RenameFirst(title) => {
						send_first!(slots, state.rows, Rename(title))
						state
					}
					BumpFirst => {
						send_first!(slots, state.rows, Bump)
						state
					}
					PingFirst => {
						send_first!(slots, state.rows, Ping)
						state
					}
					DeleteFirst => {
						send_first!(slots, state.rows, Delete)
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
							Dropped(item) => slots.send!(item, Toggle)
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
