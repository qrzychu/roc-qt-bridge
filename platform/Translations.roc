import QtValue
import Service

## The language of the app's texts, and of Qt's own (dialog buttons and the
## like). The texts are in the app's `i18n` folder, one file per language;
## `roc-qt` makes `Tr.roc` and `qml/Tr.qml` from them, and what Qt loads (see
## "Translations" in the README).
##
## Until the app chooses, the texts are in the system's language if the app has
## it, else in English. UI tests start in English.
Translations := [].{
	## Show every text in `language` (`"pl"`), at once, and Qt's own texts too.
	## A language the app has no texts in is logged, and shows its texts as
	## their keys: check with `Tr.languages` first.
	set_language! : Str => {}
	set_language! = |language| {
		_ = Service.call!("translations", [QtValue.tag("set", 1), QtValue.str(language)])
		{}
	}

	## The system's language, as `"pl"`. `ROC_QT_LANGUAGE` replaces it.
	system_language! : {} => Str
	system_language! = |{}| {
		parsed : Try(Str, [InvalidQtValue])
		parsed = QtValue.parse(Service.call!("translations", [QtValue.str("system")]))
		parsed ?? "en"
	}
}
