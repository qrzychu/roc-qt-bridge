import QtValue

## Host functions that are not tied to one object.
Host := [].{

	## Queue a slot call: object name and message (`Update(Inc)` as nodes).
	## The host hands the nodes back to Roc untouched when the call runs.
	post! : Str, List(QtValue.Node) => {}

	wait! : U64 => {}

	## EXPERIMENT: a block for `Token` (kind, id); the host hears when Roc frees it.
	token! : U64, U64 => List(U8)

	## EXPERIMENT: 0 the ids that have a block, 1 the blocks, 2 the ids whose last block went.
	token_stat! : U64 => U64
}
