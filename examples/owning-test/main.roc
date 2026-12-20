app [main] { pf: platform "../../platform/main.roc" }

import pf.QtCache
import pf.QtList
import pf.QtObject
import pf.QApp
import pf.Slots

# Objects that live as long as a row of a `QtList` or `QtCache` holds them (see
# ideas/owning.md). The board makes items (objects of a kind) and keeps the
# value that owns each (`Slots.Owned`) in a row. An item that is poked reports
# it to the board. The UI tests check that an item whose row went is removed
# after that same call, and neither gets nor reports anything afterwards.

board = QtObject.address(Board)

items = QtObject.kind(Item)

# What an item sends: `Changed` with its props, which are its whole state.
ItemSignal : [Changed(QtObject.Whole({ title : Str, pokes : U64 })), NoSignals]

Row : { title : Str, item : Slots.Owned([Poke], ItemSignal) }

Model : {
	left : QtList(Row),
	right : QtList(Row),
	cache : QtCache(U64, Row),
	# Shows why handles belong in a QtList (tests/owning.scm), so roc-qt lets it be:
	# roc-qt: handles in a List on purpose
	plain : List(Row),
	poked : List(U64),
	made : U64,
	version : U64,
}

initial : Model
initial = { left: QtList.from_list([]), right: QtList.from_list([]), cache: QtCache.empty(), plain: [], poked: [], made: 0, version: 1 }

# Ids the platform picks start at 1,000,000: the tests read them from 0.
short : U64 -> Str
short = |id| (id % 1000000).to_str()

ids : List(Row) -> Str
ids = |rows| Str.join_with(rows.map(|row| short(row.item.id())), " ")

rename : Row -> Row
rename = |row| { ..row, title: "${row.title}!" }

# A new item, and the row that owns it.
new_row! = |objects, title| { title, item: objects.create!(qt_item.new({ title, pokes: 0.U64 })) }

poke! = |outbox, row| outbox.send!(row.item.address(), Poke)

qt_item = QtObject.create_many(items, "/item")
	.with_slots(
		|{ state, id, outbox, .. }, slot|
			match slot {
				# The item tells the board, as a todo tells its list that it is done.
				Poke => {
					outbox.send!(board, Poked(id))
					Ok(({ ..state, pokes: state.pokes + 1 }, []))
				}
			},
	)

qt_board = QtObject.create(board, "/board")
	.creates(qt_item)
	.with_public_props(
		|model| {
			left: ids(model.left.items()),
			right: ids(model.right.items()),
			cached: ids(model.cache.rows()),
			plain: ids(model.plain),
			poked: Str.join_with(model.poked.map(short), " "),
			made: model.made,
			version: model.version,
		},
	)
	.with_slots(
		|{ state, objects, outbox, .. }, slot| {
			match slot {
				Poked(id) => Ok(({ ..state, poked: state.poked.append(id) }, []))
				AddLeft => Ok(({ ..state, left: state.left.append(new_row!(objects, "left")), made: state.made + 1 }, []))
				InsertLeftFront => Ok(({ ..state, left: state.left.prepend(new_row!(objects, "front")), made: state.made + 1 }, []))
				PokeLeftFirst => {
					match state.left.get(0) {
						Ok(row) => poke!(outbox, row)
						Err(_) => {}
					}
					Ok((state, []))
				}
				RemoveLeftFirst => Ok(({ ..state, left: state.left.remove(0) }, []))
				# The message to the item waits while its row goes: it must not come.
				PokeAndRemoveLeftFirst => {
					match state.left.get(0) {
						Ok(row) => poke!(outbox, row)
						Err(_) => {}
					}
					Ok(({ ..state, left: state.left.remove(0) }, []))
				}
				# Another row in the place of the first: the old row's item goes.
				SetLeftFirst => {
					new = new_row!(objects, "set")
					Ok(({ ..state, left: state.left.set(0, new) ?? state.left, made: state.made + 1 }, []))
				}
				RenameLeftFirst => Ok(({ ..state, left: state.left.update(0, rename) ?? state.left }, []))
				TurnLeft => Ok(({ ..state, left: state.left.move(0, state.left.len() - 1) ?? state.left }, []))
				MapLeft => Ok(({ ..state, left: state.left.map(rename) }, []))
				ReplaceLeft => {
					new = new_row!(objects, "replaced")
					Ok(({ ..state, left: state.left.replace([new]), made: state.made + 1 }, []))
				}
				ClearLeft => Ok(({ ..state, left: state.left.replace([]) }, []))
				# From one list to the other in one call: the item stays.
				MoveToRight =>
					match state.left.get(0) {
						Ok(row) => Ok(({ ..state, left: state.left.remove(0), right: state.right.append(row) }, []))
						Err(_) => Ok((state, []))
					}
				RemoveRightFirst => Ok(({ ..state, right: state.right.remove(0) }, []))
				# The handler takes the row out and fails: the state from before stays.
				RemoveLeftAndFail => {
					_gone = { ..state, left: state.left.remove(0) }
					Err(Refused)
				}
				# The handler makes an item and fails: the item is never there.
				AddLeftAndFail => {
					_made = { ..state, left: state.left.append(new_row!(objects, "failed")) }
					Err(Refused)
				}
				CacheAdd => {
					new = new_row!(objects, "cached")
					Ok(({ ..state, cache: state.cache.insert(new.item.id(), new), made: state.made + 1 }, []))
				}
				CachePokeAndRemoveFirst =>
					match state.cache.rows().first() {
						Ok(row) => {
							poke!(outbox, row)
							Ok(({ ..state, cache: state.cache.remove(row.item.id()) }, []))
						}
						Err(_) => Ok((state, []))
					}
				CacheRenameFirst =>
					match state.cache.keys().first() {
						Ok(key) => Ok(({ ..state, cache: state.cache.update(key, rename) }, []))
						Err(_) => Ok((state, []))
					}
				# Another row under the key of the first: the old row's item goes.
				CacheReplaceFirst =>
					match state.cache.keys().first() {
						Ok(key) => Ok(({ ..state, cache: state.cache.insert(key, new_row!(objects, "put")), made: state.made + 1 }, []))
						Err(_) => Ok((state, []))
					}
				CacheRemoveTwo => Ok(({ ..state, cache: state.cache.remove_many(state.cache.keys().take_first(2)) }, []))
				# The rows as a server would send them again, without the first.
				CacheLoadWithoutFirst => {
					rows = state.cache.rows()
					first = rows.first().map_ok(|row| row.item.id()) ?? 0
					Ok(({ ..state, cache: state.cache.load(rows.drop_if(|row| row.item.id() == first), |row| row.item.id()) }, []))
				}
				CacheClear => Ok(({ ..state, cache: state.cache.clear() }, []))
				PlainAdd => Ok(({ ..state, plain: state.plain.append(new_row!(objects, "plain")), made: state.made + 1 }, []))
				# A plain list is a part of its old block after this: the row is still in it.
				PlainSliceFirst => Ok(({ ..state, plain: state.plain.drop_first(1) }, []))
				PlainDropFirst => {
					first = state.plain.first().map_ok(|row| row.item.id()) ?? 0
					Ok(({ ..state, plain: state.plain.drop_if(|row| row.item.id() == first) }, []))
				}
			}
		},
	)

main = |{}|
	QApp.new({})
		.register(qt_board.init(QtSingleton(initial)))
		.load_qml("qml/Main.qml")
		.handle_errors(
			|{ logger, .. }, err|
				match err {
					Refused => logger.log_error!("a slot failed, as it was asked to")
				},
		)
		.run()
