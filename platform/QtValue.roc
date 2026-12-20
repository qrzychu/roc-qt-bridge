## Values crossing the Roc <-> Qt boundary: a flat, pre-order list of nodes
## the host reads straight into Qt types (and builds straight from QML values).
## Props, signals and slot messages all travel this way; no JSON text.
##
## It plugs into the compiler's derived codecs as a custom format (like
## `Json`), so any value whose type derives `encoder_for` / `parser_for` can
## cross, without hand-written conversions on either side.
##
## | kind   | value                      | node fields used          |
## |--------|----------------------------|---------------------------|
## | Null   | (unused by Roc; from QML)  |                           |
## | Bool   | `Bool`                     | `int` (0 / 1)             |
## | Int    | integers                   | `int`                     |
## | Float  | `F32`, `F64`, `Dec`        | `int` (the F64 bit pattern) |
## | Str    | `Str`                      | `text`                    |
## | List   | lists and tuples           | items follow, then `End`  |
## | Record | records                    | `Field`+value pairs, `End`|
## | Field  | a record field name        | `text`; in prop changes `int` is the field index |
## | Tag    | a tag                      | `text` name, `int` payload count; payloads follow |
## | End    | closes a List or Record    |                           |
## | Splice | rows of a list prop change | `int`: the first row; see `splices` |
## | Move   | a row of a list prop moves | `int`: the row; an `Int` follows, the row it becomes |
## | Log    | a `QtList` in short; never leaves Roc | `int`: its version; an `Int` follows; see `Format` |
##
## A node is `{ kind : U8, text : Str, int : I64 }`, 40 bytes in C. Floats
## travel as bits so that encoded values compare with `==`, which is how the
## platform diffs props before anything reaches the host: see `changed_fields`.
##
## `Counter(Save)` is `[Tag "Counter" 1, Tag "Save" 0]`;
## `{ count: 1, dirty: true }` is `[Record, Field "count", Int 1, Field "dirty", Bool 1, End]`.
##
## QML has no tags, so the parser also accepts Roc's JSON conventions as tags:
## a string is a tag without payload (`"Save"`), a single-field object a tag
## with one (`{ Update: "Inc" }`).
QtValue := [].{
	Node : { kind : U8, text : Str, int : I64 }

	kind_null : U8
	kind_null = 0

	kind_bool : U8
	kind_bool = 1

	kind_int : U8
	kind_int = 2

	kind_float : U8
	kind_float = 3

	kind_str : U8
	kind_str = 4

	kind_list : U8
	kind_list = 5

	kind_record : U8
	kind_record = 6

	kind_field : U8
	kind_field = 7

	kind_tag : U8
	kind_tag = 8

	kind_end : U8
	kind_end = 9

	kind_splice : U8
	kind_splice = 10

	kind_move : U8
	kind_move = 11

	kind_log : U8
	kind_log = 12

	## An object (`Slots.Address`): its name, or its kind's, and its id, -1 for
	## an object of its own. QML gets the QObject.
	kind_object : U8
	kind_object = 13

	node : U8, Str, I64 -> Node
	node = |kind, text, payload| { kind, text, int: payload }

	null : Node
	null = QtValue.node(QtValue.kind_null, "", 0)

	bool : Bool -> Node
	bool = |value| QtValue.node(QtValue.kind_bool, "", if value 1 else 0)

	int : I64 -> Node
	int = |value| QtValue.node(QtValue.kind_int, "", value)

	float : F64 -> Node
	float = |value| QtValue.node(QtValue.kind_float, "", F64.to_bits(value).to_i64_wrap())

	## The F64 a Float node carries.
	float_of : Node -> F64
	float_of = |n| F64.from_bits(n.int.to_u64_wrap())

	str : Str -> Node
	str = |value| QtValue.node(QtValue.kind_str, value, 0)

	list_start : Node
	list_start = QtValue.node(QtValue.kind_list, "", 0)

	## The start of all rows of a `QtList` that is not a prop itself. The host
	## takes it as any list, and warns once that the rows are sent whole.
	list_start_whole : Node
	list_start_whole = QtValue.node(QtValue.kind_list, "", 1)

	record_start : Node
	record_start = QtValue.node(QtValue.kind_record, "", 0)

	field : Str -> Node
	field = |name| QtValue.node(QtValue.kind_field, name, 0)

	tag : Str, U64 -> Node
	tag = |name, count| QtValue.node(QtValue.kind_tag, name, count.to_i64_wrap())

	end : Node
	end = QtValue.node(QtValue.kind_end, "", 0)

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
		while QtValue.kind_at(nodes, $pos) == QtValue.kind_field {
			start = $pos + 1
			if QtValue.kind_at(nodes, start) == QtValue.kind_list {
				var $rows = []
				var $row = start + 1
				while $row < nodes.len() and QtValue.kind_at(nodes, $row) != QtValue.kind_end {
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

	kind_at : List(Node), U64 -> U8
	kind_at = |nodes, pos|
		match nodes.get(pos) {
			Ok(n) => n.kind
			Err(OutOfBounds) => QtValue.kind_null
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
		QtValue.node(QtValue.kind_field, "", index.to_i64_wrap()),
		QtValue.node(QtValue.kind_splice, "", splice.at.to_i64_wrap()),
		QtValue.int(splice.remove.to_i64_wrap()),
	]

	## The fields of `after` whose values differ from `before` (two encodings
	## of the same record type), as `Field` nodes whose `int` is the field's
	## index, each followed by its new value. Unchanged fields don't cross the
	## boundary at all; the host never compares or converts them.
	##
	## Of a list only the rows that changed cross: a `Field`, a `Splice` whose
	## `int` is the first row, an `Int` with the number of rows that go, and the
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
						if QtValue.kind_at(after, new.start) == QtValue.kind_log {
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
										.append(QtValue.list_start)
										.append_sublist(after, { start, len: stop - start })
										.append(QtValue.end)
								},
							)
						} else if before.sublist({ start: old.start, len: old.len }) == after.sublist({ start: new.start, len: new.len }) {
							changes
						} else {
							changes.append(QtValue.node(QtValue.kind_field, "", (first + index).to_i64_wrap())).append_sublist(after, { start: new.start, len: new.len })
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
				if QtValue.kind_at(nodes, value.start) == QtValue.kind_log {
					changes
				} else {
					changes.append(QtValue.node(QtValue.kind_field, "", (first + index).to_i64_wrap())).append_sublist(nodes, { start: value.start, len: value.len })
				},
		)

	## An encoded record with the value of field `name` replaced by `value`
	## (the nodes of one value).
	with_field : List(Node), Str, List(Node) -> Try(List(Node), [NoSuchField])
	with_field = |record, name, value| {
		found = QtValue.layout(record).find_first(|value_at| (record.get(value_at.start - 1) ?? QtValue.null).text == name) ?? return Err(NoSuchField)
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
				match (after.get(new.start), after.get(new.start + 1), after.get(new.start - 1)) {
					(Ok(log), Ok(stamp), Ok(name)) if log.kind == QtValue.kind_log => {
						old = old_layout.get(index) ?? { start: 0, len: 0, rows: [] }
						match (before.get(old.start), before.get(old.start + 1)) {
							(Ok(old_log), Ok(old_stamp)) if old_log.kind == QtValue.kind_log and old_layout.len() == new_layout.len() =>
								if old_log.int == log.int and old_stamp.int == stamp.int {
									wanted
								} else {
									wanted.append({ name: name.text, index: first + index, version: old_log.int.to_u64_wrap(), stamp: old_stamp.int.to_u64_wrap() })
								}
							_ => wanted.append({ name: name.text, index: first + index, version: U64.highest, stamp: 0 })
						}
					}
					_ => wanted
				},
		)

	## Whether any prop is a `QtList` in short.
	has_logs : List(Node), Layout -> Bool
	has_logs = |nodes, fields| fields.any(|value| QtValue.kind_at(nodes, value.start) == QtValue.kind_log)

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
				if n.kind == QtValue.kind_bool {
					{ text: if n.int == 0 "false" else "true", pos: pos + 1 }
				} else if n.kind == QtValue.kind_int {
					{ text: n.int.to_str(), pos: pos + 1 }
				} else if n.kind == QtValue.kind_float {
					{ text: QtValue.float_of(n).to_str(), pos: pos + 1 }
				} else if n.kind == QtValue.kind_str {
					{ text: QtValue.quote(n.text), pos: pos + 1 }
				} else if n.kind == QtValue.kind_object {
					{ text: QtValue.quote(if n.int < 0 { n.text } else { "${n.text}#${n.int.to_str()}" }), pos: pos + 1 }
				} else if n.kind == QtValue.kind_list {
					items = QtValue.render_seq(nodes, pos + 1, [])
					{ text: "[${Str.join_with(items.parts, ",")}]", pos: items.pos }
				} else if n.kind == QtValue.kind_record {
					fields = QtValue.render_seq(nodes, pos + 1, [])
					{ text: "{${Str.join_with(fields.parts, ",")}}", pos: fields.pos }
				} else if n.kind == QtValue.kind_tag {
					count = n.int.to_u64_wrap()
					if count == 0 {
						{ text: QtValue.quote(n.text), pos: pos + 1 }
					} else {
						payloads = QtValue.render_n(nodes, pos + 1, count, [])
						payload = if count == 1 Str.join_with(payloads.parts, "") else "[${Str.join_with(payloads.parts, ",")}]"
						{ text: "{${QtValue.quote(n.text)}:${payload}}", pos: payloads.pos }
					}
				} else {
					{ text: "null", pos: pos + 1 }
				}
		}

	## List items or record fields up to and including `End`.
	render_seq : List(Node), U64, List(Str) -> { parts : List(Str), pos : U64 }
	render_seq = |nodes, pos, parts|
		match nodes.get(pos) {
			Err(OutOfBounds) => { parts, pos }
			Ok(n) =>
				if n.kind == QtValue.kind_end {
					{ parts, pos: pos + 1 }
				} else if n.kind == QtValue.kind_field {
					value = QtValue.render_at(nodes, pos + 1)
					QtValue.render_seq(nodes, value.pos, parts.append("${QtValue.quote(n.text)}:${value.text}"))
				} else {
					value = QtValue.render_at(nodes, pos)
					QtValue.render_seq(nodes, value.pos, parts.append(value.text))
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
					if n.kind == QtValue.kind_list or n.kind == QtValue.kind_record {
						$open = $open + 1
					} else if $open > 0 {
						if n.kind == QtValue.kind_end {
							$open = $open - 1
							if $open == 0 {
								$left = $left - 1
							}
						}
					} else if n.kind == QtValue.kind_tag and n.int > 0 {
						$left = $left + n.int - 1
					} else if n.kind != QtValue.kind_log {
						# A log is two nodes: one more follows it.
						$left = $left - 1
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

	expect_kind : Cursor, U8 -> Try(Cursor, [InvalidQtValue])
	expect_kind = |cursor, kind| {
		n = QtValue.current(cursor)?
		if n.kind == kind Ok(QtValue.advance(cursor)) else Err(InvalidQtValue)
	}

	## Integers come from Roc as Int, from QML as Int or (JS numbers) Float.
	take_int : Cursor -> Try({ value : I64, rest : Cursor }, [InvalidQtValue])
	take_int = |cursor| {
		n = QtValue.current(cursor)?
		if n.kind == QtValue.kind_int {
			Ok({ value: n.int, rest: QtValue.advance(cursor) })
		} else if n.kind == QtValue.kind_float {
			number = QtValue.float_of(n)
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
		} else {
			Err(InvalidQtValue)
		}
	}

	take_float : Cursor -> Try({ value : F64, rest : Cursor }, [InvalidQtValue])
	take_float = |cursor| {
		n = QtValue.current(cursor)?
		if n.kind == QtValue.kind_float {
			Ok({ value: QtValue.float_of(n), rest: QtValue.advance(cursor) })
		} else if n.kind == QtValue.kind_int {
			Ok({ value: n.int.to_f64(), rest: QtValue.advance(cursor) })
		} else {
			Err(InvalidQtValue)
		}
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

		## The field of a record that starts the nodes is a prop: `int` is 1 for
		## it and 0 for fields further in. A `QtList` reads this.
		prop_field : Str -> QtValue.Node
		prop_field = |name| QtValue.node(QtValue.kind_field, name, 1)

		encode_str : Str, List(QtValue.Node) -> Try(List(QtValue.Node), _never_fails)
		encode_str = |value, nodes| Ok(nodes.append(QtValue.str(value)))

		encode_bool : Bool, List(QtValue.Node) -> Try(List(QtValue.Node), _never_fails)
		encode_bool = |value, nodes| Ok(nodes.append(QtValue.bool(value)))

		encode_u8 : U8, List(QtValue.Node) -> Try(List(QtValue.Node), _never_fails)
		encode_u8 = |value, nodes| Ok(nodes.append(QtValue.int(value.to_i64())))

		encode_i8 : I8, List(QtValue.Node) -> Try(List(QtValue.Node), _never_fails)
		encode_i8 = |value, nodes| Ok(nodes.append(QtValue.int(value.to_i64())))

		encode_u16 : U16, List(QtValue.Node) -> Try(List(QtValue.Node), _never_fails)
		encode_u16 = |value, nodes| Ok(nodes.append(QtValue.int(value.to_i64())))

		encode_i16 : I16, List(QtValue.Node) -> Try(List(QtValue.Node), _never_fails)
		encode_i16 = |value, nodes| Ok(nodes.append(QtValue.int(value.to_i64())))

		encode_u32 : U32, List(QtValue.Node) -> Try(List(QtValue.Node), _never_fails)
		encode_u32 = |value, nodes| Ok(nodes.append(QtValue.int(value.to_i64())))

		encode_i32 : I32, List(QtValue.Node) -> Try(List(QtValue.Node), _never_fails)
		encode_i32 = |value, nodes| Ok(nodes.append(QtValue.int(value.to_i64())))

		encode_u64 : U64, List(QtValue.Node) -> Try(List(QtValue.Node), _never_fails)
		encode_u64 = |value, nodes| Ok(nodes.append(QtValue.int(value.to_i64_wrap())))

		encode_i64 : I64, List(QtValue.Node) -> Try(List(QtValue.Node), _never_fails)
		encode_i64 = |value, nodes| Ok(nodes.append(QtValue.int(value)))

		encode_f32 : F32, List(QtValue.Node) -> Try(List(QtValue.Node), _never_fails)
		encode_f32 = |value, nodes| Ok(nodes.append(QtValue.float(value.to_f64())))

		encode_f64 : F64, List(QtValue.Node) -> Try(List(QtValue.Node), _never_fails)
		encode_f64 = |value, nodes| Ok(nodes.append(QtValue.float(value)))

		## A Float for QML, which has no decimal type, with the exact value as text
		## for Roc: hot reload and messages between objects keep every digit.
		encode_dec : Dec, List(QtValue.Node) -> Try(List(QtValue.Node), _never_fails)
		encode_dec = |value, nodes| Ok(nodes.append({ ..QtValue.float(value.to_f64()), text: value.to_str() }))

		encode_null : List(QtValue.Node) -> Try(List(QtValue.Node), _never_fails)
		encode_null = |nodes| Ok(nodes.append(QtValue.null))

		encode_list : List(QtValue.Node), U64, (List(QtValue.Node), (List(QtValue.Node), (List(QtValue.Node) -> Try(List(QtValue.Node), err)) -> Try(List(QtValue.Node), err)) -> Try(List(QtValue.Node), err)) -> Try(List(QtValue.Node), err)
		encode_list = |nodes, _, write_items| {
			written = write_items(nodes.append(QtValue.list_start), |items, write_value| write_value(items))?
			Ok(written.append(QtValue.end))
		}

		encode_tuple : List(QtValue.Node), U64, (List(QtValue.Node), (List(QtValue.Node), (List(QtValue.Node) -> Try(List(QtValue.Node), err)) -> Try(List(QtValue.Node), err)) -> Try(List(QtValue.Node), err)) -> Try(List(QtValue.Node), err)
		encode_tuple = |nodes, count, write_items| Format.encode_list(nodes, count, write_items)

		encode_record : List(QtValue.Node), U64, (List(QtValue.Node), (List(QtValue.Node), Str, (List(QtValue.Node) -> Try(List(QtValue.Node), err)) -> Try(List(QtValue.Node), err)) -> Try(List(QtValue.Node), err)) -> Try(List(QtValue.Node), err)
		encode_record = |nodes, _, write_fields| {
			outer = nodes.is_empty()
			written = write_fields(
				nodes.append(QtValue.record_start),
				|fields, name, write_value| write_value(fields.append(if outer { Format.prop_field(name) } else { QtValue.field(name) })),
			)?
			Ok(written.append(QtValue.end))
		}

		encode_tag : List(QtValue.Node), Str, U64, (List(QtValue.Node), (List(QtValue.Node), (List(QtValue.Node) -> Try(List(QtValue.Node), err)) -> Try(List(QtValue.Node), err)) -> Try(List(QtValue.Node), err)) -> Try(List(QtValue.Node), err)
		encode_tag = |nodes, name, count, write_payloads|
			write_payloads(nodes.append(QtValue.tag(name, count)), |payloads, write_value| write_value(payloads))

		parse_str : Format, QtValue.Cursor -> Try({ value : Str, rest : QtValue.Cursor }, [InvalidQtValue])
		parse_str = |_, cursor| {
			n = QtValue.current(cursor)?
			if n.kind == QtValue.kind_str Ok({ value: n.text, rest: QtValue.advance(cursor) }) else Err(InvalidQtValue)
		}

		parse_bool : Format, QtValue.Cursor -> Try({ value : Bool, rest : QtValue.Cursor }, [InvalidQtValue])
		parse_bool = |_, cursor| {
			n = QtValue.current(cursor)?
			if n.kind == QtValue.kind_bool Ok({ value: n.int != 0, rest: QtValue.advance(cursor) }) else Err(InvalidQtValue)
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
			n = QtValue.current(cursor)?
			if n.kind == QtValue.kind_int {
				Ok({ value: n.int.to_dec(), rest: QtValue.advance(cursor) })
			} else if n.kind == QtValue.kind_float {
				match Dec.from_str(if n.text.is_empty() { QtValue.float_of(n).to_str() } else { n.text }) {
					Ok(value) => Ok({ value, rest: QtValue.advance(cursor) })
					Err(_) => Err(InvalidQtValue)
				}
			} else {
				Err(InvalidQtValue)
			}
		}

		parse_list_start : Format, QtValue.Cursor -> Try([Counted({ len : U64, rest : QtValue.Cursor }), Uncounted(QtValue.Cursor)], [InvalidQtValue])
		parse_list_start = |_, cursor| Ok(Uncounted(QtValue.expect_kind(cursor, QtValue.kind_list)?))

		parse_list_next : Format, QtValue.Cursor -> Try([Item(QtValue.Cursor), Done(QtValue.Cursor)], [InvalidQtValue])
		parse_list_next = |_, cursor| {
			n = QtValue.current(cursor)?
			if n.kind == QtValue.kind_end Ok(Done(QtValue.advance(cursor))) else Ok(Item(cursor))
		}

		parse_list_after_item : Format, QtValue.Cursor -> Try([Continue(QtValue.Cursor), Done(QtValue.Cursor)], [InvalidQtValue])
		parse_list_after_item = |_, cursor| {
			n = QtValue.current(cursor)?
			if n.kind == QtValue.kind_end Ok(Done(QtValue.advance(cursor))) else Ok(Continue(cursor))
		}

		parse_tuple_start : Format, QtValue.Cursor, U64 -> Try(QtValue.Cursor, [InvalidQtValue])
		parse_tuple_start = |_, cursor, _| QtValue.expect_kind(cursor, QtValue.kind_list)

		parse_tuple_next : Format, QtValue.Cursor, U64, U64 -> Try(QtValue.Cursor, [InvalidQtValue])
		parse_tuple_next = |_, cursor, _, _| Ok(cursor)

		parse_tuple_end : Format, QtValue.Cursor, U64 -> Try(QtValue.Cursor, [InvalidQtValue])
		parse_tuple_end = |_, cursor, _| QtValue.expect_kind(cursor, QtValue.kind_end)

		parse_record_start : Format, QtValue.Cursor -> Try([Counted({ len : U64, rest : QtValue.Cursor }), Uncounted(QtValue.Cursor)], [InvalidQtValue])
		parse_record_start = |_, cursor| Ok(Uncounted(QtValue.expect_kind(cursor, QtValue.kind_record)?))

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
			if n.kind == QtValue.kind_end {
				Ok(Done(QtValue.advance(cursor)))
			} else if n.kind == QtValue.kind_field {
				Ok(TryField({ name: n.text, rest: QtValue.advance(cursor) }))
			} else {
				Err(InvalidQtValue)
			}
		}

		parse_record_after_field : Format, QtValue.Cursor -> Try([Continue(QtValue.Cursor), Done(QtValue.Cursor)], [InvalidQtValue])
		parse_record_after_field = |_, cursor| {
			n = QtValue.current(cursor)?
			if n.kind == QtValue.kind_end Ok(Done(QtValue.advance(cursor))) else Ok(Continue(cursor))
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
			n = QtValue.current(cursor)?
			after = QtValue.advance(cursor)
			if n.kind == QtValue.kind_tag {
				declared = n.int.to_u64_wrap()
				Encoding.ParseTagUnionSpec.parse(
					spec,
					{
						tag: n.text,
						encoding,
						state: after,
						start_payloads: |state, count| if count == declared Ok(state) else Err(InvalidQtValue),
						next_payload: |state, _, _| Ok(state),
						finish_payloads: |state, _| Ok(state),
						missing: InvalidQtValue,
					},
				)
			} else if n.kind == QtValue.kind_str {
				Encoding.ParseTagUnionSpec.parse(
					spec,
					{
						tag: n.text,
						encoding,
						state: after,
						start_payloads: |state, count| if count == 0 Ok(state) else Err(InvalidQtValue),
						next_payload: |_, _, _| Err(InvalidQtValue),
						finish_payloads: |state, count| if count == 0 Ok(state) else Err(InvalidQtValue),
						missing: InvalidQtValue,
					},
				)
			} else if n.kind == QtValue.kind_record {
				key = QtValue.current(after)?
				if key.kind != QtValue.kind_field {
					return Err(InvalidQtValue)
				}
				Encoding.ParseTagUnionSpec.parse(
					spec,
					{
						tag: key.text,
						encoding,
						state: QtValue.advance(after),
						start_payloads: |state, count|
							if count == 0 {
								Err(InvalidQtValue)
							} else if count == 1 {
								Ok(state)
							} else {
								QtValue.expect_kind(state, QtValue.kind_list)
							},
						next_payload: |state, _, _| Ok(state),
						finish_payloads: |state, count|
							if count <= 1 {
								QtValue.expect_kind(state, QtValue.kind_end)
							} else {
								QtValue.expect_kind(QtValue.expect_kind(state, QtValue.kind_end)?, QtValue.kind_end)
							},
						missing: InvalidQtValue,
					},
				)
			} else {
				Err(InvalidQtValue)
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
	parsed = QtValue.parse([QtValue.record_start, QtValue.field("Update"), QtValue.str("Inc"), QtValue.end])
	parsed == Ok(Update(Inc))
}

expect {
	parsed : Try([Update([Inc, Dec]), Save], _)
	parsed = QtValue.parse([QtValue.str("Save")])
	parsed == Ok(Save)
}

# `Counter.send("Update", "Inc")`: the host writes a Tag node with one payload.
expect {
	parsed : Try([Update([Inc, Dec]), Save], _)
	parsed = QtValue.parse([QtValue.tag("Update", 1), QtValue.str("Inc")])
	parsed == Ok(Update(Inc))
}

expect {
	parsed : Try([ShowInformation({ title : Str }), Dismiss], _)
	parsed = QtValue.parse([QtValue.record_start, QtValue.field("ShowInformation"), QtValue.record_start, QtValue.field("extra"), QtValue.list_start, QtValue.int(1), QtValue.end, QtValue.field("title"), QtValue.str("hi"), QtValue.end, QtValue.end])
	parsed == Ok(ShowInformation({ title: "hi" }))
}

expect {
	parsed : Try([ShowInformation({ title : Str }), Dismiss], _)
	parsed = QtValue.parse([QtValue.record_start, QtValue.field("ShowInformation"), QtValue.record_start, QtValue.field("titel"), QtValue.str("hi"), QtValue.end, QtValue.end])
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
	parsed = QtValue.parse([QtValue.record_start, QtValue.field("n"), QtValue.float(7.0), QtValue.end])
	parsed == Ok({ n: 7 })
}

expect {
	parsed : Try({ n : I32 }, _)
	parsed = QtValue.parse([QtValue.record_start, QtValue.field("n"), QtValue.float(7.5), QtValue.end])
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
		QtValue.node(QtValue.kind_field, "", 0),
		QtValue.int(2),
		QtValue.node(QtValue.kind_field, "", 2),
		QtValue.node(QtValue.kind_splice, "", 1),
		QtValue.int(0),
		QtValue.list_start,
		QtValue.str("b"),
		QtValue.end,
	]
}

# A value that stops being a list, or becomes one, goes whole.
expect {
	before = [QtValue.record_start, QtValue.field("x"), QtValue.int(1), QtValue.end]
	after = [QtValue.record_start, QtValue.field("x"), QtValue.list_start, QtValue.int(1), QtValue.end, QtValue.end]
	QtValue.changed_fields(before, after) == [QtValue.node(QtValue.kind_field, "", 0), QtValue.list_start, QtValue.int(1), QtValue.end]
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
	parsed = QtValue.parse([QtValue.tag("Add", 1), QtValue.int(2)])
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
