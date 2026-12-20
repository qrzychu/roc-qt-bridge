app [main] { pf: platform "../../../platform/main.roc" }

# Strong handles in a `QtList`'s rows: fine. See ../run.sh.

import pf.QtList
import pf.QtObject
import pf.QApp
import pf.Slots

board = QtObject.address(Board)

items = QtObject.kind(Item)

qt_item = QtObject.create_many(items, "/item")
	.with_slots(|{ state, .. }, slot| match slot { Poke => Ok(({ ..state, pokes: state.pokes + 1 }, [])) })

Board : { rows : QtList({ item : Slots.Owned([Poke]) }), count : U64 }

qt_board = QtObject.create(board, "/board")
	.creates(qt_item)
	.with_public_props(|model| { count: model.count })
	.with_slots(
		|{ state, slots, .. }, slot|
			match slot {
				Add => {
					item = slots.create!(qt_item.new({ pokes: 0.U64 }))
					Ok(({ ..state, rows: state.rows.append({ item: item }), count: state.count + 1 }, []))
				}
			},
	)

main = |{}|
	QApp.new({})
		.register(qt_board.init(QtSingleton(initial)))
		.load_qml("qml/Main.qml")
		.handle_errors(|_, _| {})
		.run()

# Not on the builder: an annotation of a QtObject whose state holds a
# Slots.Owned crashes roc build (0.1.0).
initial : Board
initial = { rows: QtList.from_list([]), count: 0 }
