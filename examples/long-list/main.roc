app [main] { pf: platform "../../platform/main.roc" }

import pf.QtList
import pf.QtObject
import pf.QApp

# A list of any length that QML shows, as a `QtList`. A call that changes one
# row costs the same for five rows as for 100,000: the list writes down what is
# done to it, and QML is told about just that.

long = QtObject.address(Long)

Row : { id : U64, title : Str, score : I64 }

Model : { rows : QtList(Row), made : U64 }

Slot : [Bump(U64), Add, Remove(U64), Down(U64), Shift(U64), Fill(U64), BumpAndFail(U64), Discard(U64)]

row : U64 -> Row
row = |id| { id, title: "Row ${id.to_str()}", score: 0 }

## `count` rows, numbered from 0.
numbered : U64 -> List(Row)
numbered = |count| {
	var $rows = List.with_capacity(count)
	var $id = 0
	while $id < count {
		$rows = $rows.append(row($id))
		$id = $id + 1
	}
	$rows
}

bump : Row -> Row
bump = |old| { ..old, score: old.score + 1 }

## After more than 8 changes in one call QML gets all rows instead of the
## changes. The default is 64; it is this low here for `Shift` to show it.
initial : Model
initial = { rows: QtList.from_list(numbered(5)).change_threshold_for_full_reset(8), made: 5 }

## A pure function: a `QtList` needs no handler to be changed.
update : Model, Slot -> Model
update = |model, slot| {
	{ rows, made } = model
	match slot {
		Bump(at) => { made, rows: rows.update(at, bump) }
		BumpAndFail(at) => { made, rows: rows.update(at, bump) }
		Add => { made: made + 1, rows: rows.prepend(row(made)) }
		Remove(at) => { made, rows: rows.remove(at) }
		Discard(at) => { made, rows: rows.remove(at) }
		# A move: the row keeps its delegate in QML.
		Down(at) => { made, rows: rows.move(at, at + 1) }
		# The first row becomes the fourth, `times` times in one call.
		Shift(times) => {
			var $rows = rows
			var $done = 0
			while $done < times {
				$rows = $rows.move(0, 3)
				$done = $done + 1
			}
			{ made, rows: $rows }
		}
		Fill(count) => { made: count, rows: rows.replace(numbered(count)) }
	}
}

# `with_owned_slots`: nothing but the handler holds the state, so the list is
# changed where it is, also though this handler can fail. An error says which
# state the object keeps.
qt_long = QtObject.create(long, "/long")
	.with_public_props(|model| { items: model.rows, count: model.rows.len() })
	.with_owned_slots(
		|{ state, .. }, slot|
			match slot {
				# The state that comes with the error has the change, so QML shows it.
				BumpAndFail(_) => Err((update(state, slot), Failed))
				# The old state comes with the error: the change is thrown away,
				# and QML never hears of it.
				Discard(_) => {
					_changed = update(state, slot)
					Err((state, Failed))
				}
				_ => Ok((update(state, slot), []))
			},
	)

main = |{}|
	QApp.new({})
		.register(qt_long.init(QtSingleton(initial)))
		.load_qml("qml/Main.qml")
		.handle_errors(
			|{ logger, .. }, err|
				match err {
					Failed => logger.log_error!("a slot failed, as it was asked to")
					BadMessage(text) => logger.log_error!("bad message ${text}")
				},
		)
		.run()

ids = |model| model.rows.items().map(|r| r.id)

expect ids(initial |> update(Add) |> update(Remove(1)) |> update(Down(0))) == [1, 5, 2, 3, 4]
expect ids(initial |> update(Shift(9))) == [1, 2, 3, 0, 4]
expect (initial |> update(Bump(2))).rows.get(2) == Ok({ id: 2, title: "Row 2", score: 1 })
expect (initial |> update(Fill(1000))).rows.len() == 1000
