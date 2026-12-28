import QtValue

## Raw 32-bit words, as one `Words` node however many there are: for pixels in
## ARGB32, which reach the host where they are, without a copy into bytes. QML
## gets their bytes (little-endian, 4 a word) as an `ArrayBuffer`.
##
## Only Roc makes `Words` nodes: a value from QML doesn't parse as `QtWords`
## (an `ArrayBuffer` from QML is `QtBytes`). Snapshots for a hot reload and
## messages between objects keep them.
##
## Two values compare word by word, also when the platform diffs the props: for a
## large one that changes often, that is the cost of every call. A type that
## compares by a version number instead, as a `QtList` does, is still to come.
QtWords := { words : List(U32) }.{

	from_list : List(U32) -> QtWords
	from_list = |words| { words: words }

	to_list : QtWords -> List(U32)
	to_list = |value| value.words

	len : QtWords -> U64
	len = |value| value.words.len()

	is_eq : QtWords, QtWords -> Bool
	is_eq = |a, b| a.words == b.words

	encoder_for : QtValue.Format -> (QtWords, List(QtValue.Node) -> Try(List(QtValue.Node), err))
	encoder_for = |_|
		|value, nodes| Ok(nodes.append(Words(value.words)))

	parser_for : QtValue.Format -> (QtValue.Cursor -> Try({ value : QtWords, rest : QtValue.Cursor }, [InvalidQtValue]))
	parser_for = |_|
		|cursor|
			match QtValue.current(cursor)? {
				Words(words) => Ok({ value: { words: words }, rest: QtValue.advance(cursor) })
				_ => Err(InvalidQtValue)
			}
}

expect {
	value = QtWords.from_list([0xFF102030, 7])
	nodes = QtValue.encode({ pixels: value })
	parsed : Try({ pixels : QtWords }, _)
	parsed = QtValue.parse(nodes)
	nodes == [RecordStart, Prop("pixels"), Words([0xFF102030, 7]), End] and parsed.map_ok(|got| got.pixels.to_list()) == Ok([0xFF102030, 7])
}

# Bytes from QML are not words.
expect {
	parsed : Try(QtWords, _)
	parsed = QtValue.parse([Bytes([1, 2, 3, 4])])
	parsed.is_err()
}
