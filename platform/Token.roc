import Host
import QtValue

## EXPERIMENT (branch tokens-research, see ideas/tokens.md). A value the host
## hears the end of: it holds a block the host made, and when Roc frees the
## last copy of it, `roc_dealloc` gets a pointer the host knows.
##
## Copies share the block. Nothing here changes it, slices it or reads it as
## text, so Roc has no reason to copy it. Two tokens are equal when their ids
## are.
##
## In `QtValue` nodes a token is an `Int` node with the id, whose `text` is the
## block: a message that is queued holds the token itself. Where the host
## copies nodes out of Roc's memory (hot reload), it sees the block's text and
## makes a new block for the id when it makes Roc nodes again.
Token := { id : U64, block : Str }.{

	## A new token for `id` of `kind` (1 is the only kind in the experiment).
	new! : U64, U64 => Token
	new! = |kind, number| { id: number, block: Host.token!(kind, number) }

	id : Token -> U64
	id = |token| token.id

	## Whether it holds a block: one that came from QML as a number doesn't.
	is_held : Token -> Bool
	is_held = |token| !token.block.is_empty()

	is_eq : Token, Token -> Bool
	is_eq = |a, b| a.id == b.id

	to_hash : Token, Hasher -> Hasher
	to_hash = |token, hasher| Hasher.write_u64(hasher, token.id)

	## The node a token is: see `encoder_for`. For types that wrap a token.
	to_node : Token -> QtValue.Node
	to_node = |token| QtValue.node(QtValue.kind_int, token.block, token.id.to_i64_wrap())

	from_node : QtValue.Node -> Token
	from_node = |n| { id: n.int.to_u64_wrap(), block: n.text }

	encoder_for : QtValue.Format -> (Token, List(QtValue.Node) -> Try(List(QtValue.Node), err))
	encoder_for = |_|
		|token, nodes| Ok(nodes.append(QtValue.node(QtValue.kind_int, token.block, token.id.to_i64_wrap())))

	parser_for : QtValue.Format -> (QtValue.Cursor -> Try({ value : Token, rest : QtValue.Cursor }, [InvalidQtValue]))
	parser_for = |_|
		|cursor| {
			n = QtValue.current(cursor)?
			if n.kind == QtValue.kind_int {
				Ok({ value: { id: n.int.to_u64_wrap(), block: n.text }, rest: QtValue.advance(cursor) })
			} else {
				Err(InvalidQtValue)
			}
		}
}

# A token without a block, as one that came from QML: enough to compare with.
expect {
	a : Token
	a = { id: 3, block: "" }
	b : Token
	b = { id: 3, block: "roc-qt:token:00000001:0000000000000003" }
	c : Token
	c = { id: 4, block: "" }
	a == b and a != c and !a.is_held() and b.is_held()
}

# In a record, and as the key of a dictionary.
expect {
	a : Token
	a = { id: 3, block: "" }
	b : Token
	b = { id: 3, block: "roc-qt:token:00000001:0000000000000003" }
	held = Dict.empty().insert(b, "three")
	{ title: "x", token: a } == { title: "x", token: b } and held.get(a) == Ok("three")
}

# As nodes: the id for QML, with the block as the node's text.
expect {
	b : Token
	b = { id: 3, block: "roc-qt:token:00000001:0000000000000003" }
	nodes = QtValue.encode({ token: b })
	parsed : Try({ token : Token }, _)
	parsed = QtValue.parse(nodes)
	nodes.get(2) == Ok(QtValue.node(QtValue.kind_int, "roc-qt:token:00000001:0000000000000003", 3)) and parsed.map_ok(|value| value.token.is_held()) == Ok(Bool.True)
}
