app [main] { pf: platform "../../platform/main.roc" }

import pf.QtList
import pf.QtObject
import pf.QApp
import pf.Slots

# Each item keeps the address of the board that made it in its own state, and
# reports to that address. The item's code never names `board`.
#
# The board holds the strong handle (`Slots.Owned`) of every object it makes;
# the others get addresses, which are weak. An item and its partner hold each
# other's address: that keeps neither, so both go when the board drops them.

board = QtObject.address(Board)

items = QtObject.kind(Item)

partners = QtObject.kind(Partner)

Row : { title : Str, item : Slots.Owned([Poke, PokePartner, Meet(Slots.Address([Poke]))]) }

qt_item = QtObject.create_many(items, "/item")
	.with_public_props(|item| { title: item.title, pokes: item.pokes })
	.with_slots(
		|{ state, id, .. }, slot|
			match slot {
				# The item tells its owner, whoever that is.
				Poke => {
					state.owner.send!(Poked(id))
					Ok(({ ..state, pokes: state.pokes + 1 }, []))
				}
				PokePartner => {
					match state.partner {
						Partner(partner) => partner.send!(Poke)
						NoPartner => {}
					}
					Ok((state, []))
				}
				Meet(partner) => Ok(({ ..state, partner: Partner(partner) }, []))
			},
	)

# A partner knows its item, and reports to the board too.
qt_partner = QtObject.create_many(partners, "/partner")
	.with_slots(
		|{ state, id, .. }, slot|
			match slot {
				Poke => {
					state.owner.send!(Poked(id))
					Ok((state, []))
				}
			},
	)

new_item = |slots, title| qt_item.new({ title, pokes: 0.U64, owner: slots.me(), partner: NoPartner })

qt_board = QtObject.create(board, "/board")
	.creates(qt_item)
	.creates(qt_partner)
	.with_public_props(
		|model| {
			rows: Str.join_with(model.rows.items().map(|row| row.title), " "),
			poked: Str.join_with(model.poked.map(|id| (id % 1000000).to_str()), " "),
			pairs: model.pairs.len(),
		},
	)
	.with_slots(
		|{ state, slots, .. }, slot|
			match slot {
				# The new item gets this board's own address in its state.
				Add => {
					title = "item${state.rows.len().to_str()}"
					item = slots.create!(new_item(slots, title))
					Ok(({ ..state, rows: state.rows.append({ title, item }) }, []))
				}
				# An item and a partner that know each other.
				AddPair => {
					item = slots.create!(new_item(slots, "paired"))
					partner = slots.create!(qt_partner.new({ owner: slots.me(), item: item.address() }))
					item.address().send!(Meet(partner.address()))
					Ok(({ ..state, pairs: state.pairs.append({ item: item, partner: partner }) }, []))
				}
				PokeFirst => {
					match state.rows.get(0) {
						Ok(row) => row.item.address().send!(Poke)
						Err(_) => {}
					}
					Ok((state, []))
				}
				# The item pokes its partner, which reports to the board.
				PokeFirstPartner => {
					match state.pairs.get(0) {
						Ok(pair) => pair.item.address().send!(PokePartner)
						Err(_) => {}
					}
					Ok((state, []))
				}
				RemoveFirst => Ok(({ ..state, rows: state.rows.remove(0) }, []))
				RemovePairs => Ok(({ ..state, pairs: state.pairs.replace([]) }, []))
				Poked(id) => Ok(({ ..state, poked: state.poked.append(id) }, []))
			},
	)

main = |{}|
	QApp.new({})
		.register(qt_board.init(QtSingleton({ rows: QtList.from_list([]), pairs: QtList.from_list([]), poked: [] })))
		.load_qml("qml/Main.qml")
		.handle_errors(
			|{ logger, .. }, err|
				match err {
					BadMessage(text) => logger.log_error!("bad message ${text}")
				},
		)
		.run()
