# Translations

A small app whose texts are in English, Polish and Spanish. A combo box switches the language, and
every text changes at once:

- **Texts QML shows:** the window title, the button and the placeholder (`Tr.add`).
- **A text Roc picks:** "Type your name." or "Hello, Ada! Clicks: 1." (`Tr.of(Greeter.status)`).
- **Numbers:** formatted the language's way.
- **Qt's own texts:** the dialog button, Cancel, Anuluj or Cancelar.

The texts are in [i18n](i18n). `roc-qt` makes `Tr.roc`, `qml/Tr.qml` and the `.qm` files Qt loads from
them; see [Translations](../../README.md#translations) for the format and what fails the build.

```roc
status = |model| {
	name = model.name.trim()
	if name.is_empty() { Tr.NameMissing } else { Tr.Greeting(name, model.count.to_str()) }
}

expect Tr.english(status(initial)) == "Type your name."
```

```qml
Label { text: Tr.of(Greeter.status) }
Button { text: Tr.add; onClicked: Greeter.add() }
```

The language is Roc state. `with_effects` tells the host when it changes:
`Translations.set_language!(after.language)`. At the start the app takes the system's language, if
it has texts in it.

## Commands

From `roc-qt-bridge`:

```
roc cli/roc-qt.roc -- dev examples/translations        with hot reload
roc cli/roc-qt.roc -- test examples/translations       the expects
roc cli/roc-qt.roc -- ui-test examples/translations    the UI tests, without a window
roc cli/roc-qt.roc -- package examples/translations    a folder to run elsewhere
```

The UI tests cover:

- the three languages;
- a Roc text with two arguments;
- numbers;
- Qt's texts;
- the language staying across a QML and a Roc hot reload;
- a text changed in `i18n` while the app runs, and a mistake in one.
