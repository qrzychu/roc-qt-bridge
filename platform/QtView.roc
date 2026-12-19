import QtCache

## A view of a `QtCache`, defined once, at the top level, like a computed prop:
##
##     people_view =
##         QtView.of(|model| model.people)
##             .filter(|model| model.search, |p, search| p.name.contains(search))
##             .sort_by(|model| model.column, |p, column| if column == "age" { Nat(p.age) } else { Text(p.name) })
##             .descending(|model| model.descending)
##             .map(|p| { id: p.id, name: p.name, age: p.age })
##
##     qt_people = QtObject.create(people, "/people")
##         .with_view(people_view, |rows, info| { rows, total: info.total })
##
## Each step that depends on the model says on what, with a function from the
## model to a key, as `with_computed` does: `|model| model.search`. The
## platform compares the key with the one of the last call. The same key: the
## step only follows the rows of the cache that changed, which costs what they
## are. Another key: that step is done again for all rows, once. Roc can't look
## into a function, so a value the filter takes from the model without its key
## would be missed: the function gets only the row and the key.
##
## The steps always work in this order: filter (all of them), sort, direction,
## page, map. `map` depends on the row only.
QtView(state, key, row, out, on) := { make : state -> QtCache.View(key, row, out, on) }.{

	## The rows of the cache that `source_of` takes from the model, in the
	## cache's order.
	of : (state -> QtCache(key, row)) -> QtView(state, key, row, row, {})
	of = |source_of| { make: |state| QtCache.view(source_of(state)) }

	## Only the rows for which `keep(row, key)` is true. All rows are looked at
	## again when the key is another one.
	##
	##     .filter(|model| model.search, |p, search| p.name.contains(search))
	##
	## A filter that depends on nothing: `.filter(|_| {}, |p, {}| p.active)`.
	filter : QtView(state, key, row, row, on), (state -> dep), (row, dep -> Bool) -> QtView(state, key, row, row, (on, dep))
	filter = |self, key_of, keep| {
		make = self.make
		{ make: |state| make(state).filter_with(key_of(state), keep) }
	}

	## The order of the rows, by what `by(row, key)` makes of a row (see
	## `QtCache.SortKey`). All rows are sorted again when the key is another one;
	## a row that changes is moved to its new place.
	##
	##     .sort_by(|model| model.column, |p, column| if column == "age" { Nat(p.age) } else { Text(p.name) })
	sort_by : QtView(state, key, row, row, on), (state -> dep), (row, dep -> QtCache.SortKey) -> QtView(state, key, row, row, (on, dep))
	sort_by = |self, key_of, by| {
		make = self.make
		{ make: |state| make(state).sort_with(key_of(state), by) }
	}

	## Last to first, when `backwards_of(model)` is true. Turning the order
	## around sorts nothing again.
	descending : QtView(state, key, row, out, on), (state -> Bool) -> QtView(state, key, row, out, on)
	descending = |self, backwards_of| {
		make = self.make
		{ make: |state| make(state).descending(backwards_of(state)) }
	}

	## Only one page of rows: page `number`, counted from 0, of `size` rows. A
	## page past the end shows the last page. Without this QML gets all rows, and
	## a `ListView` only makes delegates for the rows it shows, so it scrolls
	## through 100,000 rows without pages too.
	page : QtView(state, key, row, out, on), (state -> { number : U64, size : U64 }) -> QtView(state, key, row, out, on)
	page = |self, page_of| {
		make = self.make
		{
			make: |state| {
				{ number, size } = page_of(state)
				make(state).page(number, size)
			},
		}
	}

	## What a row is for QML. It must depend on the row only: it is asked for a
	## row when the row comes into the view or changes.
	map : QtView(state, key, row, row, on), (row -> out) -> QtView(state, key, row, out, on)
	map = |self, shape| {
		make = self.make
		{ make: |state| make(state).map(shape) }
	}

	## The view for the model as it is (`QtObject.with_view` does this).
	at : QtView(state, key, row, out, on), state -> QtCache.View(key, row, out, on)
	at = |self, state| (self.make)(state)
}
