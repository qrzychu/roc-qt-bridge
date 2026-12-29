app [main] { pf: platform "../../platform/main.roc" }

import pf.QApp
import pf.QtObject
import pf.Text

# Objects QML makes itself: `Counter { key: "apples"; step: 2 }` in
# qml/Main.qml. Each has its own state in Roc, made from the first state below;
# the key is the platform's, and the handlers get it as `key`.
#
#   roc cli/roc-qt.roc -- ui-test examples/qml-made
#   roc cli/roc-qt.roc -- ui-test examples/qml-made examples/qml-made/tests-reload

tally = QtObject.address(Tally)

qt_counter = QtObject.create_many(Counter, "/counter")
	# A counter introduces itself when QML has made it: Roc knows it by its
	# address from then on. Not again after a hot reload, which keeps it.
	.creatable_in_qml_with!(
		{ count: 0.I64, step: 1.I64 },
		|{ state, me, outbox, .. }| {
			outbox.send!(tally, Join(me))
			state
		},
	)
	.with_slots(
		|{ state, key, outbox, .. }, slot|
			match slot {
				Increment => Ok(({ ..state, count: state.count + state.step }, []))
				# Makes `step` a prop QML may write, `step: 2` in a declaration too.
				SetStep(step) => Ok(({ ..state, step }, []))
				Poke => {
					outbox.send!(tally, Report(key))
					Ok((state, []))
				}
			},
	)

# Keeps the addresses of the counters that introduced themselves. A message to
# one QML has destroyed is `Undelivered`, which `QApp.run` logs.
qt_tally = QtObject.create(tally, "/tally")
	.with_public_props(|model| { joined: model.counters.len(), poked: Str.join_with(model.poked.sort_with(Text.compare), " ") })
	.with_slots(
		|{ state, outbox, .. }, slot|
			match slot {
				Join(counter) => Ok(({ ..state, counters: state.counters.append(counter) }, []))
				Report(key) => Ok(({ ..state, poked: state.poked.append(key) }, []))
				PokeAll => {
					state.counters.for_each!(|counter| outbox.send!(counter, Poke))
					Ok(({ ..state, poked: [] }, []))
				}
			},
	)

main = |{}|
	QApp.new({})
		.register(qt_tally.init(QtSingleton({ counters: [], poked: [] })))
		# No object makes counters, so the kind is registered by itself.
		.register(qt_counter.init_kind())
		.load_qml("qml/Main.qml")
		.run()
