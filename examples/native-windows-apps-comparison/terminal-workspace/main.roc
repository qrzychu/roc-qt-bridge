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

## `Starting` has the programs that are still to try, should the one that is
## starting not exist. `back` is how many lines the user scrolled back.
# Tab : {
# 	id : U64,
# 	profile : Str,
# 	status : [Starting(List({ program : Str, arguments : List(Str) })), Running, Ended(Str)],
# 	screen : Screen.State,
# 	back : U64,
# }

# Model : { tabs : List(Tab), current : U64, next_id : U64, profile : Str, size : { columns : U64, rows : U64 }, message : Str }
initial = {
	tabs: [],
	current: 0.U64,
	next_id: 1.U64,
	profile: "Command Prompt",
	size: { columns: 100.U64, rows: 30.U64 },
	message: "",
}

empty_screen = Screen.new({ columns: 1, rows: 1 })

new_tab = |id, profile, size| {
	id,
	profile,
	status: Starting(programs(profile)),
	screen: Screen.new(size),
	back: 0.U64,
}

find_tab = |model, id| model.tabs.find_first(|tab| tab.id == id)

current_tab = |model| find_tab(model, model.current)

can_open = |model| model.tabs.len() < max_tabs

is_active = |tab|
	match tab.status {
		Ended(_) => Bool.False
		_ => Bool.True
	}

describe = |status|
	match status {
		Starting(_) => "Starting"
		Running => "Running"
		Ended(why) => why
	}

bounded : { columns : U64, rows : U64 } -> { columns : U64, rows : U64 }
bounded = |{ columns, rows }| { columns: columns.max(2).min(320), rows: rows.max(2).min(120) }

update_tab = |model, id, change| { ..model, tabs: model.tabs.map(|tab| if tab.id == id { change(tab) } else { tab }) }

ended = |model, id, why| update_tab(model, id, |tab| { ..tab, status: Ended(why) })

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

## Starts the next program of a tab that is starting. If none is left, it has ended.
start_next! = |model, id|
	match find_tab(model, id).map_ok(|tab| tab.status) {
		Ok(Starting([{ program, arguments }, .. as rest])) => {
			Pty.start!(terminal, id, { program, arguments, folder: "", columns: model.size.columns, rows: model.size.rows })
			update_tab(model, id, |tab| { ..tab, status: Starting(rest) })
		}
		_ => ended(model, id, "Could not start: not installed")
	}

## A new tab for the chosen profile, which is the current one from now on.
open_tab! = |model| {
	id = model.next_id
	tab = new_tab(id, model.profile, model.size)
	start_next!({ ..model, tabs: model.tabs.append(tab), current: id, next_id: id + 1, message: "" }, id)
}

## To the program of the current tab, if it runs.
send! = |model, text|
	match current_tab(model) {
		Ok(tab) if is_active(tab) and !text.is_empty() => {
			Pty.write!(tab.id, text)
			update_tab(model, tab.id, |t| { ..t, back: 0 })
		}
		_ => model
	}

## What the program of a tab did.
# on_event! : Model, U64, Pty.Event => Model
on_event! = |model, id, event|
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
		Exited(code) => ended(model, id, "Exited (${code.to_str()})")
		Failed(message) => ended(model, id, "Could not start: ${message}")
		NotFound => start_next!(model, id)
	}

qt_terminal = QtObject.create(terminal, "/terminal")
	.with_public_props(
		|model| {
			tab = current_tab(model)
			screen = tab.map_ok(|t| t.screen) ?? empty_screen
			back = tab.map_ok(|t| t.back) ?? 0
			active = tab.map_ok(is_active) ?? Bool.False
			{
				tabs: model.tabs.map(|t| { id: t.id, name: t.profile, title: t.screen.title, running: is_active(t) }),
				current: model.current,
				profile: model.profile,
				lines: Screen.window(screen, back).map(|line| { text: Screen.text(line), runs: Screen.runs(line) }),
				cursor_x: screen.cursor.x.min(screen.columns - 1),
				cursor_y: screen.cursor.y,
				cursor_shown: screen.visible and back == 0 and active,
				back,
				can_open: can_open(model),
				has_tab: tab.is_ok(),
				active,
				status: match tab {
					Ok(t) => "${t.profile}  /  ${describe(t.status)}"
					Err(_) => "No active session"
				},
				size: "${model.size.columns.to_str()} x ${model.size.rows.to_str()}",
				message: model.message,
			}
		},
	)
	.with_slots(
		|{ state, .. }, slot| {
			next = match slot {
				SetProfile(profile) => { ..state, profile }
				NewTab => if can_open(state) { open_tab!(state) } else { state }
				Select(id) => { ..state, current: id }
				CloseTab(id) => {
					Pty.stop!(id)
					without(state, id)
				}
				EndSession => {
					Pty.kill!(state.current)
					state
				}

				Press(key) => send!(state, Keyboard.sends(key))
				Interrupt => send!(state, "\u(3)")
				Paste => {
					text = Clipboard.read!({})
					if text.count_utf8_bytes() > max_paste {
						{ ..state, message: "Paste limit is 64 KiB" }
					} else {
						{ ..send!(state, Keyboard.pasted(text)), message: "Pasted" }
					}
				}
				CopyScreen =>
					match current_tab(state) {
						Ok(tab) => {
							Clipboard.write!(Screen.copy(tab.screen))
							{ ..state, message: "Copied" }
						}
						Err(_) => state
					}
				Scroll(by) => update_tab(state, state.current, |tab| scrolled(tab, by))

				# All tabs have the same size, also those in the background.
				Resize(wanted) => {
					size = bounded(wanted)
					if size == state.size {
						state
					} else {
						state.tabs.for_each!(|tab| Pty.resize!(tab.id, size))
						{ ..state, size, tabs: state.tabs.map(|tab| { ..tab, screen: Screen.resize(tab.screen, size) }) }
					}
				}

				PtyEvent({ id, answer }) => on_event!(state, id, answer)
			}
			Ok((next, []))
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

small = { columns: 10, rows: 2 }

two_tabs = { ..initial, tabs: [new_tab(1, "WSL", small), new_tab(2, "WSL", small)], current: 1, next_id: 3 }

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
	tab = new_tab(1, "WSL", small) |> show_output("1\r\n2\r\n3\r\n4") |> scrolled(9)
	later = tab |> show_output("\r\n5")
	shown = |t| Screen.window(t.screen, t.back).map(Screen.text)
	tab.back == 2 and shown(tab) == ["1", "2"] and shown(later) == ["1", "2"]
}
