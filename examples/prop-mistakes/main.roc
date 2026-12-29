app [main] { pf: platform "../../platform/main.roc" }

import pf.QApp
import pf.QtObject
import pf.Slots

# Two mistakes the compiler can't see, which stop the app at start. Its test
# (tests/start.scm) expects the messages; the app never shows a window.

# Neither has slots, so nothing fixes the slot type: it has to be written out
# (Roc's nightlies leave a top-level value with an open type polymorphic).
contacts : Slots.Address([NoSlots], _)
contacts = QtObject.address(Contacts)

form : Slots.Address([NoSlots], _)
form = QtObject.address(Form)

# `items` comes from two builders.
qt_contacts = QtObject.create(contacts, "/contacts")
	.with_public_props(|model| { items: model.items })
	.with_computed(|model| model.items, |items| { items, count: items.len() })

# `with_public_props` after a builder that adds props would drop them.
qt_form = QtObject.create(form, "/form")
	.with_setters_for(|model| model, |_, model| model)
	.with_public_props(|model| { name: model.name })

main = |{}|
	QApp.new({})
		.register(qt_contacts.init(QtSingleton({ items: ["Ada"] })))
		.register(qt_form.init(QtSingleton({ name: "" })))
		.load_qml("qml/Main.qml")
		.run()
