import QtValue

## Raw bytes, for QML as one `Bytes` node however many there are: QML gets an
## `ArrayBuffer`, and an `ArrayBuffer` (or a `QByteArray`) from QML parses as
## one. A plain `List(U8)` is a list of numbers instead, a node for each.
##
## Two values compare byte by byte, also when the platform diffs the props: for a
## large one that changes often, that is the cost of every call. A type that
## compares by a version number instead, as a `QtList` does, is still to come.
QtBytes := { bytes : List(U8) }.{

	from_list : List(U8) -> QtBytes
	from_list = |bytes| { bytes: bytes }

	to_list : QtBytes -> List(U8)
	to_list = |value| value.bytes

	len : QtBytes -> U64
	len = |value| value.bytes.len()

	is_eq : QtBytes, QtBytes -> Bool
	is_eq = |a, b| a.bytes == b.bytes

	encoder_for : QtValue.Format -> (QtBytes, List(QtValue.Node) -> Try(List(QtValue.Node), err))
	encoder_for = |_|
		|value, nodes| Ok(nodes.append(Bytes(value.bytes)))

	parser_for : QtValue.Format -> (QtValue.Cursor -> Try({ value : QtBytes, rest : QtValue.Cursor }, [InvalidQtValue]))
	parser_for = |_|
		|cursor|
			match QtValue.current(cursor)? {
				Bytes(bytes) => Ok({ value: { bytes: bytes }, rest: QtValue.advance(cursor) })
				_ => Err(InvalidQtValue)
			}
}

expect {
	value = QtBytes.from_list([0, 1, 255])
	nodes = QtValue.encode({ data: value })
	parsed : Try({ data : QtBytes }, _)
	parsed = QtValue.parse(nodes)
	nodes == [RecordStart, Prop("data"), Bytes([0, 1, 255]), End] and parsed.map_ok(|got| got.data.to_list()) == Ok([0, 1, 255])
}

# One node for the bytes, so a change to them is one changed prop.
expect {
	before = QtValue.encode({ data: QtBytes.from_list([1, 2]), n: 1.U8 })
	after = QtValue.encode({ data: QtBytes.from_list([1, 3]), n: 1.U8 })
	QtValue.changed_fields(before, after) == [PropAt(0), Bytes([1, 3])]
}
