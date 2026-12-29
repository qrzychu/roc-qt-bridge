import QtValue
import Slots

## SQLite databases. A `file` is a path, relative to the app's folder or
## absolute, or a `file:` URL as QML's dialogs give it. Such a file is opened
## read-only. `""` is the app's own database, `roc_qt.sqlite`.
SQLite := [].{
	## A cell. A blob is its bytes in hexadecimal.
	Value : [Null, Int(I64), Real(F64), Text(Str), Blob(Str)]

	## `params` are bound to `?1`, `?2`, .... At most `limit` rows come back,
	## after leaving out the first `skip`; 0 is no limit.
	Query : { file : Str, sql : Str, params : List(SQLite.Value), skip : U64, limit : U64 }

	## `more`: there are rows after these. `ms`: how long it took.
	Rows : { columns : List(Str), rows : List(List(SQLite.Value)), more : Bool, ms : U64 }

	## Run a query and wait for it; nothing else happens meanwhile, so this is
	## for quick ones.
	query! : SQLite.Query => Try(SQLite.Rows, [QueryFailed(Str), ..others])
	query! = |{ file, sql, params, skip, limit }| {
		parsed : Try([Rows(SQLite.Rows), Failed(Str)], [InvalidQtValue])
		parsed = QtValue.parse(SQLite.query_host!(file, sql, QtValue.encode(params), skip, limit))
		match parsed {
			Ok(Rows(rows)) => Ok(rows)
			Ok(Failed(message)) => Err(QueryFailed(message))
			Err(_) => Err(QueryFailed("unexpected answer from the host"))
		}
	}

	## Run a query in the background. The answer is a message, so the object at
	## `address` needs a slot
	## `QueryDone({ id : U64, answer : [Rows(SQLite.Rows), Failed(Str)] })`.
	## A query of this object with an `id` that is still running replaces that one.
	start! : Slots.Address([QueryDone({ id : U64, answer : [Rows(SQLite.Rows), Failed(Str)] }), ..others], _), U64, SQLite.Query => {}
	start! = |address, id, { file, sql, params, skip, limit }|
		SQLite.start_host!(address.object, address.path, id, file, sql, QtValue.encode(params), skip, limit)

	## Stop a background query; no answer comes.
	cancel! : U64 => {}

	query_host! : Str, Str, List(QtValue.Node), U64, U64 => List(QtValue.Node)

	start_host! : Str, List(QtValue.Node), U64, Str, Str, List(QtValue.Node), U64, U64 => {}

	execute_host! : Str => Try(List(List(Str)), [WriteError(Str), Busy])

	## Run any statement on the app's own database; every cell comes back as
	## text. Put values in with `query!` and `params`, not into the text.
	##
	## Re-tags the host's closed error union so it can join the slot's
	## accumulated error union (host-boundary unions can't widen).
	execute! : Str => Try(List(List(Str)), [WriteError(Str), Busy, ..others])
	execute! = |query|
		match SQLite.execute_host!(query) {
			Ok(rows) => Ok(rows)
			Err(WriteError(message)) => Err(WriteError(message))
			Err(Busy) => Err(Busy)
		}
}
