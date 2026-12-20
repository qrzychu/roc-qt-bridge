app [main] { pf: platform "../../platform/main.roc" }

import pf.QtList
import pf.QtObject
import pf.QApp
import pf.Slots

# EXPERIMENT: each item keeps the address of the board that made it in its own
# state, and reports to that address. The item's code never names `board`.

board = QtObject.address(Board)

items = QtObject.group(Item)

Row : { title : Str, item : Slots.Owned }

qt_item = QtObject.create_many(items, "/item")
	.with_public_props(|item| { title: item.title, pokes: item.pokes })
	.with_slots(
		|{ state, slots, id, .. }, slot|
			match slot {
				# The item tells its owner, whoever that is.
				Poke => {
					slots.send!(state.owner, Poked(id))
					Ok(({ ..state, pokes: state.pokes + 1 }, []))
				}
			},
	)

qt_board = QtObject.create(board, "/board")
	.with_public_props(
		|model| {
			rows: Str.join_with(model.rows.items().map(|row| row.title), " "),
			poked: Str.join_with(model.poked.map(|id| (id % 1000000).to_str()), " "),
		},
	)
	.with_slots(
		|{ state, slots, .. }, slot|
			match slot {
				# The new item gets this board's own address in its state.
				Add => {
					title = "item${state.rows.len().to_str()}"
					item = slots.create_owned!(items, { title, pokes: 0.U64, owner: slots.me() })
					Ok(({ ..state, rows: state.rows.append({ title, item }) }, []))
				}
				PokeFirst => {
					match state.rows.get(0) {
						Ok(row) => slots.send!(row.item.address(items), Poke)
						Err(_) => {}
					}
					Ok((state, []))
				}
				RemoveFirst => Ok(({ ..state, rows: state.rows.remove(0) }, []))
				Poked(id) => Ok(({ ..state, poked: state.poked.append(id) }, []))
			},
	)

main = |{}|
	QApp.new({})
		.register(qt_board.init(QtSingleton({ rows: QtList.from_list([]), poked: [] })))
		.register(qt_item.init_many([]))
		.load_qml("qml/Main.qml")
		.handle_errors(
			|{ logger, .. }, err|
				match err {
					BadMessage(text) => logger.log_error!("bad message ${text}")
				},
		)
		.run()
