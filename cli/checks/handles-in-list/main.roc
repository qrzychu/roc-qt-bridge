app [main] { pf: platform "../../../platform/main.roc" }

# Strong handles in a plain `List`, also in its records: `roc-qt build`,
# `run` and `dev` stop with a message for each. See ../run.sh.

import pf.QtObject
import pf.QApp
import pf.Slots

board = QtObject.address(Board)

items = QtObject.kind(Item)

qt_item = QtObject.create_many(items, "/item")
	.with_slots(|{ state, .. }, slot| match slot { Poke => Ok(({ ..state, pokes: state.pokes + 1 }, [])) })

Board : { items : List(Slots.Owned([Poke])), pairs : List({ item : Slots.Owned([Poke]), name : Str }), count : U64 }

qt_board = QtObject.create(board, "/board")
	.creates(qt_item)
	.with_public_props(|model| { count: model.count })
	.with_slots(
		|{ state, slots, .. }, slot|
			match slot {
				Add => {
					item = slots.create!(qt_item.new({ pokes: 0.U64 }))
					Ok(({ ..state, items: state.items.append(item), count: state.count + 1 }, []))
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
initial = { items: [], pairs: [], count: 0 }
