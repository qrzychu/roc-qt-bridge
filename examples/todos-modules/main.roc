app [main] { pf: platform "../../platform/main.roc" }

import pf.QApp
import Todos

# Each object is in a module of its own: Todos.roc, TodoItem.roc and
# TodoDetails.roc. See README.md for what each one annotates, and why.
main = |{}|
	QApp.new({})
		.register(Todos.registration)
		.load_qml("qml/Main.qml")
		.run()
