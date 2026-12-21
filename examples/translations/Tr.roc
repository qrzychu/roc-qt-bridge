## The app's texts, made by roc-qt from i18n/en.txt: don't edit this file,
## change the files in i18n. A prop of this type shows in QML in the chosen
## language with `Tr.of(Object.prop)`; texts that only QML shows are there
## too, as `Tr.loginHeader` (see qml/Tr.qml).
Tr := [
	WindowTitle,
	Language,
	NamePlaceholder,
	Add,
	NameMissing,
	Greeting(Str, Str),
	BigNumber(Str),
].{
	encoder_for : _
	parser_for : _
	is_eq : _

	## The languages of the texts, English first.
	languages : List(Str)
	languages = ["en", "es", "pl"]

	## The text in English, with its arguments: for tests and logs.
	english : Tr -> Str
	english = |text|
		match text {
			WindowTitle => "Greetings"
			Language => "Language"
			NamePlaceholder => "Your name"
			Add => "Add one"
			NameMissing => "Type your name."
			Greeting(a1, a2) => "Hello, ${a1}! Clicks: ${a2}."
			BigNumber(a1) => "A big number: ${a1}"
		}
}
