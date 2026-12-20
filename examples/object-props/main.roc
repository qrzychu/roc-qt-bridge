app [main] { pf: platform "../../platform/main.roc" }

import pf.QtList
import pf.QtObject
import pf.QApp
import pf.Slots

# QML gets the objects themselves. `books` is a list of the shelf's books as a
# ListView's model: each delegate binds a book's props and calls its slots.
# `selected` is the book QML chose, or null: for `None`, and when the book is
# gone.

shelf = QtObject.address(Shelf)

books = QtObject.kind(Book)

Book : { title : Str, read : Bool }

BookMsg : [Toggle, Rename(Str)]

BookProps : (QtObject.Whole(Book), QtObject.Writable(Book))

# A book sends only `Changed`, with its props.
BookSignal : [Changed(BookProps), NoSignals]

qt_book : QtObject(Book, BookProps, BookMsg, BookSignal, [], [])
qt_book = QtObject.create_many(books, "/book")
	# Each field is a prop QML may assign: `book.read = true`.
	.with_setters_for(|book| book, |_, book| book)
	.with_update(
		|state, slot|
			match slot {
				Toggle => { ..state, read: !state.read }
				Rename(title) => { ..state, title }
			},
	)
	# Effects next to the update, for an object of a kind too. Not after a write.
	.with_effects(
		|{ outbox, .. }, slot| {
			if slot == Toggle {
				outbox.send!(shelf, Toggled)
			}
		},
	)

# The shelf holds the strong handles; QML gets the addresses, as objects.
Row : { book : Slots.Owned(BookMsg, BookSignal) }

Shelf : { rows : QtList(Row), selected : [None, Some(Slots.Address(BookMsg, BookSignal))], added : U64, toggles : U64, read_changes : U64 }

ShelfMsg : [Add, Select(Slots.Address(BookMsg, BookSignal)), SelectNone, RemoveSelected, MoveLastFirst, Toggled, ReadChanged]


qt_shelf = QtObject.create(shelf, "/shelf")
	.creates(qt_book)
	# The shelf listens to the books it holds, and hears of a book's `read`,
	# however it changed: a slot, or QML's write. Each book's first `Changed`
	# comes when the shelf starts to listen to it, so that counts too.
	.with_subscriptions(
		|model| model.rows.items().map(|row| row.book),
		|held, _| held.map(|book| book.on(|(whole, _)| whole.state.read, |_| Send(ReadChanged))),
	)
	.with_public_props(
		|model| {
			books: QtObject.shown(model.rows, |row| row.book.address()),
			selected: model.selected,
			count: model.rows.len(),
			toggles: model.toggles,
			read_changes: model.read_changes,
		},
	)
	# An object prop QML may assign, like C++'s writable `Todo *selected`:
	# `Shelf.chosen = book`, or `= null`.
	.with_setters_for(|model| { chosen: model.selected }, |model, { chosen }| { ..model, selected: chosen })
	.with_slots(
		|{ state, objects, .. }, slot| {
			next =
				match slot {
					# The new book is selected at once: the prop finds it, though the
					# book is made after this call.
					Add => {
						book = objects.create!(qt_book.new({ title: "book${state.added.to_str()}", read: Bool.False }))
						{ ..state, rows: state.rows.append({ book: book }), selected: Some(book.address()), added: state.added + 1 }
					}
					# QML sends the object, Roc gets its address.
					Select(book) => { ..state, selected: Some(book) }
					SelectNone => { ..state, selected: None }
					# The shelf drops the selected book, and keeps it selected: the
					# prop becomes null as the book goes.
					RemoveSelected =>
						match state.selected {
							Some(chosen) =>
								match state.rows.find_first_index(|row| row.book.address() == chosen) {
									Ok(at) => { ..state, rows: state.rows.remove(at) }
									Err(_) => state
								}
							None => state
						}
					MoveLastFirst => { ..state, rows: state.rows.move(state.rows.len() - 1, 0) ?? state.rows }
					# Sent by a book's effects.
					Toggled => { ..state, toggles: state.toggles + 1 }
					# What the shelf hears of a book (`with_subscriptions`).
					ReadChanged => { ..state, read_changes: state.read_changes + 1 }
				}
			Ok((next, []))
		},
	)

main = |{}|
	QApp.new({})
		.register(qt_shelf.init(QtSingleton(initial)))
		.load_qml("qml/Main.qml")
		.run()

initial : Shelf
initial = { rows: QtList.from_list([]), selected: None, added: 0, toggles: 0, read_changes: 0 }
