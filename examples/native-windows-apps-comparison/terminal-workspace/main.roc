app [main] { pf: platform "../../../platform/main.roc" }

import pf.Clipboard
import pf.Pty
import pf.QApp
import pf.QtObject
import Keyboard
import Screen

# roc-native-windows' terminal workspace on Qt. Each tab runs a shell in a
# Windows pseudoconsole; its output comes as messages, and Screen.roc reads it.

terminal = QtObject.address(Terminal)

max_tabs = 6

max_paste = 65536

## The programs to try for a profile, the best first.
programs = |profile|
	match profile {
		"PowerShell" => [{ program: "pwsh.exe", arguments: ["-NoLogo"] }, { program: "powershell.exe", arguments: ["-NoLogo"] }]
		"WSL" => [{ program: "wsl.exe", arguments: [] }]
		# /d: without the commands the registry may have for every start.
		_ => [{ program: "cmd.exe", arguments: ["/d"] }]
	}

## `fallbacks` are the programs to try if the one that is starting doesn't exist.
## `back` is how many lines the user scrolled back.
# Tab : {
# 	id : U64,
# 	profile : Str,
# 	status : [Starting, Running, Ended(Str)],
# 	fallbacks : List({ program : Str, arguments : List(Str) }),
# 	screen : Screen.State,
# 	back : U64,
# }

# Model : { tabs : List(Tab), current : U64, next_id : U64, profile : Str, columns : U64, rows : U64, message : Str }
initial = {
	tabs: [],
	current: 0.U64,
	next_id: 1.U64,
	profile: "Command Prompt",
	columns: 100.U64,
	rows: 30.U64,
	message: "",
}

empty_screen = Screen.new({ columns: 1, rows: 1 })

new_tab = |id, profile, columns, rows| {
	id,
	profile,
	status: Starting,
	fallbacks: programs(profile).drop_first(1),
	screen: Screen.new({ columns, rows }),
	back: 0.U64,
}

find_tab = |model, id| model.tabs.find_first(|tab| tab.id == id)

current = |model| find_tab(model, model.current)

is_active = |tab|
	match tab.status {
		Ended(_) => Bool.False
		_ => Bool.True
	}

describe = |status|
	match status {
		Starting => "Starting"
		Running => "Running"
		Ended(why) => why
	}

bounded : { columns : U64, rows : U64 } -> { columns : U64, rows : U64 }
bounded = |{ columns, rows }| { columns: columns.max(2).min(320), rows: rows.max(2).min(120) }

update_tab = |model, id, change| { ..model, tabs: model.tabs.map(|tab| if tab.id == id { change(tab) } else { tab }) }

## Without the tab; if it was the current one, the last one is now.
without = |model, id| {
	tabs = model.tabs.drop_if(|tab| tab.id == id)
	next = if model.current == id { tabs.last().map_ok(|tab| tab.id) ?? 0 } else { model.current }
	{ ..model, tabs, current: next }
}

## `by` lines further back, or forward again.
scrolled = |tab, by| {
	furthest = tab.screen.above.len().to_i64_wrap()
	{ ..tab, back: (tab.back.to_i64_wrap() + by).max(0).min(furthest).to_u64_wrap() }
}

show_output = |tab, text| {
	screen = Screen.feed(tab.screen, text)
	# Someone who scrolled back keeps seeing the same lines.
	new_lines = screen.scrolled - tab.screen.scrolled
	{ ..tab, screen, back: if tab.back == 0 { 0 } else { (tab.back + new_lines).min(screen.above.len()) } }
}

start! = |model, id, { program, arguments }|
	Pty.start!(terminal, id, { program, arguments, folder: "", columns: model.columns, rows: model.rows })

## To the program of the current tab, if it runs.
send! = |model, text|
	match current(model) {
		Ok(tab) if is_active(tab) and !text.is_empty() => {
			Pty.write!(tab.id, text)
			update_tab(model, tab.id, |t| { ..t, back: 0 })
		}
		_ => model
	}

## What the program of a tab did.
# on_event! : Model, U64, Pty.Event => Model
on_event! = |model, id, event| {
	end = |why| update_tab(model, id, |tab| { ..tab, status: Ended(why) })
	match event {
		Started => update_tab(model, id, |tab| { ..tab, status: Running })
		Output(text) => {
			next = update_tab(model, id, |tab| show_output(tab, text))
			# The program asked something, like where the cursor is.
			match find_tab(next, id) {
				Ok(tab) if !tab.screen.reply.is_empty() => Pty.write!(id, tab.screen.reply)
				_ => {}
			}
			next
		}
		Exited(code) => end("Exited (${code.to_str()})")
		Failed(message) => end("Could not start: ${message}")
		NotFound =>
			match find_tab(model, id).map_ok(|tab| tab.fallbacks) {
				Ok([other, .. as rest]) => {
					start!(model, id, other)
					update_tab(model, id, |tab| { ..tab, fallbacks: rest })
				}
				_ => end("Could not start: not installed")
			}
	}
}

qt_terminal = QtObject.create(terminal, "/terminal")
	.with_public_props(
		|model| {
			tab = current(model)
			screen = tab.map_ok(|t| t.screen) ?? empty_screen
			back = tab.map_ok(|t| t.back) ?? 0
			{
				tabs: model.tabs.map(|t| { id: t.id, name: t.profile, title: t.screen.title, running: is_active(t) }),
				current: model.current,
				profile: model.profile,
				lines: Screen.window(screen, back).map(|line| { text: Screen.text(line), runs: Screen.runs(line) }),
				cursor_x: screen.cursor.x.min(screen.columns - 1),
				cursor_y: screen.cursor.y,
				cursor_shown: screen.visible and back == 0 and (tab.map_ok(is_active) ?? Bool.False),
				back,
				can_open: model.tabs.len() < max_tabs,
				has_tab: tab.is_ok(),
				active: tab.map_ok(is_active) ?? Bool.False,
				status: match tab {
					Ok(t) => "${t.profile}  /  ${describe(t.status)}"
					Err(_) => "No active session"
				},
				size: "${model.columns.to_str()} x ${model.rows.to_str()}",
				message: model.message,
			}
		},
	)
	.with_slots(
		|{ state, .. }, slot|
			match slot {
				SetProfile(profile) => Ok(({ ..state, profile }, []))
				NewTab => {
					if state.tabs.len() >= max_tabs {
						return Ok((state, []))
					}
					id = state.next_id
					tab = new_tab(id, state.profile, state.columns, state.rows)
					programs(state.profile).take_first(1).for_each!(|program| start!(state, id, program))
					Ok(({ ..state, tabs: state.tabs.append(tab), current: id, next_id: id + 1, message: "" }, []))
				}
				Select(id) => Ok(({ ..state, current: id }, []))
				CloseTab(id) => {
					Pty.stop!(id)
					Ok((without(state, id), []))
				}
				EndSession => {
					Pty.kill!(state.current)
					Ok((state, []))
				}

				Press(key) => Ok((send!(state, Keyboard.sends(key)), []))
				Interrupt => Ok((send!(state, "\u(3)"), []))
				Paste => {
					text = Clipboard.read!({})
					if text.count_utf8_bytes() > max_paste {
						Ok(({ ..state, message: "Paste limit is 64 KiB" }, []))
					} else {
						Ok(({ ..send!(state, Keyboard.pasted(text)), message: "Pasted" }, []))
					}
				}
				CopyScreen => {
					match current(state) {
						Ok(tab) => {
							Clipboard.write!(Screen.copy(tab.screen))
							Ok(({ ..state, message: "Copied" }, []))
						}
						Err(_) => Ok((state, []))
					}
				}
				Scroll(by) => Ok((update_tab(state, state.current, |tab| scrolled(tab, by)), []))

				# All tabs have the same size, also those in the background.
				Resize(wanted) => {
					size = bounded(wanted)
					if size == { columns: state.columns, rows: state.rows } {
						return Ok((state, []))
					}
					state.tabs.for_each!(|tab| Pty.resize!(tab.id, size))
					tabs = state.tabs.map(|tab| { ..tab, screen: Screen.resize(tab.screen, size) })
					Ok(({ ..state, columns: size.columns, rows: size.rows, tabs }, []))
				}

				PtyEvent({ id, answer }) => Ok((on_event!(state, id, answer), []))
			},
	)

main = |{}|
	QApp.new({})
		.register(qt_terminal.init(QtSingleton(initial)))
		.load_qml("qml/Main.qml")
		.handle_errors(
			|{ logger, .. }, err|
				match err {
					BadMessage(text) => logger.log_error!("bad message ${text}")
				},
		)
		.run()

two_tabs = { ..initial, tabs: [new_tab(1, "WSL", 10, 2), new_tab(2, "WSL", 10, 2)], current: 1, next_id: 3 }

# Closing a tab in the background keeps the current one.
expect without(two_tabs, 2).current == 1

expect without(two_tabs, 1).current == 2 and without(without(two_tabs, 1), 2).current == 0

# Output of a tab doesn't touch the others.
expect {
	model = update_tab(two_tabs, 2, |tab| show_output(tab, "hi"))
	model.tabs.map(|tab| Screen.copy(tab.screen)) == ["", "hi"]
}

# Scrolling back stops at the first line that is kept, and new output doesn't
# move what is shown.
expect {
	tab = new_tab(1, "WSL", 10, 2) |> show_output("1\r\n2\r\n3\r\n4") |> scrolled(9)
	later = tab |> show_output("\r\n5")
	shown = |t| Screen.window(t.screen, t.back).map(Screen.text)
	tab.back == 2 and shown(tab) == ["1", "2"] and shown(later) == ["1", "2"]
}
