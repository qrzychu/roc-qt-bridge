import QtValue
import Service
import Slots

## Files on disk. A path is relative to the app's folder or absolute, or a
## `file:` URL as QML's dialogs and drops give it.
##
## Everything but `write!` works in the background, and answers with a message
## to the object at `address`, so that object needs the slot. The `id` is yours,
## to tell answers apart. One for all of these: using an `id` again stops what it
## was used for before.
Files := [].{
	write! : Str, Str => Try({}, [WriteFailed(Str), ..others])
	write! = |path, text| {
		problem = Files.write_host!(path, text)
		if problem.is_empty() Ok({}) else Err(WriteFailed(problem))
	}

	## `""` if it worked, else what went wrong.
	write_host! : Str, Str => Str

	## `size` is in bytes. `url` is for QML, as in `Image { source: file.url }`.
	File : { name : Str, path : Str, size : U64, url : Str }

	## Look files up. `refused` are the paths that aren't a file, or can't be read.
	Found : { files : List(Files.File), refused : List(Str) }

	describe! : Slots.Address([FilesFound({ id : U64, answer : Files.Found }), ..others], _), U64, List(Str) => {}
	describe! = |address, id, paths|
		Files.start!(address.object, address.path, "FilesFound", id, [QtValue.tag("describe", 1)].concat(QtValue.encode(paths)))

	## What is directly in a folder, by name, without hidden files. `limit` is
	## for the files and for the folders; `more` says that some were left out.
	## 0 is no limit.
	Listing : { files : List(Files.File), folders : List(Files.File), more : Bool, name : Str }

	list! : Slots.Address([FolderListed({ id : U64, answer : [Listing(Files.Listing), Failed(Str)] }), ..others], _), U64, { folder : Str, limit : U64 } => {}
	list! = |address, id, { folder, limit }|
		Files.start!(address.object, address.path, "FolderListed", id, Files.limited("list", folder, limit))

	## The first `limit` bytes of a text file, in UTF-8, or in UTF-16 or UTF-32 if
	## it says so. `more`: the file is longer.
	read_text! : Slots.Address([TextRead({ id : U64, answer : [Text({ more : Bool, text : Str }), Failed(Str)] }), ..others], _), U64, { path : Str, limit : U64 } => {}
	read_text! = |address, id, { path, limit }|
		Files.start!(address.object, address.path, "TextRead", id, Files.limited("text", path, limit))

	## The first `limit` bytes of any file. For small pieces: every byte is a
	## value of its own on the way to Roc.
	read_bytes! : Slots.Address([BytesRead({ id : U64, answer : [Bytes(List(U8)), Failed(Str)] }), ..others], _), U64, { path : Str, limit : U64 } => {}
	read_bytes! = |address, id, { path, limit }|
		Files.start!(address.object, address.path, "BytesRead", id, Files.limited("bytes", path, limit))

	## The SHA-256 of a file's content, in hexadecimal.
	sha256! : Slots.Address([Hashed({ id : U64, answer : [Sha256(Str), Failed(Str)] }), ..others], _), U64, Str => {}
	sha256! = |address, id, path|
		Files.start!(address.object, address.path, "Hashed", id, [QtValue.tag("sha256", 1), QtValue.str(path)])

	## From now on, send `FileChanged({ id, answer })`, with the path, whenever the
	## file changes, goes or comes back, or something directly in the folder does.
	watch! : Slots.Address([FileChanged({ id : U64, answer : Str }), ..others], _), U64, Str => {}
	watch! = |address, id, path|
		Files.start!(address.object, address.path, "FileChanged", id, [QtValue.tag("watch", 1), QtValue.str(path)])

	## Stop any of these; no answer comes after this.
	stop! : U64 => {}
	stop! = |id| Service.stop!("files", id)

	start! : Str, List(QtValue.Node), Str, U64, List(QtValue.Node) => {}
	start! = |object, path, tag, id, request| Service.start!({ service: "files", object, path, tag, id, request })

	limited : Str, Str, U64 -> List(QtValue.Node)
	limited = |what, path, limit| [QtValue.tag(what, 2), QtValue.str(path), QtValue.int(limit.to_i64_wrap())]
}
