app [main] { pf: platform "../../../platform/main.roc" }

import pf.QtObject
import pf.QApp
import pf.Clipboard
import pf.Files
import Queue

# roc-native-windows' files example on Qt. Looking up, listing, reading and hashing
# files happens in the background; every answer is a message.

inspector = QtObject.address(Inspector)

# What can run in the background at the same time.
picked = 1.U64 # looking up the files that were picked or dropped

folder = 2.U64

# About the selected file:
text = 3.U64

bytes = 4.U64

digest = 5.U64

watch = 6.U64

changed = 7.U64 # looking it up again after it changed

# About the file in the second window:
other_text = 8.U64

other_digest = 9.U64

text_limit = 65536.U64

hex_limit = 256.U64

# The original's limit for a folder.
folder_limit = 16.U64

## A file as it is shown. `digest` is 64 digits, or why there is none yet;
## `version` goes up when the file changes on disk.
# View : {
# 	file : Files.File,
# 	text : Str,
# 	more : Bool,
# 	hex : Str,
# 	digest : [Hashing, Known(Str), NoDigest(Str)],
# 	version : U64,
# }
new_view = |file| { file, text: "Reading…", more: Bool.False, hex: "", digest: Hashing, version: 0.U64 }

# Model : {
# 	items : List(Queue.Item),
# 	next_key : U64,
# 	selected : [NoFile, Showing({ key : U64, view : View })],
# 	other : [Closed, Open(View)],
# 	grouped : Bool,
# 	expanded : List(Str),
# 	group : Str,
# 	refused : Bool,
# 	reading_folder : Bool,
# 	notice : Str,
# 	warning : Bool,
# 	copy_status : Str,
# }
initial = {
	items: [],
	next_key: 1.U64,
	selected: NoFile,
	other: Closed,
	grouped: Bool.False,
	expanded: [],
	group: "",
	refused: Bool.False,
	reading_folder: Bool.False,
	notice: "",
	warning: Bool.False,
	copy_status: "",
}

group_of = |file| Queue.group_key(Queue.extension(file.name))

## The model with other files in the queue, and the first one selected. The
## grouping stays.
with_files = |model, files| {
	items = files.map_with_index(|file, index| { key: model.next_key + index, file })
	base = { ..initial, grouped: model.grouped, other: model.other, next_key: model.next_key + files.len(), items }
	match items.first() {
		Ok({ key, file }) => { ..base, selected: Showing({ key, view: new_view(file) }), expanded: [group_of(file)] }
		Err(_) => base
	}
}

## What was picked or dropped.
with_found = |model, { files, refused }| {
	next = with_files(model, files)
	if refused.is_empty() {
		next
	} else if files.is_empty() {
		{ ..next, refused: Bool.True }
	} else {
		{ ..next, notice: "${refused.len().to_str()} selected files could not be opened.", warning: Bool.True }
	}
}

with_listing = |model, { files, more, name, folders: _ }| {
	next = with_files(model, files)
	if files.is_empty() {
		{ ..next, notice: "${name} contains no files." }
	} else if more {
		{ ..next, notice: "Opened ${files.len().to_str()} files from ${name}. Some entries were omitted.", warning: Bool.True }
	} else {
		{ ..next, notice: "Opened ${files.len().to_str()} files from ${name}." }
	}
}

## The selected file after it changed on disk, or went away.
with_changed = |model, { files, refused: _ }|
	match (model.selected, files.first()) {
		(Showing({ key, view }), Ok(file)) => {
			..model,
			items: model.items.map(|item| if item.key == key { { ..item, file } } else { item }),
			selected: Showing({ key, view: { ..view, file, digest: Hashing, version: view.version + 1 } }),
			notice: "${file.name} changed on disk.",
			warning: Bool.False,
			copy_status: "",
		}
		(Showing({ view, .. }), Err(_)) => { ..model, notice: "${view.file.name} was moved or deleted.", warning: Bool.True }
		(NoFile, _) => model
	}

## Changes the selected file's view.
update_view = |model, change|
	match model.selected {
		Showing({ key, view }) => { ..model, selected: Showing({ key, view: change(view) }) }
		NoFile => model
	}

update_other = |model, change|
	match model.other {
		Open(view) => { ..model, other: Open(change(view)) }
		Closed => model
	}

with_text = |view, answer|
	match answer {
		Text({ more, text: content }) => { ..view, text: Queue.display(content), more }
		Failed(why) => { ..view, text: "Read failed: ${why}", more: Bool.False }
	}

with_digest = |view, answer|
	match answer {
		Sha256(sum) => { ..view, digest: Known(sum) }
		Failed(why) => { ..view, digest: NoDigest(why) }
	}

## The numbers of the files of the queue are text in QML, like the groups.
toggle = |keys, key| if List.contains(keys, key) { keys.drop_if(|k| k == key) } else { keys.append(key) }

stop_all! = || [picked, folder, text, bytes, digest, watch, changed].for_each!(|id| Files.stop!(id))

## Starts reading the selected file. QML reads pictures by itself.
read! = |model| {
	match model.selected {
		Showing({ view: { file, .. }, .. }) => {
			if Queue.is_photo(file.name) {
				Files.stop!(text)
				Files.stop!(bytes)
			} else {
				Files.read_text!(inspector, text, { path: file.path, limit: text_limit })
				Files.read_bytes!(inspector, bytes, { path: file.path, limit: hex_limit })
			}
			Files.sha256!(inspector, digest, file.path)
		}
		NoFile => {}
	}
	model
}

## Also from now on looks whether it changes.
inspect! = |model| {
	stop_all!()
	match model.selected {
		Showing({ view, .. }) => Files.watch!(inspector, watch, view.file.path)
		NoFile => {}
	}
	read!(model)
}

## The props about one file.
shown = |view| {
	photo = Queue.is_photo(view.file.name)
	{
		name: view.file.name,
		size: "${view.file.size.to_str()} bytes",
		kind: Queue.extension(view.file.name).with_ascii_uppercased(),
		# Another URL makes QML load the picture again.
		picture: if photo { "${view.file.url}#${view.version.to_str()}" } else { "" },
		text: if photo { "" } else { view.text },
		hex: view.hex,
		more: view.more,
		digest: match view.digest {
			Hashing => "Hashing…"
			Known(sum) => "SHA-256: ${sum}"
			NoDigest(why) => "Digest failed: ${why}"
		},
	}
}

nothing = { name: "", size: "", kind: "", picture: "", text: "", hex: "", more: Bool.False, digest: "" }

checksum = |model|
	match model.selected {
		Showing({ view: { digest: Known(sum), .. }, .. }) => sum
		_ => ""
	}

qt_inspector = QtObject.create(inspector, "/inspector")
	.with_example(with_files(initial, [{ name: "a.txt", path: "a.txt", size: 1, url: "" }]))
	.with_public_props(
		|model| {
			(selected, view) =
				match model.selected {
					Showing(current) => (current.key.to_str(), shown(current.view))
					NoFile => ("", nothing)
				}
			(comparing, other) =
				match model.other {
					Open(other_view) => (Bool.True, shown(other_view))
					Closed => (Bool.False, nothing)
				}
			{
				rows: if model.grouped { Queue.tree(model.items, model.expanded) } else { Queue.rows(model.items) },
				selected: if model.group.is_empty() { selected } else { model.group },
				grouped: model.grouped,
				group_title: if model.group.is_empty() { "" } else { Queue.group_title(model.items, model.group) },
				count: Queue.count(model.items),
				queue_size: if model.items.is_empty() { "" } else { "Queue size: ${Queue.total_size(model.items)}" },
				reading_folder: model.reading_folder,
				notice: model.notice,
				warning: model.warning,
				status: if model.items.is_empty() { "Ready — drop files or choose from disk" } else { "${Queue.count(model.items)} in queue (${Queue.total_size(model.items)})" },
				idle: if model.refused { "Could not open the selected file." } else { "Choose a file to preview its contents." },
				refused: model.refused,
				name: view.name,
				size: view.size,
				kind: view.kind,
				picture: view.picture,
				text: view.text,
				hex: view.hex,
				more: view.more,
				digest: view.digest,
				can_copy: !checksum(model).is_empty(),
				copy_status: model.copy_status,
				comparing,
				other_name: other.name,
				other_size: other.size,
				other_picture: other.picture,
				other_text: other.text,
				other_digest: other.digest,
			}
		},
	)
	.with_slots(
		|{ state, .. }, slot|
			match slot {
				# Paths or URLs, from the dialog or a drop.
				Open([]) => Ok((state, []))
				Open(paths) => {
					Files.stop!(folder)
					Files.describe!(inspector, picked, paths)
					Ok(({ ..state, reading_folder: Bool.False }, []))
				}
				FilesFound({ id, answer }) =>
					if id == changed {
						next = with_changed(state, answer)
						if answer.files.is_empty() {
							Ok((next, []))
						} else {
							Ok((read!(next), []))
						}
					} else {
						Ok((inspect!(with_found(state, answer)), []))
					}

				OpenFolder(path) => {
					Files.stop!(picked)
					Files.list!(inspector, folder, { folder: path, limit: folder_limit })
					Ok(({ ..state, reading_folder: Bool.True, notice: "Reading the folder…", warning: Bool.False }, []))
				}
				FolderListed({ id: _, answer }) =>
					match answer {
						Listing(listing) => Ok((inspect!(with_listing(state, listing)), []))
						Failed(_) => Ok(({ ..state, reading_folder: Bool.False, notice: "Could not open the selected folder.", warning: Bool.True }, []))
					}

				TextRead({ id, answer }) =>
					if id == other_text {
						Ok((update_other(state, |view| with_text(view, answer)), []))
					} else {
						Ok((update_view(state, |view| with_text(view, answer)), []))
					}
				BytesRead({ id: _, answer }) =>
					match answer {
						Bytes(raw) => Ok((update_view(state, |view| { ..view, hex: Queue.hex(raw) }), []))
						Failed(why) => Ok((update_view(state, |view| { ..view, hex: "Read failed: ${why}" }), []))
					}
				Hashed({ id, answer }) =>
					if id == other_digest {
						Ok((update_other(state, |view| with_digest(view, answer)), []))
					} else {
						Ok((update_view(state, |view| with_digest(view, answer)), []))
					}
				FileChanged({ id: _, answer: path }) => {
					Files.describe!(inspector, changed, [path])
					Ok((state, []))
				}

				# A row: a file or a group.
				Select(key) =>
					match state.items.find_first(|item| item.key.to_str() == key) {
						Ok(item) => Ok((inspect!({ ..state, selected: Showing({ key: item.key, view: new_view(item.file) }), group: "", notice: "", copy_status: "" }), []))
						Err(_) => Ok(({ ..state, group: key }, []))
					}
				ToggleGroup(key) => Ok(({ ..state, expanded: toggle(state.expanded, key) }, []))
				ToggleGrouped => {
					expanded =
						match state.selected {
							Showing({ view, .. }) if !List.contains(state.expanded, group_of(view.file)) => state.expanded.append(group_of(view.file))
							_ => state.expanded
						}
					Ok(({ ..state, grouped: !state.grouped, group: "", expanded }, []))
				}
				Clear => Ok((inspect!(with_files(state, [])), []))
				CloseNotice => Ok(({ ..state, notice: "" }, []))
				CopyDigest => {
					Clipboard.write!(checksum(state))
					Ok(({ ..state, copy_status: "SHA-256 copied." }, []))
				}

				# The second window keeps its file when another one is selected.
				Compare =>
					match state.selected {
						Showing({ view: { file, .. }, .. }) => {
							if !Queue.is_photo(file.name) {
								Files.read_text!(inspector, other_text, { path: file.path, limit: text_limit })
							}
							Files.sha256!(inspector, other_digest, file.path)
							Ok(({ ..state, other: Open(new_view(file)) }, []))
						}
						NoFile => Ok((state, []))
					}
				CloseOther => {
					Files.stop!(other_text)
					Files.stop!(other_digest)
					Ok(({ ..state, other: Closed }, []))
				}
			},
	)

main = |{}|
	QApp.new({})
		.register(qt_inspector.init(QtSingleton(initial)))
		.load_qml("qml/Main.qml")
		.handle_errors(
			|{ logger, .. }, err|
				match err {
					BadMessage(message) => logger.log_error!("bad message ${message}")
				},
		)
		.run()

file_named = |name| { name, path: name, size: 1.U64, url: "file:///${name}" }

two = with_found(initial, { files: [file_named("a.txt"), file_named("b.png")], refused: ["gone.txt"] })

expect two.items.map(|item| item.key) == [1, 2] and two.next_key == 3 and two.expanded == ["type:txt"]
expect two.notice == "1 selected files could not be opened."
# Nothing could be opened: the queue is empty, and says so.
expect {
	model = with_found(two, { files: [], refused: ["gone.txt"] })
	model.items.is_empty() and model.refused and model.next_key == 3
}
# A change on disk makes a new URL; a file that is gone stays in the queue.
expect {
	model = with_files(initial, [file_named("b.png")])
	after = with_changed(model, { files: [{ ..file_named("b.png"), size: 5 }], refused: [] })
	gone = with_changed(model, { files: [], refused: ["b.png"] })
	picture = match after.selected {
		Showing({ view, .. }) => shown(view).picture
		NoFile => ""
	}
	picture == "file:///b.png#1" and Queue.total_size(after.items) == "5 B" and gone.items.len() == 1 and gone.warning
}
