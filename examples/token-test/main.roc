app [main] { pf: platform "../../platform/main.roc" }

import pf.Host
import pf.QtCache
import pf.QtList
import pf.QtObject
import pf.QApp
import pf.Token

# EXPERIMENT (branch tokens-research, see ideas/tokens.md): values that hold a
# `Token`, in every place the platform has for a value. The UI tests ask the
# host which tokens still have a block and which are gone.

lab = QtObject.address(Lab)

shelf = QtObject.address(Shelf)

Item : { title : Str, token : Token }

Model : {
	items : List(Item),
	backup : List(Item),
	selected : List(Token),
	rows : QtList(Item),
	cache : QtCache(U64, Item),
	next : U64,
	holding : Bool,
	version : U64,
	measured : Str,
	checked : Str,
}

initial : Model
initial = {
	items: [],
	backup: [],
	selected: [],
	rows: QtList.from_list([]),
	cache: QtCache.empty(),
	next: 1,
	holding: Bool.False,
	version: 1,
	measured: "",
	checked: "",
}

## `count` new items, numbered from `first`.
make! : U64, U64 => List(Item)
make! = |first, count| {
	var $items = List.with_capacity(count)
	var $id = first
	while $id < first + count {
		$items = $items.append({ title: "Item number ${$id.to_str()} with a long title", token: Token.new!(1, $id) })
		$id = $id + 1
	}
	$items
}

ids : List(Item) -> Str
ids = |items| Str.join_with(items.map(|item| item.token.id().to_str()), " ")

rename : Item -> Item
rename = |item| { ..item, title: "${item.title}!" }

qt_lab = QtObject.create(lab, "/lab")
	.with_public_props(
		|model| {
			items: ids(model.items),
			saved: ids(model.backup),
			selected: Str.join_with(model.selected.map(|token| token.id().to_str()), " "),
			rows: ids(model.rows.items()),
			cached: model.cache.len(),
			next: model.next,
			holding: model.holding,
			version: model.version,
			measured: model.measured,
			checked: model.checked,
			# Tokens as a prop: QML gets their ids.
			handles: model.items.map(|item| item.token),
		},
	)
	.with_slots(
		|{ state, me, outbox, .. }, slot|
			match slot {
				Add(count) => Ok(({ ..state, items: state.items.concat(make!(state.next, count)), next: state.next + count }, []))
				# `drop_if` makes a new list.
				DropFirst => {
					first = state.items.first().map_ok(|item| item.token.id()) ?? 0
					Ok(({ ..state, items: state.items.drop_if(|item| item.token.id() == first) }, []))
				}
				# `drop_first` and `drop_last` make a list that is a part of the old block.
				SliceFirst => Ok(({ ..state, items: state.items.drop_first(1) }, []))
				SliceLast => Ok(({ ..state, items: state.items.drop_last(1) }, []))
				DropAll => Ok(({ ..state, items: [] }, []))
				SelectFirst =>
					match state.items.first() {
						Ok(item) => Ok(({ ..state, selected: [item.token] }, []))
						Err(_) => Ok((state, []))
					}
				Unselect => Ok(({ ..state, selected: [] }, []))
				# The first item goes to the shelf, which keeps it.
				Give =>
					match state.items.first() {
						Ok(item) => {
							outbox.send!(shelf, Keep(item.token))
							Ok(({ ..state, items: state.items.drop_if(|other| other.token == item.token) }, []))
						}
						Err(_) => Ok((state, []))
					}
				# The first item goes to the shelf, which only looks at it: for a
				# while it is in the message and nowhere else.
				Show =>
					match state.items.first() {
						Ok(item) => {
							outbox.send!(shelf, Look(item.token))
							Ok(({ ..state, items: state.items.drop_if(|other| other.token == item.token) }, []))
						}
						Err(_) => Ok((state, []))
					}
				# The first item is only in a message from now on, which is sent
				# again each time it comes, until `Release`.
				Hold =>
					match state.items.first() {
						Ok(item) => {
							outbox.send!(me, Held(item.token))
							Ok(({ ..state, holding: Bool.True, items: state.items.drop_if(|other| other.token == item.token) }, []))
						}
						Err(_) => Ok((state, []))
					}
				Held(token) => {
					if state.holding {
						outbox.send!(me, Held(token))
					}
					Ok((state, []))
				}
				Release => Ok(({ ..state, holding: Bool.False }, []))
				# The handler drops everything and fails: the state from before stays.
				DropAllAndFail => {
					_dropped = { ..state, items: [], selected: [] }
					Err(Refused)
				}
				# The handler makes items and fails: nothing keeps them.
				AddAndFail(count) => {
					_made = { ..state, items: state.items.concat(make!(state.next, count)), next: state.next + count }
					Err(Refused)
				}
				# Two lists share the items; changing one of them copies it.
				Backup => Ok(({ ..state, backup: state.items }, []))
				DropBackup => Ok(({ ..state, backup: [] }, []))
				RenameFirst =>
					match state.items.first() {
						Ok(item) => Ok(({ ..state, items: state.items.set(0, rename(item)) ?? state.items }, []))
						Err(_) => Ok((state, []))
					}
				RowsAdd(count) => {
					made = make!(state.next, count)
					Ok(({ ..state, rows: made.fold(state.rows, |rows, item| rows.append(item)), next: state.next + count }, []))
				}
				RowsRemoveFirst => Ok(({ ..state, rows: state.rows.remove(0) }, []))
				RowsRenameFirst => Ok(({ ..state, rows: state.rows.update(0, rename) ?? state.rows }, []))
				RowsClear => Ok(({ ..state, rows: state.rows.replace([]) }, []))
				CacheAdd(count) => {
					made = make!(state.next, count)
					Ok(({ ..state, cache: state.cache.insert_many(made, |item| item.token.id()), next: state.next + count }, []))
				}
				CacheRemove(id) => Ok(({ ..state, cache: state.cache.remove(id) }, []))
				CacheRename(id) => Ok(({ ..state, cache: state.cache.update(id, rename) }, []))
				# The cache writes each change down with the row from before, for its
				# views, and forgets the oldest after twice its threshold (2 x 64).
				CacheRenameTimes(id, times) => {
					var $cache = state.cache
					var $done = 0
					while $done < times {
						$cache = $cache.update(id, rename)
						$done = $done + 1
					}
					Ok(({ ..state, cache: $cache }, []))
				}
				# A new cache: nothing of the old one is left, not even what it wrote down.
				CacheReset => Ok(({ ..state, cache: QtCache.empty() }, []))
				CacheClear => Ok(({ ..state, cache: state.cache.clear() }, []))
				# What the host's check costs: see `roc::tokens::measureMisses`. In tenths
				# of a nanosecond, as the test of the slab is less than one. And whether a
				# `roc_realloc` of a block is handled (`roc::tokens::checkRealloc`), and blocks
				# freed on other threads (`roc::tokens::checkThreads`).
				Measure => {
					misses = Host.token_stat!(10) // 100000
					tokens = Host.token_stat!(11) // 100000
					realloc = if Host.token_stat!(12) == 1 { "handled" } else { "NOT handled" }
					threads = if Host.token_stat!(13) == 1 { "right" } else { "WRONG" }
					Ok(({ ..state, measured: "${(misses // 10).to_str()}.${(misses % 10).to_str()} ns a free that is no token, ${tokens.to_str()} ns a token made and freed", checked: "realloc ${realloc}, threads ${threads}" }, []))
				}
				# Made and dropped in one call.
				Churn(count) => {
					made = make!(state.next, count)
					Ok(({ ..state, next: state.next + made.len() }, []))
				}
			},
	)

ShelfModel : { kept : List(Token), looks : U64 }

qt_shelf = QtObject.create(shelf, "/shelf")
	.with_public_props(|model| { kept: Str.join_with(model.kept.map(|token| token.id().to_str()), " "), looks: model.looks })
	.with_slots(
		|{ state, .. }, slot|
			match slot {
				Keep(token) => Ok(({ ..state, kept: state.kept.append(token) }, []))
				Look(_) => Ok(({ ..state, looks: state.looks + 1 }, []))
				Forget => Ok(({ ..state, kept: [] }, []))
			},
	)

shelf_initial : ShelfModel
shelf_initial = { kept: [], looks: 0 }

main = |{}|
	QApp.new({})
		.register(qt_lab.init(QtSingleton(initial)))
		.register(qt_shelf.init(QtSingleton(shelf_initial)))
		.load_qml("qml/Main.qml")
		.handle_errors(
			|ctx, err|
				match err {
					Refused => ctx.logger.log_error!("a slot failed, as it was asked to")
					Undelivered(lost) => QApp.log_undelivered!(ctx, lost)
				},
		)
		.run()
