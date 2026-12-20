app [main] { pf: platform "../../../platform/main.roc" }

# A `send!` in `init_with!` must not compile: it gets no `outbox`. See ../run.sh.

import pf.QtObject
import pf.QApp

board = QtObject.address(Board)

items = QtObject.kind(Item)

qt_item = QtObject.create_many(items, "/item")
	.with_slots(|{ state, .. }, slot| match slot { Poke => Ok(({ ..state, pokes: state.pokes + 1 }, [])) })

qt_board = QtObject.create(board, "/board")
	.creates(qt_item)
	.with_public_props(|model| { count: model.count })
	.with_slots(|{ state, .. }, slot| match slot { Add => Ok(({ ..state, count: state.count + 1 }, [])) })

main = |{}|
	QApp.new({})
		.register(
			qt_board.init_with!(
				|{ objects, outbox, .. }| {
					item = objects.create!(qt_item.new({ pokes: 0.U64 }))
					outbox.send!(item.address(), Poke)
					{ item, count: 0.U64 }
				},
			),
		)
		.load_qml("qml/Main.qml")
		.run()
