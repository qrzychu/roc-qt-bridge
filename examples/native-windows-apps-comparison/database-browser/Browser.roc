import pf.SQLite

## What the database browser knows about SQL and cells. Like the original's
## logic/Browser.roc.
Browser := [].{
	## The value of `?1`: a number or NULL, or text. A colon in front makes it
	## text, so that `:001` keeps its zeros. Empty means there is no `?1`.
	parameters : Str -> List(SQLite.Value)
	parameters = |input|
		if input.is_empty() {
			[]
		} else if input.starts_with(":") {
			[Text(input.drop_prefix(":"))]
		} else if input == "NULL" {
			[Null]
		} else {
			match I64.from_str(input) {
				Ok(number) => [Int(number)]
				Err(_) =>
					match F64.from_str(input) {
						Ok(number) => [Real(number)]
						Err(_) => [Text(input)]
					}
			}
		}

	## Quotes in the name are doubled, so it stays one name.
	select_table : Str -> Str
	select_table = |name| "SELECT * FROM \"${name.replace_each("\"", "\"\"")}\""

	display : SQLite.Value -> Str
	display = |cell|
		match cell {
			Null => "NULL"
			Int(number) => number.to_str()
			Real(number) => number.to_str()
			Text(text) => text
			Blob(hex) => "X'${hex}'"
		}

	## Tables and views with their columns, and indexes with their table.
	schema_sql : Str
	schema_sql =
		\\SELECT s.type, s.name, s.tbl_name, coalesce(c.name, ''), coalesce(c.type, '')
		\\FROM sqlite_master s LEFT JOIN pragma_table_info(s.name) c ON s.type IN ('table','view')
		\\WHERE s.type IN ('table','view','index') AND s.name NOT LIKE 'sqlite_%'
		\\ORDER BY s.tbl_name, s.type = 'index', c.cid

	Table : { name : Str, kind : Str, details : List(Str) }

	tables : List(List(SQLite.Value)) -> List(Browser.Table)
	tables = |rows|
		rows.fold(
			[],
			|found, row|
				match row {
					[Text(kind), Text(name), Text(table), Text(column), Text(declared)] => {
						detail = if kind == "index" { "${name} (index)" } else { "${column}  ${declared}" }
						if found.any(|t| t.name == table) {
							found.map(|t| if t.name == table { { ..t, details: t.details.append(detail) } } else { t })
						} else {
							found.append({ name: table, kind, details: [detail] })
						}
					}
					_ => found
				},
		)

	## Cells with a comma, quote or line break go in quotes.
	csv : List(Str), List(List(Str)) -> Str
	csv = |columns, rows| {
		cell = |text|
			if text.contains(",") or text.contains("\"") or text.contains("\n") {
				"\"${text.replace_each("\"", "\"\"")}\""
			} else {
				text
			}
		line = |cells| Str.join_with(cells.map(cell), ",")
		Str.join_with([columns].concat(rows).map(line), "\r\n").concat("\r\n")
	}
}

expect Browser.parameters(":001") == [Text("001")]
expect Browser.parameters("NULL") == [Null]
expect Browser.parameters("") == []
expect Browser.parameters("-13") == [Int(-13)]
expect Browser.parameters("4.25") == [Real(4.25)]
expect Browser.parameters("1.2.3") == [Text("1.2.3")]
expect Browser.select_table("t\"; SELECT 1; --") == "SELECT * FROM \"t\"\"; SELECT 1; --\""
expect Browser.csv(["a", "b"], [["1", "x,\"y\""]]) == "a,b\r\n1,\"x,\"\"y\"\"\"\r\n"
expect {
	row = |kind, name, table, column| [Text(kind), Text(name), Text(table), Text(column), Text("INT")]
	Browser.tables([row("table", "t", "t", "id"), row("table", "t", "t", "n"), row("index", "i", "t", "")]) == [{ name: "t", kind: "table", details: ["id  INT", "n  INT", "i (index)"] }]
}
