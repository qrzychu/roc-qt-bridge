app [main] { pf: platform "../../../platform/main.roc" }

import pf.QtObject
import pf.QApp

# Qt's contact list example, in Roc: this replaces original/contactmodel.cpp.
# The QML is Qt's, with a few lines changed.

contacts = QtObject.address(Contacts)

Contact := { fullName : Str, address : Str, city : Str, number : Str }.{
	encoder_for : _
	parser_for : _
	is_eq : _
}

contact = |fullName, address, city, number| Contact.({ fullName, address, city, number })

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

## In front of the first contact that doesn't come before it.
# insert : List(Contact), Contact -> List(Contact)
insert = |list, new|
	match list {
		[first, .. as rest] if before(first.fullName.to_utf8(), new.fullName.to_utf8()) => [first].concat(insert(rest, new))
		_ => [new].concat(list)
	}

update = |list, slot|
	match slot {
		Append(fullName, address, city, number) => insert(list, contact(fullName, address, city, number))
		Remove(row) => list.drop_at(row)
		# Also sorts it in again, in case the name changed.
		Set(row, fullName, address, city, number) =>
			if row < list.len() {
				insert(list.drop_at(row), contact(fullName, address, city, number))
			} else {
				list
			}
	}

qt_contacts = QtObject.create(contacts, "/contacts")
	.with_public_props(|list| { items: list })
	.with_slots(|{ state, .. }, slot| Ok((update(state, slot), [])))

main = |{}|
	QApp.new({})
		.register(qt_contacts.init(QtSingleton(initial)))
		.load_qml("qml/Main.qml")
		.handle_errors(
			|{ logger, .. }, err|
				match err {
					BadMessage(text) => logger.log_error!("bad message ${text}")
				},
		)
		.run()

names = |list| list.map(|c| c.fullName)

few = initial.take_first(3)

expect names(few |> update(Append("Bob", "", "", ""))) == ["Angel Hogan", "Bob", "Felicia Patton", "Grant Crawford"]
expect names(few |> update(Remove(1))) == ["Angel Hogan", "Grant Crawford"]
expect names(few |> update(Set(0, "Zoe", "", "", ""))) == ["Felicia Patton", "Grant Crawford", "Zoe"]
expect (few |> update(Set(9, "Zoe", "", "", ""))) == few
