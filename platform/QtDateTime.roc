import QtValue

## A point in time: milliseconds since 1970-01-01 00:00 UTC, as one `DateTime`
## node. QML gets a `Date`, and a `Date` from QML parses as one. Roc has no
## calendar here: QML formats it (`Qt.formatDateTime`, `toLocaleString`).
QtDateTime := { millis : I64 }.{

	from_millis : I64 -> QtDateTime
	from_millis = |millis| { millis: millis }

	to_millis : QtDateTime -> I64
	to_millis = |time| time.millis

	is_eq : QtDateTime, QtDateTime -> Bool
	is_eq = |a, b| a.millis == b.millis

	to_hash : QtDateTime, Hasher -> Hasher
	to_hash = |time, hasher| Hasher.write_i64(hasher, time.millis)

	encoder_for : QtValue.Format -> (QtDateTime, List(QtValue.Node) -> Try(List(QtValue.Node), err))
	encoder_for = |_|
		|time, nodes| Ok(nodes.append(DateTime(time.millis)))

	parser_for : QtValue.Format -> (QtValue.Cursor -> Try({ value : QtDateTime, rest : QtValue.Cursor }, [InvalidQtValue]))
	parser_for = |_|
		|cursor|
			match QtValue.current(cursor)? {
				DateTime(millis) => Ok({ value: { millis: millis }, rest: QtValue.advance(cursor) })
				_ => Err(InvalidQtValue)
			}
}

expect {
	# 2026-12-21 12:00 UTC
	noon = QtDateTime.from_millis(1797854400000)
	nodes = QtValue.encode({ at: noon })
	parsed : Try({ at : QtDateTime }, _)
	parsed = QtValue.parse(nodes)
	nodes == [RecordStart, Prop("at"), DateTime(1797854400000), End] and parsed == Ok({ at: noon }) and parsed.map_ok(|got| got.at.to_millis()) == Ok(1797854400000)
}

# Before 1970 too.
expect {
	parsed : Try(QtDateTime, _)
	parsed = QtValue.parse([DateTime(-86400000)])
	parsed.map_ok(QtDateTime.to_millis) == Ok(-86400000) and QtValue.parse([Int(5)]).map_ok(QtDateTime.to_millis).is_err()
}
