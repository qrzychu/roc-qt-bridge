import Host
import QtValue

## EXPERIMENT (branch tokens-research, see ideas/tokens.md). A value the host
## hears the end of: it holds a block the host made, and when Roc frees the
## last copy of it, `roc_dealloc` gets a pointer the host knows.
##
## The block is a `List(U8)` of one element that the host made in an address
## range of its own (`roc::tokens::mint`), so `roc_dealloc` tells it from any
## other free with a compare. `[]` is no block: a token that came from QML as a
## number.
##
## Copies share the block. Nothing here changes it, appends to it or slices
## it, so Roc has no reason to copy it. Two tokens are equal when their ids
## are.
##
## In `QtValue` nodes a token is a `Token` node: the id, and the block. QML
## sees the id. A message that is queued holds the token itself. Where the host
## copies nodes out of Roc's memory (hot reload), it knows the block by its
## address and makes a new block for the id when it makes Roc nodes again.
Token := { id : U64, block : List(U8) }.{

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
	to_node = |token| Token(token.id, token.block)

	## A `Token` node, or an `Int` (a token from QML, without a block).
	from_node : QtValue.Node -> Try(Token, [NotAToken])
	from_node = |n|
		match n {
			Token(number, block) => Ok({ id: number, block })
			Int(number) => Ok({ id: number.to_u64_wrap(), block: [] })
			_ => Err(NotAToken)
		}

	encoder_for : QtValue.Format -> (Token, List(QtValue.Node) -> Try(List(QtValue.Node), err))
	encoder_for = |_|
		|token, nodes| Ok(nodes.append(Token(token.id, token.block)))

	parser_for : QtValue.Format -> (QtValue.Cursor -> Try({ value : Token, rest : QtValue.Cursor }, [InvalidQtValue]))
	parser_for = |_|
		|cursor|
			match Token.from_node(QtValue.current(cursor)?) {
				Ok(token) => Ok({ value: token, rest: QtValue.advance(cursor) })
				Err(NotAToken) => Err(InvalidQtValue)
			}
}

# A token without a block, as one that came from QML: enough to compare with.
expect {
	a : Token
	a = { id: 3, block: [] }
	b : Token
	b = { id: 3, block: [84] }
	c : Token
	c = { id: 4, block: [] }
	a == b and a != c and !a.is_held() and b.is_held()
}

# In a record, and as the key of a dictionary.
expect {
	a : Token
	a = { id: 3, block: [] }
	b : Token
	b = { id: 3, block: [84] }
	held = Dict.empty().insert(b, "three")
	{ title: "x", token: a } == { title: "x", token: b } and held.get(a) == Ok("three")
}

# As nodes: the id for QML, and the block.
expect {
	b : Token
	b = { id: 3, block: [84] }
	nodes = QtValue.encode({ token: b })
	parsed : Try({ token : Token }, _)
	parsed = QtValue.parse(nodes)
	nodes.get(2) == Ok(Token(3, [84])) and parsed.map_ok(|value| value.token.is_held()) == Ok(Bool.True)
}
