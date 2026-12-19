app [main] { pf: platform "../../platform/main.roc" }

import pf.QtCache
import pf.QtObject
import pf.QApp

# A table of 10,000 people that QML shows filtered, sorted and one page at a
# time. The state has them in a `QtCache`, by id and in no order. What QML sees
# is a view of it: the platform keeps the order of the rows from call to call,
# so a call that changes one person moves that one row, and QML hears only of
# the rows of its page.

people_object = QtObject.address(People)

Person : { id : U64, name : Str, city : Str, age : U64, score : I64 }

Model : {
	people : QtCache(U64, Person),
	search : Str,
	column : Str,
	descending : Bool,
	page : U64,
	page_size : U64,
	selected : I64,
	live : Bool,
	ticks : U64,
	made : U64,
}

Slot : [
	SetSearch(Str),
	SortBy(Str),
	SetPage(I64),
	SetPageSize(U64),
	Select(I64),
	Rename(U64, Str),
	Move(U64, Str),
	Add,
	Remove(U64),
	SetLive(Bool),
	Tick,
	Reload,
	Fill(U64),
]

firsts = ["Ada", "Ben", "Cleo", "Dan", "Eve", "Finn", "Gus", "Hana", "Ivo", "Jade", "Kai", "Lena", "Max", "Nora", "Otto", "Pia", "Quin", "Rosa", "Sam", "Tess", "Uma", "Vito", "Wren", "Xena", "Yuri", "Zoe"]

lasts = ["Abbot", "Baker", "Clark", "Dunn", "Evans", "Frost", "Grant", "Hale", "Irwin", "Jones", "Kent", "Lowe", "Marsh", "Nash", "Owens", "Price", "Quill", "Reed", "Stone", "Tate"]

cities = ["Aarhus", "Bergen", "Cork", "Delft", "Essen", "Faro", "Graz", "Hull", "Ivrea", "Jena", "Kiel", "Lund"]

## Person `id`, the same every time: 520 names, and a number behind the name from
## the 521st on.
person : U64 -> Person
person = |id| {
	first = firsts.get(id % 26) ?? ""
	last = lasts.get((id // 26) % 20) ?? ""
	round = id // 520
	{
		id,
		name: if round == 0 { "${first} ${last}" } else { "${first} ${last} ${(round + 1).to_str()}" },
		city: cities.get((id * 7) % 12) ?? "",
		age: 18 + (id * 37) % 60,
		score: ((id * 7919) % 1000).to_i64_wrap(),
	}
}

people : U64 -> List(Person)
people = |count| {
	var $all = List.with_capacity(count)
	var $id = 0
	while $id < count {
		$all = $all.append(person($id))
		$id = $id + 1
	}
	$all
}

initial : Model
initial = {
	people: QtCache.from_list(people(10000), |p| p.id),
	search: "",
	column: "name",
	descending: Bool.False,
	page: 0,
	page_size: 20,
	selected: -1,
	live: Bool.False,
	ticks: 0,
	made: 10000,
}

## A number that looks random, from one that counts up.
dice : U64 -> U64
dice = |n| (n.times_wrap(6364136223846793005).plus_wrap(1442695040888963407)) // 4294967296

## Ten people get another score, as a feed of live data would give them.
tick : Model -> Model
tick = |model| {
	{ people: all, search, column, descending, page, page_size, selected, live, ticks, made } = model
	var $people = all
	var $n = 0
	while $n < 10 {
		roll = dice(ticks * 10 + $n)
		# The first of them is the next person by id.
		id = if $n == 0 { ticks % made } else { roll % made }
		$people = $people.update(id, |p| { ..p, score: ((roll // 65536) % 1000).to_i64_wrap() })
		$n = $n + 1
	}
	{ people: $people, search, column, descending, page, page_size, selected, live, ticks: ticks + 1, made }
}

## The list as a server would send it again: all people, of whom a few have
## changed, one is gone and one is new.
fresh : Model -> List(Person)
fresh = |model|
	model.people.rows()
		.drop_if(|p| p.id == 3)
		.map(|p| if p.id % 2500 == 1 { { ..p, city: "Zug" } } else { p })
		.append({ ..person(model.made), name: "Aaron Aardvark" })

## A pure function: a `QtCache` needs no handler to be changed.
update : Model, Slot -> Model
update = |model, slot| {
	{ people: all, search, column, descending, page, page_size, selected, live, ticks, made } = model
	match slot {
		SetSearch(text) => { people: all, search: text, column, descending, page: 0, page_size, selected, live, ticks, made }
		# The same column again turns the order around.
		SortBy(name) => { people: all, search, column: name, descending: name == column and !descending, page: 0, page_size, selected, live, ticks, made }
		SetPage(number) => { people: all, search, column, descending, page: if number < 0 { 0 } else { number.to_u64_wrap() }, page_size, selected, live, ticks, made }
		SetPageSize(size) => { people: all, search, column, descending, page: 0, page_size: size, selected, live, ticks, made }
		Select(id) => { people: all, search, column, descending, page, page_size, selected: id, live, ticks, made }
		Rename(id, name) => { people: all.update(id, |p| { ..p, name }), search, column, descending, page, page_size, selected, live, ticks, made }
		Move(id, city) => { people: all.update(id, |p| { ..p, city }), search, column, descending, page, page_size, selected, live, ticks, made }
		Add => { people: all.insert(made, { ..person(made), name: "Aaron Aardvark" }), search, column, descending, page, page_size, selected, live, ticks, made: made + 1 }
		Remove(id) => { people: all.remove(id), search, column, descending, page, page_size, selected: if selected == id.to_i64_wrap() { -1 } else { selected }, live, ticks, made }
		SetLive(on) => { people: all, search, column, descending, page, page_size, selected, live: on, ticks, made }
		Tick => tick({ people: all, search, column, descending, page, page_size, selected, live, ticks, made })
		Reload => {
			rows = fresh({ people: all, search, column, descending, page, page_size, selected, live, ticks, made })
			{ people: all.load(rows, |p| p.id), search, column, descending, page, page_size, selected, live, ticks, made: made + 1 }
		}
		Fill(count) => { people: all.load(people(count), |p| p.id), search, column, descending, page: 0, page_size, selected: -1, live, ticks, made: count }
	}
}

## What a person is sorted by, for the column the user clicked.
sort_key : Person, Str -> QtCache.SortKey
sort_key = |p, column|
	match column {
		"city" => Text(p.city)
		"age" => Nat(p.age)
		"score" => Int(p.score)
		"id" => Nat(p.id)
		_ => Text(p.name)
	}

## Whether a person has the text in the name or the city, capital or not.
matches : Person, Str -> Bool
matches = |p, text| text.is_empty() or p.name.with_ascii_lowercased().contains(text) or p.city.with_ascii_lowercased().contains(text)

# `with_owned_slots`: nothing but the handler holds the state, so the cache is
# changed where it is. The view names what the filter and the order depend on
# (`filter_with`, `sort_with`): when one of those is another value, all rows
# are filtered and sorted again. Any other call costs what it changes.
qt_people = QtObject.create(people_object, "/people")
	.with_public_props(
		|model| {
			search: model.search,
			column: model.column,
			descending: model.descending,
			pageSize: model.page_size,
			selected: model.selected,
			live: model.live,
			count: model.people.len(),
			updates: model.ticks,
		},
	)
	.with_view(
		|model|
			model.people.view()
				.filter_with(model.search.with_ascii_lowercased(), matches)
				.sort_with(model.column, sort_key)
				.descending(model.descending)
				.page(model.page, model.page_size)
				.map(|p| p),
		|rows, info| { rows, total: info.total, page: info.page, pages: info.pages },
	)
	.with_owned_slots(|{ state, .. }, slot| Ok((update(state, slot), [])))

main = |{}|
	QApp.new({})
		.register(qt_people.init(QtSingleton(initial)))
		.load_qml("qml/Main.qml")
		.handle_errors(
			|{ logger, .. }, err|
				match err {
					BadMessage(text) => logger.log_error!("bad message ${text}")
				},
		)
		.run()

small : Model
small = { ..initial, people: QtCache.from_list(people(30), |p| p.id), made: 30 }

shown = |model|
	model.people.view()
		.filter_with(model.search.with_ascii_lowercased(), matches)
		.sort_with(model.column, sort_key)
		.descending(model.descending)
		.page(model.page, 3)
		.map(|p| p.name)

names = |model| {
	view = shown(model)
	QtCache.View.shown_rows(view, QtCache.View.begin(view))
}

expect person(0) == { id: 0, name: "Ada Abbot", city: "Aarhus", age: 18, score: 0 }
expect person(521).name == "Ben Abbot 2"
expect names(small) == ["Ada Abbot", "Ada Baker", "Ben Abbot"]
expect names(small |> update(SortBy("name"))) == ["Zoe Abbot", "Yuri Abbot", "Xena Abbot"]
expect names(small |> update(SortBy("age"))) == ["Ada Abbot", "Nora Abbot", "Ada Baker"]
expect names(small |> update(SetSearch("BAK"))) == ["Ada Baker", "Ben Baker", "Cleo Baker"]
expect names(small |> update(SetSearch("bak")) |> update(SetPage(1))) == ["Dan Baker"]
expect names(small |> update(Rename(1, "Aaa"))) == ["Aaa", "Ada Abbot", "Ada Baker"]
expect names(small |> update(Add)) == ["Aaron Aardvark", "Ada Abbot", "Ada Baker"]
expect names(small |> update(Remove(0))) == ["Ada Baker", "Ben Abbot", "Ben Baker"]
expect (small |> update(Reload)).people.len() == 30 and (small |> update(Reload)).people.version() == 3
expect (small |> update(Tick)).people.version() == 10
expect (small |> update(Fill(1000))).people.len() == 1000
