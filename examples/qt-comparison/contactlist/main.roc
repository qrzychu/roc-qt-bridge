app [main] { pf: platform "../../../platform/main.roc" }

import pf.QtList
import pf.QtObject
import pf.QApp

# Qt's contact list example, in Roc: this replaces original/contactmodel.cpp.
# The QML is Qt's, with a few lines changed.

contacts = QtObject.address(Contacts)

# The fields are the names Qt's QML uses for a row.
Contact : { fullName : Str, address : Str, city : Str, number : Str }

contact : Str, Str, Str, Str -> Contact
contact = |fullName, address, city, number| { fullName, address, city, number }

## The example's own contacts, in its order.
initial = [
	contact("Angel Hogan", "Chapel St. 368 ", "Clearwater", "0311 1823993"),
	contact("Felicia Patton", "Annadale Lane 2", "Knoxville", "0368 1244494"),
	contact("Grant Crawford", "Windsor Drive 34", "Riverdale", "0351 7826892"),
	contact("Gretchen Little", "Sunset Drive 348", "Virginia Beach", "0343 1234991"),
	contact("Geoffrey Richards", "University Lane 54", "Trussville", "0423 2144944"),
	contact("Henrietta Chavez", "Via Volto San Luca 3", "Piobesi Torinese", "0399 2826994"),
	contact("Harvey Chandler", "North Squaw Creek 11", "Madisonville", "0343 1244492"),
	contact("Miguel Gomez", "Wild Rose Street 13", "Trussville", "0343 9826996"),
	contact("Norma Rodriguez", " Glen Eagles Street  53", "Buffalo", "0241 5826596"),
	contact("Shelia Ramirez", "East Miller Ave 68", "Pickerington", "0346 4844556"),
	contact("Stephanie Moss", "Piazza Trieste e Trento 77", "Roata Chiusani", "0363 0510490"),
]

## Roc has no order for text, so this compares the bytes.
# before : List(U8), List(U8) -> Bool
before = |a, b|
	match (a, b) {
		(_, []) => Bool.False
		([], _) => Bool.True
		([x, .. as rest_a], [y, .. as rest_b]) => if x == y { before(rest_a, rest_b) } else { x < y }
	}

## The row of the first contact that doesn't come before `name`, not counting
## row `skip`: the list is sorted, so half of what is left goes at each step.
place : List(Contact), Str, U64 -> U64
place = |list, name, skip| {
	bytes = name.to_utf8()
	var $from = 0
	var $to = if skip < list.len() { list.len() - 1 } else { list.len() }
	while $from < $to {
		middle = ($from + $to) // 2
		match list.get(if middle < skip { middle } else { middle + 1 }) {
			Ok(old) if before(old.fullName.to_utf8(), bytes) => {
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

update : QtList(Contact), [Append(Str, Str, Str, Str), Remove(U64), Set(U64, Str, Str, Str, Str)] -> QtList(Contact)
update = |list, slot|
	match slot {
		Append(fullName, address, city, number) => {
			at = place(list.items(), fullName, none)
			list.insert(at, contact(fullName, address, city, number))
		}
		Remove(row) => list.remove(row)
		# Also sorts it in again, in case the name changed. Its new place is looked
		# up first: reading the list after a change has begun would make the change
		# a copy of the list.
		Set(row, fullName, address, city, number) => {
			to = place(list.items(), fullName, row)
			list.set(row, contact(fullName, address, city, number)).move(row, to)
		}
	}

# A `QtList` writes down what is done to it, so QML is told about just that
# row, however long the list is. A plain `List` would do for eleven contacts.
qt_contacts = QtObject.create(contacts, "/contacts")
	.with_public_props(|list| { items: list })
	.with_slots(|{ state, .. }, slot| Ok((update(state, slot), [])))

main = |{}|
	QApp.new({})
		.register(qt_contacts.init(QtSingleton(QtList.from_list(initial))))
		.load_qml("qml/Main.qml")
		.handle_errors(
			|{ logger, .. }, err|
				match err {
					BadMessage(text) => logger.log_error!("bad message ${text}")
				},
		)
		.run()

names = |list| list.items().map(|c| c.fullName)

few = QtList.from_list(initial.take_first(3))

expect names(few |> update(Append("Bob", "", "", ""))) == ["Angel Hogan", "Bob", "Felicia Patton", "Grant Crawford"]
expect names(few |> update(Remove(1))) == ["Angel Hogan", "Grant Crawford"]
expect names(few |> update(Set(0, "Zoe", "", "", ""))) == ["Felicia Patton", "Grant Crawford", "Zoe"]
expect names(few |> update(Set(1, "Abe", "", "", ""))) == ["Abe", "Angel Hogan", "Grant Crawford"]
expect names(few |> update(Set(1, "Fay", "", "", ""))) == ["Angel Hogan", "Fay", "Grant Crawford"]
expect (few |> update(Set(9, "Zoe", "", "", ""))).version() == 0
