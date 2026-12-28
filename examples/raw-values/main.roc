app [main] { pf: platform "../../platform/main.roc" }

import pf.QtObject
import pf.QApp
import pf.QtBytes
import pf.QtWords
import pf.QtDateTime

# Values QML gets as they are, each one node however long it is: `QtBytes`
# and `QtWords` as an `ArrayBuffer`, `QtDateTime` as a `Date`. QML sends an
# `ArrayBuffer` and a `Date` back the same way.

raw = QtObject.address(Raw)

qt_raw = QtObject.create(raw, "/raw")
	.with_public_props(|state| { bytes: state.bytes, words: state.words, at: state.at, size: state.bytes.len() })
	.with_update(
		|state, slot|
			match slot {
				SetBytes(bytes) => { ..state, bytes }
				SetAt(at) => { ..state, at }
				Grow => { ..state, bytes: QtBytes.from_list(state.bytes.to_list().append(7)) }
			},
	)

main = |{}|
	QApp.new({})
		.register(
			qt_raw.init(
				QtSingleton(
					{
						bytes: QtBytes.from_list([1, 2, 255]),
						words: QtWords.from_list([0x04030201, 0xFF102030]),
						# 2026-12-21 12:00 UTC
						at: QtDateTime.from_millis(1797854400000),
					},
				),
			),
		)
		.load_qml("qml/Main.qml")
		.run()
