import QtValue

## What of its argument a function reads, as the compiler describes the function
## (`Code`, reify fork), and whether that part of a value changed. This is how
## `QtObject.with_tracked` knows when to calculate again.
##
## `All` is the whole value, `Fields` some fields of a record.
Reads := [All, Fields(List({ name : Str, reads : Reads }))].{

	## The compiler gives the body of `f` with the functions it calls written
	## out. Its argument can only be used in two ways: a field is taken from it,
	## which is followed here, or anything else, which counts as all of it. So
	## what isn't understood makes this read more, never less.
	of : Code.Inlined(_state -> _props) -> Reads
	of = |code| {
		row = code.inline().root_row()
		# For each node the path of the field it is, if it is one.
		found = row.nodes.fold(
			{ paths: [], reads: Fields([]) },
			|{ paths, reads }, node| {
				args = node.args.keep_oks(|arg| Reads.path_of(paths, arg))
				match (node.op, args) {
					(Unwrap, [path]) => { paths: paths.append(Ok(path)), reads }
					(Field(name), [path]) => { paths: paths.append(Ok(path.append(name))), reads }
					_ => {
						paths: paths.append(Err(NotAField)),
						reads: node.op.regions().fold(args.fold(reads, Reads.add), |so_far, region| Reads.add_end(so_far, paths, region)),
					}
				}
			},
		)
		Reads.add_end(found.reads, found.paths, row.body)
	}

	path_of : List(Try(List(Str), [NotAField])), Code.Val -> Try(List(Str), [NotAField])
	path_of = |paths, val|
		match val {
			Param(_) => Ok([])
			Node(index) => paths.get(index.to_u64()) ?? Err(NotAField)
			_ => Err(NotAField)
		}

	## What the end of a region reads: the result of a function or a branch.
	add_end : Reads, List(Try(List(Str), [NotAField])), Code.Region -> Reads
	add_end = |reads, paths, region| {
		ends = match region.end {
			Value(vals) | Continue(vals) | Break(vals) => vals
			Jump({ args, .. }) => args
			Return(val) => [val]
			Branch(_) => []
		}
		ends.keep_oks(|val| Reads.path_of(paths, val)).fold(reads, Reads.add)
	}

	add : Reads, List(Str) -> Reads
	add = |reads, path|
		match (reads, path) {
			(All, _) | (_, []) => All
			(Fields(fields), [name, .. as rest]) =>
				if fields.any(|field| field.name == name) {
					Fields(
						fields.map(
							|field| if field.name == name {
								{ name, reads: Reads.add(field.reads, rest) }
							} else {
								field
							},
						),
					)
				} else {
					Fields(fields.append({ name, reads: Reads.add(Fields([]), rest) }))
				}
		}

	## `["country", "filter.text"]`, for tests. `[""]` is everything.
	names : Reads -> List(Str)
	names = |reads|
		match reads {
			All => [""]
			Fields(fields) =>
				fields.fold(
					[],
					|so_far, field| so_far.concat(
						Reads.names(field.reads).map(
							|name| if name == "" {
								field.name
							} else {
								"${field.name}.${name}"
							},
						),
					),
				)
		}

	## A walk over the parts of a value that are read, as the nodes `QtValue`
	## would make of them. The first one keeps them; later ones only compare.
	Walk : { mode : [Keep, Compare], nodes : List(QtValue.Node), pos : U64, same : Bool, found : U64, reads : Reads }

	a.Walkable : where [a.encoder_for : Reads.Format -> (a, Reads.Walk -> Try(Reads.Walk, []))]

	## What to compare with later.
	keep : Reads, a -> Reads.Walk where [a.Reads.Walkable]
	keep = |reads, value| Reads.run({ mode: Keep, nodes: [], pos: 0, same: Bool.True, found: 0, reads }, value)

	## Whether everything that is read is the same as in the value `kept` is of.
	unchanged : Reads, Reads.Walk, a -> Bool where [a.Reads.Walkable]
	unchanged = |reads, kept, value|
		kept.same and {
			walked = Reads.run({ ..kept, mode: Compare, pos: 0, reads }, value)
			walked.same and walked.pos == kept.nodes.len()
		}

	run : Reads.Walk, a -> Reads.Walk where [a.Reads.Walkable]
	run = |start, value| {
		Shape : a
		walk_shape = Shape.encoder_for(Reads.Format.Default)
		Ok(end) = walk_shape(value, start)
		end
	}

	put : Reads.Walk, QtValue.Node -> Reads.Walk
	put = |walked, node|
		match walked.mode {
			Keep => { ..walked, nodes: walked.nodes.append(node) }
			Compare =>
				if walked.same and walked.nodes.get(walked.pos) == Ok(node) {
					{ ..walked, pos: walked.pos + 1 }
				} else {
					{ ..walked, same: Bool.False }
				}
		}

	Format := [Default].{
		rename_field : Format, Str -> Str
		rename_field = |_, name| name

		encode_str : Str, Reads.Walk -> Try(Reads.Walk, _never_fails)
		encode_str = |value, walk| Ok(Reads.put(walk, QtValue.str(value)))

		encode_bool : Bool, Reads.Walk -> Try(Reads.Walk, _never_fails)
		encode_bool = |value, walk| Ok(Reads.put(walk, QtValue.bool(value)))

		encode_u8 : U8, Reads.Walk -> Try(Reads.Walk, _never_fails)
		encode_u8 = |value, walk| Ok(Reads.put(walk, QtValue.int(value.to_i64())))

		encode_i8 : I8, Reads.Walk -> Try(Reads.Walk, _never_fails)
		encode_i8 = |value, walk| Ok(Reads.put(walk, QtValue.int(value.to_i64())))

		encode_u16 : U16, Reads.Walk -> Try(Reads.Walk, _never_fails)
		encode_u16 = |value, walk| Ok(Reads.put(walk, QtValue.int(value.to_i64())))

		encode_i16 : I16, Reads.Walk -> Try(Reads.Walk, _never_fails)
		encode_i16 = |value, walk| Ok(Reads.put(walk, QtValue.int(value.to_i64())))

		encode_u32 : U32, Reads.Walk -> Try(Reads.Walk, _never_fails)
		encode_u32 = |value, walk| Ok(Reads.put(walk, QtValue.int(value.to_i64())))

		encode_i32 : I32, Reads.Walk -> Try(Reads.Walk, _never_fails)
		encode_i32 = |value, walk| Ok(Reads.put(walk, QtValue.int(value.to_i64())))

		encode_u64 : U64, Reads.Walk -> Try(Reads.Walk, _never_fails)
		encode_u64 = |value, walk| Ok(Reads.put(walk, QtValue.int(value.to_i64_wrap())))

		encode_i64 : I64, Reads.Walk -> Try(Reads.Walk, _never_fails)
		encode_i64 = |value, walk| Ok(Reads.put(walk, QtValue.int(value)))

		encode_f32 : F32, Reads.Walk -> Try(Reads.Walk, _never_fails)
		encode_f32 = |value, walk| Ok(Reads.put(walk, QtValue.float(value.to_f64())))

		encode_f64 : F64, Reads.Walk -> Try(Reads.Walk, _never_fails)
		encode_f64 = |value, walk| Ok(Reads.put(walk, QtValue.float(value)))

		encode_dec : Dec, Reads.Walk -> Try(Reads.Walk, _never_fails)
		encode_dec = |value, walk| Ok(Reads.put(walk, QtValue.str(value.to_str())))

		encode_null : Reads.Walk -> Try(Reads.Walk, _never_fails)
		encode_null = |walk| Ok(Reads.put(walk, QtValue.null))

		encode_list : Reads.Walk, U64, (Reads.Walk, (Reads.Walk, (Reads.Walk -> Try(Reads.Walk, err)) -> Try(Reads.Walk, err)) -> Try(Reads.Walk, err)) -> Try(Reads.Walk, err)
		encode_list = |walk, _, write_items| {
			inside = { ..Reads.put(walk, QtValue.list_start), reads: All }
			written = write_items(inside, |items, write_value| write_value(items))?
			Ok({ ..Reads.put(written, QtValue.end), reads: walk.reads })
		}

		encode_tuple : Reads.Walk, U64, (Reads.Walk, (Reads.Walk, (Reads.Walk -> Try(Reads.Walk, err)) -> Try(Reads.Walk, err)) -> Try(Reads.Walk, err)) -> Try(Reads.Walk, err)
		encode_tuple = |walk, count, write_items| Format.encode_list(walk, count, write_items)

		encode_record : Reads.Walk, U64, (Reads.Walk, (Reads.Walk, Str, (Reads.Walk -> Try(Reads.Walk, err)) -> Try(Reads.Walk, err)) -> Try(Reads.Walk, err)) -> Try(Reads.Walk, err)
		encode_record = |walk, _, write_fields|
			match walk.reads {
				All => {
					written = write_fields(
						Reads.put(walk, QtValue.record_start),
						|fields, name, write_value| write_value(Reads.put(fields, QtValue.field(name))),
					)?
					Ok(Reads.put(written, QtValue.end))
				}
				Fields(wanted) => {
					before = { ..Reads.put(walk, QtValue.record_start), found: 0 }
					written = write_fields(
						before,
						|fields, name, write_value|
							match wanted.find_first(|field| field.name == name) {
								Ok({ reads, .. }) => {
									value = write_value({ ..Reads.put(fields, QtValue.field(name)), reads })?
									Ok({ ..value, found: fields.found + 1, reads: walk.reads })
								}
								Err(_) => Ok(fields)
							},
					)?
					# A type with an encoder of its own can call its fields something
					# else. Then nothing is ever the same.
					ended = Reads.put(written, QtValue.end)
					Ok({ ..ended, same: ended.same and ended.found == wanted.len(), found: walk.found })
				}
			}

		encode_tag : Reads.Walk, Str, U64, (Reads.Walk, (Reads.Walk, (Reads.Walk -> Try(Reads.Walk, err)) -> Try(Reads.Walk, err)) -> Try(Reads.Walk, err)) -> Try(Reads.Walk, err)
		encode_tag = |walk, name, count, write_payloads| {
			inside = { ..Reads.put(walk, QtValue.tag(name, count)), reads: All }
			written = write_payloads(inside, |payloads, write_value| write_value(payloads))?
			Ok({ ..written, reads: walk.reads })
		}
	}
}

TestModel : {
	country : Str,
	months : U64,
	draft : Str,
	filter : { text : Str, limit : U64 },
	rows : List({ title : Str, done : Bool }),
	page : [Home, Edit({ id : U64, text : Str })],
	place : (U64, U64),
}

test_model : TestModel
test_model = { country: "DE", months: 3, draft: "", filter: { text: "", limit: 5 }, rows: [{ title: "a", done: Bool.True }], page: Edit({ id: 1, text: "x" }), place: (1, 2) }

found_in : Code.Inlined(TestModel -> _out) -> List(Str)
found_in = |code| Reads.names(Reads.of(code))

# A record pattern, and fields of fields.
expect found_in(|{ country, filter: { limit, .. }, .. }| { a: country, b: limit }) == ["country", "filter.limit"]

# In a function that takes the whole model, and one that it calls.
test_total : TestModel -> U64
test_total = |model| test_base(model) * model.months

test_base = |model| if model.country == "DE" {
	model.filter.limit
} else {
	0
}

expect found_in(|model| { total: test_total(model) }) == ["filter.limit", "months", "country"]

# Both branches, whatever the model is now.
expect found_in(
	|model| if model.months == 0 {
		model.country
	} else {
		model.draft
	},
) == ["months", "country", "draft"]

# A union, a tuple and a list count as a whole.
expect found_in(
	|model|
		match model.page {
			Edit({ id, .. }) => id
			Home => model.place.0
		},
) == ["page", "place"]

expect found_in(|model| model.rows.count_if(|row| row.done)) == ["rows"]

expect found_in(
	|model| {
		var $sum = 0
		for row in model.rows {
			if row.done {
				$sum = $sum + model.months
			}
		}
		$sum
	},
) == ["months", "rows"]

# Only what comes out counts.
expect found_in(
	|model| {
		_unused = model.draft
		other = { ..model, country: "" }
		other.months
	},
) == ["months"]

expect found_in(|_| 1.U64) == []

# Everything: the model is given back, put in something, shown, or used in a
# function that calls itself or one that is given to a function.
expect found_in(|model| model) == [""]

expect found_in(|model| [{ ..model, draft: "" }]).len() == 6

expect found_in(|model| (1.U64, model)) == [""]

expect found_in(|model| Str.inspect(model)) == [""]

expect found_in(
	|model| if model.months == 0 {
		test_model
	} else {
		model
	},
) == [""]

test_countdown : TestModel, U64 -> U64
test_countdown = |model, n| if n == 0 {
	model.filter.limit
} else {
	test_countdown(model, n - 1) + test_countdown(model, n / 2)
}

expect found_in(|model| test_countdown(model, model.months)) == [""]

# What is compared. `unchanged` after a change of `test_model`:
same_after : Code.Inlined(TestModel -> _out), TestModel -> Bool
same_after = |code, after| {
	reads = Reads.of(code)
	Reads.unchanged(reads, Reads.keep(reads, test_model), after)
}

test_after : TestModel -> List(Bool)
test_after = |after| [
	same_after(|{ country, months, .. }| (country, months), after),
	same_after(|model| model.filter.text, after),
	same_after(|model| model.rows.len(), after),
	same_after(|model| model.page, after),
	same_after(|model| Str.inspect(model), after),
]

expect test_after(test_model) == [True, True, True, True, True]
expect test_after({ ..test_model, draft: "a" }) == [True, True, True, True, False]
expect test_after({ ..test_model, months: 4 }) == [False, True, True, True, False]
expect test_after({ ..test_model, filter: { text: "", limit: 6 } }) == [True, True, True, True, False]
expect test_after({ ..test_model, filter: { text: "a", limit: 5 } }) == [True, False, True, True, False]
expect test_after({ ..test_model, rows: [{ title: "a", done: Bool.False }] }) == [True, True, False, True, False]
expect test_after({ ..test_model, rows: [] }) == [True, True, False, True, False]
expect test_after({ ..test_model, rows: test_model.rows.concat(test_model.rows) }) == [True, True, False, True, False]
expect test_after({ ..test_model, page: Edit({ id: 1, text: "y" }) }) == [True, True, True, False, False]
expect test_after({ ..test_model, page: Home }) == [True, True, True, False, False]

# A type that writes its fields under other names can't be compared by field:
# it is never the same.
TestRenamed := { cents : I64 }.{
	encoder_for : Reads.Format -> (TestRenamed, Reads.Walk -> Try(Reads.Walk, err))
	encoder_for = |_| |{ cents }, walk| Reads.Format.encode_record(walk, 1, |fields, write| write(fields, "c", |value| Reads.Format.encode_i64(cents, value)))
}

expect {
	model = { price: TestRenamed.({ cents: 1 }) }
	by_field = Fields([{ name: "price", reads: Fields([{ name: "cents", reads: All }]) }])
	whole = Fields([{ name: "price", reads: All }])
	!Reads.unchanged(by_field, Reads.keep(by_field, model), model) and Reads.unchanged(whole, Reads.keep(whole, model), model)
}
