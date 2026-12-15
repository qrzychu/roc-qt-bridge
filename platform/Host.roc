import QtValue

## Host functions that are not tied to one object.
Host := [].{

	## Queue a slot call: object name and message (`Update(Inc)` as nodes).
	## The host hands the nodes back to Roc untouched when the call runs.
	post! : Str, List(QtValue.Node) => {}

	wait! : U64 => {}
}
