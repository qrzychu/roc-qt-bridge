## Values crossing the Roc <-> Qt boundary: a flat, pre-order list of nodes
## the host reads straight into Qt types (and builds straight from QML values).
## Props, signals and slot messages all travel this way; no JSON text.
##
## It plugs into the compiler's derived codecs as a custom format (like
## `Json`), so any value whose type derives `encoder_for` / `parser_for` can
## cross, without hand-written conversions on either side.
##
## | node              | value                                                         |
## |-------------------|---------------------------------------------------------------|
## | `Null`            | nothing (unused by Roc; from QML)                             |
## | `Bool(b)`         | `Bool`                                                        |
## | `Int(i)`          | integers                                                      |
## | `Float(bits)`     | `F32`, `F64`: the F64 bit pattern                             |
## | `Dec(bits, text)` | `Dec`: the F64 for QML, the exact text for Roc                |
## | `Str(s)`          | `Str`                                                         |
## | `Bytes(bytes)`    | raw bytes; QML gets an `ArrayBuffer`                          |
## | `Words(words)`    | raw 32-bit words; QML gets their bytes (little-endian) as an `ArrayBuffer` |
## | `DateTime(ms)`    | a point in time, ms since 1970-01-01 UTC (`QtDateTime`); QML gets a `Date` |
## | `ListStart`       | lists and tuples: the items follow, then `End`                |
## | `WholeListStart`  | all rows of a `QtList` that is not a prop: as `ListStart`     |
## | `RecordStart`     | records: `Field`+value pairs follow, then `End`               |
## | `Field(name)`     | a record field                                                |
## | `Prop(name)`      | a field of the outer record: a prop (a `QtList` reads this)   |
## | `PropAt(index)`   | in prop changes: the prop that changed; its value follows     |
## | `Tag(name, n)`    | a tag with `n` payloads; they follow                          |
## | `End`             | closes a list or a record                                     |
## | `Splice(row)`     | rows of a list prop change: the first row; see `splices`      |
## | `Move(row)`       | a row of a list prop moves; an `Int` follows, the row it becomes |
## | `Log(version)`    | a `QtList` in short, never leaves Roc; an `Int` follows, its stamp; see `Format` |
## | `Object(name, id)`| an address (`Slots.Address`): the object's name or its kind's, and its id, -1 for an object of its own. QML gets the QObject |
## | `Token(id, block)`| a `Token`: QML gets the id; the block is a `List(U8)` the host made, `[]` for none |
## | `Member(id, by)`  | one object of a kind in `Create` and in a snapshot: its id, and the address of the object that made it |
##
## In C a node is 40 bytes: a 32-byte payload (the largest is a `Str` and a
## number) and the tag. Floats travel as bits so that encoded values compare
## with `==`, which is how the platform diffs props before anything reaches
## the host: see `changed_fields`. `Bytes` and `Words` compare element by
## element, at every call: a large value that changes often wants a version
## node beside it that the diff compares instead, as a `QtList` has (`Log`).
##
## `Counter(Save)` is `[Tag("Counter", 1), Tag("Save", 0)]`;
## `{ count: 1, dirty: true }` is `[RecordStart, Prop("count"), Int(1), Prop("dirty"), Bool(Bool.True), End]`.
##
## QML has no tags, so the parser also accepts Roc's JSON conventions as tags:
## a string is a tag without payload (`"Save"`), a single-field object a tag
## with one (`{ Update: "Inc" }`).
QtValue := [].{
	Node : [
		Null,
		Bool(Bool),
		Int(I64),
		Float(U64),
		Dec(U64, Str),
		Str(Str),
		Bytes(List(U8)),
		Words(List(U32)),
		DateTime(I64),
		ListStart,
		WholeListStart,
		RecordStart,
		Field(Str),
		Prop(Str),
		PropAt(U64),
		Tag(Str, U64),
		End,
		Splice(U64),
		Move(U64),
		Log(U64),
		Object(Str, I64),
		Token(U64, List(U8)),
		Member(U64, Str),
	]

	float : F64 -> Node
	float = |value| Float(F64.to_bits(value))

	## The name of a `Field` or a `Prop`.
	field_name : Node -> Try(Str, [NotAField])
	field_name = |n|
		match n {
			Field(name) => Ok(name)
			Prop(name) => Ok(name)
			_ => Err(NotAField)
		}

	is_field : Node -> Bool
	is_field = |n| QtValue.field_name(n).is_ok()

	## The node at `pos`; `Null` past the end.
	node_at : List(Node), U64 -> Node
	node_at = |nodes, pos| nodes.get(pos) ?? Null

	## The name of a `Tag` node, "" for any other.
	tag_name_of : Node -> Str
	tag_name_of = |n|
		match n {
			Tag(name, _) => name
			_ => ""
		}

	## The number of an `Int` node, 0 for any other.
	int_of : Node -> I64
	int_of = |n|
		match n {
			Int(value) => value
			_ => 0
		}

	## A value whose type derives an encoder for this format.
	a.Encodable(err) :
		where [
			a.encoder_for : QtValue.Format -> (a, List(QtValue.Node) -> Try(List(QtValue.Node), err)),
		]

	## A value whose type derives a parser for this format.
	a.Parseable :
		where [
			a.parser_for : QtValue.Format -> (QtValue.Cursor -> Try({ value : a, rest : QtValue.Cursor }, [InvalidQtValue])),
		]

	encode : a -> List(Node) where [a.QtValue.Encodable([])]
	encode = |value| QtValue.encode_into([], value)

	## The same in another format: what a `QtList` in the props becomes depends on
	## it, see `Format`.
	encode_with : Format, a -> List(Node) where [a.QtValue.Encodable([])]
	encode_with = |format, value| {
		Shape : a
		encode_shape = Shape.encoder_for(format)
		Ok(encoded) = encode_shape(value, [])
		encoded
	}

	## A state for a snapshot (hot reload) or for `objects.create!`: the only
	## places a strong handle (`Slots.Owned`) may go. Its encoder says it may
	## fail with `StrongHandle`, so a message, a signal or a prop that holds one
	## (they need `Encodable([])`) does not compile. It never fails.
	encode_state : Format, a -> List(Node) where [a.QtValue.Encodable([StrongHandle])]
	encode_state = |format, value| {
		Shape : a
		encode_shape = Shape.encoder_for(format)
		match encode_shape(value, []) {
			Ok(encoded) => encoded
			Err(StrongHandle) => []
		}
	}

	## Append the nodes of `value` to `nodes`; signals are encoded one after
	## another into a single list this way.
	encode_into : List(Node), a -> List(Node) where [a.QtValue.Encodable([])]
	encode_into = |nodes, value| {
		Shape : a
		encode_shape = Shape.encoder_for(QtValue.Format.Default)
		Ok(encoded) = encode_shape(value, nodes)
		encoded
	}

	## Read one value; the nodes must hold exactly one.
	parse : List(Node) -> Try(a, [InvalidQtValue]) where [a.QtValue.Parseable]
	parse = |nodes| {
		Shape : a
		parse_shape = Shape.parser_for(QtValue.Format.Default)
		parsed = parse_shape({ nodes, pos: 0 })?
		if parsed.rest.pos == nodes.len() Ok(parsed.value) else Err(InvalidQtValue)
	}

	## Where the value of each top-level field of an encoded record sits. For a
	## list, `rows` says where each row starts, and last where the list's `End` is;
	## it is empty for any other value.
	Layout : List({ start : U64, len : U64, rows : List(U64) })

	layout : List(Node) -> Layout
	layout = |nodes| {
		var $pos = 1
		var $fields = []
		while QtValue.is_field(QtValue.node_at(nodes, $pos)) {
			start = $pos + 1
			if QtValue.is_list_start(QtValue.node_at(nodes, start)) {
				var $rows = []
				var $row = start + 1
				while $row < nodes.len() and QtValue.node_at(nodes, $row) != End {
					$rows = $rows.append($row)
					$row = QtValue.skip_value(nodes, $row)
				}
				$fields = $fields.append({ start, len: $row + 1 - start, rows: $rows.append($row) })
				$pos = $row + 1
			} else {
				after = QtValue.skip_value(nodes, start)
				$fields = $fields.append({ start, len: after - start, rows: [] })
				$pos = after
			}
		}
		$fields
	}

	## `ListStart` or `WholeListStart`.
	is_list_start : Node -> Bool
	is_list_start = |n|
		match n {
			ListStart => Bool.True
			WholeListStart => Bool.True
			_ => Bool.False
		}

	## Whether the node at `pos` is a `Log`: a `QtList` in short.
	is_log_at : List(Node), U64 -> Bool
	is_log_at = |nodes, pos|
		match nodes.get(pos) {
			Ok(Log(_)) => Bool.True
			_ => Bool.False
		}

	## One change to the rows of a list: `remove` rows from row `at` on go, and the
	## `count` new rows from row `from` of the new list on take their place.
	Splice : { at : U64, remove : U64, from : U64, count : U64 }

	## How a list of `old` rows becomes one of `new` rows: splices to make in this
	## order. `same(i, j, count)` says whether `count` old rows from row `i` on equal
	## the new rows from row `j` on.
	##
	## Rows that stay in front and at the end are left alone. Between them it finds
	## rows that changed where they are, and one row that went from one end of the
	## others to the other end (a row that was sorted in again). Anything else
	## replaces all rows in between.
	splices : U64, U64, (U64, U64, U64 -> Bool) -> List(Splice)
	splices = |old, new, same| {
		shorter = if old < new { old } else { new }
		prefix = QtValue.run_length(shorter, |at, count| same(at, at, count))
		suffix = QtValue.run_length(shorter - prefix, |at, count| same(old - at - count, new - at - count, count))
		old_mid = old - prefix - suffix
		new_mid = new - prefix - suffix
		if old_mid == 0 and new_mid == 0 {
			[]
		} else if old_mid == new_mid and old_mid > 1 {
			last = prefix + old_mid - 1
			if same(prefix + 1, prefix, old_mid - 1) {
				# The first of them left, and a row came after the others.
				[{ at: prefix, remove: 1, from: prefix, count: 0 }, { at: last, remove: 0, from: last, count: 1 }]
			} else if same(prefix, prefix + 1, old_mid - 1) {
				# The last of them left, and a row came before the others.
				[{ at: last, remove: 1, from: last, count: 0 }, { at: prefix, remove: 0, from: prefix, count: 1 }]
			} else {
				QtValue.changed_runs(prefix, last + 1, |at, count| same(at, at, count))
			}
		} else {
			[{ at: prefix, remove: old_mid, from: prefix, count: new_mid }]
		}
	}

	## How many rows at a time are compared where most are the same: one call for
	## them all takes far less than one for each.
	stride : U64
	stride = 32

	## How many rows from the first on are the same, of `limit` rows.
	## `same_from(at, count)` says it for `count` rows from row `at` on.
	run_length : U64, (U64, U64 -> Bool) -> U64
	run_length = |limit, same_from| {
		var $rows = 0
		while $rows + QtValue.stride <= limit and same_from($rows, QtValue.stride) {
			$rows = $rows + QtValue.stride
		}
		while $rows < limit and same_from($rows, 1) {
			$rows = $rows + 1
		}
		$rows
	}

	## A splice for each run of rows from `start` up to `stop` that differ from the
	## rows at the same place.
	changed_runs : U64, U64, (U64, U64 -> Bool) -> List(Splice)
	changed_runs = |start, stop, same_from| {
		var $runs = []
		var $i = start
		while $i < stop {
			if $i + QtValue.stride <= stop and same_from($i, QtValue.stride) {
				$i = $i + QtValue.stride
			} else if same_from($i, 1) {
				$i = $i + 1
			} else {
				first = $i
				$i = $i + 1
				while $i < stop and !same_from($i, 1) {
					$i = $i + 1
				}
				$runs = $runs.append({ at: first, remove: $i - first, from: first, count: $i - first })
			}
		}
		$runs
	}

	## What comes before the new rows of a splice of prop `index`: the rows follow
	## as a list.
	splice_start : U64, Splice -> List(Node)
	splice_start = |index, splice| [
		PropAt(index),
		Splice(splice.at),
		Int(splice.remove.to_i64_wrap()),
	]

	## The fields of `after` whose values differ from `before` (two encodings
	## of the same record type), as `PropAt` nodes with the field's
	## index, each followed by its new value. Unchanged fields don't cross the
	## boundary at all; the host never compares or converts them.
	##
	## Of a list only the rows that changed cross: a `PropAt`, a `Splice` with
	## the first row, an `Int` with the number of rows that go, and the
	## new rows as a list. A list can have several, in the order to make them.
	changed_fields : List(Node), List(Node) -> List(Node)
	changed_fields = |before, after| QtValue.changes_between(0, before, QtValue.layout(before), after, QtValue.layout(after))

	## The same with the layouts at hand, for a record whose first field has the
	## index `first`.
	changes_between : U64, List(Node), Layout, List(Node), Layout -> List(Node)
	changes_between = |first, before, old_layout, after, new_layout| {
		if old_layout.len() != new_layout.len() {
			# Not two encodings of one record type: send every field.
			return QtValue.all_fields(first, after, new_layout)
		}
		new_layout.fold_with_index(
			[],
			|changes, new, index|
				match old_layout.get(index) {
					Err(OutOfBounds) => changes
					Ok(old) =>
						if QtValue.is_log_at(after, new.start) {
							# A `QtList`: its changes come from the list itself, see `asked`.
							changes
						} else if !old.rows.is_empty() and !new.rows.is_empty() {
							QtValue.splices(old.rows.len() - 1, new.rows.len() - 1, |i, j, count| QtValue.same_rows(before, old.rows, i, after, new.rows, j, count)).fold(
								changes,
								|so_far, splice| {
									start = new.rows.get(splice.from) ?? 0
									stop = new.rows.get(splice.from + splice.count) ?? start
									so_far
										.concat(QtValue.splice_start(first + index, splice))
										.append(ListStart)
										.append_sublist(after, { start, len: stop - start })
										.append(End)
								},
							)
						} else if before.sublist({ start: old.start, len: old.len }) == after.sublist({ start: new.start, len: new.len }) {
							changes
						} else {
							changes.append(PropAt(first + index)).append_sublist(after, { start: new.start, len: new.len })
						}
				},
		)
	}

	## Whether `count` rows from row `i` of one list on equal those from row `j` of
	## another on; see `Layout`.
	same_rows : List(Node), List(U64), U64, List(Node), List(U64), U64, U64 -> Bool
	same_rows = |before, old_rows, i, after, new_rows, j, count|
		match (old_rows.get(i), old_rows.get(i + count), new_rows.get(j), new_rows.get(j + count)) {
			(Ok(old), Ok(old_end), Ok(new), Ok(new_end)) =>
				old_end - old == new_end - new and before.sublist({ start: old, len: old_end - old }) == after.sublist({ start: new, len: new_end - new })
			_ => Bool.False
		}

	all_fields : U64, List(Node), Layout -> List(Node)
	all_fields = |first, nodes, fields|
		fields.fold_with_index(
			[],
			|changes, value, index|
				if QtValue.is_log_at(nodes, value.start) {
					changes
				} else {
					changes.append(PropAt(first + index)).append_sublist(nodes, { start: value.start, len: value.len })
				},
		)

	## An encoded record with the value of field `name` replaced by `value`
	## (the nodes of one value).
	with_field : List(Node), Str, List(Node) -> Try(List(Node), [NoSuchField])
	with_field = |record, name, value| {
		found = QtValue.layout(record).find_first(|value_at| QtValue.field_name(QtValue.node_at(record, value_at.start - 1)) == Ok(name)) ?? return Err(NoSuchField)
		Ok(record.take_first(found.start).concat(value).concat(record.drop_first(found.start + found.len)))
	}

	## A `QtList` prop whose changes are wanted: its name, its index among all
	## props, and the version and stamp of the list the host has. A version no
	## list has asks for all rows.
	Asked : { name : Str, index : U64, version : U64, stamp : U64 }

	## The `QtList` props of `after` (encoded in short, see `Format`) that are not
	## the list they were in `before`. `first` is the index of the first field.
	asked : U64, List(Node), Layout, List(Node), Layout -> List(Asked)
	asked = |first, before, old_layout, after, new_layout|
		new_layout.fold_with_index(
			[],
			|wanted, new, index|
				match (after.get(new.start), after.get(new.start + 1)) {
					(Ok(Log(version)), Ok(Int(stamp))) => {
						name = QtValue.field_name(QtValue.node_at(after, new.start - 1)) ?? ""
						old = old_layout.get(index) ?? { start: 0, len: 0, rows: [] }
						match (before.get(old.start), before.get(old.start + 1)) {
							(Ok(Log(old_version)), Ok(Int(old_stamp))) if old_layout.len() == new_layout.len() =>
								if old_version == version and old_stamp == stamp {
									wanted
								} else {
									wanted.append({ name, index: first + index, version: old_version, stamp: old_stamp.to_u64_wrap() })
								}
							_ => wanted.append({ name, index: first + index, version: U64.highest, stamp: 0 })
						}
					}
					_ => wanted
				},
		)

	## Whether any prop is a `QtList` in short.
	has_logs : List(Node), Layout -> Bool
	has_logs = |nodes, fields| fields.any(|value| QtValue.is_log_at(nodes, value.start))

	## `changes` and then what the asked lists wrote into `more`: the props encoded
	## with `Format.Since(wanted)`, where each of those lists is a list of its
	## changes, ready for the host.
	with_asked : List(Node), U64, List(Asked), List(Node) -> List(Node)
	with_asked = |changes, first, wanted, more| {
		fields = QtValue.layout(more)
		wanted.fold(
			changes,
			|so_far, ask|
				match fields.get(ask.index - first) {
					Ok(value) if value.len >= 2 =>
						if so_far.is_empty() {
							# No copy: these nodes are a part of `more`, which goes to
							# the host as it is. All rows of a long list can be here.
							more.sublist({ start: value.start + 1, len: value.len - 2 })
						} else {
							so_far.append_sublist(more, { start: value.start + 1, len: value.len - 2 })
						}
					_ => so_far
				},
		)
	}

	## JSON-like text for one value, for logs, error messages and tests only:
	## nothing on the normal path renders.
	render : List(Node) -> Str
	render = |nodes| QtValue.render_at(nodes, 0).text

	render_at : List(Node), U64 -> { text : Str, pos : U64 }
	render_at = |nodes, pos|
		match nodes.get(pos) {
			Err(OutOfBounds) => { text: "", pos }
			Ok(n) =>
				match n {
					Bool(value) => { text: if value "true" else "false", pos: pos + 1 }
					Int(value) => { text: value.to_str(), pos: pos + 1 }
					Float(bits) => { text: F64.from_bits(bits).to_str(), pos: pos + 1 }
					Dec(bits, _) => { text: F64.from_bits(bits).to_str(), pos: pos + 1 }
					Token(id, _) => { text: id.to_str(), pos: pos + 1 }
					Member(id, _) => { text: id.to_str(), pos: pos + 1 }
					DateTime(ms) => { text: ms.to_str(), pos: pos + 1 }
					Str(text) => { text: QtValue.quote(text), pos: pos + 1 }
					Bytes(bytes) => { text: "[${Str.join_with(bytes.map(|b| b.to_str()), ",")}]", pos: pos + 1 }
					Words(words) => { text: "[${Str.join_with(words.map(|w| w.to_str()), ",")}]", pos: pos + 1 }
					Object(name, id) => { text: QtValue.quote(if id < 0 { name } else { "${name}#${id.to_str()}" }), pos: pos + 1 }
					ListStart | WholeListStart => {
						items = QtValue.render_seq(nodes, pos + 1, [])
						{ text: "[${Str.join_with(items.parts, ",")}]", pos: items.pos }
					}
					RecordStart => {
						fields = QtValue.render_seq(nodes, pos + 1, [])
						{ text: "{${Str.join_with(fields.parts, ",")}}", pos: fields.pos }
					}
					Tag(name, count) =>
						if count == 0 {
							{ text: QtValue.quote(name), pos: pos + 1 }
						} else {
							payloads = QtValue.render_n(nodes, pos + 1, count, [])
							payload = if count == 1 Str.join_with(payloads.parts, "") else "[${Str.join_with(payloads.parts, ",")}]"
							{ text: "{${QtValue.quote(name)}:${payload}}", pos: payloads.pos }
						}
					_ => { text: "null", pos: pos + 1 }
				}
		}

	## List items or record fields up to and including `End`.
	render_seq : List(Node), U64, List(Str) -> { parts : List(Str), pos : U64 }
	render_seq = |nodes, pos, parts|
		match nodes.get(pos) {
			Err(OutOfBounds) => { parts, pos }
			Ok(End) => { parts, pos: pos + 1 }
			Ok(n) =>
				match QtValue.field_name(n) {
					Ok(name) => {
						value = QtValue.render_at(nodes, pos + 1)
						QtValue.render_seq(nodes, value.pos, parts.append("${QtValue.quote(name)}:${value.text}"))
					}
					Err(NotAField) => {
						value = QtValue.render_at(nodes, pos)
						QtValue.render_seq(nodes, value.pos, parts.append(value.text))
					}
				}
		}

	render_n : List(Node), U64, U64, List(Str) -> { parts : List(Str), pos : U64 }
	render_n = |nodes, pos, count, parts|
		if count == 0 {
			{ parts, pos }
		} else {
			value = QtValue.render_at(nodes, pos)
			QtValue.render_n(nodes, value.pos, count - 1, parts.append(value.text))
		}

	quote : Str -> Str
	quote = |text| "\"${text.replace_each("\\", "\\\\").replace_each("\"", "\\\"")}\""

	## Position after the value starting at `pos`.
	skip_value : List(Node), U64 -> U64
	skip_value = |nodes, pos| {
		var $pos = pos
		# Lists and records that are open, and the values still to pass outside them:
		# the payloads of a tag follow it.
		var $open = 0.U64
		var $left = 1.I64
		while $left > 0 {
			match nodes.get($pos) {
				Err(OutOfBounds) => {
					return $pos
				}
				Ok(n) => {
					$pos = $pos + 1
					match n {
						ListStart | WholeListStart | RecordStart => {
							$open = $open + 1
						}
						End if $open > 0 => {
							$open = $open - 1
							if $open == 0 {
								$left = $left - 1
							}
						}
						_ if $open > 0 => {}
						Tag(_, count) if count > 0 => {
							$left = $left + count.to_i64_wrap() - 1
						}
						# A log is two nodes: one more follows it.
						Log(_) => {}
						_ => {
							$left = $left - 1
						}
					}
				}
			}
		}
		$pos
	}

	## Parser position: an index into the nodes, so parsing never copies them.
	Cursor : { nodes : List(Node), pos : U64 }

	advance : Cursor -> Cursor
	advance = |cursor| { nodes: cursor.nodes, pos: cursor.pos + 1 }

	current : Cursor -> Try(Node, [InvalidQtValue])
	current = |cursor|
		match cursor.nodes.get(cursor.pos) {
			Ok(n) => Ok(n)
			Err(OutOfBounds) => Err(InvalidQtValue)
		}

	## Past a node without payload (`End`, `RecordStart`), or an error.
	expect_node : Cursor, Node -> Try(Cursor, [InvalidQtValue])
	expect_node = |cursor, wanted| {
		n = QtValue.current(cursor)?
		if n == wanted Ok(QtValue.advance(cursor)) else Err(InvalidQtValue)
	}

	## Past a `ListStart` or a `WholeListStart`, or an error.
	expect_list : Cursor -> Try(Cursor, [InvalidQtValue])
	expect_list = |cursor| {
		n = QtValue.current(cursor)?
		if QtValue.is_list_start(n) Ok(QtValue.advance(cursor)) else Err(InvalidQtValue)
	}

	## Integers come from Roc as Int, from QML as Int or (JS numbers) Float.
	take_int : Cursor -> Try({ value : I64, rest : Cursor }, [InvalidQtValue])
	take_int = |cursor|
		match QtValue.current(cursor)? {
			Int(value) => Ok({ value, rest: QtValue.advance(cursor) })
			Token(id, _) => Ok({ value: id.to_i64_wrap(), rest: QtValue.advance(cursor) })
			Float(bits) | Dec(bits, _) => {
				number = F64.from_bits(bits)
				match number.to_i64_try() {
					Ok(value) => {
						diff = number - value.to_f64()
						if diff > 0.0 or diff < 0.0 {
							Err(InvalidQtValue)
						} else {
							Ok({ value, rest: QtValue.advance(cursor) })
						}
					}
					Err(_) => Err(InvalidQtValue)
				}
			}
			_ => Err(InvalidQtValue)
		}

	take_float : Cursor -> Try({ value : F64, rest : Cursor }, [InvalidQtValue])
	take_float = |cursor|
		match QtValue.current(cursor)? {
			Float(bits) | Dec(bits, _) => Ok({ value: F64.from_bits(bits), rest: QtValue.advance(cursor) })
			Int(value) => Ok({ value: value.to_f64(), rest: QtValue.advance(cursor) })
			_ => Err(InvalidQtValue)
		}

	narrow : Cursor, (I64 -> Try(n, [OutOfRange])) -> Try({ value : n, rest : Cursor }, [InvalidQtValue])
	narrow = |cursor, convert| {
		taken = QtValue.take_int(cursor)?
		match convert(taken.value) {
			Ok(value) => Ok({ value, rest: taken.rest })
			Err(OutOfRange) => Err(InvalidQtValue)
		}
	}

	## `Default` is every value in full. The others differ from it only in what
	## a `QtList` becomes (`QtList.encoder_for`). `Snapshot` is for the state
	## that goes through a hot reload: the list's threshold comes with its rows.
	## The other two are for props:
	##
	## - `Brief`: a `Log` node with its version and an `Int` with its stamp, so
	##   that a list of any length is two nodes to make and to compare
	## - `Since(asked)`: for a list that was asked for, a list of its changes
	##   since the version asked for, ready for the host; `Brief` for the others
	Format := [Default, Brief, Since(List(QtValue.Asked)), Snapshot, Computed].{
		rename_field : Format, Str -> Str
		rename_field = |_, name| name

		## For modules that have a format and want to know which one it is.
		mode : Format -> [Default, Brief, Since(List(QtValue.Asked)), Snapshot, Computed]
		mode = |format|
			match format {
				Default => Default
				Brief => Brief
				Since(wanted) => Since(wanted)
				Snapshot => Snapshot
				Computed => Computed
			}


		encode_str : Str, List(QtValue.Node) -> Try(List(QtValue.Node), _never_fails)
		encode_str = |value, nodes| Ok(nodes.append(Str(value)))

		encode_bool : Bool, List(QtValue.Node) -> Try(List(QtValue.Node), _never_fails)
		encode_bool = |value, nodes| Ok(nodes.append(Bool(value)))

		encode_u8 : U8, List(QtValue.Node) -> Try(List(QtValue.Node), _never_fails)
		encode_u8 = |value, nodes| Ok(nodes.append(Int(value.to_i64())))

		encode_i8 : I8, List(QtValue.Node) -> Try(List(QtValue.Node), _never_fails)
		encode_i8 = |value, nodes| Ok(nodes.append(Int(value.to_i64())))

		encode_u16 : U16, List(QtValue.Node) -> Try(List(QtValue.Node), _never_fails)
		encode_u16 = |value, nodes| Ok(nodes.append(Int(value.to_i64())))

		encode_i16 : I16, List(QtValue.Node) -> Try(List(QtValue.Node), _never_fails)
		encode_i16 = |value, nodes| Ok(nodes.append(Int(value.to_i64())))

		encode_u32 : U32, List(QtValue.Node) -> Try(List(QtValue.Node), _never_fails)
		encode_u32 = |value, nodes| Ok(nodes.append(Int(value.to_i64())))

		encode_i32 : I32, List(QtValue.Node) -> Try(List(QtValue.Node), _never_fails)
		encode_i32 = |value, nodes| Ok(nodes.append(Int(value.to_i64())))

		encode_u64 : U64, List(QtValue.Node) -> Try(List(QtValue.Node), _never_fails)
		encode_u64 = |value, nodes| Ok(nodes.append(Int(value.to_i64_wrap())))

		encode_i64 : I64, List(QtValue.Node) -> Try(List(QtValue.Node), _never_fails)
		encode_i64 = |value, nodes| Ok(nodes.append(Int(value)))

		encode_f32 : F32, List(QtValue.Node) -> Try(List(QtValue.Node), _never_fails)
		encode_f32 = |value, nodes| Ok(nodes.append(QtValue.float(value.to_f64())))

		encode_f64 : F64, List(QtValue.Node) -> Try(List(QtValue.Node), _never_fails)
		encode_f64 = |value, nodes| Ok(nodes.append(QtValue.float(value)))

		## A Float for QML, which has no decimal type, with the exact value as text
		## for Roc: hot reload and messages between objects keep every digit.
		encode_dec : Dec, List(QtValue.Node) -> Try(List(QtValue.Node), _never_fails)
		encode_dec = |value, nodes| Ok(nodes.append(Dec(F64.to_bits(value.to_f64()), value.to_str())))

		encode_null : List(QtValue.Node) -> Try(List(QtValue.Node), _never_fails)
		encode_null = |nodes| Ok(nodes.append(Null))

		encode_list : List(QtValue.Node), U64, (List(QtValue.Node), (List(QtValue.Node), (List(QtValue.Node) -> Try(List(QtValue.Node), err)) -> Try(List(QtValue.Node), err)) -> Try(List(QtValue.Node), err)) -> Try(List(QtValue.Node), err)
		encode_list = |nodes, _, write_items| {
			written = write_items(nodes.append(ListStart), |items, write_value| write_value(items))?
			Ok(written.append(End))
		}

		encode_tuple : List(QtValue.Node), U64, (List(QtValue.Node), (List(QtValue.Node), (List(QtValue.Node) -> Try(List(QtValue.Node), err)) -> Try(List(QtValue.Node), err)) -> Try(List(QtValue.Node), err)) -> Try(List(QtValue.Node), err)
		encode_tuple = |nodes, count, write_items| Format.encode_list(nodes, count, write_items)

		encode_record : List(QtValue.Node), U64, (List(QtValue.Node), (List(QtValue.Node), Str, (List(QtValue.Node) -> Try(List(QtValue.Node), err)) -> Try(List(QtValue.Node), err)) -> Try(List(QtValue.Node), err)) -> Try(List(QtValue.Node), err)
		encode_record = |nodes, _, write_fields| {
			outer = nodes.is_empty()
			written = write_fields(
				nodes.append(RecordStart),
				|fields, name, write_value| write_value(fields.append(if outer { Prop(name) } else { Field(name) })),
			)?
			Ok(written.append(End))
		}

		encode_tag : List(QtValue.Node), Str, U64, (List(QtValue.Node), (List(QtValue.Node), (List(QtValue.Node) -> Try(List(QtValue.Node), err)) -> Try(List(QtValue.Node), err)) -> Try(List(QtValue.Node), err)) -> Try(List(QtValue.Node), err)
		encode_tag = |nodes, name, count, write_payloads|
			write_payloads(nodes.append(Tag(name, count)), |payloads, write_value| write_value(payloads))

		parse_str : Format, QtValue.Cursor -> Try({ value : Str, rest : QtValue.Cursor }, [InvalidQtValue])
		parse_str = |_, cursor| {
			n = QtValue.current(cursor)?
			match n {
				Str(value) => Ok({ value, rest: QtValue.advance(cursor) })
				_ => Err(InvalidQtValue)
			}
		}

		parse_bool : Format, QtValue.Cursor -> Try({ value : Bool, rest : QtValue.Cursor }, [InvalidQtValue])
		parse_bool = |_, cursor| {
			n = QtValue.current(cursor)?
			match n {
				Bool(value) => Ok({ value, rest: QtValue.advance(cursor) })
				_ => Err(InvalidQtValue)
			}
		}

		parse_u8 : Format, QtValue.Cursor -> Try({ value : U8, rest : QtValue.Cursor }, [InvalidQtValue])
		parse_u8 = |_, cursor| QtValue.narrow(cursor, I64.to_u8_try)

		parse_i8 : Format, QtValue.Cursor -> Try({ value : I8, rest : QtValue.Cursor }, [InvalidQtValue])
		parse_i8 = |_, cursor| QtValue.narrow(cursor, I64.to_i8_try)

		parse_u16 : Format, QtValue.Cursor -> Try({ value : U16, rest : QtValue.Cursor }, [InvalidQtValue])
		parse_u16 = |_, cursor| QtValue.narrow(cursor, I64.to_u16_try)

		parse_i16 : Format, QtValue.Cursor -> Try({ value : I16, rest : QtValue.Cursor }, [InvalidQtValue])
		parse_i16 = |_, cursor| QtValue.narrow(cursor, I64.to_i16_try)

		parse_u32 : Format, QtValue.Cursor -> Try({ value : U32, rest : QtValue.Cursor }, [InvalidQtValue])
		parse_u32 = |_, cursor| QtValue.narrow(cursor, I64.to_u32_try)

		parse_i32 : Format, QtValue.Cursor -> Try({ value : I32, rest : QtValue.Cursor }, [InvalidQtValue])
		parse_i32 = |_, cursor| QtValue.narrow(cursor, I64.to_i32_try)

		parse_u64 : Format, QtValue.Cursor -> Try({ value : U64, rest : QtValue.Cursor }, [InvalidQtValue])
		parse_u64 = |_, cursor| QtValue.narrow(cursor, I64.to_u64_try)

		parse_i64 : Format, QtValue.Cursor -> Try({ value : I64, rest : QtValue.Cursor }, [InvalidQtValue])
		parse_i64 = |_, cursor| QtValue.take_int(cursor)

		parse_f64 : Format, QtValue.Cursor -> Try({ value : F64, rest : QtValue.Cursor }, [InvalidQtValue])
		parse_f64 = |_, cursor| QtValue.take_float(cursor)

		parse_f32 : Format, QtValue.Cursor -> Try({ value : F32, rest : QtValue.Cursor }, [InvalidQtValue])
		parse_f32 = |_, cursor| {
			taken = QtValue.take_float(cursor)?
			Ok({ value: taken.value.to_f32_wrap(), rest: taken.rest })
		}

		## From `encode_dec` with its exact text. From QML as an F64, which Roc only
		## turns into a Dec through text: 0.1 becomes exactly 0.1.
		parse_dec : Format, QtValue.Cursor -> Try({ value : Dec, rest : QtValue.Cursor }, [InvalidQtValue])
		parse_dec = |_, cursor| {
			exact =
				match QtValue.current(cursor)? {
					Int(value) => return Ok({ value: value.to_dec(), rest: QtValue.advance(cursor) })
					Dec(_, text) => text
					Float(bits) => F64.from_bits(bits).to_str()
					_ => return Err(InvalidQtValue)
				}
			match Dec.from_str(exact) {
				Ok(value) => Ok({ value, rest: QtValue.advance(cursor) })
				Err(_) => Err(InvalidQtValue)
			}
		}

		parse_list_start : Format, QtValue.Cursor -> Try([Counted({ len : U64, rest : QtValue.Cursor }), Uncounted(QtValue.Cursor)], [InvalidQtValue])
		parse_list_start = |_, cursor| Ok(Uncounted(QtValue.expect_list(cursor)?))

		parse_list_next : Format, QtValue.Cursor -> Try([Item(QtValue.Cursor), Done(QtValue.Cursor)], [InvalidQtValue])
		parse_list_next = |_, cursor| {
			n = QtValue.current(cursor)?
			if n == End Ok(Done(QtValue.advance(cursor))) else Ok(Item(cursor))
		}

		parse_list_after_item : Format, QtValue.Cursor -> Try([Continue(QtValue.Cursor), Done(QtValue.Cursor)], [InvalidQtValue])
		parse_list_after_item = |_, cursor| {
			n = QtValue.current(cursor)?
			if n == End Ok(Done(QtValue.advance(cursor))) else Ok(Continue(cursor))
		}

		parse_tuple_start : Format, QtValue.Cursor, U64 -> Try(QtValue.Cursor, [InvalidQtValue])
		parse_tuple_start = |_, cursor, _| QtValue.expect_list(cursor)

		parse_tuple_next : Format, QtValue.Cursor, U64, U64 -> Try(QtValue.Cursor, [InvalidQtValue])
		parse_tuple_next = |_, cursor, _, _| Ok(cursor)

		parse_tuple_end : Format, QtValue.Cursor, U64 -> Try(QtValue.Cursor, [InvalidQtValue])
		parse_tuple_end = |_, cursor, _| QtValue.expect_node(cursor, End)

		parse_record_start : Format, QtValue.Cursor -> Try([Counted({ len : U64, rest : QtValue.Cursor }), Uncounted(QtValue.Cursor)], [InvalidQtValue])
		parse_record_start = |_, cursor| Ok(Uncounted(QtValue.expect_node(cursor, RecordStart)?))

		parse_record_field : Format,
		Encoding.FieldName.FieldNames(_shape),
		QtValue.Cursor -> Try(
			[
				Field({ field : Encoding.FieldName(_shape), rest : QtValue.Cursor }),
				TryField({ name : Str, rest : QtValue.Cursor }),
				TryFieldCaseless({ name : Str, rest : QtValue.Cursor }),
				Continue(QtValue.Cursor),
				Done(QtValue.Cursor),
			],
			[InvalidQtValue],
		)
		parse_record_field = |_, _, cursor| {
			n = QtValue.current(cursor)?
			if n == End {
				Ok(Done(QtValue.advance(cursor)))
			} else {
				match QtValue.field_name(n) {
					Ok(name) => Ok(TryField({ name, rest: QtValue.advance(cursor) }))
					Err(NotAField) => Err(InvalidQtValue)
				}
			}
		}

		parse_record_after_field : Format, QtValue.Cursor -> Try([Continue(QtValue.Cursor), Done(QtValue.Cursor)], [InvalidQtValue])
		parse_record_after_field = |_, cursor| {
			n = QtValue.current(cursor)?
			if n == End Ok(Done(QtValue.advance(cursor))) else Ok(Continue(cursor))
		}

		skip_record_field : Format, QtValue.Cursor -> Try(QtValue.Cursor, [InvalidQtValue])
		skip_record_field = |_, cursor| Ok({ nodes: cursor.nodes, pos: QtValue.skip_value(cursor.nodes, cursor.pos) })

		invalid_value : Format, QtValue.Cursor -> [InvalidQtValue]
		invalid_value = |_, _| InvalidQtValue

		missing_field : Format, Str -> [InvalidQtValue]
		missing_field = |_, _| InvalidQtValue

		## A Tag node (from Roc, or from `send("Tag", payload)`) carries its
		## payload count; a string (from QML) is a tag without payload; a
		## single-field record (from QML) is a tag whose payload is the
		## field's value, or a list of payloads.
		parse_tag_union : Format, Encoding.ParseTagUnionSpec(a, Format, QtValue.Cursor, [InvalidQtValue]), QtValue.Cursor -> Try({ value : a, rest : QtValue.Cursor }, [InvalidQtValue])
		parse_tag_union = |encoding, spec, cursor| {
			after = QtValue.advance(cursor)
			match QtValue.current(cursor)? {
				Tag(name, declared) =>
					Encoding.ParseTagUnionSpec.parse(
						spec,
						{
							tag: name,
							encoding,
							state: after,
							start_payloads: |state, count| if count == declared Ok(state) else Err(InvalidQtValue),
							next_payload: |state, _, _| Ok(state),
							finish_payloads: |state, _| Ok(state),
							missing: InvalidQtValue,
						},
					)
				Str(name) =>
					Encoding.ParseTagUnionSpec.parse(
						spec,
						{
							tag: name,
							encoding,
							state: after,
							start_payloads: |state, count| if count == 0 Ok(state) else Err(InvalidQtValue),
							next_payload: |_, _, _| Err(InvalidQtValue),
							finish_payloads: |state, count| if count == 0 Ok(state) else Err(InvalidQtValue),
							missing: InvalidQtValue,
						},
					)
				RecordStart => {
					name =
						match QtValue.field_name(QtValue.current(after)?) {
							Ok(key) => key
							Err(NotAField) => return Err(InvalidQtValue)
						}
					Encoding.ParseTagUnionSpec.parse(
						spec,
						{
							tag: name,
							encoding,
							state: QtValue.advance(after),
							start_payloads: |state, count|
								if count == 0 {
									Err(InvalidQtValue)
								} else if count == 1 {
									Ok(state)
								} else {
									QtValue.expect_list(state)
								},
							next_payload: |state, _, _| Ok(state),
							finish_payloads: |state, count|
								if count <= 1 {
									QtValue.expect_node(state, End)
								} else {
									QtValue.expect_node(QtValue.expect_node(state, End)?, End)
								},
							missing: InvalidQtValue,
						},
					)
				}
				_ => Err(InvalidQtValue)
			}
		}
	}
}

expect QtValue.render(QtValue.encode({ count: 1.I32, dirty: Bool.True })) == "{\"count\":1,\"dirty\":true}"

expect {
	value : [Counter([Update([Inc, Dec]), Save]), Snackbar([ShowInformation({ title : Str })])]
	value = Snackbar(ShowInformation({ title: "hi" }))
	QtValue.render(QtValue.encode(value)) == "{\"Snackbar\":{\"ShowInformation\":{\"title\":\"hi\"}}}"
}

expect {
	value : [Pair(Str, U64), Single]
	value = Pair("x", 9)
	nodes = QtValue.encode(value)
	QtValue.render(nodes) == "{\"Pair\":[\"x\",9]}" and QtValue.encode(Single).len() == 1
}

expect {
	parsed : Try([Update([Inc, Dec]), Save], _)
	parsed = QtValue.parse(QtValue.encode(Update(Dec)))
	parsed == Ok(Update(Dec))
}

# From QML: a string is a payload-free tag, a one-field object a tag with payload.
expect {
	parsed : Try([Update([Inc, Dec]), Save], _)
	parsed = QtValue.parse([RecordStart, Field("Update"), Str("Inc"), End])
	parsed == Ok(Update(Inc))
}

expect {
	parsed : Try([Update([Inc, Dec]), Save], _)
	parsed = QtValue.parse([Str("Save")])
	parsed == Ok(Save)
}

# `Counter.send("Update", "Inc")`: the host writes a Tag node with one payload.
expect {
	parsed : Try([Update([Inc, Dec]), Save], _)
	parsed = QtValue.parse([Tag("Update", 1), Str("Inc")])
	parsed == Ok(Update(Inc))
}

expect {
	parsed : Try([ShowInformation({ title : Str }), Dismiss], _)
	parsed = QtValue.parse([RecordStart, Field("ShowInformation"), RecordStart, Field("extra"), ListStart, Int(1), End, Field("title"), Str("hi"), End, End])
	parsed == Ok(ShowInformation({ title: "hi" }))
}

expect {
	parsed : Try([ShowInformation({ title : Str }), Dismiss], _)
	parsed = QtValue.parse([RecordStart, Field("ShowInformation"), RecordStart, Field("titel"), Str("hi"), End, End])
	parsed.is_err()
}

expect {
	parsed : Try({ n : I32, xs : List(U8), f : F64, pair : (Str, Bool) }, _)
	parsed = QtValue.parse(QtValue.encode({ n: -3.I32, xs: [1.U8, 2], f: 2.5.F64, pair: ("a", Bool.False) }))
	match parsed {
		Ok(v) => v.n == -3 and v.xs == [1, 2] and v.f > 2.4 and v.f < 2.6 and v.pair == ("a", Bool.False)
		Err(_) => Bool.False
	}
}

# JS numbers arrive as Float; integral ones parse as integers.
expect {
	parsed : Try({ n : I32 }, _)
	parsed = QtValue.parse([RecordStart, Field("n"), QtValue.float(7.0), End])
	parsed == Ok({ n: 7 })
}

expect {
	parsed : Try({ n : I32 }, _)
	parsed = QtValue.parse([RecordStart, Field("n"), QtValue.float(7.5), End])
	parsed.is_err()
}

# Only changed fields cross, tagged with their index, and of a list only the
# rows that changed: here no row goes, and one comes as row 1.
expect {
	before = QtValue.encode({ count: 1.I32, dirty: Bool.True, items: ["a"] })
	after = QtValue.encode({ count: 2.I32, dirty: Bool.True, items: ["a", "b"] })
	changes = QtValue.changed_fields(before, after)
	changes
	== [
		PropAt(0),
		Int(2),
		PropAt(2),
		Splice(1),
		Int(0),
		ListStart,
		Str("b"),
		End,
	]
}

# A value that stops being a list, or becomes one, goes whole.
expect {
	before = [RecordStart, Field("x"), Int(1), End]
	after = [RecordStart, Field("x"), ListStart, Int(1), End, End]
	QtValue.changed_fields(before, after) == [PropAt(0), ListStart, Int(1), End]
}

expect {
	same = QtValue.encode({ ratio: 0.5.F64, name: "x" })
	QtValue.changed_fields(same, same) == []
}

# A bare number in an app's state is a Dec: it survives a round trip, and takes
# whole and fractional numbers from QML.
expect {
	parsed : Try({ count : Dec }, _)
	parsed = QtValue.parse(QtValue.encode({ count: 1.25.Dec }))
	parsed == Ok({ count: 1.25 })
}

expect {
	parsed : Try([Add(Dec)], _)
	parsed = QtValue.parse([Tag("Add", 1), Int(2)])
	parsed == Ok(Add(2))
}

# More digits than an F64 holds.
expect {
	exact : Dec
	exact = 1234567890123.123456789012345678
	parsed : Try(Dec, _)
	parsed = QtValue.parse(QtValue.encode(exact))
	parsed == Ok(exact)
}

# 0.1 from QML is a double.
expect {
	parsed : Try(Dec, _)
	parsed = QtValue.parse([QtValue.float(0.1)])
	parsed == Ok(0.1)
}

# Rows can be anything: here records with a list and a tag with payloads in them.
expect {
	row = |name, tags| { name, tags, state: if tags.is_empty() { Idle } else { Busy(tags.len(), "x") } }
	before = QtValue.encode({ rows: [row("a", []), row("b", ["t"]), row("c", [])] })
	after = QtValue.encode({ rows: [row("a", []), row("b", ["t", "u"]), row("c", [])] })
	QtValue.changed_fields(before, after) == QtValue.splice_start(0, { at: 1, remove: 1, from: 1, count: 1 }).concat(QtValue.encode([row("b", ["t", "u"])]))
}

expect QtValue.skip_value(QtValue.encode((Busy(2.U64, ["x"]), 1.U64)), 1) == 6

expect QtValue.layout(QtValue.encode({ a: 1.U8, rows: ["x", "y"], none: [].map(|x| x + 1.U8) })) == [{ start: 2, len: 1, rows: [] }, { start: 4, len: 2, rows: [5] }, { start: 7, len: 4, rows: [8, 9, 10] }]

test_splices = |old, new| QtValue.splices(old.len(), new.len(), |i, j, count| old.sublist({ start: i, len: count }) == new.sublist({ start: j, len: count }))

# What the host does with them.
test_spliced = |old, new|
	test_splices(old, new).fold(
		old,
		|rows, splice| rows.take_first(splice.at).concat(new.sublist({ start: splice.from, len: splice.count })).concat(rows.drop_first(splice.at + splice.remove)),
	)

test_rows = ["a", "b", "c", "d", "e", "f"]

expect test_splices(test_rows, test_rows) == []

# One row changed, came or went.
expect test_splices(test_rows, ["a", "b", "C", "d", "e", "f"]) == [{ at: 2, remove: 1, from: 2, count: 1 }]
expect test_splices(test_rows, ["a", "b", "x", "c", "d", "e", "f"]) == [{ at: 2, remove: 0, from: 2, count: 1 }]
expect test_splices(test_rows, ["a", "b", "c", "d", "e", "f", "g"]) == [{ at: 6, remove: 0, from: 6, count: 1 }]
expect test_splices(test_rows, ["b", "c", "d", "e", "f"]) == [{ at: 0, remove: 1, from: 0, count: 0 }]
expect test_splices(test_rows, []) == [{ at: 0, remove: 6, from: 0, count: 0 }]
expect test_splices([], test_rows) == [{ at: 0, remove: 0, from: 0, count: 6 }]

# A row that was sorted in again further down or up, changed or not: the rows
# it passed are left alone.
expect test_splices(test_rows, ["a", "c", "d", "e", "B", "f"]) == [{ at: 1, remove: 1, from: 1, count: 0 }, { at: 4, remove: 0, from: 4, count: 1 }]
expect test_splices(test_rows, ["a", "e", "b", "c", "d", "f"]) == [{ at: 4, remove: 1, from: 4, count: 0 }, { at: 1, remove: 0, from: 1, count: 1 }]

# Rows that changed here and there.
expect test_splices(test_rows, ["A", "b", "c", "D", "E", "f"]) == [{ at: 0, remove: 1, from: 0, count: 1 }, { at: 3, remove: 2, from: 3, count: 2 }]

# Anything else: all rows between the ones that stay.
expect test_splices(test_rows, ["a", "x", "y", "f"]) == [{ at: 1, remove: 4, from: 1, count: 2 }]

expect
	[
		["a", "b", "C", "d", "e", "f"],
		["a", "c", "d", "e", "B", "f"],
		["a", "e", "b", "c", "d", "f"],
		["A", "b", "c", "D", "E", "f"],
		["a", "x", "y", "f"],
		["f", "e", "d", "c", "b", "a"],
		["a", "a", "a"],
		["b", "a"],
		[],
	].all(|new| test_spliced(test_rows, new) == new and test_spliced(new, test_rows) == test_rows)

# Long lists are compared many rows at a time.
expect {
	old = List.repeat("row", 100).concat(["a", "b"]).concat(List.repeat("row", 100))
	new = List.repeat("row", 100).concat(["b", "A"]).concat(List.repeat("row", 100))
	changed = List.repeat("row", 70).append("x").concat(List.repeat("row", 29)).concat(["a", "b"]).concat(List.repeat("row", 99)).append("y")
	test_splices(old, new) == [{ at: 100, remove: 1, from: 100, count: 0 }, { at: 101, remove: 0, from: 101, count: 1 }]
	and test_splices(old, changed) == [{ at: 70, remove: 1, from: 70, count: 1 }, { at: 201, remove: 1, from: 201, count: 1 }]
	and test_spliced(old, new) == new
	and test_spliced(old, changed) == changed
}
