## Per-object logger handed to every slot through the context record.
Logger := { object : Str }.{
	for_object : Str -> Logger
	for_object = |object| { object: object }

	log_error! : Logger, Str => {}
}
