import QtValue

## Rows by key, in no order, that remember what was done to them: the source
## for long tables that QML shows filtered, sorted and in pages.
##
##     Model : { contacts : QtCache(U64, Contact), filter : Str, page : U64 }
##
##     update = |model, slot|
##         match slot {
##             Rename(id, name) => { ..model, contacts: model.contacts.update(id, |c| { ..c, name }) }
##             Add(contact) => { ..model, contacts: model.contacts.insert(contact.id, contact) }
##             Remove(id) => { ..model, contacts: model.contacts.remove(id) }
##             Loaded(rows) => { ..model, contacts: model.contacts.load(rows, |c| c.id) }
##         }
##
## QML never sees the cache itself. It sees a view of it (`view`, and
## `QtObject.with_view`), which says which rows, in which order, which page of
## them, and what a row looks like to QML:
##
##     .with_view(
##         |model|
##             model.contacts.view()
##                 .filter_with(model.filter, |c, text| c.name.contains(text))
##                 .sort_by(|c| Text(c.name))
##                 .page(model.page, 50)
##                 .map(|c| { id: c.id, name: c.name, city: c.city }),
##         |rows, info| { visible: rows, total: info.total, pages: info.pages },
##     )
##
## The view keeps the order of its rows from call to call. When the cache
## changed, it reads the changes, moves just those rows to their new places, and
## tells QML about the rows of its page that came, went, moved or changed.
##
## The functions are pure, so they work in any helper. Every change gives the
## cache a new version and is written down (which slot, not the row); a view
## remembers the version it has seen. After more than 64 changes since then
## (`change_threshold_for_full_reset` sets another number) the view is worked
## out anew from all rows.
##
## Rules:
##
## - Change the cache in the state only with these functions. To put other rows
##   in its place use `load`, not a new `from_list`: a view can only tell two
##   caches apart by their history.
## - For a change in place, nothing else may hold the cache while the handler
##   runs, as in a handler that can't fail. With one that can, the platform
##   keeps the old state for the error.
## - A `QtList` is the type for a list whose order the app decides.
QtCache(key, row) := {
	# A row keeps its slot for as long as it is in the cache, and a view names
	# rows by their slots. The slot of a row that went is used for the next new
	# one. The slots are in blocks of 256 (`slot_block`): when the old state is
	# kept (a handler that can fail), a change copies one block, not all slots.
	slots : List(List([Used(key, row), Free])),
	index : Dict(key, U64),
	spare : List(U64),
	count : U64,
	number : U64,
	stamp : U64,
	log : List({ kind : U8, slot : U64, before : U64 }),
	limit : U64,
}.{

	## One change: `slot` is where the row is or was, `before` the cache's stamp
	## before it. The row from before is not kept: nothing here holds a row that
	## left the cache, so what the row holds (the handle of an object) goes when
	## the row does, in the same call.
	Change : { kind : U8, slot : U64, before : U64 }

	kind_add : U8
	kind_add = 0

	kind_update : U8
	kind_update = 1

	kind_remove : U8
	kind_remove = 2

	kind_reset : U8
	kind_reset = 3

	## How many slots a block has. All blocks but the last are full.
	slot_block : U64
	slot_block = 256

	## The slots as blocks.
	blocks_of : List([Used(key, row), Free]) -> List(List([Used(key, row), Free]))
	blocks_of = |flat| {
		var $blocks = List.with_capacity(flat.len() // QtCache.slot_block + 1)
		var $start = 0
		while $start < flat.len() {
			$blocks = $blocks.append(List.with_capacity(QtCache.slot_block).append_sublist(flat, { start: $start, len: QtCache.slot_block }))
			$start = $start + QtCache.slot_block
		}
		$blocks
	}

	## How many slots there are, used or free.
	slot_total : List(List([Used(key, row), Free])) -> U64
	slot_total = |slots|
		match slots.last() {
			Ok(last) => (slots.len() - 1) * QtCache.slot_block + last.len()
			Err(_) => 0
		}

	slot_get : List(List([Used(key, row), Free])), U64 -> Try([Used(key, row), Free], [OutOfBounds])
	slot_get = |slots, slot|
		match slots.get(slot // QtCache.slot_block) {
			Ok(entries) => entries.get(slot % QtCache.slot_block)
			Err(_) => Err(OutOfBounds)
		}

	## `slots` with `value` in `slot`, where they are.
	slot_put : List(List([Used(key, row), Free])), U64, [Used(key, row), Free] -> List(List([Used(key, row), Free]))
	slot_put = |slots, slot, value|
		match slots.update(slot // QtCache.slot_block, |entries| QtCache.put_at(entries, slot % QtCache.slot_block, value)) {
			Ok(done) => done
			Err(OutOfBounds) => []
		}

	## `slots` with one more slot, at `slot_total`.
	slot_append : List(List([Used(key, row), Free])), [Used(key, row), Free] -> List(List([Used(key, row), Free]))
	slot_append = |slots, value| {
		room =
			match slots.last() {
				Ok(last) => last.len() < QtCache.slot_block
				Err(_) => Bool.False
			}
		if room {
			match slots.update(slots.len() - 1, |entries| entries.append(value)) {
				Ok(done) => done
				Err(OutOfBounds) => []
			}
		} else {
			slots.append(List.with_capacity(QtCache.slot_block).append(value))
		}
	}

	empty : () -> QtCache(key, row)
	empty = || { slots: [], index: Dict.empty(), spare: [], count: 0, number: 0, stamp: 0, log: [], limit: 64 }

	## A new cache with these rows, version 0. Of two rows with the same key the
	## later one is kept.
	##
	##     QtCache.from_list(contacts, |c| c.id)
	from_list : List(row), (row -> key) -> QtCache(key, row)
		where [key.is_eq : key, key -> Bool, key.to_hash : key, Hasher -> Hasher]
	from_list = |list, key_of| QtCache.from_pairs(list.map(|row| (key_of(row), row)), 64)

	from_pairs : List((key, row)), U64 -> QtCache(key, row)
		where [key.is_eq : key, key -> Bool, key.to_hash : key, Hasher -> Hasher]
	from_pairs = |pairs, limit| {
		var $slots = List.with_capacity(pairs.len())
		var $index = Dict.with_capacity(pairs.len())
		for (key, row) in pairs {
			match $index.get(key) {
				Ok(slot) => {
					$slots = QtCache.put_at($slots, slot, Used(key, row))
				}
				Err(_) => {
					$index = $index.insert(key, $slots.len())
					$slots = $slots.append(Used(key, row))
				}
			}
		}
		count = $slots.len()
		{ slots: QtCache.blocks_of($slots), index: $index, spare: [], count, number: 0, stamp: count, log: [], limit }
	}

	## After more changes than this since a view last looked, the view is worked
	## out from all rows instead of from the changes, and QML gets its whole page:
	## one handler that changes 1,000 rows one by one is better told as one new
	## page. 64 unless set here. The cache keeps that many changes, and up to
	## twice as many before it drops the older half. 0 does it after every change.
	##
	##     QtCache.from_list(rows, |r| r.id).change_threshold_for_full_reset(500)
	change_threshold_for_full_reset : QtCache(key, row), U64 -> QtCache(key, row)
	change_threshold_for_full_reset = |self, changes| {
		{ slots, index, spare, count, number, stamp, log, limit: _ } = self
		{ slots, index, spare, count, number, stamp, log: log.take_last(changes), limit: changes }
	}

	len : QtCache(key, row) -> U64
	len = |self| self.count

	is_empty : QtCache(key, row) -> Bool
	is_empty = |self| self.count == 0

	get : QtCache(key, row), key -> Try(row, [KeyNotFound])
		where [key.is_eq : key, key -> Bool, key.to_hash : key, Hasher -> Hasher]
	get = |self, key|
		match self.index.get(key) {
			Ok(slot) =>
				match QtCache.slot_get(self.slots, slot) {
					Ok(Used(_, row)) => Ok(row)
					_ => Err(KeyNotFound)
				}
			Err(_) => Err(KeyNotFound)
		}

	contains : QtCache(key, row), key -> Bool
		where [key.is_eq : key, key -> Bool, key.to_hash : key, Hasher -> Hasher]
	contains = |self, key| self.index.contains(key)

	## The keys, in no order that means anything.
	keys : QtCache(key, row) -> List(key)
	keys = |self|
		self.slots.join().keep_oks(
			|slot|
				match slot {
					Used(key, _) => Ok(key)
					Free => Err(Free)
				},
		)

	## The rows, in the order of `keys`.
	rows : QtCache(key, row) -> List(row)
	rows = |self|
		self.slots.join().keep_oks(
			|slot|
				match slot {
					Used(_, row) => Ok(row)
					Free => Err(Free)
				},
		)

	fold : QtCache(key, row), state, (state, key, row -> state) -> state
	fold = |self, start, step|
		self.slots.fold(
			start,
			|outer, entries|
				entries.fold(
					outer,
					|so_far, slot|
						match slot {
							Used(key, row) => step(so_far, key, row)
							Free => so_far
						},
				),
		)

	## How many changes were made to it. A cache that was changed has another
	## version than before.
	version : QtCache(key, row) -> U64
	version = |self| self.number

	## Put `row` under `key`: a new row, or in the place of the one that is there.
	insert : QtCache(key, row), key, row -> QtCache(key, row)
		where [key.is_eq : key, key -> Bool, key.to_hash : key, Hasher -> Hasher]
	insert = |self, key, row| {
		{ slots, index, spare, count, number, stamp, log, limit } = self
		match index.get(key) {
			Ok(slot) => {
				QtCache.changed(QtCache.slot_put(slots, slot, Used(key, row)), index, spare, count, number, stamp, log, limit, QtCache.kind_update, slot)
			}
			Err(_) =>
				match spare.last() {
					Ok(slot) => QtCache.changed(QtCache.slot_put(slots, slot, Used(key, row)), index.insert(key, slot), spare.drop_last(1), count + 1, number, stamp, log, limit, QtCache.kind_add, slot)
					Err(_) => {
						slot = QtCache.slot_total(slots)
						QtCache.changed(QtCache.slot_append(slots, Used(key, row)), index.insert(key, slot), spare, count + 1, number, stamp, log, limit, QtCache.kind_add, slot)
					}
				}
		}
	}

	## Change the row under `key` with a function. A key that isn't there changes
	## nothing, here and in `remove`.
	update : QtCache(key, row), key, (row -> row) -> QtCache(key, row)
		where [key.is_eq : key, key -> Bool, key.to_hash : key, Hasher -> Hasher]
	update = |self, key, change| {
		{ slots, index, spare, count, number, stamp, log, limit } = self
		found =
			match index.get(key) {
				Ok(slot) =>
					match QtCache.slot_get(slots, slot) {
						Ok(Used(_, old)) => Ok((slot, old))
						_ => Err(KeyNotFound)
					}
				Err(_) => Err(KeyNotFound)
			}
		match found {
			Ok((slot, old)) => QtCache.changed(QtCache.slot_put(slots, slot, Used(key, change(old))), index, spare, count, number, stamp, log, limit, QtCache.kind_update, slot)
			Err(KeyNotFound) => { slots, index, spare, count, number, stamp, log, limit }
		}
	}

	remove : QtCache(key, row), key -> QtCache(key, row)
		where [key.is_eq : key, key -> Bool, key.to_hash : key, Hasher -> Hasher]
	remove = |self, key| {
		{ slots, index, spare, count, number, stamp, log, limit } = self
		match index.get(key) {
			Ok(slot) => {
				QtCache.changed(QtCache.slot_put(slots, slot, Free), index.remove(key), spare.append(slot), count - 1, number, stamp, log, limit, QtCache.kind_remove, slot)
			}
			Err(_) => { slots, index, spare, count, number, stamp, log, limit }
		}
	}

	## `insert` for each row, with its key from `key_of`.
	insert_many : QtCache(key, row), List(row), (row -> key) -> QtCache(key, row)
		where [key.is_eq : key, key -> Bool, key.to_hash : key, Hasher -> Hasher]
	insert_many = |self, list, key_of| {
		var $cache = self
		for row in list {
			$cache = QtCache.insert($cache, key_of(row), row)
		}
		$cache
	}

	remove_many : QtCache(key, row), List(key) -> QtCache(key, row)
		where [key.is_eq : key, key -> Bool, key.to_hash : key, Hasher -> Hasher]
	remove_many = |self, gone| {
		var $cache = self
		for key in gone {
			$cache = QtCache.remove($cache, key)
		}
		$cache
	}

	## No rows. Views are worked out anew.
	clear : QtCache(key, row) -> QtCache(key, row)
	clear = |self| {
		{ slots: _, index: _, spare: _, count: _, number, stamp, log, limit } = self
		QtCache.changed([], Dict.empty(), [], 0, number, stamp, log, limit, QtCache.kind_reset, 0)
	}

	## Make the cache hold exactly the rows of a list, as a fresh list from a server or a
	## database would have them. It is compared with what is there, by key: rows
	## with new keys come, rows whose keys are not in the list go, and a row that
	## differs from the one under its key takes its place. A row that is the same
	## is not a change, so a view hears only of what really changed.
	load : QtCache(key, row), List(row), (row -> key) -> QtCache(key, row)
		where [key.is_eq : key, key -> Bool, key.to_hash : key, Hasher -> Hasher, row.is_eq : row, row -> Bool]
	load = |self, list, key_of| {
		var $wanted = Dict.with_capacity(list.len())
		for row in list {
			$wanted = $wanted.insert(key_of(row), {})
		}
		wanted = $wanted
		gone = QtCache.keys(self).drop_if(|key| wanted.contains(key))
		var $cache = QtCache.remove_many(self, gone)
		for row in list {
			key = key_of(row)
			same =
				match QtCache.get($cache, key) {
					Ok(old) => old == row
					Err(KeyNotFound) => Bool.False
				}
			if !same {
				$cache = QtCache.insert($cache, key, row)
			}
		}
		$cache
	}

	## The cache after a change of `kind` to the row in `slot`.
	changed : List(List([Used(key, row), Free])), Dict(key, U64), List(U64), U64, U64, U64, List(Change), U64, U8, U64 -> QtCache(key, row)
	changed = |slots, index, spare, count, number, stamp, log, limit, kind, slot| {
		recent = if log.len() >= limit * 2 { log.take_last(limit) } else { log }
		{
			slots,
			index,
			spare,
			count,
			number: number + 1,
			# Depends on every change so far. Two caches with the same version and
			# the same stamp were, as far as can be told, changed the same way.
			stamp: stamp.times_wrap(11400714819323198485).plus_wrap(slot.times_wrap(8).plus_wrap(kind.to_u64())),
			log: recent.append({ kind, slot, before: stamp }),
			limit,
		}
	}

	## `list` with `value` at `at`, where the list is. Not `list.set(at, value) ?? list`:
	## a list that is named again for the case of an error may be copied.
	put_at : List(a), U64, a -> List(a)
	put_at = |list, at, value|
		match list.set(at, value) {
			Ok(done) => done
			Err(OutOfBounds) => []
		}

	## The row in `slot`.
	row_at : QtCache(key, row), U64 -> Try(row, [Free])
	row_at = |self, slot|
		match QtCache.slot_get(self.slots, slot) {
			Ok(Used(_, row)) => Ok(row)
			_ => Err(Free)
		}

	## The changes that lead from the version with this number and stamp to the
	## cache as it is, if it is one of the last versions of this cache and the
	## changes can be followed one by one.
	since : QtCache(key, row), U64, U64 -> Try(List(Change), [AllRows])
	since = |self, number, stamp| {
		if number > self.number {
			return Err(AllRows)
		}
		count = self.number - number
		if count > self.limit or count > self.log.len() {
			return Err(AllRows)
		}
		changes = self.log.take_last(count)
		was =
			match changes.first() {
				Ok(change) => change.before
				Err(_) => self.stamp
			}
		if was != stamp or changes.any(|change| change.kind == QtCache.kind_reset) {
			Err(AllRows)
		} else {
			Ok(changes)
		}
	}

	## A slot that changed since a view last looked. `replaced` says that the
	## row went, so what is there now is another row.
	Touched : { slot : U64, replaced : Bool }

	## The slots that changes were made to, each once.
	touched_slots : List(Change) -> List(Touched)
	touched_slots = |changes| {
		var $all = []
		for change in changes {
			gone = change.kind == QtCache.kind_remove
			match $all.find_first_index(|one| one.slot == change.slot) {
				Ok(at) => {
					if gone {
						$all = QtCache.put_at($all, at, { slot: change.slot, replaced: Bool.True })
					}
				}
				Err(_) => {
					$all = $all.append({ slot: change.slot, replaced: gone })
				}
			}
		}
		$all
	}

	## What rows are sorted by, as `sort_by` takes it:
	##
	## - `Text`: letters first to last, capital or not (for ASCII letters; other
	##   letters by their bytes)
	## - `TextExact`: by the bytes of the text, so "Z" comes before "a"
	## - `Int`, `Nat`, `Dec`, `Float`: by the number
	##
	## Rows that are the same in this stay in the order of the cache.
	SortKey : [Text(Str), TextExact(Str), Int(I64), Nat(U64), Dec(Dec), Float(F64)]

	## A sort key made ready to be compared many times.
	Rank : [Bytes(List(U8)), Int(I64), Nat(U64), Dec(Dec), Float(F64), None]

	rank_of : SortKey -> Rank
	rank_of = |by|
		match by {
			Text(text) => Bytes(text.with_ascii_lowercased().to_utf8())
			TextExact(text) => Bytes(text.to_utf8())
			Int(number) => Int(number)
			Nat(number) => Nat(number)
			Dec(number) => Dec(number)
			Float(number) => Float(number)
		}

	order : Rank, Rank -> [Before, Same, After]
	order = |a, b|
		match (a, b) {
			(Bytes(x), Bytes(y)) => QtCache.order_bytes(x, y)
			(Int(x), Int(y)) => if x < y { Before } else if x > y { After } else { Same }
			(Nat(x), Nat(y)) => if x < y { Before } else if x > y { After } else { Same }
			(Dec(x), Dec(y)) => if x < y { Before } else if x > y { After } else { Same }
			(Float(x), Float(y)) => if x < y { Before } else if x > y { After } else { Same }
			# Keys of two kinds in one view: one kind after the other, so that
			# it is still an order.
			_ => {
				x = QtCache.kind_of(a)
				y = QtCache.kind_of(b)
				if x < y { Before } else if x > y { After } else { Same }
			}
		}

	kind_of : Rank -> U8
	kind_of = |rank|
		match rank {
			None => 0
			Bytes(_) => 1
			Int(_) => 2
			Nat(_) => 3
			Dec(_) => 4
			Float(_) => 5
		}

	order_bytes : List(U8), List(U8) -> [Before, Same, After]
	order_bytes = |a, b| {
		shared = a.len().min(b.len())
		var $at = 0
		while $at < shared {
			x = a.get($at) ?? 0
			y = b.get($at) ?? 0
			if x != y {
				return if x < y { Before } else { After }
			}
			$at = $at + 1
		}
		if a.len() < b.len() { Before } else if a.len() > b.len() { After } else { Same }
	}

	## Whether the row with rank `a` in slot `i` comes before the one with rank
	## `b` in slot `j`. No two rows are the same in this.
	comes_before : Rank, U64, Rank, U64 -> Bool
	comes_before = |a, i, b, j|
		match QtCache.order(a, b) {
			Before => Bool.True
			After => Bool.False
			Same => i < j
		}

	order_in : Rank, U64, Rank, U64 -> [Before, Same, After]
	order_in = |a, i, b, j|
		match QtCache.order(a, b) {
			Same => if i < j { Before } else if i > j { After } else { Same }
			other => other
		}

	## What a view tells about itself: how many rows pass its filter, the page
	## it shows (the last one, if the page asked for is past the end; from 0), and
	## how many pages there are (at least 1).
	Info : { total : U64, page : U64, pages : U64 }

	## One change to the rows of the page QML has, in the order to make them:
	## the row at a place is another one or changed, a row comes in at a place, the
	## row at a place goes, or the row at a place moves to another.
	Op(out) : [Set(U64, out), Insert(U64, out), Remove(U64), Move(U64, U64)]

	## What a view remembers from call to call: the slots of the rows that pass
	## its filter, in its order (first to last, also for a view that shows them
	## last to first), the version of the cache that this is for, what the filter
	## and the order depended on, and the page QML has. `member` says for each
	## slot of the cache whether its row is in `shown`.
	Seen(on) : { shown : List(U64), member : List(Bool), number : U64, stamp : U64, on : on, first : U64, stop : U64, reversed : Bool, page : U64, pages : U64 }

	## All rows of the cache as a view, to say more about with `filter`,
	## `sort_by`, `page` and `map`. See `QtObject.with_view`.
	view : QtCache(key, row) -> View(key, row, row, {})
	view = |self| {
		source: self,
		keep: |_| Bool.True,
		rank: |_| None,
		sorted: Bool.False,
		reversed: Bool.False,
		number: 0,
		size: 0,
		shape: |row| row,
		on: {},
	}

	## Which rows of a cache QML shows, and how. `out` is the row QML gets, and
	## `on` is what the filter and the order depend on: when it is another value
	## than at the last call, the rows are filtered and sorted anew.
	##
	## The steps always work in this order, however they are written: filter,
	## sort, page, map. `filter` and `sort_by` see the rows of the cache.
	View(key, row, out, on) := {
		source : QtCache(key, row),
		keep : row -> Bool,
		rank : row -> Rank,
		sorted : Bool,
		reversed : Bool,
		number : U64,
		size : U64,
		shape : row -> out,
		on : on,
	}.{
		## Only the rows for which `keep` says so. With several filters a row has
		## to pass all of them.
		##
		## The function must give the same answer for the same row every time: what
		## it reads from the model besides the row goes through `filter_with`.
		filter : View(key, row, row, on), (row -> Bool) -> View(key, row, row, on)
		filter = |self, keep| {
			{ source, keep: also, rank, sorted, reversed, number, size, shape, on } = self
			{ source, keep: |row| also(row) and keep(row), rank, sorted, reversed, number, size, shape, on }
		}

		## A filter that depends on something in the model, such as the text of a
		## search field:
		##
		##     .filter_with(model.search, |c, text| c.name.contains(text))
		##
		## When that value is another one than at the last call, all rows are
		## filtered and sorted again, and QML gets its page anew.
		filter_with : View(key, row, row, on), dep, (row, dep -> Bool) -> View(key, row, row, (on, dep))
		filter_with = |self, dep, keep| {
			{ source, keep: also, rank, sorted, reversed, number, size, shape, on } = self
			{ source, keep: |row| also(row) and keep(row, dep), rank, sorted, reversed, number, size, shape, on: (on, dep) }
		}

		## The order of the rows: by what `by` makes of a row, see `SortKey`.
		##
		##     .sort_by(|c| Text(c.name))
		##
		## A row that changes is moved to its new place. Of several, the last one
		## counts.
		sort_by : View(key, row, row, on), (row -> SortKey) -> View(key, row, row, on)
		sort_by = |self, by| {
			{ source, keep, rank: _, sorted: _, reversed, number, size, shape, on } = self
			{ source, keep, rank: |row| QtCache.rank_of(by(row)), sorted: Bool.True, reversed, number, size, shape, on }
		}

		## An order that depends on something in the model, such as the column
		## the user clicked:
		##
		##     .sort_with(model.column, |c, column| match column { Name => Text(c.name), Age => Nat(c.age) })
		##
		## When that value is another one, all rows are filtered and sorted again.
		sort_with : View(key, row, row, on), dep, (row, dep -> SortKey) -> View(key, row, row, (on, dep))
		sort_with = |self, dep, by| {
			{ source, keep, rank: _, sorted: _, reversed, number, size, shape, on } = self
			{ source, keep, rank: |row| QtCache.rank_of(by(row, dep)), sorted: Bool.True, reversed, number, size, shape, on: (on, dep) }
		}

		## Last to first, if `backwards`. Turning the order around costs nothing
		## but the page that is sent: the rows are not sorted again.
		descending : View(key, row, out, on), Bool -> View(key, row, out, on)
		descending = |self, backwards| {
			{ source, keep, rank, sorted, reversed: _, number, size, shape, on } = self
			{ source, keep, rank, sorted, reversed: backwards, number, size, shape, on }
		}

		## Only `size` rows: page `number`, counted from 0. A page past the end
		## shows the last page. Without this, or with a size of 0, QML gets all
		## rows.
		page : View(key, row, out, on), U64, U64 -> View(key, row, out, on)
		page = |self, index, length| {
			{ source, keep, rank, sorted, reversed, number: _, size: _, shape, on } = self
			{ source, keep, rank, sorted, reversed, number: index, size: length, shape, on }
		}

		## What a row is for QML. The function must depend on the row only: it is
		## asked for a row when the row comes into the page or changes, not when
		## something else in the model changes.
		map : View(key, row, row, on), (row -> out) -> View(key, row, out, on)
		map = |self, shape| {
			{ source, keep, rank, sorted, reversed, number, size, shape: _, on } = self
			{ source, keep, rank, sorted, reversed, number, size, shape, on }
		}

		## The slots of the rows that pass the filter, in order, from all rows.
		arrange : View(key, row, out, on) -> List(U64)
		arrange = |self| {
			keep = self.keep
			if self.sorted {
				rank = self.rank
				var $ranked = List.with_capacity(self.source.count)
				var $slot = 0
				for entries in self.source.slots {
					for entry in entries {
						match entry {
							Used(_, row) => {
								if keep(row) {
									$ranked = $ranked.append({ rank: rank(row), slot: $slot })
								}
							}
							Free => {}
						}
						$slot = $slot + 1
					}
				}
				$ranked.sort_with(|a, b| QtCache.order_in(a.rank, a.slot, b.rank, b.slot)).map(|one| one.slot)
			} else {
				var $slots = List.with_capacity(self.source.count)
				var $slot = 0
				for entries in self.source.slots {
					for entry in entries {
						match entry {
							Used(_, row) => {
								if keep(row) {
									$slots = $slots.append($slot)
								}
							}
							Free => {}
						}
						$slot = $slot + 1
					}
				}
				$slots
			}
		}

		## Which rows page `page` of `size` has when there are `total` rows: from
		## row `first` to before row `stop`, counted in the order QML shows them.
		window : U64, U64, U64 -> { page : U64, pages : U64, first : U64, stop : U64 }
		window = |wanted, size, total|
			if size == 0 {
				{ page: 0, pages: 1, first: 0, stop: U64.highest }
			} else {
				pages = if total == 0 { 1 } else { (total + size - 1) // size }
				shown = wanted.min(pages - 1)
				{ page: shown, pages, first: shown * size, stop: shown * size + size }
			}

		## What to remember of the view, for rows in this order.
		seen_as : View(key, row, out, on), List(U64), List(Bool) -> Seen(on)
		seen_as = |self, shown, member| {
			at = View.window(self.number, self.size, shown.len())
			{ shown, member, number: self.source.number, stamp: self.source.stamp, on: self.on, first: at.first, stop: at.stop, reversed: self.reversed, page: at.page, pages: at.pages }
		}

		## The view worked out from all rows.
		begin : View(key, row, out, on) -> Seen(on)
		begin = |self| {
			shown = View.arrange(self)
			var $member = List.repeat(Bool.False, QtCache.slot_total(self.source.slots))
			for slot in shown {
				$member = QtCache.put_at($member, slot, Bool.True)
			}
			View.seen_as(self, shown, $member)
		}

		info : Seen(on) -> Info
		info = |seen| { total: seen.shown.len(), page: seen.page, pages: seen.pages }

		## The slot of the row QML shows as row `place` of all, if there is one.
		slot_at : List(U64), Bool, U64 -> Try(U64, [OutOfBounds])
		slot_at = |shown, reversed, place|
			if place >= shown.len() {
				Err(OutOfBounds)
			} else if reversed {
				shown.get(shown.len() - 1 - place)
			} else {
				shown.get(place)
			}

		## The rows of the page, as QML gets them.
		shown_rows : View(key, row, out, on), Seen(on) -> List(out)
		shown_rows = |self, seen| {
			stop = seen.stop.min(seen.shown.len())
			var $rows = List.with_capacity(if stop > seen.first { stop - seen.first } else { 0 })
			var $place = seen.first
			while $place < stop {
				match View.slot_at(seen.shown, seen.reversed, $place) {
					Ok(slot) =>
						match QtCache.row_at(self.source, slot) {
							Ok(row) => {
								$rows = $rows.append((self.shape)(row))
							}
							Err(Free) => {}
						}
					Err(OutOfBounds) => {}
				}
				$place = $place + 1
			}
			$rows
		}

		## The view for the cache as it is now, from what was remembered of it,
		## and what that means for the page QML has: `Whole` if QML is to get the
		## page anew, or the changes to its rows.
		##
		## `Whole` when what the filter and the order depend on changed, when the
		## cache can't say what happened since (see `since`), and when QML is to
		## see another page, another page size or the other direction.
		##
		## The cache does not say what a row was before a change: it keeps no row
		## that left it. So the view goes by what it remembers itself. `member`
		## says whether a slot's row was in the view. Where it was is found with
		## the row as it is now, which is right when its place did not change, and
		## else by looking through `shown` for the slot.
		follow : View(key, row, out, on), Seen(on) -> { seen : Seen(on), step : [Whole, Ops(List(Op(out)))] }
			where [on.is_eq : on, on -> Bool]
		follow = |self, seen| {
			{ shown, member, number, stamp, on, first, stop, reversed, page: _, pages: _ } = seen
			if self.on != on {
				return { seen: View.begin(self), step: Whole }
			}
			match QtCache.since(self.source, number, stamp) {
				Err(AllRows) => { seen: View.begin(self), step: Whole }
				Ok(changes) => {
					touched = QtCache.touched_slots(changes)
					var $shown = shown
					var $member = View.grown(member, QtCache.slot_total(self.source.slots))
					var $ops = []
					var $lost = Bool.False

					# First the rows that left the cache, from the last one QML shows
					# to the first: then the row that comes into the page from behind
					# it is never one of them, and there is a row to show.
					went = View.leaving(self, touched, $member)
					if !went.is_empty() {
						places = View.find_all($shown, went, $member.len())
						if places.len() != went.len() {
							$lost = Bool.True
						}
						ordered = places.sort_with(|a, b| if a.at == b.at { Same } else if (a.at < b.at) == reversed { Before } else { After })
						var $done = 0
						for one in ordered {
							if !$lost {
								# With `reversed` the rows before this one in `shown` went already.
								at = if reversed { one.at - $done } else { one.at }
								count = $shown.len()
								match View.ops_remove(self, $shown, if reversed { count - 1 - at } else { at }, first, stop, reversed, $ops) {
									Ok(ops) => {
										$ops = ops
										$shown = View.taken_out($shown, at)
										$member = QtCache.put_at($member, one.slot, Bool.False)
									}
									Err(Lost) => {
										$lost = Bool.True
									}
								}
								$done = $done + 1
							}
						}
					}

					var $next = 0
					while !$lost and $next < touched.len() {
						match View.settle(self, $shown, $member, touched, $next, first, stop, reversed, $ops) {
							Ok(done) => {
								$shown = done.shown
								$member = done.member
								$ops = done.ops
							}
							Err(Lost) => {
								$shown = []
								$member = []
								$lost = Bool.True
							}
						}
						$next = $next + 1
					}
					if $lost {
						# What the view remembers is not what its functions say of the
						# rows: they don't always say the same of a row.
						return { seen: View.begin(self), step: Whole }
					}
					now = View.seen_as(self, $shown, $member)
					if now.first != first or now.stop != stop or now.reversed != reversed {
						{ seen: now, step: Whole }
					} else {
						{ seen: now, step: Ops($ops) }
					}
				}
			}
		}

		## `member` with a place for each of `total` slots.
		grown : List(Bool), U64 -> List(Bool)
		grown = |member, total| {
			var $member = member
			while $member.len() < total {
				$member = $member.append(Bool.False)
			}
			$member
		}

		## The slots that changed whose rows were in the view and left the cache.
		leaving : View(key, row, out, on), List(Touched), List(Bool) -> List(U64)
		leaving = |self, touched, member| {
			var $slots = []
			for one in touched {
				if member.get(one.slot) ?? Bool.False {
					match QtCache.row_at(self.source, one.slot) {
						Ok(_) => {}
						Err(Free) => {
							$slots = $slots.append(one.slot)
						}
					}
				}
			}
			$slots
		}

		## Where `slot` is in `shown`: every slot before it is looked at.
		find : List(U64), U64 -> Try(U64, [Lost])
		find = |shown, slot|
			match shown.find_first_index(|other| other == slot) {
				Ok(at) => Ok(at)
				Err(_) => Err(Lost)
			}

		## Where each of `slots` is in `shown`, in one pass for all of them. `total`:
		## how many slots the cache has.
		find_all : List(U64), List(U64), U64 -> List({ slot : U64, at : U64 })
		find_all = |shown, slots, total|
			match slots {
				[only] =>
					match View.find(shown, only) {
						Ok(at) => [{ slot: only, at }]
						Err(Lost) => []
					}
				_ => {
					# A mark for each slot: looking a slot up in `slots` for every row
					# took 4 ms for 60 of 100,000 rows.
					var $wanted = List.repeat(Bool.False, total)
					for slot in slots {
						$wanted = QtCache.put_at($wanted, slot, Bool.True)
					}
					var $found = List.with_capacity(slots.len())
					var $at = 0
					for slot in shown {
						if $wanted.get(slot) ?? Bool.False {
							$found = $found.append({ slot, at: $at })
						}
						$at = $at + 1
					}
					$found
				}
			}

		## Whether `slot` is one that changed and was not gone into yet (`touched`
		## from `from` on): its place in `shown` is by what its row was, which
		## nobody knows any more.
		unsettled : List(Touched), U64, U64 -> Bool
		unsettled = |touched, from, slot| {
			var $next = from
			while $next < touched.len() {
				match touched.get($next) {
					Ok(one) =>
						if one.slot == slot {
							return Bool.True
						}
					Err(OutOfBounds) => {}
				}
				$next = $next + 1
			}
			Bool.False
		}

		## Where in `shown` a row with this rank in this slot belongs: before the
		## first row that doesn't come before it. Slots that are `unsettled` are
		## passed over: they are compared with no one, and go to their own places
		## when their turn comes.
		place_of : View(key, row, out, on), List(U64), List(Touched), U64, Rank, U64 -> U64
		place_of = |self, shown, touched, from, rank, slot| {
			var $low = 0
			var $high = shown.len()
			while $low < $high {
				middle = ($low + $high) // 2
				# The first row from the middle on that has its place.
				var $probe = middle
				while $probe < $high and View.unsettled(touched, from, shown.get($probe) ?? 0) {
					$probe = $probe + 1
				}
				if $probe == $high {
					$high = middle
				} else {
					other = shown.get($probe) ?? 0
					first =
						if self.sorted {
							match QtCache.row_at(self.source, other) {
								Ok(row) => QtCache.comes_before((self.rank)(row), other, rank, slot)
								Err(Free) => other < slot
							}
						} else {
							other < slot
						}
					if first {
						$low = $probe + 1
					} else {
						$high = middle
					}
				}
			}
			$low
		}

		## Where `slot` is in `shown`, if it is at `spot` or with only unsettled
		## slots between it and `spot`: then it is where its row belongs.
		near : List(U64), List(Touched), U64, U64, U64 -> Try(U64, [NotNear])
		near = |shown, touched, from, spot, slot| {
			var $at = spot
			var $on = Bool.True
			while $on and $at < shown.len() {
				other = shown.get($at) ?? U64.highest
				if other == slot {
					return Ok($at)
				}
				$on = View.unsettled(touched, from, other)
				$at = $at + 1
			}
			$at = spot
			$on = Bool.True
			while $on and $at > 0 {
				other = shown.get($at - 1) ?? U64.highest
				if other == slot {
					return Ok($at - 1)
				}
				$on = View.unsettled(touched, from, other)
				$at = $at - 1
			}
			Err(NotNear)
		}

		## Slot `touched[next]` taken to its new place in `shown`, and what that
		## does to the page from `first` to before `stop`.
		settle : View(key, row, out, on), List(U64), List(Bool), List(Touched), U64, U64, U64, Bool, List(Op(out)) -> Try({ shown : List(U64), member : List(Bool), ops : List(Op(out)) }, [Lost])
		settle = |self, shown, member, touched, next, first, stop, reversed, ops| {
			me =
				match touched.get(next) {
					Ok(one) => one
					Err(OutOfBounds) => {
						return Ok({ shown, member, ops })
					}
				}
			now = QtCache.row_at(self.source, me.slot)
			was = member.get(me.slot) ?? Bool.False
			is =
				match now {
					Ok(row) => (self.keep)(row)
					Err(Free) => Bool.False
				}
			count = shown.len()
			match now {
				Ok(row) if was and is and !me.replaced => {
					# The same row, before and after: it stays, or moves.
					spot = View.place_of(self, shown, touched, next, (self.rank)(row), me.slot)
					match View.near(shown, touched, next, spot, me.slot) {
						Ok(from) => {
							place = if reversed { count - 1 - from } else { from }
							if place >= first and place < stop {
								Ok({ shown, member, ops: ops.append(Set(place - first, (self.shape)(row))) })
							} else {
								Ok({ shown, member, ops })
							}
						}
						Err(NotNear) => {
							from = View.find(shown, me.slot)?
							to = if spot > from { spot - 1 } else { spot }
							old_place = if reversed { count - 1 - from } else { from }
							new_place = if reversed { count - 1 - to } else { to }
							if from == to {
								if old_place >= first and old_place < stop {
									Ok({ shown, member, ops: ops.append(Set(old_place - first, (self.shape)(row))) })
								} else {
									Ok({ shown, member, ops })
								}
							} else if old_place >= first and old_place < stop and new_place >= first and new_place < stop {
								Ok({ shown: View.shifted(shown, from, to, me.slot), member, ops: ops.append(Move(old_place - first, new_place - first)).append(Set(new_place - first, (self.shape)(row))) })
							} else if (old_place < first and new_place < first) or (old_place >= stop and new_place >= stop) {
								# From one place outside the page to another on the same side.
								Ok({ shown: View.shifted(shown, from, to, me.slot), member, ops })
							} else {
								left = View.ops_remove(self, shown, old_place, first, stop, reversed, ops)?
								moved = View.shifted(shown, from, to, me.slot)
								both = View.ops_insert(self, moved, new_place, count - 1, first, stop, reversed, left)?
								Ok({ shown: moved, member, ops: both })
							}
						}
					}
				}
				_ => {
					var $shown = shown
					var $member = member
					var $ops = ops
					if was {
						# A row that left the cache went before (see `follow`): this is
						# a row the filter no longer lets in, or another row in the slot.
						from = View.find($shown, me.slot)?
						$ops = View.ops_remove(self, $shown, if reversed { count - 1 - from } else { from }, first, stop, reversed, $ops)?
						$shown = View.taken_out($shown, from)
						$member = QtCache.put_at($member, me.slot, Bool.False)
					}
					match now {
						Ok(row) if is => {
							before = $shown.len()
							to = View.place_of(self, $shown, touched, next + 1, (self.rank)(row), me.slot)
							$shown = View.put_in($shown, to, me.slot)
							$member = QtCache.put_at($member, me.slot, Bool.True)
							$ops = View.ops_insert(self, $shown, if reversed { before - to } else { to }, before, first, stop, reversed, $ops)?
						}
						_ => {}
					}
					Ok({ shown: $shown, member: $member, ops: $ops })
				}
			}
		}

		## What the page gets when the row QML shows as row `place` of all goes:
		## that row or, if it is before the page, the page's first row goes, and the
		## row behind the page comes in as its last. `shown` still has the row.
		ops_remove : View(key, row, out, on), List(U64), U64, U64, U64, Bool, List(Op(out)) -> Try(List(Op(out)), [Lost])
		ops_remove = |self, shown, place, first, stop, reversed, ops| {
			at = place.max(first)
			if place >= stop or at >= shown.len() {
				return Ok(ops)
			}
			gone = ops.append(Remove(at - first))
			if shown.len() > stop {
				match View.slot_at(shown, reversed, stop) {
					Ok(slot) =>
						match QtCache.row_at(self.source, slot) {
							Ok(row) => Ok(gone.append(Insert(stop - 1 - first, (self.shape)(row))))
							Err(Free) => Err(Lost)
						}
					Err(OutOfBounds) => Err(Lost)
				}
			} else {
				Ok(gone)
			}
		}

		## What the page gets when a row comes in as row `place` of all: if the
		## page was full (`before` rows were there), its last row goes, and the new
		## row comes in or, if its place is before the page, the row that is now
		## the page's first. `shown` already has the row.
		ops_insert : View(key, row, out, on), List(U64), U64, U64, U64, U64, Bool, List(Op(out)) -> Try(List(Op(out)), [Lost])
		ops_insert = |self, shown, place, before, first, stop, reversed, ops| {
			if place >= stop {
				return Ok(ops)
			}
			room = if before >= stop { ops.append(Remove(stop - 1 - first)) } else { ops }
			at = place.max(first)
			if at >= shown.len() {
				return Ok(room)
			}
			match View.slot_at(shown, reversed, at) {
				Ok(slot) =>
					match QtCache.row_at(self.source, slot) {
						Ok(row) => Ok(room.append(Insert(at - first, (self.shape)(row))))
						Err(Free) => Err(Lost)
					}
				Err(OutOfBounds) => Err(Lost)
			}
		}

		## `shown` with the slot at `from` at `to` instead: the slots between them
		## make room, in one go and where the list is.
		shifted : List(U64), U64, U64, U64 -> List(U64)
		shifted = |shown, from, to, slot|
			if from < to {
				QtCache.put_at(View.copied_within(shown, from, from + 1, to - from), to, slot)
			} else {
				QtCache.put_at(View.copied_within(shown, to + 1, to, from - to), to, slot)
			}

		taken_out : List(U64), U64 -> List(U64)
		taken_out = |shown, at| {
			count = shown.len()
			View.copied_within(shown, at, at + 1, count - 1 - at).drop_last(1)
		}

		put_in : List(U64), U64, U64 -> List(U64)
		put_in = |shown, at, slot| {
			count = shown.len()
			QtCache.put_at(View.copied_within(shown.append(slot), at + 1, at, count - at), at, slot)
		}

		copied_within : List(U64), U64, U64, U64 -> List(U64)
		copied_within = |list, to, from, count|
			match list.copy_range_within(to, from, count) {
				Ok(done) => done
				Err(OutOfBounds) => []
			}
	}

	## For a hot reload (`Format.Snapshot`) the keys and rows, and the threshold.
	## Anywhere else a cache is encoded as the list of its rows: it is not meant
	## to be a prop, see `view`.
	encoder_for : QtValue.Format -> (QtCache(key, row), List(QtValue.Node) -> Try(List(QtValue.Node), err))
		where [
			key.encoder_for : QtValue.Format -> (key, List(QtValue.Node) -> Try(List(QtValue.Node), err)),
			row.encoder_for : QtValue.Format -> (row, List(QtValue.Node) -> Try(List(QtValue.Node), err)),
		]
	encoder_for = |format| {
		Key : key
		Row : row
		encode_key = Key.encoder_for(QtValue.Format.Default)
		encode_row = Row.encoder_for(QtValue.Format.Default)
		mode = QtValue.Format.mode(format)

		|self, nodes|
			match mode {
				Snapshot => {
					var $out = nodes.append(QtValue.tag("QtCache", 2)).append(QtValue.int(self.limit.to_i64_wrap())).append(QtValue.list_start)
					for entries in self.slots {
						for slot in entries {
							match slot {
								Used(key, row) => {
									$out = encode_row(row, encode_key(key, $out)?)?
								}
								Free => {}
							}
						}
					}
					Ok($out.append(QtValue.end))
				}
				_ => {
					var $out = nodes.append(QtValue.list_start)
					for entries in self.slots {
						for slot in entries {
							match slot {
								Used(_, row) => {
									$out = encode_row(row, $out)?
								}
								Free => {}
							}
						}
					}
					Ok($out.append(QtValue.end))
				}
			}
	}

	## From a snapshot.
	parser_for : QtValue.Format -> (QtValue.Cursor -> Try({ value : QtCache(key, row), rest : QtValue.Cursor }, [InvalidQtValue]))
		where [
			key.is_eq : key, key -> Bool,
			key.to_hash : key, Hasher -> Hasher,
			key.parser_for : QtValue.Format -> (QtValue.Cursor -> Try({ value : key, rest : QtValue.Cursor }, [InvalidQtValue])),
			row.parser_for : QtValue.Format -> (QtValue.Cursor -> Try({ value : row, rest : QtValue.Cursor }, [InvalidQtValue])),
		]
	parser_for = |format| {
		Key : key
		Row : row
		parse_key = Key.parser_for(format)
		parse_row = Row.parser_for(format)

		# Each error is named, as in `QtList.parser_for`.
		|cursor| {
			head =
				match (QtValue.current(cursor), QtValue.take_int(QtValue.advance(cursor))) {
					(Ok(tag), Ok(number)) if tag.kind == QtValue.kind_tag and tag.text == "QtCache" and tag.int == 2 =>
						match QtValue.expect_kind(number.rest, QtValue.kind_list) {
							Ok(first) => Ok({ limit: number.value.to_u64_wrap(), first })
							Err(InvalidQtValue) => Err(InvalidQtValue)
						}
					_ => Err(InvalidQtValue)
				}
			match head {
				Ok({ limit, first }) => {
					var $at = first
					var $pairs = []
					while QtValue.kind_at($at.nodes, $at.pos) != QtValue.kind_end {
						if $at.pos >= $at.nodes.len() {
							return Err(InvalidQtValue)
						}
						match parse_key($at) {
							Ok(key) =>
								match parse_row(key.rest) {
									Ok(row) => {
										$pairs = $pairs.append((key.value, row.value))
										$at = row.rest
									}
									Err(InvalidQtValue) => {
										return Err(InvalidQtValue)
									}
								}
							Err(InvalidQtValue) => {
								return Err(InvalidQtValue)
							}
						}
					}
					if $at.pos >= $at.nodes.len() {
						Err(InvalidQtValue)
					} else {
						Ok({ value: QtCache.from_pairs($pairs, limit), rest: QtValue.advance($at) })
					}
				}
				Err(InvalidQtValue) => Err(InvalidQtValue)
			}
		}
	}
}

TestRow : { id : U64, name : Str, n : I64 }

test_rows : List(TestRow)
test_rows = [{ id: 1, name: "delta", n: 4 }, { id: 2, name: "Alpha", n: 1 }, { id: 3, name: "charlie", n: 3 }, { id: 4, name: "bravo", n: 2 }, { id: 5, name: "echo", n: 5 }]

test_cache : QtCache(U64, TestRow)
test_cache = QtCache.from_list(test_rows, |row| row.id)

test_names : QtCache(U64, TestRow) -> List(Str)
test_names = |cache| cache.rows().map(|row| row.name)

expect test_cache.len() == 5 and test_cache.version() == 0
expect test_cache.get(3) == Ok({ id: 3, name: "charlie", n: 3 })
expect test_cache.get(9) == Err(KeyNotFound)
expect test_cache.contains(5) and !test_cache.contains(6)
expect test_cache.keys() == [1, 2, 3, 4, 5]
expect test_cache.fold(0, |sum, _, row| sum + row.n) == 15

# A new key is a new row, a key that is there gets the row.
expect test_names(test_cache.insert(6, { id: 6, name: "fox", n: 6 })) == ["delta", "Alpha", "charlie", "bravo", "echo", "fox"]
expect test_cache.insert(2, { id: 2, name: "alpha", n: 9 }).get(2) == Ok({ id: 2, name: "alpha", n: 9 })
expect test_cache.insert(2, { id: 2, name: "alpha", n: 9 }).len() == 5
expect test_cache.update(4, |row| { ..row, n: 20 }).get(4) == Ok({ id: 4, name: "bravo", n: 20 })
expect test_cache.remove(1).keys() == [2, 3, 4, 5] and test_cache.remove(1).len() == 4

# The place of a row that went is used for the next new one.
expect test_names(test_cache.remove(2).insert(7, { id: 7, name: "golf", n: 7 })) == ["delta", "golf", "charlie", "bravo", "echo"]
expect test_cache.remove(2).insert(7, { id: 7, name: "golf", n: 7 }).get(2) == Err(KeyNotFound)

# What isn't there changes nothing, and is not a change.
expect test_cache.update(9, |row| row).remove(9).version() == 0
expect test_cache.update(1, |row| row).remove(1).version() == 2

expect test_cache.insert_many([{ id: 5, name: "E", n: 0 }, { id: 6, name: "F", n: 0 }], |row| row.id).keys() == [1, 2, 3, 4, 5, 6]
expect test_cache.remove_many([1, 9, 5]).keys() == [2, 3, 4]
expect test_cache.clear().is_empty() and test_cache.clear().insert(1, { id: 1, name: "a", n: 0 }).keys() == [1]

# `load`: only what differs is a change.
expect test_cache.load(test_rows, |row| row.id).version() == 0

expect {
	loaded = test_cache.load([{ id: 2, name: "Alpha", n: 1 }, { id: 3, name: "CHARLIE", n: 3 }, { id: 8, name: "hotel", n: 8 }, { id: 5, name: "echo", n: 5 }], |row| row.id)
	loaded.version() == 4 and loaded.len() == 4 and loaded.get(3) == Ok({ id: 3, name: "CHARLIE", n: 3 }) and loaded.contains(8) and !loaded.contains(1) and !loaded.contains(4)
}

# The changes since a version, with the rows from before.
expect test_cache.since(0, 5) == Ok([])
expect test_cache.since(0, 6) == Err(AllRows)

expect {
	changed = test_cache.update(4, |row| { ..row, n: 20 }).remove(1)
	match changed.since(0, 5) {
		Ok([first, second]) => first.kind == QtCache.kind_update and first.slot == 3 and second.kind == QtCache.kind_remove and second.slot == 0
		_ => Bool.False
	}
}

expect test_cache.clear().since(0, 5) == Err(AllRows)

# Up to the threshold the changes can be followed, one more and they can't.
test_again = |cache, times| List.repeat(0.U8, times).fold(cache, |so_far, _| so_far.update(1, |row| { ..row, n: row.n + 1 }))

expect (test_again(test_cache, 64).since(0, 5) ?? []).len() == 64
expect test_again(test_cache, 65).since(0, 5) == Err(AllRows)
expect (test_again(test_cache, 200).since(199, test_again(test_cache, 199).stamp) ?? []).len() == 1
expect test_again(test_cache.change_threshold_for_full_reset(2), 3).since(0, 5) == Err(AllRows)

# Several changes to one slot are one, with the first row from before.
expect {
	changed = test_cache.update(4, |row| { ..row, n: 20 }).update(4, |row| { ..row, n: 30 }).remove(2).insert(9, { id: 9, name: "india", n: 9 })
	QtCache.touched_slots(changed.since(0, 5) ?? [])
	== [{ slot: 3, replaced: Bool.False }, { slot: 1, replaced: Bool.True }]
}

# A snapshot for a hot reload has the keys and the threshold, and comes back.
expect {
	parsed : Try({ rows : QtCache(U64, TestRow), draft : Str }, [InvalidQtValue])
	parsed = QtValue.parse(QtValue.encode_with(QtValue.Format.Snapshot, { rows: test_cache.remove(2).change_threshold_for_full_reset(7), draft: "d" }))
	match parsed {
		Ok(model) => model.rows.keys() == [1, 3, 4, 5] and model.rows.get(4) == Ok({ id: 4, name: "bravo", n: 2 }) and model.rows.limit == 7 and model.draft == "d"
		Err(_) => Bool.False
	}
}

# Anywhere else it is the list of its rows.
expect QtValue.render(QtValue.encode({ rows: QtCache.from_list(["a", "b"], |text| text) })) == "{\"rows\":[\"a\",\"b\"]}"

# Views. What QML does with the changes, on a page of rows.
test_apply : List(Str), List(QtCache.Op(Str)) -> List(Str)
test_apply = |old, ops| {
	var $page = old
	for op in ops {
		$page =
			match op {
				Set(at, row) => $page.set(at, row) ?? ["no row to set"]
				Insert(at, row) => $page.insert(at, row) ?? ["no place to insert"]
				Remove(at) => if at < $page.len() { $page.drop_at(at) } else { ["no row to remove"] }
				Move(from, to) =>
					match $page.get(from) {
						Ok(row) => $page.drop_at(from).insert(to, row) ?? ["no place to move to"]
						Err(_) => ["no row to move"]
					}
			}
	}
	$page
}

# The page of a view worked out from all rows.
test_page = |view| view.shown_rows(view.begin())

# Whether the view of `new`, followed from that of `old`, is the view worked
# out from all rows, and the changes make the old page the new one.
test_follows = |make, old, new| {
	before = make(old)
	seen = before.begin()
	was = before.shown_rows(seen)
	after = make(new)
	done = after.follow(seen)
	fresh = after.begin()
	done.seen == fresh
	and (
		match done.step {
			Whole => after.shown_rows(done.seen) == after.shown_rows(fresh)
			Ops(ops) => test_apply(was, ops) == after.shown_rows(fresh)
		}
	)
}

# The changes themselves.
test_ops = |make, old, new|
	match make(new).follow(make(old).begin()).step {
		Whole => Err(Whole)
		Ops(ops) => Ok(ops)
	}

test_by_name = |cache| cache.view().sort_by(|row| Text(row.name)).map(|row| row.name)
test_page_of = |number, size| |cache| cache.view().sort_by(|row| Text(row.name)).page(number, size).map(|row| row.name)

expect test_page(test_cache.view().map(|row| row.name)) == ["delta", "Alpha", "charlie", "bravo", "echo"]
expect test_page(test_by_name(test_cache)) == ["Alpha", "bravo", "charlie", "delta", "echo"]
expect test_page(test_cache.view().sort_by(|row| TextExact(row.name)).map(|row| row.name)) == ["Alpha", "bravo", "charlie", "delta", "echo"]
expect test_page(test_cache.view().sort_by(|row| Int(row.n)).descending(Bool.True).map(|row| row.name)) == ["echo", "delta", "charlie", "bravo", "Alpha"]
expect test_page(test_cache.view().filter(|row| row.n > 1).filter(|row| row.n < 5).sort_by(|row| Int(0 - row.n)).map(|row| row.name)) == ["delta", "charlie", "bravo"]
expect test_page(test_cache.view().filter_with("a", |row, text| row.name.contains(text)).sort_with(Bool.True, |row, by_n| if by_n { Int(row.n) } else { Text(row.name) }).map(|row| row.name)) == ["Alpha", "bravo", "charlie", "delta"]
expect test_page(test_page_of(0, 2)(test_cache)) == ["Alpha", "bravo"]
expect test_page(test_page_of(2, 2)(test_cache)) == ["echo"]
# A page past the end is the last one.
expect test_page(test_page_of(7, 2)(test_cache)) == ["echo"]
expect test_page(test_cache.view().sort_by(|row| Text(row.name)).descending(Bool.True).page(1, 2).map(|row| row.name)) == ["charlie", "bravo"]
expect QtCache.View.info(test_page_of(7, 2)(test_cache).begin()) == { total: 5, page: 2, pages: 3 }
expect QtCache.View.info(test_page_of(0, 2)(QtCache.empty()).begin()) == { total: 0, page: 0, pages: 1 }

# Nothing changed: nothing to tell.
expect test_ops(test_by_name, test_cache, test_cache) == Ok([])

# A row that changes where it is.
expect test_ops(test_by_name, test_cache, test_cache.update(3, |row| { ..row, name: "Charly" })) == Ok([Set(2, "Charly")])

# A row whose place changes is moved, and keeps its delegate in QML.
expect test_ops(test_by_name, test_cache, test_cache.update(3, |row| { ..row, name: "zulu" })) == Ok([Move(2, 4), Set(4, "zulu")])
expect test_ops(test_by_name, test_cache, test_cache.update(5, |row| { ..row, name: "Aaa" })) == Ok([Move(4, 0), Set(0, "Aaa")])
expect test_ops(test_by_name, test_cache, test_cache.insert(6, { id: 6, name: "beta", n: 0 })) == Ok([Insert(1, "beta")])
expect test_ops(test_by_name, test_cache, test_cache.remove(4)) == Ok([Remove(1)])

# A key that went and came back in one call is another row.
expect test_ops(test_by_name, test_cache, test_cache.remove(4).insert(4, { id: 4, name: "bravo", n: 2 })) == Ok([Remove(1), Insert(1, "bravo")])

# A filter: a row that no longer passes goes, one that passes now comes, and a
# row that passes neither before nor after is nothing to tell.
test_small = |cache| cache.view().filter(|row| row.n < 4).sort_by(|row| Int(row.n)).map(|row| row.name)

expect test_page(test_small(test_cache)) == ["Alpha", "bravo", "charlie"]
expect test_ops(test_small, test_cache, test_cache.update(4, |row| { ..row, n: 9 })) == Ok([Remove(1)])
expect test_ops(test_small, test_cache, test_cache.update(5, |row| { ..row, n: 0 })) == Ok([Insert(0, "echo")])
expect test_ops(test_small, test_cache, test_cache.update(5, |row| { ..row, n: 50 })) == Ok([])
expect test_ops(test_small, test_cache, test_cache.remove(1)) == Ok([])

# Pages: a row that goes before or in the page lets the next one in at the
# end, and one that comes pushes the last one out.
expect test_page(test_page_of(1, 2)(test_cache)) == ["charlie", "delta"]
expect test_ops(test_page_of(1, 2), test_cache, test_cache.remove(2)) == Ok([Remove(0), Insert(1, "echo")])
expect test_ops(test_page_of(1, 2), test_cache, test_cache.remove(1)) == Ok([Remove(1), Insert(1, "echo")])
expect test_ops(test_page_of(1, 2), test_cache, test_cache.remove(5)) == Ok([])
expect test_ops(test_page_of(1, 2), test_cache, test_cache.insert(6, { id: 6, name: "aa", n: 0 })) == Ok([Remove(1), Insert(0, "bravo")])
expect test_ops(test_page_of(1, 2), test_cache, test_cache.insert(6, { id: 6, name: "cz", n: 0 })) == Ok([Remove(1), Insert(1, "cz")])
expect test_ops(test_page_of(1, 2), test_cache, test_cache.insert(6, { id: 6, name: "zz", n: 0 })) == Ok([])
# A row that moves out of the page, into it, or past it.
expect test_ops(test_page_of(1, 2), test_cache, test_cache.update(3, |row| { ..row, name: "zz" })) == Ok([Remove(0), Insert(1, "echo")])
expect test_ops(test_page_of(1, 2), test_cache, test_cache.update(5, |row| { ..row, name: "cz" })) == Ok([Remove(1), Insert(1, "cz")])
expect test_ops(test_page_of(1, 2), test_cache, test_cache.update(2, |row| { ..row, name: "zz" })) == Ok([Remove(0), Insert(1, "echo")])
expect test_ops(test_page_of(1, 2), test_cache, test_cache.update(4, |row| { ..row, name: "Aa" })) == Ok([])
# The last row of the last page goes, and the page with it: the page before.
expect test_ops(test_page_of(2, 2), test_cache, test_cache.remove(5)) == Err(Whole)
expect test_follows(test_page_of(2, 2), test_cache, test_cache.remove(5))

# The whole page: another page, another size, the other direction, and when
# what the filter or the order depends on is another value.
expect test_ops(test_page_of(1, 2), test_cache, test_cache) == Ok([])
expect make_follow_step(test_page_of(1, 2), test_page_of(0, 2)) == Whole
expect make_follow_step(test_page_of(1, 2), test_page_of(1, 3)) == Whole
expect make_follow_step(|cache| test_by_name(cache).descending(Bool.False), |cache| test_by_name(cache).descending(Bool.True)) == Whole

make_follow_step = |old, new|
	match new(test_cache).follow(old(test_cache).begin()).step {
		Whole => Whole
		Ops(_) => Changes
	}

test_search = |text| |cache| cache.view().filter_with(text, |row, part| row.name.contains(part)).sort_by(|row| Text(row.name)).map(|row| row.name)

expect make_follow_step(test_search("a"), test_search("a")) == Changes
expect make_follow_step(test_search("a"), test_search("e")) == Whole
expect test_page(test_search("e")(test_cache)) == ["charlie", "delta", "echo"]

# More changes than the threshold, a cleared cache, another cache: all rows.
expect test_ops(test_by_name, test_cache, test_again(test_cache, 64)) == Ok([Set(3, "delta")])
expect test_ops(test_by_name, test_cache, test_again(test_cache, 65)) == Err(Whole)
expect test_follows(test_by_name, test_cache, test_again(test_cache, 65))
expect test_follows(test_by_name, test_cache, test_cache.clear().insert(1, { id: 1, name: "a", n: 0 }))
expect test_follows(test_by_name, test_cache.update(1, |row| row), test_cache.remove(1))

# Any changes, one or several in a call, to any view: the changes to the page
# lead to the page that the view has when it is worked out from all rows.
test_views = [
	|cache| cache.view().map(|row| row.name),
	|cache| cache.view().sort_by(|row| Text(row.name)).map(|row| row.name),
	|cache| cache.view().sort_by(|row| Int(row.n)).descending(Bool.True).map(|row| row.name),
	|cache| cache.view().sort_by(|row| Int(row.n)).page(1, 3).map(|row| row.name),
	|cache| cache.view().sort_by(|row| Int(row.n)).page(0, 4).descending(Bool.True).map(|row| row.name),
	|cache| cache.view().sort_by(|row| Text(row.name)).descending(Bool.True).page(2, 2).map(|row| row.name),
	|cache| cache.view().filter(|row| row.n % 3 != 0).sort_by(|row| Int(row.n % 5)).page(1, 2).map(|row| row.name),
	|cache| cache.view().filter(|row| row.n % 2 == 0).page(0, 3).map(|row| row.name),
]

# One change that the number `dice` picks.
test_change : QtCache(U64, TestRow), U64 -> QtCache(U64, TestRow)
test_change = |cache, dice| {
	key = (dice // 7) % 12
	n = ((dice // 91) % 17).to_i64_wrap()
	match dice % 4 {
		0 => cache.insert(key, { id: key, name: "row ${n.to_str()}", n })
		1 => cache.update(key, |row| { ..row, n })
		2 => cache.update(key, |row| { ..row, name: "${row.name}!" })
		_ => cache.remove(key)
	}
}

test_dice : U64 -> U64
test_dice = |seed| (seed.times_wrap(6364136223846793005).plus_wrap(1442695040888963407)) // 65536

expect {
	var $cache = test_cache
	var $seed = 1
	var $round = 0
	var $good = Bool.True
	while $good and $round < 400 {
		old = $cache
		# One to five changes in a call.
		var $left = $round % 5 + 1
		while $left > 0 {
			$seed = test_dice($seed)
			$cache = test_change($cache, $seed)
			$left = $left - 1
		}
		new = $cache
		$good = test_views.all(|make| test_follows(make, old, new))
		$round = $round + 1
	}
	$good
}

# The cache keeps no row that left it: the changes say which slot, and a view
# finds the row's old place in its own order. So following never falls back to
# all rows for want of an old row: views without a page (their page never
# changes) get the changes for every round of the random test.
expect {
	var $cache = test_cache
	var $seed = 7
	var $round = 0
	var $good = Bool.True
	while $good and $round < 400 {
		old = $cache
		var $left = $round % 5 + 1
		while $left > 0 {
			$seed = test_dice($seed)
			$cache = test_change($cache, $seed)
			$left = $left - 1
		}
		new = $cache
		$good = test_views.take_first(3).all(|make| test_ops(make, old, new) != Err(Whole) and test_follows(make, old, new))
		$round = $round + 1
	}
	$good
}

# Several rows that leave the cache in one call, next to each other and at the
# edge of the page: they go from the last to the first, so a row that comes in
# from behind the page is never one that left too.
expect test_ops(test_page_of(0, 2), test_cache, test_cache.remove_many([2, 4, 3])) == Ok([Remove(1), Insert(1, "delta"), Remove(0), Insert(1, "echo")])
expect test_follows(test_page_of(0, 2), test_cache, test_cache.remove_many([2, 4, 3]))
expect test_follows(|cache| cache.view().sort_by(|row| Text(row.name)).descending(Bool.True).page(0, 2).map(|row| row.name), test_cache, test_cache.remove_many([5, 1, 3]))
expect test_ops(|cache| cache.view().sort_by(|row| Text(row.name)).descending(Bool.True).page(0, 2).map(|row| row.name), test_cache, test_cache.remove_many([5, 1, 3])) != Err(Whole)

# Two rows change so that each belongs where the other was: both are moved,
# though neither is where its row says while the other is not placed yet.
expect {
	swapped = test_cache.update(2, |row| { ..row, name: "delta" }).update(1, |row| { ..row, name: "Alpha" })
	test_ops(test_by_name, test_cache, swapped) != Err(Whole) and test_follows(test_by_name, test_cache, swapped)
}

# What a view remembers of the slots holds no row: a row that left is nowhere.
expect {
	seen = test_by_name(test_cache).begin()
	done = test_by_name(test_cache.remove(4)).follow(seen)
	done.seen.shown == [1, 2, 0, 4] and done.seen.member == [Bool.True, Bool.True, Bool.True, Bool.False, Bool.True]
}
