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
	sql: "SELECT * FROM events ORDER BY id",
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

preset = |name|
	match name {
		"Events" => { sql: "SELECT * FROM events ORDER BY id", parameter: "" }
		"Summary" => { sql: "SELECT * FROM summary ORDER BY mean_ms DESC", parameter: "" }
		"Typed values" => { sql: "SELECT NULL AS missing, ?1 AS count, 1.25 AS ratio, 'London' AS city, X'00CAFE' AS trace", parameter: "42" }
		_ => { sql: "WITH RECURSIVE n(i) AS (VALUES(1) UNION ALL SELECT i+1 FROM n WHERE i<1000000000) SELECT sum(i) FROM n", parameter: "" }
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
	saved = found.rows.keep_oks(
		|row|
			match row {
				[Int(saved_id), Text(sql), Text(parameter)] => Ok({ saved_id, sql, parameter })
				_ => Err(NotASavedQuery)
			},
	)
	Ok({ ..model, saved })
}

qt_browser = QtObject.create(browser, "/database")
	.with_public_props(
		|model| {
			first = model.skip + 1
			last = model.skip + model.rows.len()
			{
				name: match model.file.split_last("/") {
					Ok({ after, .. }) => after
					Err(_) => model.file
				},
				tables: model.tables,
				sql: model.sql,
				parameter: model.parameter,
				columns: model.columns,
				rows: model.rows.map(|cells| { cells: cells }),
				page: if model.rows.is_empty() { "0 rows" } else { "${first.to_str()}–${last.to_str()}" },
				more: model.more,
				earlier: model.skip > 0,
				running: model.running,
				can_run: !model.running and !model.file.is_empty() and !model.sql.trim().is_empty(),
				status: model.status,
				problem: model.problem,
				saved: model.saved,
			}
		},
	)
	.with_slots(
		|{ state, .. }, slot|
			match slot {
				SetSql(sql) => Ok(({ ..state, sql }, []))
				SetParameter(parameter) => Ok(({ ..state, parameter }, []))
				ChoosePreset(name) => {
					{ sql, parameter } = preset(name)
					Ok(({ ..state, sql, parameter }, []))
				}

				Open(file) => {
					SQLite.start!(browser, schema_query, { file, sql: Browser.schema_sql, params: [], skip: 0, limit: 0 })
					opened = load_saved!({ ..initial, file })?
					Ok((read_page!(opened, "SELECT type, name, tbl_name FROM sqlite_master ORDER BY type, name", "", 0), []))
				}
				SelectTable(name) => {
					sql = Browser.select_table(name)
					Ok((read_page!({ ..state, sql, parameter: "" }, sql, "", 0), []))
				}
				Run => Ok((read_page!(state, state.sql, state.parameter, 0), []))
				Next => Ok((read_page!(state, state.page_sql, state.page_parameter, state.skip + page_size), []))
				Previous => Ok((read_page!(state, state.page_sql, state.page_parameter, state.skip.minus_saturated(page_size)), []))
				Cancel => {
					SQLite.cancel!(rows_query)
					Ok(({ ..state, running: Bool.False, status: "Query cancelled" }, []))
				}

				QueryDone({ id, answer }) =>
					match answer {
						Failed(message) => Ok((show_problem(state, message), []))
						Rows(rows) =>
							if id == schema_query {
								Ok(({ ..state, tables: Browser.tables(rows.rows) }, []))
							} else {
								Ok((show_rows(state, rows), []))
							}
					}

				Export(path) => {
					Files.write!(path, Browser.csv(state.columns, state.rows))?
					Ok(({ ..state, status: "Exported ${state.rows.len().to_str()} rows" }, []))
				}
				Save => {
					_ = own_query!("INSERT OR REPLACE INTO queries(sql, parameter) VALUES (?1, ?2)", [Text(state.sql), Text(state.parameter)])?
					Ok(({ ..load_saved!(state)?, status: "Query saved" }, []))
				}
				EditSaved(id) =>
					match state.saved.find_first(|query| query.saved_id == id) {
						Ok({ sql, parameter, .. }) => Ok(({ ..state, sql, parameter }, []))
						Err(_) => Ok((state, []))
					}
				RemoveSaved(id) => {
					_ = own_query!("DELETE FROM queries WHERE id = ?1", [Int(id)])?
					Ok((load_saved!(state)?, []))
				}
				ShowProblem(message) => Ok((show_problem(state, message), []))
			},
	)
	.handle_errors(
		|{ slots, .. }, err|
			match err {
				QueryFailed(message) => Ok(slots.trigger!(ShowProblem(message)))
				WriteFailed(message) => Ok(slots.trigger!(ShowProblem(message)))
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
