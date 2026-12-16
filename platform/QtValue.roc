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
##
## A node is `{ kind : U8, text : Str, int : I64 }`, 40 bytes in C. Floats
## travel as bits so that encoded values compare with `==`, which is how the
## platform diffs props before anything reaches the host.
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

	## Where each top-level field value of an encoded record sits.
	field_spans : List(Node) -> List({ start : U64, len : U64 })
	field_spans = |nodes| QtValue.field_spans_from(nodes, 1, [])

	field_spans_from : List(Node), U64, List({ start : U64, len : U64 }) -> List({ start : U64, len : U64 })
	field_spans_from = |nodes, pos, spans|
		match nodes.get(pos) {
			Ok(n) if n.kind == QtValue.kind_field => {
				start = pos + 1
				after = QtValue.skip_value(nodes, start)
				QtValue.field_spans_from(nodes, after, spans.append({ start, len: after - start }))
			}
			_ => spans
		}

	## The fields of `after` whose values differ from `before` (two encodings
	## of the same record type), as `Field` nodes whose `int` is the field's
	## index, each followed by its new value. Unchanged fields don't cross the
	## boundary at all; the host never compares or converts them.
	changed_fields : List(Node), List(Node) -> List(Node)
	changed_fields = |before, after| QtValue.changed_fields_from(0, before, after)

	## The same for a record whose first field has the index `first`.
	changed_fields_from : U64, List(Node), List(Node) -> List(Node)
	changed_fields_from = |first, before, after| {
		old_spans = QtValue.field_spans(before)
		new_spans = QtValue.field_spans(after)
		if old_spans.len() != new_spans.len() {
			# Not two encodings of one record type: send every field.
			QtValue.all_fields(first, after, new_spans)
		} else {
			new_spans.fold_with_index(
				[],
				|changes, span, index| {
					same = match old_spans.get(index) {
						Ok(old) => before.sublist(old) == after.sublist(span)
						Err(OutOfBounds) => Bool.False
					}
					if same {
						changes
					} else {
						changes.append(QtValue.node(QtValue.kind_field, "", (first + index).to_i64_wrap())).concat(after.sublist(span))
					}
				},
			)
		}
	}

	all_fields : U64, List(Node), List({ start : U64, len : U64 }) -> List(Node)
	all_fields = |first, nodes, spans|
		spans.fold_with_index(
			[],
			|changes, span, index| changes.append(QtValue.node(QtValue.kind_field, "", (first + index).to_i64_wrap())).concat(nodes.sublist(span)),
		)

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
	skip_value = |nodes, pos|
		match nodes.get(pos) {
			Err(OutOfBounds) => pos
			Ok(n) =>
				if n.kind == QtValue.kind_list or n.kind == QtValue.kind_record {
					QtValue.skip_seq(nodes, pos + 1)
				} else if n.kind == QtValue.kind_tag {
					QtValue.skip_n(nodes, pos + 1, n.int.to_u64_wrap())
				} else {
					pos + 1
				}
		}

	skip_seq : List(Node), U64 -> U64
	skip_seq = |nodes, pos|
		match nodes.get(pos) {
			Err(OutOfBounds) => pos
			Ok(n) =>
				if n.kind == QtValue.kind_end {
					pos + 1
				} else if n.kind == QtValue.kind_field {
					QtValue.skip_seq(nodes, pos + 1)
				} else {
					QtValue.skip_seq(nodes, QtValue.skip_value(nodes, pos))
				}
		}

	skip_n : List(Node), U64, U64 -> U64
	skip_n = |nodes, pos, count|
		if count == 0 pos else QtValue.skip_n(nodes, QtValue.skip_value(nodes, pos), count - 1)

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

	Format := [Default].{
		rename_field : Format, Str -> Str
		rename_field = |_, name| name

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
			written = write_fields(
				nodes.append(QtValue.record_start),
				|fields, name, write_value| write_value(fields.append(QtValue.field(name))),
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

# Only changed fields cross, tagged with their index.
expect {
	before = QtValue.encode({ count: 1.I32, dirty: Bool.True, items: ["a"] })
	after = QtValue.encode({ count: 2.I32, dirty: Bool.True, items: ["a", "b"] })
	changes = QtValue.changed_fields(before, after)
	changes
	== [
		QtValue.node(QtValue.kind_field, "", 0),
		QtValue.int(2),
		QtValue.node(QtValue.kind_field, "", 2),
		QtValue.list_start,
		QtValue.str("a"),
		QtValue.str("b"),
		QtValue.end,
	]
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
