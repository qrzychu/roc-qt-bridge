## What was copied, newest first, without duplicates and up to a limit. Like the
## original's logic/History.roc.
History := [].{
	## `Image` is a URL for QML. `source` is `""` if it isn't known.
	Content : [Text(Str), Image(Str)]

	Entry : { key : Str, number : U64, content : History.Content, source : Str, format : Str, pinned : Bool }

	Filter : [All, TextOnly, ImagesOnly]

	History : { entries : List(History.Entry), next_key : U64, copies : U64, limit : U64 }

	empty : U64 -> History.History
	empty = |limit| { entries: [], next_key: 1, copies: 0, limit }

	## Put something new at the top. Text that is there already moves up, and
	## stays pinned. An image is always new.
	record : History.History, { content : History.Content, source : Str, format : Str } -> History.History
	record = |history, { content, source, format }| {
		number = history.copies + 1
		same = |entry|
			match (entry.content, content) {
				(Text(old), Text(new)) => old == new
				_ => Bool.False
			}
		next =
			match history.entries.find_first(same) {
				Ok(found) => {
					..history,
					entries: history.entries.drop_if(|entry| entry.key == found.key).prepend({ ..found, number, source, format }),
				}
				Err(_) => {
					entry = { key: "clip-${history.next_key.to_str()}", number, content, source, format, pinned: Bool.False }
					{ ..history, entries: history.entries.prepend(entry), next_key: history.next_key + 1 }
				}
			}
		{ ..next, copies: number, entries: within(next.entries, history.limit) }
	}

	toggle_pin : History.History, Str -> History.History
	toggle_pin = |history, key| {
		..history,
		entries: history.entries.map(|entry| if entry.key == key { { ..entry, pinned: !entry.pinned } } else { entry }),
	}

	clear_unpinned : History.History -> History.History
	clear_unpinned = |history| { ..history, entries: history.entries.keep_if(|entry| entry.pinned) }

	pinned_count : History.History -> U64
	pinned_count = |history| history.entries.count_if(|entry| entry.pinned)

	## The entries that match, pinned ones first.
	visible : History.History, Str, History.Filter -> List(History.Entry)
	visible = |history, query, filter| {
		wanted = query.trim().with_ascii_lowercased()
		found = history.entries.keep_if(|entry| passes(entry, filter) and mentions(entry, wanted))
		found.keep_if(|entry| entry.pinned).concat(found.drop_if(|entry| entry.pinned))
	}

	app_name : History.Entry -> Str
	app_name = |entry| if entry.source.is_empty() { "Unknown app" } else { entry.source }

	## One line for the list.
	preview : History.Entry -> Str
	preview = |entry|
		match entry.content {
			Image(_) => "Captured image"
			Text(text) => first_line(text)
		}
}

passes = |entry, filter|
	match (filter, entry.content) {
		(All, _) => Bool.True
		(TextOnly, Text(_)) => Bool.True
		(ImagesOnly, Image(_)) => Bool.True
		_ => Bool.False
	}

mentions = |entry, wanted| {
	body =
		match entry.content {
			Text(text) => text
			Image(_) => "image"
		}
	wanted.is_empty() or [body, History.app_name(entry), entry.format].any(|text| text.with_ascii_lowercased().contains(wanted))
}

## Drops the oldest that isn't pinned, or the oldest if all are.
within = |entries, limit|
	if entries.len() <= limit {
		entries
	} else {
		unpinned = entries.keep_if(|entry| !entry.pinned)
		oldest = unpinned.last() ?? (entries.last() ?? crash "more than the limit, so not empty")
		within(entries.drop_if(|entry| entry.key == oldest.key), limit)
	}

## The text with every run of white space as one space. QML cuts it off where it
## doesn't fit; this only keeps a very long text from getting there.
first_line = |text| {
	bytes = text.to_utf8()
	words = Str.from_utf8_lossy(bytes.sublist({ start: 0, len: 400 }))
		.replace_each("\r", " ")
		.replace_each("\n", " ")
		.replace_each("\t", " ")
		.split_on(" ")
		.drop_if(|word| word.is_empty())
	Str.join_with(words, " ")
}

test_text = |content, source| { content: Text(content), source, format: "Text" }

keys = |entries| entries.map(|entry| entry.key)

# The same text again: moves up, stays pinned.
expect {
	history = History.empty(10)
		|> History.record(test_text("alpha", "notepad.exe"))
		|> History.toggle_pin("clip-1")
		|> History.record(test_text("beta", "code.exe"))
		|> History.record(test_text("alpha", "wt.exe"))
	history.entries.map(|entry| (entry.key, entry.pinned, entry.number, entry.source)) == [("clip-1", Bool.True, 3, "wt.exe"), ("clip-2", Bool.False, 2, "code.exe")]
}

# Over the limit: the oldest that isn't pinned goes.
expect {
	history = History.empty(2)
		|> History.record(test_text("one", ""))
		|> History.toggle_pin("clip-1")
		|> History.record(test_text("two", ""))
		|> History.record(test_text("three", ""))
	keys(history.entries) == ["clip-3", "clip-1"]
}

# No room left besides the pinned ones.
expect {
	history = History.empty(1) |> History.record(test_text("one", "")) |> History.toggle_pin("clip-1")
	keys((history |> History.record(test_text("two", ""))).entries) == ["clip-1"]
}

expect {
	history = History.empty(10)
		|> History.record(test_text("Release checklist", "notepad.exe"))
		|> History.toggle_pin("clip-1")
		|> History.record({ content: Image("data:"), source: "ScreenClippingHost.exe", format: "Image" })
		|> History.record(test_text("Second note", "code.exe"))
	keys(history |> History.visible("", ImagesOnly)) == ["clip-2"]
		and keys(history |> History.visible("", TextOnly)) == ["clip-1", "clip-3"]
		and keys(history |> History.visible(" NOTEPAD", All)) == ["clip-1"]
		and keys((history |> History.clear_unpinned).entries) == ["clip-1"]
}

expect first_line("  line one\r\n\tline two   ") == "line one line two"
