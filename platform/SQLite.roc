## Mock SQLite: runs any query, returns rows of text cells.
SQLite := [].{
	execute_host! : Str => Try(List(List(Str)), [WriteError(Str), Busy])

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
