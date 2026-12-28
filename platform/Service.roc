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
	## message to `object`: `path`, then `tag({ answer, id })`.
	##
	## The work is the object's whose handler starts it, and so are its ids: two
	## objects can both use `1`. Starting the same `id` again stops that object's
	## work with it; `tell!` and `stop!` reach that object's. When the object
	## goes, or the one the answers go to, the work stops. At the start of the
	## app (`init!`), where no handler runs, it is the object the answers go to.
	start! : { service : Str, object : Str, path : List(QtValue.Node), tag : Str, id : U64, request : List(QtValue.Node) } => {}
	start! = |{ service, object, path, tag, id, request }| Service.start_host!(service, object, path, tag, id, request)

	## Give something to what was started: more input, for example.
	tell! : Str, U64, List(QtValue.Node) => {}

	## Stop it. No answer comes after this.
	stop! : Str, U64 => {}

	start_host! : Str, Str, List(QtValue.Node), Str, U64, List(QtValue.Node) => {}
}
