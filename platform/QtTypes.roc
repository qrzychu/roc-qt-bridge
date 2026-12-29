import QtList
import Slots

## An object's slot, signal and prop types as JSON, made at compile time from
## the compiler's own description of the app's types (`Code.ty_of`, reify fork).
## No example value is involved, so a list that starts empty still has its
## row type and a signal that was never sent still has its payloads. It is what
## `host/src/DocsProbe.cpp` read from `roc docs` on `main`.
##
##     {"object":"Todos","slots":[{"name":"Toggle","payloads":[TYPE]}],
##      "signals":[{"name":"Saved","payloads":[TYPE]}],
##      "props":[{"name":"items","part":0,"type":TYPE}]}
##
## A prop of `with_setters_for` has `"writable":true`; `part` counts the
## records the props are made of (`with_computed` adds one).
##
## TYPE is `{"k":"int"}`, `"float"` (also `Dec`), `"bool"`, `"str"`,
## `{"k":"list","of":TYPE}` (also a `QtList`, and `QtObject.shown`),
## `{"k":"record","name":"Todo","fields":[...]}`,
## `{"k":"tags","name":"","tags":[...]}`, `{"k":"object","slots":"Poke,Rename"}`
## (a `Slots.Address`; the host makes it the object's kind) or `{"k":"other"}`.
## `name` is the nominal type's name without its module, or `""`.
QtTypes := [].{
	## `warnings`: what the host logs when the object starts (`allows_handles_in_lists`).
	describe : Str, { slots : Code.Ty, signals : Code.Ty, props : Code.Ty }, List(Str) -> Str
	describe = |object, { slots, signals, props }, warnings|
		Str.join_with(["{\"object\":", quote(object), ",\"slots\":", variants(slots), ",\"signals\":", variants(signals), ",\"props\":", array(props_of(props)), ",\"warnings\":", array(warnings.map(quote)), "}"], "")

	## Where a strong handle (`Slots.Owned`) is in a `List`, `Dict`, `Set` or
	## `Box`, at any depth, in the state of `object`. Dropping a row of a plain
	## list can leave it in the list's block (a "seamless slice"), so its object
	## lives on; `QtList` and `QtCache` free a row at once. One message for
	## each field of the state, as `roc-qt` on `main` gives them.
	handles_in_lists : Str, Code.Ty -> List(Str)
	handles_in_lists = |object, state|
		QtTypes.find_handles(state, object, "", Bool.False).fold([], |found, problem| if found.contains(problem) { found } else { found.append(problem) })

	## `path`: the field of the state; `holder`: the outermost of those types
	## around it, "" while there is none; `direct`: the handle is its only item.
	find_handles : Code.Ty, Str, Str, Bool -> List(Str)
	find_handles = |ty, path, holder, direct| {
		inside = |each, in_holder, in_direct| QtTypes.find_handles(each, path, in_holder, in_direct)
		match ty {
			Named("Slots.Owned", _, _) =>
				if holder == "" {
					[]
				} else {
					what = if direct { "Owned(...)" } else { "... Owned(...) ..." }
					["${path} is a ${holder}(${what}): keep handles in a QtList or QtCache, where removing frees them at once"]
				}
			# Their rows are freed when removed: what is in them, as if it were not.
			Named("QtList", args, _) | Named("QtCache", args, _) => args.join_map(|arg| inside(arg, holder, Bool.False))
			Named(_, _, backing) => inside(backing, holder, direct)
			ListOf(item) => inside(item, if holder == "" { "List" } else { holder }, holder == "")
			Abstract(name, _, args) if name == "Dict" or name == "Set" or name == "Box" =>
				args.join_map(|arg| inside(arg, if holder == "" { name } else { holder }, holder == "" and args.len() == 1))
			Abstract(_, _, args) => args.join_map(|arg| inside(arg, holder, Bool.False))
			Record(fields) => fields.join_map(|field| QtTypes.find_handles(field.ty, if holder == "" { "${path}.${field.name}" } else { path }, holder, Bool.False))
			TagUnion(tags) => tags.join_map(|tag| tag.payloads.join_map(|payload| inside(payload, holder, Bool.False)))
			Tuple(parts) => parts.join_map(|part| inside(part, holder, Bool.False))
			_ => []
		}
	}

	## The tags of a slot or signal union; `[]` for anything else.
	variants : Code.Ty -> Str
	variants = |ty|
		match ty {
			Named(_, _, backing) => variants(backing)
			TagUnion(tags) => tags_json(tags)
			_ => "[]"
		}

	## The props, one record or more. `with_computed` adds to them as
	## `(props, more)`, `with_setters_for` as `(props, Writable(fields))`. An
	## object made with `create` has `Whole(state)`, the state's fields, but
	## only until something adds props: in a tuple it has none.
	props_of : Code.Ty -> List(Str)
	props_of = |ty| QtTypes.parts_of(ty, { fields: [], part: 0 }, Bool.False).fields

	parts_of : Code.Ty, { fields : List(Str), part : U64 }, Bool -> { fields : List(Str), part : U64 }
	parts_of = |ty, so_far, writable|
		match ty {
			Tuple(parts) => parts.fold(so_far, |done, part| if QtTypes.is_marker(part, "Whole") { done } else { QtTypes.parts_of(part, done, Bool.False) })
			Named(name, [inner], _) if QtTypes.short_name(name) == "Whole" or QtTypes.short_name(name) == "Writable" =>
				QtTypes.parts_of(inner, so_far, QtTypes.short_name(name) == "Writable")
			Named(_, _, backing) => QtTypes.parts_of(backing, so_far, writable)
			Record(fields) => {
				fields: so_far.fields.concat(fields.map(|field| QtTypes.prop_json(field, so_far.part, writable))),
				part: so_far.part + 1,
			}
			_ => so_far
		}

	is_marker : Code.Ty, Str -> Bool
	is_marker = |ty, marker|
		match ty {
			Named(name, [_], _) => QtTypes.short_name(name) == marker
			_ => Bool.False
		}

	prop_json = |field, part, writable|
		Str.join_with(["{\"name\":", quote(field.name), ",\"part\":", part.to_str(), if writable { ",\"writable\":true" } else { "" }, ",\"type\":", type_json(field.ty), "}"], "")

	type_json : Code.Ty -> Str
	type_json = |ty| named_json("", ty)

	named_json : Str, Code.Ty -> Str
	named_json = |name, ty|
		match ty {
			I8 | U8 | I16 | U16 | I32 | U32 | I64 | U64 | I128 | U128 => "{\"k\":\"int\"}"
			F32 | F64 | Dec => "{\"k\":\"float\"}"
			Bool => "{\"k\":\"bool\"}"
			Str => "{\"k\":\"str\"}"
			ListOf(item) => list_json(item)
			Record(fields) => Str.join_with(["{\"k\":\"record\",\"name\":", quote(name), ",\"fields\":", fields_json(fields), "}"], "")
			TagUnion(tags) => Str.join_with(["{\"k\":\"tags\",\"name\":", quote(name), ",\"tags\":", tags_json(tags), "}"], "")
			Named(nominal, args, backing) => QtTypes.nominal_json(nominal, args, backing)
			_ => "{\"k\":\"other\"}"
		}

	## The platform's own types are what they are to QML; the app's types by
	## their contents, with their name.
	nominal_json : Str, List(Code.Ty), Code.Ty -> Str
	nominal_json = |nominal, args, backing|
		match (nominal, args) {
			("QtList", [row]) => list_json(row)
			("QtObject.Shown", [_, shown]) => list_json(shown)
			("Slots.Address", [msg, _]) => Str.join_with(["{\"k\":\"object\",\"slots\":", quote(QtTypes.signature(msg)), "}"], "")
			_ if QtTypes.is_platform(nominal) or !args.is_empty() => "{\"k\":\"other\"}"
			_ => named_json(QtTypes.row_name(nominal), backing)
		}

	list_json = |item| Str.join_with(["{\"k\":\"list\",\"of\":", type_json(item), "}"], "")

	## The tag names of a union, in name order as `Code.Ty` gives them, as the host matches them with an
	## object's slots.
	signature : Code.Ty -> Str
	signature = |ty|
		match ty {
			Named(_, _, backing) => QtTypes.signature(backing)
			TagUnion(tags) => Str.join_with(tags.map(|tag| tag.name), ",")
			_ => ""
		}

	## A type of the platform (`Token`, `QtDateTime`, `Slots.Owned`, ...) or of
	## Roc (`Builtin.Try`).
	## The compiler names them by their module (`Slots.Owned`), or as the
	## module itself (`Token`), as it names a type of main.roc (`Todo`).
	is_platform : Str -> Bool
	is_platform = |nominal| {
		owner = (nominal.split_first(".") ?? { before: nominal, after: "" }).before
		owner == "Builtin" or QtTypes.platform_modules.contains(owner)
	}

	platform_modules : List(Str)
	platform_modules = ["Bridge", "Clipboard", "Devices", "Drawing", "Entity", "Files", "Host", "Http", "Logger", "Motion", "Pty", "QApp", "QtBytes", "QtCache", "QtDateTime", "QtList", "QtObject", "QtTypes", "QtValue", "QtView", "QtWords", "Reads", "SQLite", "Service", "Slots", "Taskbar", "Tcp", "Telemetry", "Text", "Token", "Translations", "WindowFrame"]

	## A record from one of the app's other modules (`Other.Row`) keeps no
	## name, as with the stock version's probe: QML's row types are then named
	## after the prop.
	row_name : Str -> Str
	row_name = |nominal| if nominal.contains(".") { "" } else { nominal }

	tags_json : List({ name : Str, payloads : List(Code.Ty) }) -> Str
	tags_json = |tags|
		array(tags.map(|tag| Str.join_with(["{\"name\":", quote(tag.name), ",\"payloads\":", array(tag.payloads.map(type_json)), "}"], "")))

	fields_json = |fields| array(fields.map(|field| Str.join_with(["{\"name\":", quote(field.name), ",\"type\":", type_json(field.ty), "}"], "")))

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

# Strong handles: in a plain List, a Dict, a record in a List; not in a QtList,
# nor by themselves.
TestState : { items : List(Slots.Owned([Poke], [NoSignals])), pairs : List({ item : Slots.Owned([Poke], [NoSignals]), name : Str }), by_name : Dict(Str, Slots.Owned([Poke], [NoSignals])), kept : QtList({ item : Slots.Owned([Poke], [NoSignals]) }), one : Slots.Owned([Poke], [NoSignals]), count : U64 }

test_state_proxy : Code.Proxy(TestState)
test_state_proxy = Code.proxy()

expect QtTypes.handles_in_lists("Board", Code.ty_of(test_state_proxy)) == [
	"Board.by_name is a Dict(... Owned(...) ...): keep handles in a QtList or QtCache, where removing frees them at once",
	"Board.items is a List(Owned(...)): keep handles in a QtList or QtCache, where removing frees them at once",
	"Board.pairs is a List(... Owned(...) ...): keep handles in a QtList or QtCache, where removing frees them at once",
]
