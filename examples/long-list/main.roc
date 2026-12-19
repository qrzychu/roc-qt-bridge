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

Slot : [Bump(U64), Add, Remove(U64), Down(U64), Shift(U64), Fill(U64), BumpAndFail(U64), Insert(Str), Rename(U64, Str)]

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

## Roc has no order for text, so this compares the bytes.
before : List(U8), List(U8) -> Bool
before = |a, b|
	match (a, b) {
		(_, []) => Bool.False
		([], _) => Bool.True
		([x, .. as rest_a], [y, .. as rest_b]) => if x == y { before(rest_a, rest_b) } else { x < y }
	}

## The row of the first one whose title doesn't come before `title`, not
## counting row `skip`, in rows that are in the order of their titles: half of
## what is left goes at each step, so 10,000 rows take 14 steps. It reads single
## rows with `get`: `items` would make a new list of all of them.
place : QtList(Row), Str, U64 -> U64
place = |rows, title, skip| {
	bytes = title.to_utf8()
	var $from = 0
	var $to = if skip < rows.len() { rows.len() - 1 } else { rows.len() }
	while $from < $to {
		middle = ($from + $to) // 2
		match rows.get(if middle < skip { middle } else { middle + 1 }) {
			Ok(old) if before(old.title.to_utf8(), bytes) => {
				$from = middle + 1
			}
			_ => {
				$to = middle
			}
		}
	}
	$from
}

none : U64
none = U64.highest

bump : Row -> Row
bump = |old| { ..old, score: old.score + 1 }

## After more than 8 changes in one call QML gets all rows instead of the
## changes. The default is 64; it is this low here for `Shift` to show it.
initial : Model
initial = { rows: QtList.from_list(numbered(5)).change_threshold_for_full_reset(8), made: 5 }

## A pure function: a `QtList` needs no handler to be changed. As with `List`,
## a row that isn't there is `Err(OutOfBounds)`, and `?` passes it on.
update = |model, slot| {
	{ rows, made } = model
	match slot {
		Bump(at) => Ok({ made, rows: rows.update(at, bump)? })
		BumpAndFail(at) => Ok({ made, rows: rows.update(at, bump)? })
		Add => Ok({ made: made + 1, rows: rows.prepend(row(made)) })
		Remove(at) => Ok({ made, rows: rows.remove(at) })
		# A move: the row keeps its delegate in QML.
		Down(at) => Ok({ made, rows: rows.move(at, at + 1)? })
		# The first row becomes the fourth, `times` times in one call.
		Shift(times) => {
			var $rows = rows
			var $done = 0
			while $done < times {
				$rows = $rows.move(0, 3)?
				$done = $done + 1
			}
			Ok({ made, rows: $rows })
		}
		Fill(count) => Ok({ made: count, rows: rows.replace(numbered(count)) })
		# A list kept in order: the rows start in the order of their titles, and
		# these two keep them so. A new row goes where its title belongs.
		Insert(title) => Ok({ made: made + 1, rows: rows.insert(place(rows, title, none), { id: made, title, score: 0 })? })
		# A row with a new title moves to where that belongs, and keeps its
		# delegate. The place is looked up first: reading the list after a change
		# to it has begun would make the change a copy of the list.
		Rename(at, title) => {
			to = place(rows, title, at)
			Ok({ made, rows: rows.update(at, |old| { ..old, title })?.move(at, to)? })
		}
	}
}

# A handler that can fail: after an error the object keeps the state it had
# before the call. The platform keeps that state while the handler runs, so a
# change copies one block of the list's rows (at most 256), not all of them.
qt_long = QtObject.create(long, "/long")
	.with_public_props(|model| { items: model.rows, count: model.rows.len() })
	.with_slots(
		|{ state, .. }, slot|
			match slot {
				# The change is made and then the handler fails: it is thrown
				# away, and QML never hears of it.
				BumpAndFail(_) => {
					_changed = update(state, slot)?
					Err(Failed)
				}
				_ => Ok((update(state, slot)?, []))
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
					OutOfBounds => logger.log_error!("no such row")
					BadMessage(text) => logger.log_error!("bad message ${text}")
				},
		)
		.run()

## The state after these slots, as the object has it: one that fails changes
## nothing.
after : List(Slot) -> Model
after = |slots| slots.fold(initial, |model, slot| update(model, slot) ?? model)

ids = |model| model.rows.items().map(|r| r.id)

expect ids(after([Add, Remove(1), Down(0)])) == [1, 5, 2, 3, 4]
expect ids(after([Shift(9)])) == [1, 2, 3, 0, 4]
expect after([Bump(2)]).rows.get(2) == Ok({ id: 2, title: "Row 2", score: 1 })
expect after([Fill(1000)]).rows.len() == 1000

titles = |model| model.rows.items().map(|r| r.title)

expect titles(after([Insert("Row 25")])) == ["Row 0", "Row 1", "Row 2", "Row 25", "Row 3", "Row 4"]
expect titles(after([Insert("A")])) == ["A", "Row 0", "Row 1", "Row 2", "Row 3", "Row 4"]
expect titles(after([Rename(0, "Row 35")])) == ["Row 1", "Row 2", "Row 3", "Row 35", "Row 4"]
expect titles(after([Rename(4, "Row 00")])) == ["Row 0", "Row 00", "Row 1", "Row 2", "Row 3"]
expect titles(after([Rename(2, "Row 2b")])) == ["Row 0", "Row 1", "Row 2b", "Row 3", "Row 4"]

# A row that isn't there is an error, as with `List`.
expect update(initial, Rename(9, "Zoe")).is_err()
expect update(initial, Bump(5)).is_err()
expect update(initial, Down(4)).is_err()
expect !update(initial, Down(3)).is_err()
