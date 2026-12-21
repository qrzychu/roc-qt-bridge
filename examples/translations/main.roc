app [main] { pf: platform "../../platform/main.roc" }

import pf.QtObject
import pf.QApp
import pf.Translations
import Tr

# The texts are in i18n/en.txt, pl.txt and es.txt. From them roc-qt makes Tr.roc,
# a tag for each text, and qml/Tr.qml, a property or a function for each. Roc
# says which text with a tag (`Tr.Greeting(name, count)`); QML shows it in the
# chosen language with `Tr.of(Greeter.status)`. A misspelled tag doesn't
# compile, and neither does a misspelled `Tr.` in QML (`roc-qt build`).
greeter = QtObject.address(Greeter)

Model : { language : Str, name : Str, count : I64 }

## What the app says about the name and the count.
status : Model -> Tr
status = |model| {
	name = model.name.trim()
	if name.is_empty() {
		Tr.NameMissing
	} else {
		Tr.Greeting(name, model.count.to_str())
	}
}

update = |model, slot|
	match slot {
		SetLanguage(language) => if Tr.languages.contains(language) { { ..model, language } } else { model }
		SetName(name) => { ..model, name }
		Add => { ..model, count: model.count + 1 }
	}

qt_greeter = QtObject.create(greeter, "/greeter")
	.with_public_props(|model| { language: model.language, languages: Tr.languages, name: model.name, status: status(model) })
	.with_update(update)
	.with_effects(
		|{ before, after, .. }, _| {
			if before.language != after.language {
				Translations.set_language!(after.language)
			}
		},
	)

initial : Model
initial = { language: "en", name: "", count: 0 }

main = |{}|
	QApp.new({})
		# The system's language, if the app has texts in it.
		.register(qt_greeter.init!(QtSingleton(initial), |{ state, .. }| {
			system = Translations.system_language!({})
			language = if Tr.languages.contains(system) { system } else { "en" }
			Translations.set_language!(language)
			{ ..state, language }
		}))
		.load_qml("qml/Main.qml")
		.run()

expect Tr.english(status(initial)) == "Type your name."
expect Tr.english(status(update(update(initial, SetName(" Ada ")), Add))) == "Hello, Ada! Clicks: 1."
expect update(initial, SetLanguage("xx")).language == "en"
