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

qt_item = QtObject.create_many(items, "/item")
	.with_public_props(|item| { title: item.title, pokes: item.pokes })
	.with_slots(
		|{ state, id, outbox, .. }, slot|
			match slot {
				# The item tells its owner, whoever that is.
				Poke => {
					outbox.send!(state.owner, Poked(id))
					Ok(({ ..state, pokes: state.pokes + 1 }, []))
				}
				PokePartner => {
					match state.partner {
						Partner(partner) => outbox.send!(partner, Poke)
						NoPartner => {}
					}
					Ok((state, []))
				}
				Meet(partner) => Ok(({ ..state, partner: Partner(partner) }, []))
			},
	)

# A partner knows its item, and reports to the board too.
qt_partner = QtObject.create_many(partners, "/partner")
	# Not `item`: the item's messages hold the partner's address, and a
	# partner's `Changed` carries its props, so Roc would see a type that
	# holds itself.
	.with_public_props(|partner| { owner: partner.owner })
	.with_slots(
		|{ state, id, outbox, .. }, slot|
			match slot {
				Poke => {
					outbox.send!(state.owner, Poked(id))
					Ok((state, []))
				}
			},
	)

new_item = |me, title| qt_item.new({ title, pokes: 0.U64, owner: me, partner: NoPartner })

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
		|{ state, me, objects, outbox, .. }, slot|
			match slot {
				# The new item gets this board's own address in its state.
				Add => {
					title = "item${state.rows.len().to_str()}"
					item = objects.create!(new_item(me, title))
					Ok(({ ..state, rows: state.rows.append({ title, item }) }, []))
				}
				# An item and a partner that know each other.
				AddPair => {
					item = objects.create!(new_item(me, "paired"))
					partner = objects.create!(qt_partner.new({ owner: me, item: item.address() }))
					outbox.send!(item.address(), Meet(partner.address()))
					Ok(({ ..state, pairs: state.pairs.append({ item: item, partner: partner }) }, []))
				}
				PokeFirst => {
					match state.rows.get(0) {
						Ok(row) => outbox.send!(row.item.address(), Poke)
						Err(_) => {}
					}
					Ok((state, []))
				}
				# The item pokes its partner, which reports to the board.
				PokeFirstPartner => {
					match state.pairs.get(0) {
						Ok(pair) => outbox.send!(pair.item.address(), PokePartner)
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
		.run()
