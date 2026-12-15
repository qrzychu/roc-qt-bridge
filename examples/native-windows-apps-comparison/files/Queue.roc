import pf.Files

## The files that were picked, and the rows that show them: a list, or a tree
## with a group for every kind of file. And how a file is shown as text.
Queue := [].{
	Item : { key : U64, file : Files.File }

	## `key` is the item's, or `type:txt` for a group. `depth` is 1 in a group.
	Row : { key : Str, title : Str, size : Str, depth : U64, group : Bool, expanded : Bool }

	rows : List(Queue.Item) -> List(Queue.Row)
	rows = |items| items.map(|item| file_row(item, 0))

	## `expanded` are the keys of the open groups.
	tree : List(Queue.Item), List(Str) -> List(Queue.Row)
	tree = |items, expanded|
		kinds(items).fold(
			[],
			|found, kind| {
				key = Queue.group_key(kind)
				members = items.keep_if(|item| Queue.extension(item.file.name) == kind)
				open = expanded.contains(key)
				group = { key, title: title_of(kind, members.len()), size: Queue.bytes(total(members)), depth: 0, group: Bool.True, expanded: open }
				found.append(group).concat(if open { members.map(|item| file_row(item, 1)) } else { [] })
			},
		)

	group_key : Str -> Str
	group_key = |kind| "type:${kind}"

	## `.txt (2)`
	group_title : List(Queue.Item), Str -> Str
	group_title = |items, key| {
		kind = key.drop_prefix("type:")
		title_of(kind, items.count_if(|item| Queue.extension(item.file.name) == kind))
	}

	count : List(Queue.Item) -> Str
	count = |items| if items.len() == 1 { "1 file" } else { "${items.len().to_str()} files" }

	total_size : List(Queue.Item) -> Str
	total_size = |items| Queue.bytes(total(items))

	## In lower case, without the dot; `""` for `.profile` and `LICENSE`.
	extension : Str -> Str
	extension = |name|
		match name.drop_prefix(".").split_last(".") {
			Ok({ after, .. }) => after.with_ascii_lowercased()
			Err(_) => ""
		}

	is_photo : Str -> Bool
	is_photo = |name| ["png", "jpg", "jpeg", "bmp"].contains(Queue.extension(name))

	## `72 B`, `1.5 KB`
	bytes : U64 -> Str
	bytes = |size|
		if size < 1024 {
			"${size.to_str()} B"
		} else if size < 1024 * 1024 {
			scaled(size, 1024, "KB")
		} else if size < 1024 * 1024 * 1024 {
			scaled(size, 1024 * 1024, "MB")
		} else {
			scaled(size, 1024 * 1024 * 1024, "GB")
		}

	## What the text area shows for the text of a file.
	display : Str -> Str
	display = |text|
		if text.is_empty() {
			"The file is empty."
		} else {
			text.replace_each("\r\n", "\n").replace_each("\r", "\n").replace_each("\u(0000)", "␀")
		}

	hex : List(U8) -> Str
	hex = |raw| {
		digits = "0123456789abcdef".to_utf8()
		digit = |value| digits.get(value.to_u64()) ?? '0'
		Str.from_utf8_lossy(raw.fold([], |out, byte| out.append(digit(byte // 16)).append(digit(byte % 16))))
	}
}

file_row = |{ key, file }, depth| { key: key.to_str(), title: file.name, size: Queue.bytes(file.size), depth, group: Bool.False, expanded: Bool.False }

title_of = |kind, members| "${if kind.is_empty() { "No extension" } else { ".${kind}" }} (${members.to_str()})"

total = |items| items.fold(0.U64, |sum, item| sum + item.file.size)

## Every kind of file once, in the order they come.
kinds = |items|
	items.fold(
		[],
		|found, item| {
			kind = Queue.extension(item.file.name)
			if List.contains(found, kind) { found } else { found.append(kind) }
		},
	)

## One decimal, rounded down.
scaled = |size, unit, name| {
	tenths = size * 10 // unit
	"${(tenths // 10).to_str()}.${(tenths % 10).to_str()} ${name}"
}

file = |name, size| { name, path: name, size, url: "" }

items = [{ key: 1.U64, file: file("a.txt", 23) }, { key: 2, file: file("b.md", 43) }, { key: 3, file: file("C.TXT", 6) }]

expect Queue.extension("User.Guide.TxT") == "txt"
expect Queue.extension(".profile") == ""
expect Queue.extension("LICENSE") == ""
expect Queue.bytes(72) == "72 B"
expect Queue.bytes(1536) == "1.5 KB"
expect Queue.bytes(3 * 1024 * 1024 * 1024) == "3.0 GB"
expect Queue.hex([0, 15, 255]) == "000fff"
expect Queue.display("a\r\nb\rc\u(0000)") == "a\nb\nc␀"
expect Queue.tree(items, ["type:txt"]).map(|row| (row.key, row.title, row.depth)) == [("type:txt", ".txt (2)", 0), ("1", "a.txt", 1), ("3", "C.TXT", 1), ("type:md", ".md (1)", 0)]
