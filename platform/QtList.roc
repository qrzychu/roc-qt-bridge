import QtValue

## A list that remembers what was done to it, for long lists that QML shows.
##
## With a plain `List` in the props the platform finds what changed by going
## over the rows, at every call. A `QtList` writes each change down as it is
## made, so the platform tells QML about exactly those rows, and a call costs
## the same for 100 rows as for 100,000:
##
##     Model : { contacts : QtList(Contact), draft : Str }
##
##     update = |model, slot|
##         match slot {
##             Rename(row, name) => { ..model, contacts: model.contacts.update(row, |c| { ..c, name }) }
##             Remove(row) => { ..model, contacts: model.contacts.remove(row) }
##         }
##
##     QtObject.create(contacts, "/contacts")
##         .with_public_props(|model| { items: model.contacts, draft: model.draft })
##
## In QML `items` is a list model like any other list prop. A row that is set or
## updated gets `dataChanged`, `insert` and `remove` give `rowsInserted` and
## `rowsRemoved`, and `move` is a real move: the row keeps its delegate.
##
## The functions are pure, so they work in any helper, not only in a handler.
## Nothing has to be cleared: every change gives the list a new version, and the
## platform remembers the version it sent last. After more than 64 changes in
## one call (`change_threshold_for_full_reset` sets another number), or after
## `replace` or `map`, all rows are sent.
##
## Rules:
##
## - It must be a prop itself (`{ items: model.contacts }`), from
##   `with_public_props` or as a field of the state when that is not used.
##   Inside another value (a record in a prop, a list of lists) and in
##   `with_computed` it is sent like a plain list.
## - Change the list in the state only with these functions. To put other rows
##   in its place use `replace`, not a new `from_list`: the platform can only
##   tell two lists apart by their history.
## - For a change in place, nothing else may hold the list while the handler
##   runs: see `QtObject.with_owned_slots` for handlers that can fail.
QtList(a) := { rows : List(a), number : U64, stamp : U64, log : List({ kind : U8, at : U64, to : U64, before : U64 }), limit : U64 }.{

	## One change: `at` is the row, `to` the row it became (a move), `before`
	## the list's stamp before the change.
	Change : { kind : U8, at : U64, to : U64, before : U64 }

	kind_set : U8
	kind_set = 0

	kind_insert : U8
	kind_insert = 1

	kind_remove : U8
	kind_remove = 2

	kind_move : U8
	kind_move = 3

	kind_replace : U8
	kind_replace = 4

	from_list : List(a) -> QtList(a)
	from_list = |rows| { stamp: rows.len(), rows, number: 0, log: [], limit: 64 }

	## After more changes than this since the platform last sent the list, all
	## rows are sent instead of the changes: one handler that changes 1,000 rows
	## one by one is better told as one new list. 64 unless set here. The list
	## keeps that many changes, and up to twice as many before it drops the
	## older half. 0 sends all rows after every change.
	##
	##     QtList.from_list(rows).change_threshold_for_full_reset(500)
	change_threshold_for_full_reset : QtList(a), U64 -> QtList(a)
	change_threshold_for_full_reset = |self, changes| {
		{ rows, number, stamp, log, limit: _ } = self
		{ rows, number, stamp, log: log.take_last(changes), limit: changes }
	}

	## The rows as a plain list, for reading.
	items : QtList(a) -> List(a)
	items = |self| self.rows

	len : QtList(a) -> U64
	len = |self| self.rows.len()

	is_empty : QtList(a) -> Bool
	is_empty = |self| self.rows.is_empty()

	get : QtList(a), U64 -> Try(a, [OutOfBounds])
	get = |self, index| self.rows.get(index)

	find_first_index : QtList(a), (a -> Bool) -> Try(U64, [NotFound])
	find_first_index = |self, wanted| self.rows.find_first_index(wanted)

	fold : QtList(a), state, (state, a -> state) -> state
	fold = |self, start, step| self.rows.fold(start, step)

	## How many changes were made to it. A list that was changed has another
	## version than before.
	version : QtList(a) -> U64
	version = |self| self.number

	## Put `row` in the place of row `index`. A row that isn't there changes
	## nothing, here and in `update`, `remove` and `move`.
	set : QtList(a), U64, a -> QtList(a)
	set = |self, index, row| {
		{ rows, number, stamp, log, limit } = self
		if index < rows.len() {
			QtList.changed(rows.set(index, row) ?? rows, number, stamp, log, limit, QtList.kind_set, index, index)
		} else {
			{ rows, number, stamp, log, limit }
		}
	}

	## Change row `index` with a function.
	update : QtList(a), U64, (a -> a) -> QtList(a)
	update = |self, index, change| {
		{ rows, number, stamp, log, limit } = self
		if index < rows.len() {
			QtList.changed(rows.update(index, change) ?? rows, number, stamp, log, limit, QtList.kind_set, index, index)
		} else {
			{ rows, number, stamp, log, limit }
		}
	}

	## Put `row` in front of row `index`, or at the end if there is no such row.
	insert : QtList(a), U64, a -> QtList(a)
	insert = |self, index, row| {
		{ rows, number, stamp, log, limit } = self
		last = rows.len()
		at = if index < last { index } else { last }
		QtList.changed(QtList.carry(rows.append(row), last, at), number, stamp, log, limit, QtList.kind_insert, at, at)
	}

	append : QtList(a), a -> QtList(a)
	append = |self, row| QtList.insert(self, U64.highest, row)

	prepend : QtList(a), a -> QtList(a)
	prepend = |self, row| QtList.insert(self, 0, row)

	remove : QtList(a), U64 -> QtList(a)
	remove = |self, index| {
		{ rows, number, stamp, log, limit } = self
		if index < rows.len() {
			QtList.changed(QtList.rows_without(rows, index), number, stamp, log, limit, QtList.kind_remove, index, index)
		} else {
			{ rows, number, stamp, log, limit }
		}
	}

	## Row `from` becomes row `to`, and the rows between them make room. In QML
	## the row keeps its delegate, with all that the delegate knows.
	move : QtList(a), U64, U64 -> QtList(a)
	move = |self, from, to| {
		{ rows, number, stamp, log, limit } = self
		if from < rows.len() and to < rows.len() and from != to {
			QtList.changed(QtList.carry(rows, from, to), number, stamp, log, limit, QtList.kind_move, from, to)
		} else {
			{ rows, number, stamp, log, limit }
		}
	}

	## Other rows altogether. All of them are sent.
	replace : QtList(a), List(a) -> QtList(a)
	replace = |self, rows| {
		{ rows: old, number, stamp, log, limit } = self
		QtList.changed(rows, number, stamp, log, limit, QtList.kind_replace, old.len(), rows.len())
	}

	## Change every row. All of them are sent.
	map : QtList(a), (a -> a) -> QtList(a)
	map = |self, change| {
		{ rows, number, stamp, log, limit } = self
		count = rows.len()
		QtList.changed(rows.map(change), number, stamp, log, limit, QtList.kind_replace, count, count)
	}

	## The list after a change of `kind`.
	changed : List(a), U64, U64, List(Change), U64, U8, U64, U64 -> QtList(a)
	changed = |rows, number, stamp, log, limit, kind, at, to| {
		recent = if log.len() >= limit * 2 { log.take_last(limit) } else { log }
		{
			rows,
			number: number + 1,
			# Depends on every change so far. Two lists with the same version and
			# the same stamp were, as far as can be told, changed the same way.
			stamp: stamp.times_wrap(11400714819323198485).plus_wrap(at.times_wrap(31).plus_wrap(to).times_wrap(8).plus_wrap(kind.to_u64())),
			log: recent.append({ kind, at, to, before: stamp }),
			limit,
		}
	}

	## The rows without row `index`, in the block of memory they are in.
	## `List.drop_at` of the first row doesn't move the others: it gives a list
	## that starts one row further into its block. Roc can't make such a list
	## longer or take a row out of its middle where it is, so the next `insert`
	## or `remove` would copy all rows. Taking out the second row does move the
	## others, so the first two change places first.
	rows_without : List(a), U64 -> List(a)
	rows_without = |rows, index|
		if index == 0 and rows.len() > 1 {
			(rows.swap(0, 1) ?? rows).drop_at(1)
		} else {
			rows.drop_at(index)
		}

	## Row `from` to row `to` by swapping it with its neighbours, which changes
	## the list where it is. `List.insert` always makes a new list.
	carry : List(a), U64, U64 -> List(a)
	carry = |rows, from, to| {
		var $rows = rows
		var $at = from
		while $at > to {
			$rows = $rows.swap($at, $at - 1) ?? $rows
			$at = $at - 1
		}
		while $at < to {
			$rows = $rows.swap($at, $at + 1) ?? $rows
			$at = $at + 1
		}
		$rows
	}

	## Where the row that is row `index` after change `first` of `log` is when
	## all later changes are made.
	place : List(Change), U64, U64 -> Try(U64, [Gone])
	place = |log, first, index| {
		var $row = index
		var $next = first + 1
		while $next < log.len() {
			change = log.get($next) ?? { kind: QtList.kind_set, at: 0, to: 0, before: 0 }
			if change.kind == QtList.kind_insert {
				if change.at <= $row {
					$row = $row + 1
				}
			} else if change.kind == QtList.kind_remove {
				if change.at == $row {
					return Err(Gone)
				}
				if change.at < $row {
					$row = $row - 1
				}
			} else if change.kind == QtList.kind_move {
				if change.at == $row {
					$row = change.to
				} else {
					without = if $row > change.at { $row - 1 } else { $row }
					$row = if without >= change.to { without + 1 } else { without }
				}
			}
			$next = $next + 1
		}
		Ok($row)
	}

	## The stamp the list had `ago` changes ago.
	stamp_ago : QtList(a), U64 -> Try(U64, [TooLongAgo])
	stamp_ago = |self, ago|
		if ago == 0 {
			Ok(self.stamp)
		} else if ago > self.log.len() {
			Err(TooLongAgo)
		} else {
			match self.log.get(self.log.len() - ago) {
				Ok(change) => Ok(change.before)
				Err(_) => Err(TooLongAgo)
			}
		}

	## How many of the last changes lead from the list the host has to this one,
	## if they can be sent one by one.
	behind : QtList(a), QtValue.Asked -> Try(U64, [AllRows])
	behind = |self, ask| {
		if ask.version > self.number {
			return Err(AllRows)
		}
		count = self.number - ask.version
		if count > self.limit {
			return Err(AllRows)
		}
		match QtList.stamp_ago(self, count) {
			Ok(stamp) if stamp == ask.stamp =>
				if self.log.take_last(count).any(|change| change.kind == QtList.kind_replace) {
					Err(AllRows)
				} else {
					Ok(count)
				}
			_ => Err(AllRows)
		}
	}

	## The changes since the list the host has, as the host takes them (see
	## `QtValue.changed_fields` and `RocListModel::update` in the host). Each
	## starts with the prop's index:
	##
	## - a row set or inserted: `Splice row`, `Int` 1 or 0 rows that go, the row
	##   as a list of one
	## - a row removed: `Splice row`, `Int 1`, an empty list
	## - a row moved: `Move row`, `Int` the row it becomes
	##
	## A row is sent as it is now, also for a change made before the last one.
	## All rows, as a list, when the host's list is not one of the last versions
	## of this one.
	changes_since : QtList(a), QtValue.Asked, (a, List(QtValue.Node) -> Try(List(QtValue.Node), err)), List(QtValue.Node) -> Try(List(QtValue.Node), err)
	changes_since = |self, ask, encode_row, nodes| {
		field = QtValue.node(QtValue.kind_field, "", ask.index.to_i64_wrap())
		match QtList.behind(self, ask) {
			Err(AllRows) => QtList.all_rows(self.rows, encode_row, nodes.append(field))
			Ok(count) => {
				var $out = nodes
				var $next = self.log.len() - count
				while $next < self.log.len() {
					change = self.log.get($next) ?? { kind: QtList.kind_set, at: 0, to: 0, before: 0 }
					if change.kind == QtList.kind_remove {
						$out = $out.append(field).append(QtValue.node(QtValue.kind_splice, "", change.at.to_i64_wrap())).append(QtValue.int(1)).append(QtValue.list_start).append(QtValue.end)
					} else if change.kind == QtList.kind_move {
						$out = $out.append(field).append(QtValue.node(QtValue.kind_move, "", change.at.to_i64_wrap())).append(QtValue.int(change.to.to_i64_wrap()))
					} else {
						gone = if change.kind == QtList.kind_set { 1 } else { 0 }
						match QtList.place(self.log, $next, change.at) {
							Ok(now) =>
								match self.rows.get(now) {
									Ok(row) => {
										start = $out.append(field).append(QtValue.node(QtValue.kind_splice, "", change.at.to_i64_wrap())).append(QtValue.int(gone)).append(QtValue.list_start)
										$out = encode_row(row, start)?.append(QtValue.end)
									}
									Err(_) => {
										return QtList.all_rows(self.rows, encode_row, nodes.append(field))
									}
								}
							Err(Gone) =>
								if change.kind == QtList.kind_insert {
									# Inserted and removed again: sending neither would
									# shift the rows of the changes between the two.
									return QtList.all_rows(self.rows, encode_row, nodes.append(field))
								}
						}
					}
					$next = $next + 1
				}
				Ok($out)
			}
		}
	}

	all_rows : List(a), (a, List(QtValue.Node) -> Try(List(QtValue.Node), err)), List(QtValue.Node) -> Try(List(QtValue.Node), err)
	all_rows = |rows, encode_row, nodes| QtList.rows_from(rows, encode_row, nodes.append(QtValue.list_start))

	## The rows after the start of their list.
	rows_from : List(a), (a, List(QtValue.Node) -> Try(List(QtValue.Node), err)), List(QtValue.Node) -> Try(List(QtValue.Node), err)
	rows_from = |rows, encode_row, nodes| {
		var $out = nodes
		for row in rows {
			$out = encode_row(row, $out)?
		}
		Ok($out.append(QtValue.end))
	}

	## Whether what is encoded next is a prop: see `QtValue.Format.prop_field`.
	prop_name : List(QtValue.Node) -> Try(Str, [NotAProp])
	prop_name = |nodes|
		match nodes.last() {
			Ok(field) if field.kind == QtValue.kind_field and field.int == 1 => Ok(field.text)
			_ => Err(NotAProp)
		}

	## The two nodes of `QtValue.Format.Brief`.
	brief : QtList(a), List(QtValue.Node) -> List(QtValue.Node)
	brief = |self, nodes| nodes.append(QtValue.node(QtValue.kind_log, "", self.number.to_i64_wrap())).append(QtValue.int(self.stamp.to_i64_wrap()))

	## A plain list wherever all of it is wanted: the props at the start, a list
	## inside another value (marked, see `QtValue.list_start_whole`). As a prop it depends on the format, see
	## `QtValue.Format`. In a snapshot for a hot reload its threshold comes first.
	encoder_for : QtValue.Format -> (QtList(a), List(QtValue.Node) -> Try(List(QtValue.Node), err))
		where [a.encoder_for : QtValue.Format -> (a, List(QtValue.Node) -> Try(List(QtValue.Node), err))]
	encoder_for = |format| {
		Item : a
		encode_row = Item.encoder_for(QtValue.Format.Default)
		mode = QtValue.Format.mode(format)

		|self, nodes|
			match (mode, QtList.prop_name(nodes)) {
				(Brief, Ok(_)) => Ok(QtList.brief(self, nodes))
				(Since(wanted), Ok(name)) =>
					match wanted.find_first(|ask| ask.name == name) {
						Ok(ask) => Ok(QtList.changes_since(self, ask, encode_row, nodes.append(QtValue.list_start))?.append(QtValue.end))
						Err(_) => Ok(QtList.brief(self, nodes))
					}
				(Snapshot, _) => QtList.all_rows(self.rows, encode_row, nodes.append(QtValue.tag("QtList", 2)).append(QtValue.int(self.limit.to_i64_wrap())))
				# The props as they are at the start.
				(Default, Ok(_)) => QtList.all_rows(self.rows, encode_row, nodes)
				# Not a prop itself: inside another value, or in what `with_computed`
				# made. All rows go at every change, and the list says so with a
				# mark that the host warns about once.
				_ => QtList.rows_from(self.rows, encode_row, nodes.append(QtValue.list_start_whole))
			}
	}

	## From a snapshot, or from a plain list, so a state can change from `List` to
	## `QtList` across a hot reload.
	parser_for : QtValue.Format -> (QtValue.Cursor -> Try({ value : QtList(a), rest : QtValue.Cursor }, [InvalidQtValue]))
		where [a.parser_for : QtValue.Format -> (QtValue.Cursor -> Try({ value : a, rest : QtValue.Cursor }, [InvalidQtValue]))]
	parser_for = |format| {
		Rows : List(a)
		parse_rows = Rows.parser_for(format)

		# Each error is named: with `?` the compiler takes the error type of a
		# list that is the whole state for an open one, and refuses it.
		|cursor| {
			limit =
				match (QtValue.current(cursor), QtValue.take_int(QtValue.advance(cursor))) {
					(Ok(head), Ok(number)) if head.kind == QtValue.kind_tag and head.text == "QtList" and head.int == 2 => Ok(number)
					_ => Err(PlainList)
				}
			match limit {
				Ok(number) =>
					match parse_rows(number.rest) {
						Ok(parsed) => Ok({ value: QtList.from_list(parsed.value).change_threshold_for_full_reset(number.value.to_u64_wrap()), rest: parsed.rest })
						Err(InvalidQtValue) => Err(InvalidQtValue)
					}
				Err(PlainList) =>
					match parse_rows(cursor) {
						Ok(parsed) => Ok({ value: QtList.from_list(parsed.value), rest: parsed.rest })
						Err(InvalidQtValue) => Err(InvalidQtValue)
					}
			}
		}
	}
}

test_names = QtList.from_list(["a", "b", "c", "d"])

expect test_names.set(1, "B").items() == ["a", "B", "c", "d"]
expect test_names.update(1, |name| "${name}!").items() == ["a", "b!", "c", "d"]
expect test_names.insert(1, "x").items() == ["a", "x", "b", "c", "d"]
expect test_names.insert(9, "x").items() == ["a", "b", "c", "d", "x"]
expect test_names.append("x").prepend("y").items() == ["y", "a", "b", "c", "d", "x"]
expect test_names.remove(1).items() == ["a", "c", "d"]
expect test_names.remove(0).items() == ["b", "c", "d"]
expect test_names.remove(3).items() == ["a", "b", "c"]
expect test_names.remove(0).remove(0).items() == ["c", "d"]
expect test_names.remove(0).remove(0).remove(0).items() == ["d"]
expect test_names.remove(0).remove(0).remove(0).remove(0).items() == []
expect test_names.remove(0).append("x").remove(1).prepend("y").items() == ["y", "b", "d", "x"]
expect test_names.move(0, 2).items() == ["b", "c", "a", "d"]
expect test_names.move(3, 1).items() == ["a", "d", "b", "c"]
expect test_names.replace(["z"]).items() == ["z"]
expect test_names.map(|name| "${name}${name}").items() == ["aa", "bb", "cc", "dd"]

# What isn't there changes nothing, and is not a change.
expect test_names.set(4, "x").remove(4).move(0, 4).move(2, 2).version() == 0
expect test_names.set(0, "x").remove(0).version() == 2

# Encoded in full it is a plain list, and it comes back from one.
expect QtValue.render(QtValue.encode({ items: test_names.remove(0) })) == "{\"items\":[\"b\",\"c\",\"d\"]}"

# As a prop it is two nodes, however long it is. Further in, it is a list.
expect QtValue.encode_with(QtValue.Format.Brief, { items: test_names, n: 1.U8 }).len() == 7
# It is marked there, for the host to warn that all rows are sent each time. So
# is one that `with_computed` made. A prop itself is not.
expect QtValue.encode({ page: { items: test_names } }).contains(QtValue.list_start_whole)
expect QtValue.encode_with(QtValue.Format.Brief, { pages: [test_names] }).contains(QtValue.list_start_whole)
expect QtValue.encode_with(QtValue.Format.Computed, { items: test_names }).contains(QtValue.list_start_whole)
expect !QtValue.encode({ items: test_names }).contains(QtValue.list_start_whole)
expect QtValue.render(QtValue.encode_with(QtValue.Format.Brief, { page: { items: test_names.remove(0) } })) == "{\"page\":{\"items\":[\"b\",\"c\",\"d\"]}}"

# What the host does with the changes, on a list of names.
test_apply : List(Str), List(QtValue.Node) -> List(Str)
test_apply = |rows, changes| {
	var $rows = rows
	var $pos = 0
	while $pos < changes.len() {
		head = changes.get($pos + 1) ?? QtValue.null
		count = (changes.get($pos + 2) ?? QtValue.null).int.to_u64_wrap()
		at = head.int.to_u64_wrap()
		if head.kind == QtValue.kind_move {
			row = $rows.get(at) ?? "?"
			$rows = $rows.drop_at(at).insert(count, row) ?? ["bad move"]
			$pos = $pos + 3
		} else if head.kind == QtValue.kind_splice {
			after = QtValue.skip_value(changes, $pos + 3)
			new = changes.sublist({ start: $pos + 4, len: after - $pos - 5 }).map(|n| n.text)
			$rows = $rows.take_first(at).concat(new).concat($rows.drop_first(at + count))
			$pos = after
		} else {
			after = QtValue.skip_value(changes, $pos + 1)
			$rows = changes.sublist({ start: $pos + 2, len: after - $pos - 3 }).map(|n| n.text)
			$pos = after
		}
	}
	$rows
}

# The changes that lead from `old` to `new`, as a part of the props gets them.
test_changes : QtList(Str), QtList(Str) -> List(QtValue.Node)
test_changes = |old, new| {
	before = QtValue.encode_with(QtValue.Format.Brief, { items: old })
	after = QtValue.encode_with(QtValue.Format.Brief, { items: new })
	wanted = QtValue.asked(0, before, QtValue.layout(before), after, QtValue.layout(after))
	QtValue.with_asked([], 0, wanted, QtValue.encode_with(QtValue.Format.Since(wanted), { items: new }))
}

test_follows = |old, new| test_apply(old.items(), test_changes(old, new)) == new.items()

expect test_changes(test_names, test_names) == []

expect
	test_changes(test_names, test_names.set(2, "C"))
	== [QtValue.node(QtValue.kind_field, "", 0), QtValue.node(QtValue.kind_splice, "", 2), QtValue.int(1), QtValue.list_start, QtValue.str("C"), QtValue.end]

expect
	test_changes(test_names, test_names.insert(1, "x"))
	== [QtValue.node(QtValue.kind_field, "", 0), QtValue.node(QtValue.kind_splice, "", 1), QtValue.int(0), QtValue.list_start, QtValue.str("x"), QtValue.end]

expect
	test_changes(test_names, test_names.remove(3))
	== [QtValue.node(QtValue.kind_field, "", 0), QtValue.node(QtValue.kind_splice, "", 3), QtValue.int(1), QtValue.list_start, QtValue.end]

expect test_changes(test_names, test_names.move(3, 0)) == [QtValue.node(QtValue.kind_field, "", 0), QtValue.node(QtValue.kind_move, "", 3), QtValue.int(0)]

# All rows after `replace`.
expect test_changes(test_names, test_names.replace(["z"])) == [QtValue.node(QtValue.kind_field, "", 0), QtValue.list_start, QtValue.str("z"), QtValue.end]

# Several changes in one call: each row is sent as it is in the end.
expect {
	new = test_names.set(0, "A").insert(0, "x").move(1, 4).remove(1).update(3, |name| "${name}!").append("y").move(4, 0)
	new.items() == ["y", "x", "c", "d", "A!"] and test_follows(test_names, new)
}

# Set and then removed: the set is left out. Inserted and then removed: all rows.
expect {
	new = test_names.set(1, "B").remove(1)
	test_changes(test_names, new).len() == 5 and test_follows(test_names, new)
}

expect {
	new = test_names.insert(1, "x").set(0, "A").remove(1)
	test_changes(test_names, new).len() == 7 and test_follows(test_names, new)
}

# The host is several calls behind (a part that was not asked for a while).
expect {
	sent = test_names.set(0, "A")
	new = sent.remove(2).append("e")
	test_changes(sent, new).len() == 11 and test_follows(sent, new)
}

# Up to the threshold the changes are sent, one more and all rows are.
test_again = |list, times| List.repeat(0.U8, times).fold(list, |so_far, _| so_far.update(0, |name| name))

expect test_changes(test_names, test_again(test_names, 64)).len() == 64 * 6
expect test_changes(test_names, test_again(test_names, 65)).len() == 7 and test_follows(test_names, test_again(test_names, 65))

expect {
	few = test_names.change_threshold_for_full_reset(2)
	test_changes(few, test_again(few, 2)).len() == 12 and test_changes(few, test_again(few, 3)).len() == 7 and test_changes(few, test_again(few, 9).remove(0)).len() == 6
}

expect {
	none = test_names.change_threshold_for_full_reset(0)
	test_changes(none, none.remove(0)).len() == 6 and test_follows(none, none.remove(0))
}

# The last changes of a long history are still sent one by one.
expect {
	old = test_again(test_names, 200)
	test_changes(old, old.remove(0)).len() == 5
}

# Not a later version of the list the host has: an older one (undo), or one that
# was changed in another way. All rows.
expect {
	sent = test_names.set(0, "A").set(1, "B")
	undone = test_names.set(0, "A")
	other = test_names.set(0, "A").remove(1)
	test_changes(sent, undone).len() == 7 and test_follows(sent, undone) and test_changes(sent, other).len() == 6 and test_follows(sent, other)
}

# A new list in place of the old one is told apart by its length, if at all:
# use `replace`.
expect test_follows(test_names, QtList.from_list(["z"]))
