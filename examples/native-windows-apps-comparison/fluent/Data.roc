## The sample tables, trees and lists, and what can be done with them.
Data := [].{
	Control : { key : Str, name : Str, category : Str, status : Str, version : Str }

	controls : List(Data.Control)
	controls = [
		{ key: "button", name: "Button", category: "Input", status: "Stable", version: "2.4" },
		{ key: "range-slider", name: "RangeSlider", category: "Input", status: "Preview", version: "2.5" },
		{ key: "data-grid", name: "DataGrid", category: "Data", status: "Stable", version: "2.4" },
		{ key: "date-picker", name: "DatePicker", category: "Pickers", status: "Review", version: "2.3" },
		{ key: "info-bar", name: "InfoBar", category: "Status", status: "Stable", version: "2.4" },
		{ key: "legacy-dialog", name: "OldDialog", category: "Overlay", status: "Deprecated", version: "1.9" },
	]

	status_tone : Str -> Str
	status_tone = |status|
		match status {
			"Stable" => "success"
			"Review" => "warning"
			"Deprecated" => "critical"
			_ => "accent"
		}

	## Which column the rows are sorted by: `order` is "ascending", "descending"
	## or "" for the order they came in.
	Sort : { column : Str, order : Str }

	## Pressing a column header: up, down, and back.
	next_sort : Data.Sort, Str -> Data.Sort
	next_sort = |sort, column|
		if sort.column != column {
			{ column, order: "ascending" }
		} else {
			match sort.order {
				"ascending" => { column, order: "descending" }
				"descending" => { column: "", order: "" }
				_ => { column, order: "ascending" }
			}
		}

	sorted : List(row), Data.Sort, (row, row, Str -> [Before, Same, After]) -> List(row)
	sorted = |rows, { column, order }, compare|
		match order {
			"ascending" => rows.sort_with(|a, b| compare(a, b, column))
			"descending" => rows.sort_with_reversed(|a, b| compare(a, b, column))
			_ => rows
		}

	compare_controls : Data.Control, Data.Control, Str -> [Before, Same, After]
	compare_controls = |a, b, column| {
		field = |control|
			match column {
				"category" => control.category
				"status" => control.status
				"version" => control.version
				_ => control.name
			}
		compare_text(field(a), field(b))
	}

	## `draft` and `problem` are there while a score can't be accepted.
	Metric : { id : I64, component : Str, group : Str, score : I64, coverage : I64, draft : Str, problem : Str }

	metrics : List(Data.Metric)
	metrics = {
		row = |id, component, group, score, coverage| { id, component, group, score, coverage, draft: "", problem: "" }
		[
			row(1, "Fluent Button", "Input", 96, 98),
			row(2, "Fluent Tabs", "Navigation", 84, 92),
			row(3, "Data Grid", "Collections", 71, 87),
			row(4, "Date Picker", "Pickers", 58, 79),
			row(5, "Content Dialog", "Overlays", 91, 95),
		]
	}

	compare_metrics : Data.Metric, Data.Metric, Str -> [Before, Same, After]
	compare_metrics = |a, b, column|
		match column {
			"score" => a.score.order_relative_to(b.score)
			"coverage" => a.coverage.order_relative_to(b.coverage)
			"group" => compare_text(a.group, b.group)
			_ => compare_text(a.component, b.component)
		}

	edit_score : List(Data.Metric), I64, Str -> List(Data.Metric)
	edit_score = |rows, id, text|
		rows.map(
			|row|
				if row.id != id {
					row
				} else if text.trim().is_empty() {
					{ ..row, draft: text, problem: "Enter a score from 0 to 100" }
				} else {
					match I64.from_str(text.trim()) {
						Ok(score) if score >= 0 and score <= 100 => { ..row, score, draft: "", problem: "" }
						Ok(_) => { ..row, draft: text, problem: "Score must be between 0 and 100" }
						Err(_) => { ..row, draft: text, problem: "Score must be a whole number" }
					}
				},
		)

	health : I64 -> { label : Str, tone : Str }
	health = |score|
		if score >= 85 {
			{ label: "Excellent", tone: "success" }
		} else if score >= 65 {
			{ label: "Good", tone: "warning" }
		} else {
			{ label: "Needs work", tone: "critical" }
		}

	csv : List(Data.Metric) -> Str
	csv = |rows| {
		cell = |text|
			if text.contains(",") or text.contains("\"") or text.contains("\n") {
				"\"${text.replace_each("\"", "\"\"")}\""
			} else {
				text
			}
		line = |row| Str.join_with([row.component, row.group, row.score.to_str(), "${row.coverage.to_str()}%", Data.health(row.score).label].map(cell), ",")
		Str.join_with(["Component,Category,Score,Coverage,Health"].concat(rows.map(line)), "\n").concat("\n")
	}

	## A tree as a list, parents before their children; `depth` says whose.
	Node : { key : Str, label : Str, icon : Str, depth : I64, branch : Bool, kind : Str, metric : Str, tone : Str }

	folder : Str, Str, I64 -> Data.Node
	folder = |key, label, depth| { key, label, icon: "\u(E8B7)", depth, branch: Bool.True, kind: "Folder", metric: "", tone: "" }

	file : Str, Str, I64 -> Data.Node
	file = |key, label, depth| { key, label, icon: "\u(E8A5)", depth, branch: Bool.False, kind: "File", metric: "", tone: "" }

	project : List(Data.Node)
	project = [
		Data.folder("root-design", "Fluent 2", 0),
		Data.folder("dir-tokens", "Tokens", 1),
		Data.file("file-colors", "Colors.roc", 2),
		Data.file("file-type", "Type.roc", 2),
		Data.folder("dir-controls", "Controls", 1),
		Data.file("file-buttons", "Buttons.roc", 2),
		Data.file("file-grid", "Grid.roc", 2),
		Data.file("file-settings", "Theme.json", 1),
	]

	system : List(Data.Node)
	system = [
		{ ..Data.folder("tg-root", "Fluent 2 Platform", 0), icon: "\u(E734)", kind: "Package", metric: "100%", tone: "success" },
		{ ..Data.folder("tg-tokens", "Design Tokens", 1), metric: "42 active", tone: "accent" },
		{ ..Data.file("tg-viz", "VizPalette.roc", 2), kind: "Module", metric: "WCAG AA", tone: "success" },
		{ ..Data.folder("tg-controls", "Collections", 1), metric: "6 views", tone: "success" },
		{ ..Data.file("tg-grid", "FluentDataGrid.roc", 2), kind: "Module", metric: "5 rows", tone: "accent" },
	]

	## The rows to show when the branches in `open` are.
	visible : List(Data.Node), List(Str) -> List({ key : Str, label : Str, icon : Str, depth : I64, branch : Bool, kind : Str, metric : Str, tone : Str, open : Bool })
	visible = |nodes, open|
		nodes.fold(
			# Nothing deeper than `limit` is shown until a node that isn't deeper.
			{ rows: [], limit: 1000 },
			|{ rows, limit }, { key, label, icon, depth, branch, kind, metric, tone }|
				if depth > limit {
					{ rows, limit }
				} else {
					is_open = List.contains(open, key)
					{
						rows: rows.append({ key, label, icon, depth, branch, kind, metric, tone, open: is_open }),
						limit: if branch and !is_open {
							depth
						} else {
							1000
						},
					}
				},
		).rows

	toggle : List(Str), Str -> List(Str)
	toggle = |keys, key| if List.contains(keys, key) {
		keys.drop_if(|k| k == key)
	} else {
		keys.append(key)
	}

	Palette : { key : Str, label : Str, color : Str, role : Str }

	queue : List(Data.Palette)
	queue = [
		{ key: "default", label: "Communication Blue", color: "#0078D4", role: "Primary" },
		{ key: "iris", label: "Iris Indigo", color: "#635BFF", role: "Creative" },
		{ key: "forest", label: "Forest Botanical", color: "#107C10", role: "Success" },
		{ key: "amber", label: "Amber Terracotta", color: "#CA5010", role: "Warm" },
	]

	## Puts `key` where `target` is now.
	move : List(Data.Palette), Str, Str -> List(Data.Palette)
	move = |rows, key, target| {
		rest = rows.drop_if(|row| row.key == key)
		match (rows.find_first(|row| row.key == key), rows.find_first_index(|row| row.key == target)) {
			(Ok(row), Ok(index)) => rest.insert(index, row) ?? rows
			_ => rows
		}
	}

	## One place up (-1) or down (1).
	step : List(Data.Palette), Str, I64 -> List(Data.Palette)
	step = |rows, key, by|
		match rows.find_first_index(|row| row.key == key) {
			Ok(index) => rows.swap(index, (index.to_i64_wrap() + by).to_u64_wrap()) ?? rows
			Err(_) => rows
		}
}

## In the order of their bytes, so capitals come first.
compare_text : Str, Str -> [Before, Same, After]
compare_text = |a, b| {
	left = a.to_utf8()
	right = b.to_utf8()
	var $i = 0
	while $i < left.len() and $i < right.len() and left.get($i) == right.get($i) {
		$i = $i + 1
	}
	match (left.get($i), right.get($i)) {
		(Ok(x), Ok(y)) => x.order_relative_to(y)
		(Err(_), Ok(_)) => Before
		(Ok(_), Err(_)) => After
		_ => Same
	}
}

expect {
	up = Data.next_sort({ column: "", order: "" }, "name")
	down = up |> Data.next_sort("name")
	first = |sort| Data.sorted(Data.controls, sort, Data.compare_controls).first().map_ok(|row| row.name)
	first(up) == Ok("Button") and first(down) == Ok("RangeSlider") and (down |> Data.next_sort("name")).order == "" and (down |> Data.next_sort("status")).order == "ascending"
}

expect {
	edited = Data.metrics |> Data.edit_score(1, "99") |> Data.edit_score(2, "140") |> Data.edit_score(3, "x")
	edited.map(|row| row.score) == [99, 84, 71, 58, 91] and edited.map(|row| row.problem).take_first(3) == ["", "Score must be between 0 and 100", "Score must be a whole number"]
}

expect {
	rows = Data.metrics.take_first(1).map(|row| { ..row, component: "Button, Primary" })
	Data.csv(rows) == "Component,Category,Score,Coverage,Health\n\"Button, Primary\",Input,96,98%,Excellent\n"
}

expect Data.visible(Data.project, ["root-design", "dir-tokens"]).map(|row| row.key) == ["root-design", "dir-tokens", "file-colors", "file-type", "dir-controls", "file-settings"]
expect Data.visible(Data.project, ["dir-tokens"]).map(|row| row.key) == ["root-design"]
expect Data.move(Data.queue, "amber", "default").map(|row| row.key) == ["amber", "default", "iris", "forest"]
expect Data.move(Data.queue, "default", "forest").map(|row| row.key) == ["iris", "forest", "default", "amber"]
expect Data.step(Data.queue, "default", -1) == Data.queue
expect Data.step(Data.queue, "default", 1).map(|row| row.key) == ["iris", "default", "forest", "amber"]
