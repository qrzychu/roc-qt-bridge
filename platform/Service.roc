import QtValue

## What a platform module uses to reach a C++ service of the host
## (host/src/Service.h). Apps use the modules made with it, like `Clipboard`.
##
## A service has a name, and gets and gives `QtValue` nodes, so a new one needs
## no new host functions: a Roc module here, a C++ class there.
Service := [].{
	## Ask and wait for the answer.
	call! : Str, List(QtValue.Node) => List(QtValue.Node)

	## Start something that answers later, any number of times. Each answer is a
	## message to `object`: `path`, then `tag({ answer, id })`. Starting the same
	## `id` again stops the one before.
	start! : { service : Str, object : Str, path : List(QtValue.Node), tag : Str, id : U64, request : List(QtValue.Node) } => {}
	start! = |{ service, object, path, tag, id, request }| Service.start_host!(service, object, path, tag, id, request)

	## Give something to what was started: more input, for example.
	tell! : Str, U64, List(QtValue.Node) => {}

	## Stop it. No answer comes after this.
	stop! : Str, U64 => {}

	start_host! : Str, Str, List(QtValue.Node), Str, U64, List(QtValue.Node) => {}
}
