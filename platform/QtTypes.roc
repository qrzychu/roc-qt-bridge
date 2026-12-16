## An object's slot, signal and prop types as JSON, made at compile time from
## the compiler's own description of the app's types (`Code.ty_of`, reify fork).
## No example value is involved, so a list that starts empty still has its
## row type and a signal that was never sent still has its payloads.
##
##     {"object":"Todos","slots":[{"name":"Toggle","payloads":[TYPE]}],
##      "signals":[{"name":"Saved","payloads":[TYPE]}],
##      "props":[{"name":"items","type":TYPE}]}
##
## TYPE is `{"k":"int"}`, `"float"` (also `Dec`), `"bool"`, `"str"`,
## `{"k":"list","of":TYPE}`, `{"k":"record","name":"Todo","fields":[...]}`,
## `{"k":"tags","name":"","tags":[...]}` or `{"k":"other"}`. `name` is the
## nominal type's name without its module, or `""`.
QtTypes := [].{
	describe : Str, { slots : Code.Ty, signals : Code.Ty, props : Code.Ty } -> Str
	describe = |object, { slots, signals, props }|
		Str.join_with(["{\"object\":", quote(object), ",\"slots\":", variants(slots), ",\"signals\":", variants(signals), ",\"props\":", array(props_of(props)), "}"], "")

	## The tags of a slot or signal union; `[]` for anything else.
	variants : Code.Ty -> Str
	variants = |ty|
		match ty {
			Named(_, _, backing) => variants(backing)
			TagUnion(tags) => tags_json(tags)
			_ => "[]"
		}

	## The fields of the props record. `with_computed` adds to it as `(props, more)`.
	props_of : Code.Ty -> List(Str)
	props_of = |ty|
		match ty {
			Named(_, _, backing) => props_of(backing)
			Record(fields) => fields.map(field_json)
			Tuple(parts) => parts.fold([], |fields, part| fields.concat(props_of(part)))
			_ => []
		}

	type_json : Code.Ty -> Str
	type_json = |ty| named_json("", ty)

	named_json : Str, Code.Ty -> Str
	named_json = |name, ty|
		match ty {
			I8 | U8 | I16 | U16 | I32 | U32 | I64 | U64 | I128 | U128 => "{\"k\":\"int\"}"
			F32 | F64 | Dec => "{\"k\":\"float\"}"
			Bool => "{\"k\":\"bool\"}"
			Str => "{\"k\":\"str\"}"
			ListOf(item) => Str.join_with(["{\"k\":\"list\",\"of\":", type_json(item), "}"], "")
			Record(fields) => Str.join_with(["{\"k\":\"record\",\"name\":", quote(name), ",\"fields\":", fields_json(fields), "}"], "")
			TagUnion(tags) => Str.join_with(["{\"k\":\"tags\",\"name\":", quote(name), ",\"tags\":", tags_json(tags), "}"], "")
			Named(nominal, _, backing) => named_json(short_name(nominal), backing)
			_ => "{\"k\":\"other\"}"
		}

	tags_json : List({ name : Str, payloads : List(Code.Ty) }) -> Str
	tags_json = |tags|
		array(tags.map(|tag| Str.join_with(["{\"name\":", quote(tag.name), ",\"payloads\":", array(tag.payloads.map(type_json)), "}"], "")))

	fields_json = |fields| array(fields.map(field_json))

	field_json = |field| Str.join_with(["{\"name\":", quote(field.name), ",\"type\":", type_json(field.ty), "}"], "")

	array : List(Str) -> Str
	array = |items| Str.join_with(["[", Str.join_with(items, ","), "]"], "")

	## `main.Todo` and `Store.Id` are `Todo` and `Id` to QML.
	short_name : Str -> Str
	short_name = |name| (name.split_last(".") ?? { before: "", after: name }).after

	quote : Str -> Str
	quote = |text| Str.join_with(["\"", text.replace_each("\\", "\\\\").replace_each("\"", "\\\""), "\""], "")
}

Filter := [All, Done(Bool)]

Row := { title : Str, price : Dec, filter : Filter, pair : (U8, U8) }

row_proxy : Code.Proxy(List(Row))
row_proxy = Code.proxy()

signals_proxy : Code.Proxy([Saved({ count : U64 }), Cleared])
signals_proxy = Code.proxy()

expect QtTypes.type_json(Code.ty_of(row_proxy)) == "{\"k\":\"list\",\"of\":{\"k\":\"record\",\"name\":\"Row\",\"fields\":[{\"name\":\"filter\",\"type\":{\"k\":\"tags\",\"name\":\"Filter\",\"tags\":[{\"name\":\"All\",\"payloads\":[]},{\"name\":\"Done\",\"payloads\":[{\"k\":\"bool\"}]}]}},{\"name\":\"pair\",\"type\":{\"k\":\"other\"}},{\"name\":\"price\",\"type\":{\"k\":\"float\"}},{\"name\":\"title\",\"type\":{\"k\":\"str\"}}]}}"

expect QtTypes.variants(Code.ty_of(signals_proxy)) == "[{\"name\":\"Cleared\",\"payloads\":[]},{\"name\":\"Saved\",\"payloads\":[{\"k\":\"record\",\"name\":\"\",\"fields\":[{\"name\":\"count\",\"type\":{\"k\":\"int\"}}]}]}]"

props_proxy : Code.Proxy((({ draft : Str }, { total : I64 }), { rows : List(Row) }))
props_proxy = Code.proxy()

expect QtTypes.props_of(Code.ty_of(props_proxy)).len() == 3
