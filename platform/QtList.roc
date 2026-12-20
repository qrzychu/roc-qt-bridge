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
##   runs, as in a handler that can't fail. With one that can, the platform
##   keeps the old state for the error, and a change copies one block of 256
##   rows and the list of blocks: the rows are kept in blocks for that.
QtList(a) := { chunks : List(List(a)), count : U64, number : U64, stamp : U64, log : List({ kind : U8, at : U64, to : U64, before : U64 }), limit : U64 }.{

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

	## The rows are kept in blocks of at most this many. When something else
	## still holds the list (the state from before a handler, kept for an
	## error), a change copies one block and the list of blocks, not all rows.
	chunk_max : U64
	chunk_max = 256

	from_list : List(a) -> QtList(a)
	from_list = |rows| { chunks: QtList.chunked(rows), count: rows.len(), stamp: rows.len(), number: 0, log: [], limit: 64 }

	## `rows` in new blocks of half the most, so the next inserts have room.
	chunked : List(a) -> List(List(a))
	chunked = |rows| {
		size = QtList.chunk_max // 2
		var $chunks = List.with_capacity(rows.len() // size + 1)
		var $start = 0
		while $start < rows.len() {
			$chunks = $chunks.append(List.with_capacity(QtList.chunk_max).append_sublist(rows, { start: $start, len: size }))
			$start = $start + size
		}
		$chunks
	}

	## After more changes than this since the platform last sent the list, all
	## rows are sent instead of the changes: one handler that changes 1,000 rows
	## one by one is better told as one new list. 64 unless set here. The list
	## keeps that many changes, and up to twice as many before it drops the
	## older half. 0 sends all rows after every change.
	##
	##     QtList.from_list(rows).change_threshold_for_full_reset(500)
	change_threshold_for_full_reset : QtList(a), U64 -> QtList(a)
	change_threshold_for_full_reset = |self, changes| {
		{ chunks, count, number, stamp, log, limit: _ } = self
		{ chunks, count, number, stamp, log: log.take_last(changes), limit: changes }
	}

	## The rows as a plain list, for reading. This makes a new list of all
	## rows: for one row use `get`.
	items : QtList(a) -> List(a)
	items = |self| self.chunks.join()

	len : QtList(a) -> U64
	len = |self| self.count

	is_empty : QtList(a) -> Bool
	is_empty = |self| self.count == 0

	## Which block row `index` is in, and where in it. `index` may be the
	## length: then it is just past the last row of the last block.
	locate : List(List(a)), U64 -> { block : U64, at : U64 }
	locate = |chunks, index| {
		var $block = 0
		var $rest = index
		var $found = Bool.False
		while !$found and $block < chunks.len() {
			size = QtList.size_of(chunks, $block)
			if $rest < size or ($rest == size and $block + 1 == chunks.len()) {
				$found = Bool.True
			} else {
				$rest = $rest - size
				$block = $block + 1
			}
		}
		{ block: $block, at: $rest }
	}

	size_of : List(List(a)), U64 -> U64
	size_of = |chunks, block|
		match chunks.get(block) {
			Ok(chunk) => chunk.len()
			Err(_) => 0
		}

	get : QtList(a), U64 -> Try(a, [OutOfBounds])
	get = |self, index|
		if index < self.count {
			{ block, at } = QtList.locate(self.chunks, index)
			match self.chunks.get(block) {
				Ok(chunk) => chunk.get(at)
				Err(_) => Err(OutOfBounds)
			}
		} else {
			Err(OutOfBounds)
		}

	find_first_index : QtList(a), (a -> Bool) -> Try(U64, [NotFound])
	find_first_index = |self, wanted| {
		var $before = 0
		for chunk in self.chunks {
			match chunk.find_first_index(wanted) {
				Ok(at) => {
					return Ok($before + at)
				}
				Err(_) => {
					$before = $before + chunk.len()
				}
			}
		}
		Err(NotFound)
	}

	fold : QtList(a), state, (state, a -> state) -> state
	fold = |self, start, step| self.chunks.fold(start, |so_far, chunk| chunk.fold(so_far, step))

	## How many changes were made to it. A list that was changed has another
	## version than before.
	version : QtList(a) -> U64
	version = |self| self.number

	## Put `row` in the place of row `index`. Like `List.set`, a row that isn't
	## there is `Err(OutOfBounds)`, here and in `update`, `insert` and `move`.
	set : QtList(a), U64, a -> Try(QtList(a), [OutOfBounds])
	set = |self, index, row| QtList.update(self, index, |_| row)

	## Change row `index` with a function.
	update : QtList(a), U64, (a -> a) -> Try(QtList(a), [OutOfBounds])
	update = |self, index, change|
		if index < self.count {
			{ chunks, count, number, stamp, log, limit } = self
			{ block, at } = QtList.locate(chunks, index)
			changed_chunks = chunks.update(block, |chunk| chunk.update(at, change) ?? chunk) ?? chunks
			Ok(QtList.changed(changed_chunks, count, number, stamp, log, limit, QtList.kind_set, index, index))
		} else {
			Err(OutOfBounds)
		}

	## Put `row` in front of row `index`. Like `List.insert`, the length itself
	## adds it at the end, and a greater index is `Err(OutOfBounds)`.
	insert : QtList(a), U64, a -> Try(QtList(a), [OutOfBounds])
	insert = |self, index, row|
		if index <= self.count {
			Ok(QtList.inserted(self, index, row))
		} else {
			Err(OutOfBounds)
		}

	inserted : QtList(a), U64, a -> QtList(a)
	inserted = |self, at, row| {
		{ chunks, count, number, stamp, log, limit } = self
		QtList.changed(QtList.put(chunks, at, row), count + 1, number, stamp, log, limit, QtList.kind_insert, at, at)
	}

	append : QtList(a), a -> QtList(a)
	append = |self, row| QtList.inserted(self, self.count, row)

	prepend : QtList(a), a -> QtList(a)
	prepend = |self, row| QtList.inserted(self, 0, row)

	## Take out row `index`. Like `List.drop_at`, a row that isn't there changes
	## nothing.
	remove : QtList(a), U64 -> QtList(a)
	remove = |self, index| {
		{ chunks, count, number, stamp, log, limit } = self
		if index < count {
			QtList.changed(QtList.take(chunks, index), count - 1, number, stamp, log, limit, QtList.kind_remove, index, index)
		} else {
			{ chunks, count, number, stamp, log, limit }
		}
	}

	## Row `from` becomes row `to`, and the rows between them make room. In QML
	## the row keeps its delegate, with all that the delegate knows.
	## Both rows have to be there. Moving a row to its own place changes nothing.
	move : QtList(a), U64, U64 -> Try(QtList(a), [OutOfBounds])
	move = |self, from, to|
		if from >= self.count or to >= self.count {
			Err(OutOfBounds)
		} else if from == to {
			Ok(self)
		} else {
			match QtList.get(self, from) {
				Ok(row) => {
					{ chunks, count, number, stamp, log, limit } = self
					Ok(QtList.changed(QtList.put(QtList.take(chunks, from), to, row), count, number, stamp, log, limit, QtList.kind_move, from, to))
				}
				Err(_) => Err(OutOfBounds)
			}
		}

	## Other rows altogether. All of them are sent.
	replace : QtList(a), List(a) -> QtList(a)
	replace = |self, rows| {
		{ chunks: _, count, number, stamp, log, limit } = self
		QtList.changed(QtList.chunked(rows), rows.len(), number, stamp, log, limit, QtList.kind_replace, count, rows.len())
	}

	## Change every row. All of them are sent.
	map : QtList(a), (a -> a) -> QtList(a)
	map = |self, change| {
		{ chunks, count, number, stamp, log, limit } = self
		QtList.changed(chunks.map(|chunk| chunk.map(change)), count, number, stamp, log, limit, QtList.kind_replace, count, count)
	}

	## The list after a change of `kind`.
	changed : List(List(a)), U64, U64, U64, List(Change), U64, U8, U64, U64 -> QtList(a)
	changed = |chunks, count, number, stamp, log, limit, kind, at, to| {
		recent = if log.len() >= limit * 2 { log.take_last(limit) } else { log }
		{
			chunks,
			count,
			number: number + 1,
			# Depends on every change so far. Two lists with the same version and
			# the same stamp were, as far as can be told, changed the same way.
			stamp: stamp.times_wrap(11400714819323198485).plus_wrap(at.times_wrap(31).plus_wrap(to).times_wrap(8).plus_wrap(kind.to_u64())),
			log: recent.append({ kind, at, to, before: stamp }),
			limit,
		}
	}

	## The blocks with `row` in front of row `index`, or after the last row. A
	## block that gets too long is split in two new ones.
	put : List(List(a)), U64, a -> List(List(a))
	put = |chunks, index, row|
		if chunks.is_empty() {
			[List.with_capacity(QtList.chunk_max).append(row)]
		} else {
			{ block, at } = QtList.locate(chunks, index)
			grown = chunks.update(block, |chunk| QtList.carry(chunk.append(row), chunk.len(), at)) ?? chunks
			if QtList.size_of(grown, block) > QtList.chunk_max {
				QtList.split(grown, block)
			} else {
				grown
			}
		}

	## Block `block` as two blocks, each in its own new memory.
	split : List(List(a)), U64 -> List(List(a))
	split = |chunks, block|
		match chunks.replace(block, []) {
			Ok({ list, prev }) => {
				half = prev.len() // 2
				first = List.with_capacity(QtList.chunk_max).append_sublist(prev, { start: 0, len: half })
				second = List.with_capacity(QtList.chunk_max).append_sublist(prev, { start: half, len: prev.len() - half })
				with_first = list.set(block, first) ?? list
				QtList.carry(with_first.append(second), with_first.len(), block + 1)
			}
			Err(_) => chunks
		}

	## The blocks without row `index`. A block that becomes empty goes.
	take : List(List(a)), U64 -> List(List(a))
	take = |chunks, index| {
		{ block, at } = QtList.locate(chunks, index)
		smaller = chunks.update(block, |chunk| QtList.rows_without(chunk, at)) ?? chunks
		if smaller.len() > 1 and QtList.size_of(smaller, block) == 0 {
			QtList.rows_without(smaller, block)
		} else {
			smaller
		}
	}

	## The rows without row `index`, in the block of memory they are in.
	## `List.drop_at` of the first or the last row doesn't move the others: it
	## gives a list that is a part of its block (a "seamless slice"). The row
	## that was dropped is still in the block then, and is freed only with it:
	## a strong handle in it would keep its object. And Roc can't make such a
	## list longer or take a row out of its middle where it is, so the next
	## `insert` or `remove` would copy all rows. A row out of the middle is
	## freed at once and moves the others, so the row to take out changes
	## places with its neighbour first. Of two rows, the other one goes into a
	## block of its own.
	rows_without : List(b), U64 -> List(b)
	rows_without = |rows, index| {
		count = rows.len()
		if index >= count or count == 1 {
			rows.drop_at(index)
		} else if count == 2 {
			match rows.get(1 - index) {
				Ok(other) => List.with_capacity(QtList.chunk_max).append(other)
				Err(_) => rows.drop_at(index)
			}
		} else if index == 0 {
			(rows.swap(0, 1) ?? rows).drop_at(1)
		} else if index == count - 1 {
			(rows.swap(index - 1, index) ?? rows).drop_at(index - 1)
		} else {
			rows.drop_at(index)
		}
	}

	## Row `from` to row `to` by swapping it with its neighbours, which changes
	## the list where it is. `List.insert` always makes a new list.
	carry : List(b), U64, U64 -> List(b)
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
			Err(AllRows) => QtList.all_rows(self.chunks, encode_row, nodes.append(field))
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
								match QtList.get(self, now) {
									Ok(row) => {
										start = $out.append(field).append(QtValue.node(QtValue.kind_splice, "", change.at.to_i64_wrap())).append(QtValue.int(gone)).append(QtValue.list_start)
										$out = encode_row(row, start)?.append(QtValue.end)
									}
									Err(_) => {
										return QtList.all_rows(self.chunks, encode_row, nodes.append(field))
									}
								}
							Err(Gone) =>
								if change.kind == QtList.kind_insert {
									# Inserted and removed again: sending neither would
									# shift the rows of the changes between the two.
									return QtList.all_rows(self.chunks, encode_row, nodes.append(field))
								}
						}
					}
					$next = $next + 1
				}
				Ok($out)
			}
		}
	}

	all_rows : List(List(a)), (a, List(QtValue.Node) -> Try(List(QtValue.Node), err)), List(QtValue.Node) -> Try(List(QtValue.Node), err)
	all_rows = |chunks, encode_row, nodes| QtList.rows_from(chunks, encode_row, nodes.append(QtValue.list_start))

	## The rows after the start of their list.
	rows_from : List(List(a)), (a, List(QtValue.Node) -> Try(List(QtValue.Node), err)), List(QtValue.Node) -> Try(List(QtValue.Node), err)
	rows_from = |chunks, encode_row, nodes| {
		var $out = nodes
		for chunk in chunks {
			for row in chunk {
				$out = encode_row(row, $out)?
			}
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

		|self, nodes| QtList.encode_as(self, mode, encode_row, nodes)
	}

	## How the list encodes, with `encode_row` for its rows (see `QtObject.shown`).
	encode_as : QtList(a), [Default, Brief, Since(List(QtValue.Asked)), Snapshot, Computed], (a, List(QtValue.Node) -> Try(List(QtValue.Node), err)), List(QtValue.Node) -> Try(List(QtValue.Node), err)
	encode_as = |self, mode, encode_row, nodes|
			match (mode, QtList.prop_name(nodes)) {
				(Brief, Ok(_)) => Ok(QtList.brief(self, nodes))
				(Since(wanted), Ok(name)) =>
					match wanted.find_first(|ask| ask.name == name) {
						Ok(ask) => Ok(QtList.changes_since(self, ask, encode_row, nodes.append(QtValue.list_start))?.append(QtValue.end))
						Err(_) => Ok(QtList.brief(self, nodes))
					}
				(Snapshot, _) => QtList.all_rows(self.chunks, encode_row, nodes.append(QtValue.tag("QtList", 2)).append(QtValue.int(self.limit.to_i64_wrap())))
				# The props as they are at the start.
				(Default, Ok(_)) => QtList.all_rows(self.chunks, encode_row, nodes)
				# Not a prop itself: inside another value, or in what `with_computed`
				# made. All rows go at every change, and the list says so with a
				# mark that the host warns about once.
				_ => QtList.rows_from(self.chunks, encode_row, nodes.append(QtValue.list_start_whole))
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

expect test_names.set(1, "B").map_ok(QtList.items) == Ok(["a", "B", "c", "d"])
expect test_names.update(1, |name| "${name}!").map_ok(QtList.items) == Ok(["a", "b!", "c", "d"])
expect test_names.insert(1, "x").map_ok(QtList.items) == Ok(["a", "x", "b", "c", "d"])
expect test_names.insert(4, "x").map_ok(QtList.items) == Ok(["a", "b", "c", "d", "x"])
# Like `List`: a row that isn't there is an error.
expect test_names.set(4, "x").map_ok(QtList.items) == Err(OutOfBounds)
expect test_names.update(4, |name| name).map_ok(QtList.items) == Err(OutOfBounds)
expect test_names.insert(5, "x").map_ok(QtList.items) == Err(OutOfBounds)
expect test_names.move(0, 4).map_ok(QtList.items) == Err(OutOfBounds)
expect test_names.move(4, 0).map_ok(QtList.items) == Err(OutOfBounds)
expect test_names.append("x").prepend("y").items() == ["y", "a", "b", "c", "d", "x"]
expect test_names.remove(1).items() == ["a", "c", "d"]
expect test_names.remove(0).items() == ["b", "c", "d"]
expect test_names.remove(3).items() == ["a", "b", "c"]
expect test_names.remove(0).remove(0).items() == ["c", "d"]
expect test_names.remove(0).remove(0).remove(0).items() == ["d"]
expect test_names.remove(0).remove(0).remove(0).remove(0).items() == []
expect test_names.remove(0).append("x").remove(1).prepend("y").items() == ["y", "b", "d", "x"]
expect test_names.move(0, 2).map_ok(QtList.items) == Ok(["b", "c", "a", "d"])
expect test_names.move(3, 1).map_ok(QtList.items) == Ok(["a", "d", "b", "c"])
expect test_names.replace(["z"]).items() == ["z"]
expect test_names.map(|name| "${name}${name}").items() == ["aa", "bb", "cc", "dd"]

# A row that isn't there, removed, and a row moved to its own place change
# nothing, and are not a change.
expect test_names.remove(4).move(2, 2).map_ok(QtList.version) == Ok(0)
expect test_names.set(0, "x").map_ok(|list| list.remove(0).version()) == Ok(2)

# The list after a change a test makes, which must be there.
test_ok : Try(QtList(Str), [OutOfBounds]) -> QtList(Str)
test_ok = |done|
	match done {
		Ok(list) => list
		Err(OutOfBounds) => crash "a change in a test was out of bounds"
	}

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
	test_changes(test_names, test_ok(test_names.set(2, "C")))
	== [QtValue.node(QtValue.kind_field, "", 0), QtValue.node(QtValue.kind_splice, "", 2), QtValue.int(1), QtValue.list_start, QtValue.str("C"), QtValue.end]

expect
	test_changes(test_names, test_ok(test_names.insert(1, "x")))
	== [QtValue.node(QtValue.kind_field, "", 0), QtValue.node(QtValue.kind_splice, "", 1), QtValue.int(0), QtValue.list_start, QtValue.str("x"), QtValue.end]

expect
	test_changes(test_names, test_names.remove(3))
	== [QtValue.node(QtValue.kind_field, "", 0), QtValue.node(QtValue.kind_splice, "", 3), QtValue.int(1), QtValue.list_start, QtValue.end]

expect test_changes(test_names, test_ok(test_names.move(3, 0))) == [QtValue.node(QtValue.kind_field, "", 0), QtValue.node(QtValue.kind_move, "", 3), QtValue.int(0)]

# All rows after `replace`.
expect test_changes(test_names, test_names.replace(["z"])) == [QtValue.node(QtValue.kind_field, "", 0), QtValue.list_start, QtValue.str("z"), QtValue.end]

# Several changes in one call: each row is sent as it is in the end.
# As an app writes it: `?` after each change that can fail.
test_several : QtList(Str) -> Try(QtList(Str), [OutOfBounds])
test_several = |list| list.set(0, "A")?.insert(0, "x")?.move(1, 4)?.remove(1).update(3, |name| "${name}!")?.append("y").move(4, 0)

expect {
	new = test_ok(test_several(test_names))
	new.items() == ["y", "x", "c", "d", "A!"] and test_follows(test_names, new)
}

# Set and then removed: the set is left out. Inserted and then removed: all rows.
expect {
	new = test_ok(test_names.set(1, "B")).remove(1)
	test_changes(test_names, new).len() == 5 and test_follows(test_names, new)
}

expect {
	new = test_ok(test_ok(test_names.insert(1, "x")).set(0, "A")).remove(1)
	test_changes(test_names, new).len() == 7 and test_follows(test_names, new)
}

# The host is several calls behind (a part that was not asked for a while).
expect {
	sent = test_ok(test_names.set(0, "A"))
	new = sent.remove(2).append("e")
	test_changes(sent, new).len() == 11 and test_follows(sent, new)
}

# Up to the threshold the changes are sent, one more and all rows are.
test_again = |list, times| List.repeat(0.U8, times).fold(list, |so_far, _| test_ok(so_far.update(0, |name| name)))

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
	sent = test_ok(test_ok(test_names.set(0, "A")).set(1, "B"))
	undone = test_ok(test_names.set(0, "A"))
	other = test_ok(test_names.set(0, "A")).remove(1)
	test_changes(sent, undone).len() == 7 and test_follows(sent, undone) and test_changes(sent, other).len() == 6 and test_follows(sent, other)
}

# A new list in place of the old one is told apart by its length, if at all:
# use `replace`.
expect test_follows(test_names, QtList.from_list(["z"]))

# Lists of many blocks: every change is made to a plain list too, and both must
# have the same rows, also after blocks were split and emptied.
test_many : U64 -> List(Str)
test_many = |count| test_upto(count).map(|n| "r${n.to_str()}")

test_upto : U64 -> List(U64)
test_upto = |count| {
	var $numbers = List.with_capacity(count)
	var $n = 0
	while $n < count {
		$numbers = $numbers.append($n)
		$n = $n + 1
	}
	$numbers
}

# One step of a fixed series of changes, the same on both lists.
test_step : (QtList(Str), List(Str)), U64 -> (QtList(Str), List(Str))
test_step = |(list, plain), i| {
	size = plain.len()
	at = (i * 7919) % (size + 1)
	inside = if size == 0 { 0 } else { (i * 104729) % size }
	match i % 5 {
		0 => (test_ok(list.insert(at, "n${i.to_str()}")), plain.insert(at, "n${i.to_str()}") ?? plain)
		1 => (list.remove(inside), plain.drop_at(inside))
		2 => (list.update(inside, |row| "${row}!") ?? list, plain.update(inside, |row| "${row}!") ?? plain)
		3 => {
			to = (i * 31) % (if size == 0 { 1 } else { size })
			row = plain.get(inside) ?? "?"
			moved = if inside < size and to < size and inside != to { plain.drop_at(inside).insert(to, row) ?? plain } else { plain }
			(list.move(inside, to) ?? list, moved)
		}
		_ => (list.append("a${i.to_str()}"), plain.append("a${i.to_str()}"))
	}
}

test_run : U64, U64 -> (QtList(Str), List(Str))
test_run = |rows, steps| test_upto(steps).fold((QtList.from_list(test_many(rows)), test_many(rows)), test_step)

expect {
	(list, plain) = test_run(1000, 2000)
	list.items() == plain and list.len() == plain.len()
}

# Inserts in one place split its block again and again.
expect {
	list = test_upto(700).fold(QtList.from_list(test_many(300)), |so_far, n| test_ok(so_far.insert(150, "x${n.to_str()}")))
	list.len() == 1000 and list.get(150) == Ok("x699") and list.get(849) == Ok("x0") and list.get(850) == Ok("r150") and list.get(999) == Ok("r299")
}

# Removing all rows empties every block, and the list can grow again.
expect {
	empty = test_upto(600).fold(QtList.from_list(test_many(600)), |so_far, _| so_far.remove(0))
	empty.is_empty() and empty.append("a").items() == ["a"]
}

# The host can follow changes across blocks.
expect {
	old = QtList.from_list(test_many(1000))
	new = test_ok(test_ok(test_ok(test_ok(old.move(5, 990)).insert(500, "x")).remove(130).update(700, |row| "${row}!")).move(999, 0))
	test_follows(old, new)
}

expect {
	list = QtList.from_list(test_many(1000))
	list.find_first_index(|row| row == "r777") == Ok(777) and list.fold(0, |n, _| n + 1) == 1000 and list.map(|row| "${row}?").get(999) == Ok("r999?")
}
