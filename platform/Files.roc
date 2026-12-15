## Files on disk. A path is relative to the app's folder or absolute, or a
## `file:` URL as QML's dialogs give it.
Files := [].{
	write! : Str, Str => Try({}, [WriteFailed(Str), ..others])
	write! = |path, text| {
		problem = Files.write_host!(path, text)
		if problem.is_empty() Ok({}) else Err(WriteFailed(problem))
	}

	## `""` if it worked, else what went wrong.
	write_host! : Str, Str => Str
}
