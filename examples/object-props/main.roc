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

qt_book : QtObject(Book, Book, BookMsg, [NoSignals], [BadMessage(Str)])
qt_book = QtObject.create_many(books, "/book")
	.with_slots(
		|{ state, .. }, slot|
			match slot {
				Toggle => Ok(({ ..state, read: !state.read }, []))
				Rename(title) => Ok(({ ..state, title }, []))
			},
	)

# The shelf holds the strong handles; QML gets the addresses, as objects.
Row : { book : Slots.Owned(BookMsg) }

Shelf : { rows : QtList(Row), selected : [None, Some(Slots.Address(BookMsg))], added : U64 }

ShelfMsg : [Add, Select(Slots.Address(BookMsg)), SelectNone, RemoveSelected, MoveLastFirst]


qt_shelf = QtObject.create(shelf, "/shelf")
	.creates(qt_book)
	.with_public_props(
		|model| {
			books: QtObject.shown(model.rows, |row| row.book.address()),
			selected: model.selected,
			count: model.rows.len(),
		},
	)
	.with_slots(
		|{ state, slots, .. }, slot| {
			next =
				match slot {
					# The new book is selected at once: the prop finds it, though the
					# book is made after this call.
					Add => {
						book = slots.create!(qt_book.new({ title: "book${state.added.to_str()}", read: Bool.False }))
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
				}
			Ok((next, []))
		},
	)

main = |{}|
	QApp.new({})
		.register(qt_shelf.init(QtSingleton(initial)))
		.load_qml("qml/Main.qml")
		.handle_errors(
			|{ logger, .. }, err|
				match err {
					BadMessage(text) => logger.log_error!("bad message ${text}")
				},
		)
		.run()

initial : Shelf
initial = { rows: QtList.from_list([]), selected: None, added: 0 }
