## An app's texts, from its `i18n` folder: one file per language, `en.txt`,
## `pl.txt`, with a line `Key = text` for each text. English is the source: its
## keys and arguments (`%1`, `%2`) are the ones every other language has.
##
## From them `roc-qt` makes `Tr.roc` (a tag for each text, for Roc), `Tr.qml`
## (a property or a function for each, for QML) and one `.ts` file per language,
## which Qt's `lrelease` turns into what the app loads. The functions here make
## the text of those files, and say what is wrong with the texts.
I18n := [].{
	Entry : { key : Str, text : Str, line : U64 }

	Language : { language : Str, entries : List(I18n.Entry) }

	## The texts of one file, and what is wrong with its lines. `file` names it
	## in the messages. A line is `Key = text`, empty, or a comment (`#`). In the
	## text, `\n` is a new line and `\\` a backslash; spaces around it go.
	parse : Str, Str -> { entries : List(I18n.Entry), problems : List(Str) }
	parse = |file, content| {
		var $entries = []
		var $problems = []
		var $number = 0
		for raw in without_bom(content).split_on("\n") {
			$number = $number + 1
			line = raw.trim()
			if !line.is_empty() and !line.starts_with("#") {
				match line.split_first("=") {
					Ok({ before, after }) => {
						key = before.trim()
						if !is_key(key) {
							$problems = $problems.append("${file}:${$number.to_str()}: \"${key}\" can't be a key: it has to start with a letter, then letters, digits and _")
						} else if $entries.any(|entry| entry.key == key) {
							$problems = $problems.append("${file}:${$number.to_str()}: ${key} is there twice")
						} else {
							$entries = $entries.append({ key, text: unescape(after.trim()), line: $number })
						}
					}
					Err(_) => {
						$problems = $problems.append("${file}:${$number.to_str()}: a line is `Key = text`, a comment (#) or empty")
					}
				}
			}
		}
		{ entries: $entries, problems: $problems }
	}

	## What is wrong with the texts as a whole: `source` is English, and each
	## of `others` has to have its keys, no others, and the same arguments.
	problems : List(I18n.Entry), List(I18n.Language) -> List(Str)
	problems = |source, others| {
		var $found = []
		var $tags = []
		for entry in source {
			numbers = placeholders(entry.text)
			count = I18n.arguments(entry.text)
			missing = up_to(count).keep_if(|n| !numbers.contains(n))
			if !missing.is_empty() {
				$found = $found.append("en.txt:${entry.line.to_str()}: ${entry.key} has %${count.to_str()} but not ${Str.join_with(missing.map(|n| "%${n.to_str()}"), ", ")}")
			}
			tag = I18n.tag_name(entry.key)
			match $tags.find_first(|(other_tag, _)| other_tag == tag) {
				Ok((_, other)) => {
					$found = $found.append("en.txt:${entry.line.to_str()}: ${entry.key} and ${other} are both ${tag} in Roc")
				}
				Err(_) => {
					$tags = $tags.append((tag, entry.key))
				}
			}
			name = I18n.qml_name(entry.key)
			if reserved.contains(name) or is_handler(name) {
				$found = $found.append("en.txt:${entry.line.to_str()}: ${entry.key} would be `${name}` in QML, which QML keeps for itself: choose another key")
			}
		}
		for other in others {
			file = "${other.language}.txt"
			for entry in source {
				match other.entries.find_first(|e| e.key == entry.key) {
					Ok(translated) => {
						if distinct(placeholders(translated.text)) != distinct(placeholders(entry.text)) {
							$found = $found.append("${file}:${translated.line.to_str()}: ${entry.key} needs the arguments of en.txt, ${shown_arguments(entry.text)}, and has ${shown_arguments(translated.text)}")
						}
					}
					Err(_) => {
						$found = $found.append("${file}: ${entry.key} is missing (en.txt:${entry.line.to_str()})")
					}
				}
			}
			for entry in other.entries {
				if !source.any(|e| e.key == entry.key) {
					$found = $found.append("${file}:${entry.line.to_str()}: ${entry.key} is not in en.txt")
				}
			}
		}
		$found
	}

	## `Login_Header` is the tag `LoginHeader`.
	tag_name : Str -> Str
	tag_name = |key|
		Str.join_with(key.split_on("_").keep_if(|part| !part.is_empty()).map(capitalized), "")

	## `Login_Header` is `loginHeader` in QML.
	qml_name : Str -> Str
	qml_name = |key| {
		bytes = I18n.tag_name(key).to_utf8()
		match bytes {
			[first, .. as rest] => Str.from_utf8_lossy(rest.prepend(to_lower(first)))
			[] => ""
		}
	}

	## How many arguments a text takes: its highest `%n`.
	arguments : Str -> U64
	arguments = |text| placeholders(text).fold(0, |most, n| if n > most { n } else { most })

	## Tr.roc: a tag for each text, the languages, and each text in English.
	roc_module : List(I18n.Entry), List(Str) -> Str
	roc_module = |source, languages| {
		tags = source.map(|entry| "\t${I18n.tag_name(entry.key)}${payloads(entry.text)},")
		cases = source.map(|entry| "\t\t\t${I18n.tag_name(entry.key)}${bound(entry.text)} => \"${roc_text(entry.text)}\"")
		shown = Str.join_with(languages.map(|language| "\"${language}\""), ", ")
		lines = [
			"## The app's texts, made by roc-qt from i18n/en.txt: don't edit this file,",
			"## change the files in i18n. A prop of this type shows in QML in the chosen",
			"## language with `Tr.of(Object.prop)`; texts that only QML shows are there",
			"## too, as `Tr.loginHeader` (see qml/Tr.qml).",
			"Tr := [",
		]
		.concat(tags)
		.concat(
			[
				"].{",
				"\tencoder_for : _",
				"\tparser_for : _",
				"\tis_eq : _",
				"",
				"\t## The languages of the texts, English first.",
				"\tlanguages : List(Str)",
				"\tlanguages = [${shown}]",
				"",
				"\t## The text in English, with its arguments: for tests and logs.",
				"\tenglish : Tr -> Str",
				"\tenglish = |text|",
				"\t\tmatch text {",
			],
		)
		.concat(cases)
		.concat(["\t\t}", "}", ""])
		Str.join_with(lines, "\n")
	}

	## Tr.qml: a property for each text without arguments, a function for each
	## with, and `of` for a Tr from Roc.
	qml_singleton : List(I18n.Entry) -> Str
	qml_singleton = |source| {
		ids = Str.join_with(source.map(|entry| "        ${I18n.tag_name(entry.key)}: \"${entry.key}\""), ",\n")
		lines = [
			"// The app's texts, made by roc-qt from i18n/en.txt: don't edit this file,",
			"// change the files in i18n. `Tr.loginHeader` is a text in the chosen",
			"// language, and so is `Tr.of(Object.prop)` for a prop of the type Tr (Tr.roc).",
			"pragma Singleton",
			"import QtQml",
			"",
			"QtObject {",
		]
		.concat(source.map(qml_member))
		.concat(
			[
				"",
				"    // A Tr from Roc, as QML gets it: \"LoginHeader\", or { FieldInvalid: \"Age\" },",
				"    // or { DocumentInfo: [\"a.png\", \"640\", \"480\"] } for one with more arguments.",
				"    function of(value: var): string {",
				"        if (value === undefined || value === null)",
				"            return \"\"",
				"        const tag = typeof value === \"string\" ? value : Object.keys(value)[0]",
				"        const id = ids[tag]",
				"        if (id === undefined)",
				"            return tag",
				"        const payload = typeof value === \"string\" ? [] : value[tag]",
				"        // More than one argument is a list from Qt, not a JS array.",
				"        const many = typeof payload === \"object\" && payload !== null && payload.length !== undefined",
				"        const count = many ? payload.length : 1",
				"        let text = qsTrId(id)",
				"        for (let i = 0; i < count; ++i)",
				"            text = text.arg(many ? payload[i] : payload)",
				"        return text",
				"    }",
				"",
				"    readonly property var ids: ({",
				ids,
				"    })",
				"}",
				"",
			],
		)
		Str.join_with(lines, "\n")
	}

	## The .ts file of `language`, what Qt's lrelease reads. English's has its
	## own texts as the translations.
	ts_file : Str, List(I18n.Entry), List(I18n.Entry) -> Str
	ts_file = |language, source, translated| {
		messages = source.map(
			|entry| {
				text = match translated.find_first(|e| e.key == entry.key) {
					Ok(found) => found.text
					Err(_) => entry.text
				}
				"    <message id=\"${xml(entry.key)}\">\n        <source>${xml(entry.text)}</source>\n        <translation>${xml(text)}</translation>\n    </message>"
			},
		)
		lines = [
			"<?xml version=\"1.0\" encoding=\"utf-8\"?>",
			"<!DOCTYPE TS>",
			"<TS version=\"2.1\" language=\"${xml(language)}\">",
			"<context>",
			"    <name></name>",
		]
		.concat(messages)
		.concat(["</context>", "</TS>", ""])
		Str.join_with(lines, "\n")
	}
}

without_bom = |content| {
	bytes = content.to_utf8()
	if bytes.starts_with([0xEF, 0xBB, 0xBF]) { Str.from_utf8_lossy(bytes.drop_first(3)) } else { content }
}

is_letter = |byte| (byte >= 'A' and byte <= 'Z') or (byte >= 'a' and byte <= 'z')

is_digit = |byte| byte >= '0' and byte <= '9'

is_key = |key|
	match key.to_utf8() {
		[first, .. as rest] => is_letter(first) and rest.all(|byte| is_letter(byte) or is_digit(byte) or byte == '_')
		[] => Bool.False
	}

to_lower = |byte| if byte >= 'A' and byte <= 'Z' { byte + 32 } else { byte }

to_upper = |byte| if byte >= 'a' and byte <= 'z' { byte - 32 } else { byte }

capitalized = |part|
	match part.to_utf8() {
		[first, .. as rest] => Str.from_utf8_lossy(rest.prepend(to_upper(first)))
		[] => ""
	}

## `\n` is a new line, `\\` a backslash; any other backslash stays.
unescape = |text| {
	bytes = text.to_utf8()
	var $out = []
	var $at = 0
	while $at < bytes.len() {
		byte = bytes.get($at) ?? 0
		next = bytes.get($at + 1) ?? 0
		if byte == '\\' and next == 'n' {
			$out = $out.append('\n')
			$at = $at + 2
		} else if byte == '\\' and next == '\\' {
			$out = $out.append('\\')
			$at = $at + 2
		} else {
			$out = $out.append(byte)
			$at = $at + 1
		}
	}
	Str.from_utf8_lossy($out)
}

## The numbers of the `%n` in a text, as often as they are there.
placeholders = |text| {
	bytes = text.to_utf8()
	var $found = []
	var $at = 0
	while $at + 1 < bytes.len() {
		byte = bytes.get($at) ?? 0
		next = bytes.get($at + 1) ?? 0
		if byte == '%' and next >= '1' and next <= '9' {
			$found = $found.append((next - '0').to_u64())
			$at = $at + 2
		} else {
			$at = $at + 1
		}
	}
	$found
}

distinct = |numbers| up_to(9).keep_if(|n| numbers.contains(n))

## 1, 2, ..., `count`.
up_to : U64 -> List(U64)
up_to = |count| {
	var $numbers = []
	var $n = 1
	while $n <= count {
		$numbers = $numbers.append($n)
		$n = $n + 1
	}
	$numbers
}

shown_arguments = |text|
	match distinct(placeholders(text)) {
		[] => "none"
		numbers => Str.join_with(numbers.map(|n| "%${n.to_str()}"), " ")
	}

## Names QML keeps for itself, or that Tr.qml uses.
reserved = [
	"of", "ids", "objectName", "break", "case", "catch", "class", "const", "continue", "debugger", "default", "delete", "do",
	"else", "enum", "export", "extends", "false", "finally", "for", "function", "if", "import", "in", "instanceof", "let",
	"new", "null", "return", "super", "switch", "this", "throw", "true", "try", "typeof", "var", "void", "while", "with",
	"yield", "await", "static", "implements", "interface", "package", "private", "protected", "public", "property",
	"signal", "readonly", "required", "alias", "component", "pragma", "as", "on",
]

## `onSave` would be a handler of the signal `save`.
is_handler = |name|
	match name.to_utf8() {
		['o', 'n', third, ..] => third >= 'A' and third <= 'Z'
		_ => Bool.False
	}

## `(Str, Str)` for a text with two arguments.
payloads = |text| {
	count = I18n.arguments(text)
	if count == 0 { "" } else { "(${Str.join_with(List.repeat("Str", count), ", ")})" }
}

## `(a1, a2)` for a text with two arguments.
bound = |text| {
	count = I18n.arguments(text)
	if count == 0 { "" } else { "(${Str.join_with(up_to(count).map(|n| "a${n.to_str()}"), ", ")})" }
}

## A text as the inside of a Roc string, its `%n` filled in from `a1`, `a2`.
roc_text = |text| {
	bytes = text.to_utf8()
	var $out = ""
	var $at = 0
	while $at < bytes.len() {
		byte = bytes.get($at) ?? 0
		next = bytes.get($at + 1) ?? 0
		if byte == '%' and next >= '1' and next <= '9' {
			$out = $out.concat("\${a${(next - '0').to_u64().to_str()}}")
			$at = $at + 2
		} else {
			piece = match byte {
				'\\' => "\\\\"
				'"' => "\\\""
				'$' => "\\$"
				'\n' => "\\n"
				_ => Str.from_utf8_lossy([byte])
			}
			$out = $out.concat(piece)
			$at = $at + 1
		}
	}
	$out
}

qml_member = |entry| {
	name = I18n.qml_name(entry.key)
	count = I18n.arguments(entry.text)
	comment = "    // ${entry.text.replace_each("\n", "\\n")}\n"
	if count == 0 {
		"${comment}    readonly property string ${name}: qsTrId(\"${entry.key}\")"
	} else {
		parameters = Str.join_with(up_to(count).map(|n| "a${n.to_str()}: string"), ", ")
		calls = Str.join_with(up_to(count).map(|n| ".arg(a${n.to_str()})"), "")
		"${comment}    function ${name}(${parameters}): string { return qsTrId(\"${entry.key}\")${calls} }"
	}
}

xml = |text| text.replace_each("&", "&amp;").replace_each("<", "&lt;").replace_each(">", "&gt;").replace_each("\"", "&quot;")

expect I18n.tag_name("Login_Header") == "LoginHeader"
expect I18n.tag_name("login_header") == "LoginHeader"
expect I18n.qml_name("Login_Header") == "loginHeader"
expect I18n.qml_name("FieldIntegerInvalid") == "fieldIntegerInvalid"
expect I18n.arguments("%1 · %2 × %3 pixels") == 3
expect I18n.arguments("100%") == 0
expect unescape("a\\nb\\\\c\\d") == "a\nb\\c\\d"
expect roc_text("Say \"%1\" for \$5") == "Say \\\"\${a1}\\\" for \\\$5"

expect {
	parsed = I18n.parse("en.txt", "# texts\n\nLogin_Header = Login\nbad line\n1x = y\nLogin_Header = again\r\n")
	parsed.entries == [{ key: "Login_Header", text: "Login", line: 3 }]
	and parsed.problems
	== [
		"en.txt:4: a line is `Key = text`, a comment (#) or empty",
		"en.txt:5: \"1x\" can't be a key: it has to start with a letter, then letters, digits and _",
		"en.txt:6: Login_Header is there twice",
	]
}

expect {
	source = I18n.parse("en.txt", "A = one %1\nB = two %2\nOn_Save = x\n").entries
	pl = I18n.parse("pl.txt", "A = jeden\nC = trzy\n").entries
	I18n.problems(source, [{ language: "pl", entries: pl }])
	== [
		"en.txt:2: B has %2 but not %1",
		"en.txt:3: On_Save would be `onSave` in QML, which QML keeps for itself: choose another key",
		"pl.txt:1: A needs the arguments of en.txt, %1, and has none",
		"pl.txt: B is missing (en.txt:2)",
		"pl.txt: On_Save is missing (en.txt:3)",
		"pl.txt:2: C is not in en.txt",
	]
}
