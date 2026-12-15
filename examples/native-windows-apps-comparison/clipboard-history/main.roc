app [main] { pf: platform "../../../platform/main.roc" }

import pf.QtObject
import pf.QApp
import pf.Clipboard
import History

# roc-native-windows' clipboard history on Qt. Every copy in any app arrives as a
# message, `Copied`. The history is only kept in memory.

clips = QtObject.address(Clips)

# The one thing this app watches.
clipboard = 1.U64

# Model : {
# 	history : History.History,
# 	query : Str,
# 	filter : History.Filter,
# 	selected : Str,
# 	paused : Bool,
# 	status : Str,
# }
initial = {
	history: History.empty(50),
	query: "",
	filter: All,
	selected: "",
	paused: Bool.False,
	status: "Watching clipboard changes",
}

visible = |model| History.visible(model.history, model.query, model.filter)

## The entry on the right: the selected one, or the first if none was chosen.
shown = |model|
	if model.selected.is_empty() {
		visible(model).first().map_err(|_| NothingShown)
	} else {
		visible(model).find_first(|entry| entry.key == model.selected).map_err(|_| NothingShown)
	}

badge = |model| {
	total = model.history.entries.len().to_str()
	pinned = History.pinned_count(model.history)
	if model.paused {
		"Paused · ${total} saved"
	} else if pinned > 0 {
		"Capturing · ${total} (${pinned.to_str()} pinned)"
	} else {
		"Capturing · ${total} saved"
	}
}

## The entry on the right as QML shows it.
details = |model|
	match shown(model) {
		Ok(entry) => {
			(text, image) =
				match entry.content {
					Text(copied) => (copied, "")
					Image(url) => ("", url)
				}
			{
				key: entry.key,
				title: "${entry.format} · #${entry.number.to_str()}",
				info: "Source: ${History.app_name(entry)} · ${if entry.pinned { "Pinned" } else { "Unpinned" }}",
				text,
				image,
				pinned: entry.pinned,
			}
		}
		Err(_) => {
			key: "",
			title: "No item selected",
			info: "Copy text or an image in any app to capture it here. Password manager entries are skipped.",
			text: "",
			image: "",
			pinned: Bool.False,
		}
	}

## What a copy does to the model.
capture = |model, { content, html, own, source }| {
	from = if source.is_empty() { "an unknown app" } else { source }
	record = |captured, format, what| {
		..model,
		history: History.record(model.history, { content: captured, source, format }),
		status: "Captured ${what} from ${from}",
	}
	if model.paused or own {
		# `own`: the Copy button.
		model
	} else {
		match content {
			Text("") => model
			Text(text) => record(Text(text), if html { "HTML" } else { "Text" }, "text")
			Image(url) => record(Image(url), "Image", "image")
			Private => { ..model, status: "Skipped a private copy" }
			TooLarge => { ..model, status: "Skipped a copy that is too large" }
			Other => { ..model, status: "Ignored a copy that is neither text nor an image" }
		}
	}
}

qt_clips = QtObject.create(clips, "/clips")
	.with_public_props(
		|model| {
			entry = details(model)
			{
				rows: visible(model).map(
					|row| {
						key: row.key,
						format: row.format,
						preview: History.preview(row),
						source: History.app_name(row),
						pinned: row.pinned,
					},
				),
				total: model.history.entries.len(),
				query: model.query,
				filter: match model.filter {
					All => "All"
					TextOnly => "Text"
					ImagesOnly => "Images"
				},
				paused: model.paused,
				badge: badge(model),
				status: model.status,
				can_clear: model.history.entries.any(|e| !e.pinned),
				selected: entry.key,
				title: entry.title,
				info: entry.info,
				text: entry.text,
				image: entry.image,
				pinned: entry.pinned,
			}
		},
	)
	.with_slots(
		|{ state, .. }, slot|
			match slot {
				Start => {
					if !state.paused {
						Clipboard.watch_all!(clips, clipboard)
					}
					Ok((state, []))
				}
				Copied({ id: _, answer }) => Ok((capture(state, answer), []))
				TogglePaused => {
					paused = !state.paused
					if paused {
						Clipboard.unwatch!(clipboard)
					} else {
						Clipboard.watch_all!(clips, clipboard)
					}
					Ok(({ ..state, paused, status: if paused { "Capture paused" } else { "Watching clipboard changes" } }, []))
				}
				SetQuery(query) => Ok(({ ..state, query }, []))
				ShowAll => Ok(({ ..state, filter: All }, []))
				ShowText => Ok(({ ..state, filter: TextOnly }, []))
				ShowImages => Ok(({ ..state, filter: ImagesOnly }, []))
				Select(key) => Ok(({ ..state, selected: key }, []))
				TogglePin =>
					match shown(state) {
						Ok(entry) => Ok(({ ..state, history: History.toggle_pin(state.history, entry.key), selected: entry.key, status: if entry.pinned { "Unpinned entry" } else { "Pinned entry" } }, []))
						Err(_) => Ok((state, []))
					}
				CopyBack =>
					match shown(state) {
						Ok({ content: Text(text), .. }) => {
							Clipboard.write!(text)
							Ok(({ ..state, status: "Copied back to clipboard" }, []))
						}
						_ => Ok((state, []))
					}
				ClearUnpinned => Ok(({ ..state, history: History.clear_unpinned(state.history), selected: "", status: "Cleared unpinned clipboard entries" }, []))
			},
	)

main = |{}|
	QApp.new({})
		.register(qt_clips.init(QtSingleton(initial)))
		.load_qml("qml/Main.qml")
		.handle_errors(
			|{ logger, .. }, err|
				match err {
					BadMessage(text) => logger.log_error!("bad message ${text}")
				},
		)
		.run()

copied = |content| { content, html: Bool.False, own: Bool.False, source: "notepad.exe" }

# What this app copied itself doesn't come back, and a pause is a pause.
expect capture(initial, { ..copied(Text("a")), own: Bool.True }) == initial
expect capture({ ..initial, paused: Bool.True }, copied(Text("a"))) == { ..initial, paused: Bool.True }
expect capture(initial, { ..copied(Text("a")), html: Bool.True }).history.entries.map(|entry| entry.format) == ["HTML"]
expect capture(initial, copied(Private)).history.entries.is_empty()
expect {
	model = capture(capture(initial, copied(Text("a"))), copied(Text("b")))
	details(model).text == "b" and details({ ..model, selected: "clip-1" }).text == "a" and details({ ..model, query: "none" }).key == ""
}
