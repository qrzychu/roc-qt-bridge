app [main] { pf: platform "../../../platform/main.roc" }

import pf.QtObject
import pf.QApp
import pf.SQLite
import pf.Files
import Browser

# roc-native-windows' database browser on Qt. Queries run in the background and
# answer with a message, `QueryDone`.

browser = QtObject.address(Database)

page_size = 200.U64

# The background queries this app can have running at the same time.
rows_query = 1.U64

schema_query = 2.U64

preset = |name|
	match name {
		"Events" => { sql: "SELECT * FROM events ORDER BY id", parameter: "" }
		"Summary" => { sql: "SELECT * FROM summary ORDER BY mean_ms DESC", parameter: "" }
		"Typed values" => { sql: "SELECT NULL AS missing, ?1 AS count, 1.25 AS ratio, 'London' AS city, X'00CAFE' AS trace", parameter: "42" }
		# "Slow recursive query": adds up a billion numbers.
		_ => { sql: "WITH RECURSIVE n(i) AS (VALUES(1) UNION ALL SELECT i+1 FROM n WHERE i<1000000000) SELECT sum(i) FROM n", parameter: "" }
	}

## `page_sql` and `page_parameter` are what the rows on screen come from, also
## after the text was changed.
# Model : {
# 	file : Str,
# 	tables : List(Browser.Table),
# 	sql : Str,
# 	parameter : Str,
# 	page_sql : Str,
# 	page_parameter : Str,
# 	columns : List(Str),
# 	rows : List(List(Str)),
# 	skip : U64,
# 	more : Bool,
# 	running : Bool,
# 	status : Str,
# 	problem : Str,
# 	saved : List({ saved_id : I64, sql : Str, parameter : Str }),
# }
initial = {
	file: "",
	tables: [],
	sql: preset("Events").sql,
	parameter: "",
	page_sql: "",
	page_parameter: "",
	columns: [],
	rows: [],
	skip: 0.U64,
	more: Bool.False,
	running: Bool.False,
	status: "Choose a database.",
	problem: "",
	saved: [],
}

## Start reading a page; the model shows that it is running.
read_page! = |model, sql, parameter, skip| {
	SQLite.start!(browser, rows_query, { file: model.file, sql, params: Browser.parameters(parameter), skip, limit: page_size })
	{ ..model, running: Bool.True, status: "Running…", problem: "", page_sql: sql, page_parameter: parameter, skip }
}

show_rows = |model, { columns, rows, more, ms }| {
	..model,
	running: Bool.False,
	columns,
	rows: rows.map(|row| row.map(Browser.display)),
	more,
	status: "${rows.len().to_str()} rows in ${ms.to_str()} ms",
}

show_problem = |model, message| { ..model, running: Bool.False, status: "Query failed", problem: message }

## The saved queries are in the app's own database, never in the one on screen.
own_query! = |sql, params| SQLite.query!({ file: "", sql, params, skip: 0, limit: 0 })

load_saved! = |model| {
	_ = own_query!("CREATE TABLE IF NOT EXISTS queries(id INTEGER PRIMARY KEY, sql TEXT, parameter TEXT, UNIQUE(sql, parameter))", [])?
	found = own_query!("SELECT id, sql, parameter FROM queries ORDER BY id DESC", [])?
	Ok({ ..model, saved: found.rows.keep_oks(saved_query) })
}

saved_query = |row|
	match row {
		[Int(saved_id), Text(sql), Text(parameter)] => Ok({ saved_id, sql, parameter })
		_ => Err(NotASavedQuery)
	}

## The last part of a path, or of a `file:` URL.
file_name = |file|
	match file.split_last("/") {
		Ok({ after, .. }) => after
		Err(_) => file
	}

## Which rows are on screen, like "201–400".
page_label = |model|
	if model.rows.is_empty() {
		"0 rows"
	} else {
		"${(model.skip + 1).to_str()}–${(model.skip + model.rows.len()).to_str()}"
	}

can_run = |model| !model.running and !model.file.is_empty() and !model.sql.trim().is_empty()

qt_browser = QtObject.create(browser, "/database")
	.with_public_props(
		|model| {
			name: file_name(model.file),
			tables: model.tables,
			sql: model.sql,
			parameter: model.parameter,
			columns: model.columns,
			rows: model.rows.map(|cells| { cells: cells }),
			page: page_label(model),
			more: model.more,
			earlier: model.skip > 0,
			running: model.running,
			can_run: can_run(model),
			status: model.status,
			problem: model.problem,
			saved: model.saved,
		},
	)
	.with_slots(
		|{ state, .. }, slot| {
			next = match slot {
				SetSql(sql) => { ..state, sql }
				SetParameter(parameter) => { ..state, parameter }
				ChoosePreset(name) => {
					{ sql, parameter } = preset(name)
					{ ..state, sql, parameter }
				}

				Open(file) => {
					SQLite.start!(browser, schema_query, { file, sql: Browser.schema_sql, params: [], skip: 0, limit: 0 })
					opened = load_saved!({ ..initial, file })?
					read_page!(opened, "SELECT type, name, tbl_name FROM sqlite_master ORDER BY type, name", "", 0)
				}
				SelectTable(name) => {
					sql = Browser.select_table(name)
					read_page!({ ..state, sql, parameter: "" }, sql, "", 0)
				}
				Run => read_page!(state, state.sql, state.parameter, 0)
				Next => read_page!(state, state.page_sql, state.page_parameter, state.skip + page_size)
				Previous => read_page!(state, state.page_sql, state.page_parameter, state.skip.minus_saturated(page_size))
				Cancel => {
					SQLite.cancel!(rows_query)
					{ ..state, running: Bool.False, status: "Query cancelled" }
				}

				QueryDone({ id, answer }) =>
					match answer {
						Failed(message) => show_problem(state, message)
						Rows(schema) if id == schema_query => { ..state, tables: Browser.tables(schema.rows) }
						Rows(page) => show_rows(state, page)
					}

				Export(path) => {
					Files.write!(path, Browser.csv(state.columns, state.rows))?
					{ ..state, status: "Exported ${state.rows.len().to_str()} rows" }
				}
				Save => {
					_ = own_query!("INSERT OR REPLACE INTO queries(sql, parameter) VALUES (?1, ?2)", [Text(state.sql), Text(state.parameter)])?
					{ ..load_saved!(state)?, status: "Query saved" }
				}
				EditSaved(id) =>
					match state.saved.find_first(|query| query.saved_id == id) {
						Ok({ sql, parameter, .. }) => { ..state, sql, parameter }
						Err(_) => state
					}
				RemoveSaved(id) => {
					_ = own_query!("DELETE FROM queries WHERE id = ?1", [Int(id)])?
					load_saved!(state)?
				}
				ShowProblem(message) => show_problem(state, message)
			}
			Ok((next, []))
		},
	)
	.handle_errors(
		|{ slots, .. }, err|
			match err {
				QueryFailed(message) | WriteFailed(message) => Ok(slots.trigger!(ShowProblem(message)))
				other => Err(other)
			},
	)

main = |{}|
	QApp.new({})
		.register(qt_browser.init(QtSingleton(initial)))
		.load_qml("qml/Main.qml")
		.handle_errors(
			|{ logger, .. }, err|
				match err {
					BadMessage(text) => logger.log_error!("bad message ${text}")
					_ => {}
				},
		)
		.run()

expect file_name("file:///C:/data/sample.db") == "sample.db"

expect page_label(initial) == "0 rows"

# The second page of a query with 250 rows.
expect page_label({ ..initial, skip: 200, rows: List.repeat(["cell"], 50) }) == "201–250"

# Nothing to run without a database, without SQL, or while a query is running.
expect !can_run(initial)

expect can_run({ ..initial, file: "sample.db" })

expect !can_run({ ..initial, file: "sample.db", sql: "  " })

expect !can_run({ ..initial, file: "sample.db", running: Bool.True })

expect {
	model = show_rows({ ..initial, running: Bool.True }, { columns: ["n"], rows: [[Int(1)], [Null]], more: Bool.False, ms: 3.U64 })
	model.rows == [["1"], ["NULL"]] and model.status == "2 rows in 3 ms" and !model.running
}

expect saved_query([Int(7), Text("SELECT ?1"), Text("42")]) == Ok({ saved_id: 7, sql: "SELECT ?1", parameter: "42" })
