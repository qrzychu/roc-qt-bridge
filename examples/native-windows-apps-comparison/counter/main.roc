app [main] { pf: platform "../../../platform/main.roc" }

import pf.QtObject
import pf.QApp

counter = QtObject.address(Counter)

## The badge next to the count.
badge = |count|
	if count < 0 {
		"Negative"
	} else if count > 0 {
		"Positive"
	} else {
		"Zero"
	}

qt_counter = QtObject.create(counter, "/counter")
	.with_public_props(|state| { count: state.count, badge: badge(state.count) })
	.with_slots(
		|{ state, .. }, slot|
			match slot {
				Increase => Ok(({ count: state.count + 1 }, []))
				Decrease => Ok(({ count: state.count - 1 }, []))
				Reset => Ok(({ count: 0 }, []))
			},
	)

main = |{}|
	QApp.new({})
		.register(qt_counter.init(QtSingleton({ count: 0.I64 })))
		.load_qml("qml/Main.qml")
		.handle_errors(
			|{ logger, .. }, err|
				match err {
					BadMessage(text) => logger.log_error!("bad message ${text}")
				},
		)
		.run()

expect badge(-3) == "Negative"
expect badge(0) == "Zero"
expect badge(4) == "Positive"
