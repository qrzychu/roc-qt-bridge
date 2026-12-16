app [main] { pf: platform "../../../platform/main.roc" }

import pf.QtObject
import pf.QApp
import pf.Clipboard
import pf.Files
import pf.WindowFrame
import Theme
import Catalog
import Forms
import Format
import Data

# A gallery of Fluent controls. One object for the window (`Gallery`), one for
# how everything looks (`Look`), and one for the demos of each page.

gallery = QtObject.address(Gallery)

look = QtObject.address(Look)

samples = QtObject.address(Samples)

basics = QtObject.address(Basics)

pickers = QtObject.address(Pickers)

collections = QtObject.address(Collections)

layouts = QtObject.address(Layouts)

overlays = QtObject.address(Overlays)

graphics = QtObject.address(Graphics)

toast = |title, message, severity| ShowToast({ title, message, severity, action: "" })

plural = |n, word| if n == 1 {
	"${n.to_str()} ${word}"
} else {
	"${n.to_str()} ${word}s"
}

# ---- The window: which page, the search, the command palette, the toasts

gallery_start = {
	page: "tokens",
	query: "",
	commands_open: Bool.False,
	command_query: "",
	inspector: Bool.False,
	toasts: { next_id: 1.U64, waiting: [] },
}

theme_names = Theme.all.map(|{ key, label, .. }| { key, label })

all_commands = Catalog.commands(theme_names)

qt_gallery = QtObject.create(gallery, "/gallery")
	.with_public_props(
		|model| {
			page = Catalog.find(model.page)
			{
				page: model.page,
				page_label: page.label,
				page_summary: page.summary,
				query: model.query,
				pages: Catalog.search(model.query).map(|{ key, label, icon, .. }| { key, label, icon }),
				commands_open: model.commands_open,
				command_query: model.command_query,
				commands: Catalog.find_commands(model.command_query, all_commands),
				inspector: model.inspector,
				toasts: model.toasts.waiting.take_first(Catalog.toasts_shown),
			}
		},
	)
	.with_slots(
		|{ state, slots, .. }, slot|
			match slot {
				SetPage(page) => Ok(({ ..state, page }, []))
				SetQuery(query) => Ok(({ ..state, query }, []))
				SetInspector(inspector) => Ok(({ ..state, inspector }, []))

				SetCommandsOpen(commands_open) => Ok(({ ..state, commands_open, command_query: "" }, []))
				SetCommandQuery(command_query) => Ok(({ ..state, command_query }, []))
				RunCommand(key) => {
					done = { ..state, commands_open: Bool.False }
					match Str.split_first(key, ":") {
						Ok({ before: "page", after: page }) => Ok(({ ..done, page }, []))
						Ok({ before: "mode", after: mode }) => {
							slots.send!(look, SetMode(mode))
							Ok((done, []))
						}
						Ok({ before: "density", after: density }) => {
							slots.send!(look, SetDensity(density))
							Ok((done, []))
						}
						Ok({ before: "theme", after: theme }) => {
							slots.send!(look, SetTheme(theme))
							Ok((done, []))
						}
						Ok({ before: "open", after: "inspector" }) => Ok(({ ..done, inspector: !state.inspector }, []))
						Ok({ before: "open", .. }) => {
							slots.send!(overlays, OpenDialog)
							Ok(({ ..done, page: "status-overlays" }, []))
						}
						_ => Ok((state, []))
					}
				}

				ShowToast(shown) => Ok(({ ..state, toasts: Catalog.push(state.toasts, shown) }, []))
				DismissToast(id) => Ok(({ ..state, toasts: Catalog.dismiss(state.toasts, id) }, []))
				# Undo is the only button a toast has so far.
				DismissUndo => Ok(({ ..state, toasts: Catalog.dismiss_actions(state.toasts) }, []))
				PressToastButton(id) => {
					slots.send!(look, UndoTheme)
					Ok(({ ..state, toasts: Catalog.dismiss(state.toasts, id) }, []))
				}
			},
	)

# ---- How everything looks, and the limits of the window's size

look_start = {
	choice: Theme.defaults,
	bounds: "gallery",
	saved: { choice: Theme.defaults, bounds: "gallery" },
	note: "Save a snapshot for this session.",
	# The theme that Undo brings back.
	before: "",
	system_dark: Bool.False,
	width: 1120.I64,
	height: 740.I64,
}

is_dark = |model| model.choice.mode == "dark" or (model.choice.mode == "system" and model.system_dark)

current_colors = |model| {
	colors = Theme.colors(model.choice)
	if is_dark(model) {
		colors.dark
	} else {
		colors.light
	}
}

no_limit = 16777215.I64

bounds_of = |preset|
	match preset {
		"unbounded" => { label: "Unbounded", min_width: 0.I64, min_height: 0.I64, max_width: no_limit, max_height: no_limit }
		"min" => { label: "Minimum 640×480 DIP", min_width: 640, min_height: 480, max_width: no_limit, max_height: no_limit }
		"compact" => { label: "Active bounds: 480×360 .. 800×600 DIP (re-clamps live)", min_width: 480, min_height: 360, max_width: 800, max_height: 600 }
		_ => { label: "Gallery minimum 480×480 DIP", min_width: 480, min_height: 480, max_width: no_limit, max_height: no_limit }
	}

change_look = |model, slot| {
	choice = model.choice
	changed = |next| { ..model, choice: next }
	match slot {
		SetMode(mode) => changed({ ..choice, mode })
		SetTheme(theme) => changed({ ..choice, theme })
		SetBackdrop(backdrop) => changed({ ..choice, backdrop })
		SetDensity(density) => changed({ ..choice, density })
		SetAccentTitle(accent_title) => changed({ ..choice, accent_title })
		SetCustomPalette(custom_palette) => changed({ ..choice, custom_palette })
		SetCustomAccent(custom_accent) => changed({ ..choice, custom_accent })
		SetHue(hue) => changed({ ..choice, hue })
		SetBorder(border) => changed({ ..choice, border })
		SetCorners(corners) => changed({ ..choice, corners })
		SetBounds(bounds) => { ..model, bounds }
		Save => {
			..model,
			saved: { choice, bounds: model.bounds },
			note: "Saved ${Theme.find(choice.theme).label} for this session.",
		}
		Revert => { ..model, choice: model.saved.choice, bounds: model.saved.bounds, note: "Restored the saved preview." }
		Reset => { ..model, choice: Theme.defaults, bounds: "gallery", note: "Restored gallery defaults." }
		# With an Undo in a toast; choosing a theme in the list has none.
		ApplyTheme(theme) => { ..model, choice: { ..choice, theme }, before: choice.theme }
		UndoTheme => if model.before == "" {
			model
		} else {
			{ ..model, choice: { ..choice, theme: model.before }, before: "" }
		}
		SetSystemDark(system_dark) => { ..model, system_dark }
		Resized(width, height) => { ..model, width, height }
		WindowReady => model
	}
}

## What Windows draws around the window.
frame_of = |model| {
	accent = current_colors(model).accent
	{
		title_bar: if model.choice.accent_title {
			accent
		} else {
			""
		},
		title_text: if !model.choice.accent_title {
			""
		} else if is_dark(model) {
			"#000000"
		} else {
			"#FFFFFF"
		},
		border: match model.choice.border {
			"accent" => accent
			"custom" => Theme.hex(Theme.hue_color(model.choice.hue))
			"none" => "none"
			_ => ""
		},
		corners: if model.choice.corners == "system" {
			""
		} else {
			model.choice.corners
		},
	}
}

qt_look = QtObject.create(look, "/look")
	.with_public_props(
		|model| {
			choice = model.choice
			colors = current_colors(model)
			sizes = Theme.density_sizes(choice.density)
			bounds = bounds_of(model.bounds)
			{
				mode: choice.mode,
				mode_label: Theme.mode_label(choice.mode),
				dark: is_dark(model),
				themes: theme_names,
				theme: choice.theme,
				theme_label: Theme.find(choice.theme).label,
				summary: Theme.summary(choice),
				accent_hex: Theme.hex(Theme.accent(choice)),
				window: colors.window,
				card: colors.card,
				text: colors.text,
				accent: colors.accent,
				backdrop: choice.backdrop,
				backdrop_label: Theme.backdrop_label(choice.backdrop),
				density: choice.density,
				density_label: Theme.density_label(choice.density),
				row: sizes.row,
				gap: sizes.gap,
				accent_title: choice.accent_title,
				custom_palette: choice.custom_palette,
				custom_accent: choice.custom_accent,
				hue: choice.hue,
				hue_used: choice.custom_accent or choice.border == "custom",
				border: choice.border,
				corners: choice.corners,
				bounds: model.bounds,
				bounds_label: bounds.label,
				min_width: bounds.min_width,
				min_height: bounds.min_height,
				max_width: bounds.max_width,
				max_height: bounds.max_height,
				shell: Theme.breakpoint(model.width),
				size: "${model.width.to_str()} × ${model.height.to_str()}",
				note: model.note,
			}
		},
	)
	.with_slots(
		|{ state, slots, .. }, slot| {
			next = change_look(state, slot)
			match slot {
				ApplyTheme(theme) => {
					slots.send!(gallery, DismissUndo)
					if theme != state.choice.theme {
						slots.send!(gallery, ShowToast({ title: "${Theme.find(theme).label} applied", message: "The theme was ${Theme.find(state.choice.theme).label}.", severity: "success", action: "Undo" }))
					}
				}
				# Another theme was chosen: too late to undo.
				SetTheme(_) | Revert | Reset => slots.send!(gallery, DismissUndo)
				_ => {}
			}
			if slot == WindowReady or frame_of(next) != frame_of(state) {
				WindowFrame.set!(frame_of(next))
			}
			Ok((next, []))
		},
	)

# ---- Tokens & Themes, and the preview on the Appearance page

samples_start = {
	swatch_open: Bool.False,
	swatch_count: 0.U64,
	previews: Bool.True,
	notifications: Bool.True,
	volume: 60.I64,
	tab: "recent",
	recent: "report",
	syncing: Bool.False,
	animate: Bool.True,
	banner: Bool.True,
	low: 20.I64,
	high: 75.I64,
}

change_samples = |model, slot|
	match slot {
		SetSwatchOpen(open) => {
			..model,
			swatch_open: open,
			swatch_count: if open {
				model.swatch_count + 1
			} else {
				model.swatch_count
			},
		}
		SetPreviews(previews) => { ..model, previews }
		SetNotifications(notifications) => { ..model, notifications }
		SetVolume(volume) => { ..model, volume }
		SetTab(tab) => { ..model, tab }
		SetRecent(recent) => { ..model, recent }
		SetSyncing(syncing) => { ..model, syncing }
		SetAnimate(animate) => { ..model, animate }
		SetBanner(banner) => { ..model, banner }
		SetLow(low) => { ..model, low }
		SetHigh(high) => { ..model, high }
	}

qt_samples = QtObject.create(samples, "/samples")
	.with_public_props(
		|model| {
			swatch_open: model.swatch_open,
			swatch_note: "Opened: ${model.swatch_count.to_str()}x",
			previews: model.previews,
			notifications: model.notifications,
			volume: model.volume,
			tab: model.tab,
			recent: model.recent,
			syncing: model.syncing,
			animate: model.animate,
			banner: model.banner,
			low: model.low,
			high: model.high,
			range_note: "Selected window: ${model.low.to_str()}% to ${model.high.to_str()}%",
		},
	)
	.with_slots(|{ state, .. }, slot| Ok((change_samples(state, slot), [])))

# ---- Basic Input

wizard_start = {
	step: 0.U64,
	project: Forms.history("Fluent Studio"),
	email: "design@fluent.example",
	budget: { draft: "5000", value: 5000.Dec, problem: "" },
	note: "Complete the 3 steps to provision a workspace.",
}

basics_start = {
	note: "Press any button or link.",
	clicks: 0.U64,
	role: "cta",
	radius: 8.I64,
	low: 20.I64,
	high: 80.I64,
	rounded: Bool.True,
	motion: Bool.True,
	focus: Bool.False,
	adaptive: Bool.True,
	compact_rows: Bool.False,
	seats: { draft: "24", value: 24.Dec, problem: "" },
	price: { draft: "149.50", value: 149.5.Dec, problem: "" },
	wizard: wizard_start,
}

seat_limits = { low: 1.Dec, high: 500.Dec }

price_limits = { low: 0.Dec, high: 10000.Dec }

budget_limits = { low: 100.Dec, high: 50000.Dec }

project_note = |wizard| Forms.required(wizard.project.text, "Project name is required")

## Whether the step on screen can be left.
step_is_good = |wizard|
	match wizard.step {
		0 => project_note(wizard).tone != "error" and Forms.email(wizard.email).tone == "success"
		1 => wizard.budget.problem == ""
		_ => Bool.True
	}

last_step = 2.U64

change_basics = |model, slot| {
	wizard = model.wizard
	in_wizard = |next| { ..model, wizard: next }
	match slot {
		Press(name) => { ..model, note: "Pressed ${name}.", clicks: model.clicks + 1 }
		ResetClicks => { ..model, note: "Counter reset to 0.", clicks: 0 }
		SetRole(role) => { ..model, role }
		SetRadius(radius) => { ..model, radius }
		SetLow(low) => { ..model, low }
		SetHigh(high) => { ..model, high }
		SetRounded(rounded) => { ..model, rounded }
		SetMotion(motion) => { ..model, motion }
		SetFocus(focus) => { ..model, focus }
		# All on, unless all are on already.
		ToggleEffects => {
			on = !(model.rounded and model.motion and model.focus)
			{ ..model, rounded: on, motion: on, focus: on }
		}
		SetAdaptive(adaptive) => { ..model, adaptive }
		SetCompactRows(compact_rows) => { ..model, compact_rows }
		SetSeats(text) => { ..model, seats: Forms.number(model.seats, text, seat_limits) }
		SetPrice(text) => { ..model, price: Forms.number(model.price, text, price_limits) }
		AddSeats(by) => { ..model, seats: Forms.step(model.seats, by, seat_limits) }

		SetProject(text) => in_wizard({ ..wizard, project: Forms.edit(wizard.project, text) })
		PauseProject => in_wizard({ ..wizard, project: Forms.pause(wizard.project) })
		UndoProject => in_wizard({ ..wizard, project: Forms.undo(wizard.project) })
		RedoProject => in_wizard({ ..wizard, project: Forms.redo(wizard.project) })
		SetEmail(email) => in_wizard({ ..wizard, email })
		SetBudget(text) => in_wizard({ ..wizard, budget: Forms.number(wizard.budget, text, budget_limits) })
		Back => in_wizard({ ..wizard, step: wizard.step.minus_saturated(1) })
		Next =>
			if !step_is_good(wizard) {
				model
			} else if wizard.step < last_step {
				in_wizard({ ..wizard, step: wizard.step + 1 })
			} else {
				# Finish: a new wizard, for a project of the same name.
				project = wizard.project.text.trim()
				in_wizard({ ..wizard_start, project: Forms.history(project), note: "Provisioned workspace: ${project}." })
			}
	}
}

qt_basics = QtObject.create(basics, "/basics")
	.with_public_props(
		|model| {
			wizard = model.wizard
			email = Forms.email(wizard.email)
			checked = [model.rounded, model.motion, model.focus].count_if(|on| on)
			{
				note: "${model.note} (${model.clicks.to_str()} clicks)",
				clicks: model.clicks,
				role: model.role,
				radius: model.radius,
				low: model.low,
				high: model.high,
				range_note: "Range: ${model.low.to_str()}% to ${model.high.to_str()}%",
				rounded: model.rounded,
				motion: model.motion,
				focus: model.focus,
				# As Qt.CheckState has it: 1 is neither.
				effects: if checked == 0 {
					0.I64
				} else if checked == 3 {
					2
				} else {
					1
				},
				adaptive: model.adaptive,
				compact_rows: model.compact_rows,
				seats: model.seats.draft,
				seats_problem: model.seats.problem,
				price: model.price.draft,
				price_problem: model.price.problem,
				total: "NumberBox: ${Format.fixed(model.seats.value, 0, Format.us)} seats · ${Format.currency(model.price.value, Format.us)}",
				total_price: "${Format.currency(model.seats.value * model.price.value, Format.us)} in all",
				step: wizard.step,
				step_is_good: step_is_good(wizard),
				project: wizard.project.text,
				project_problem: project_note(wizard).text,
				can_undo: !wizard.project.past.is_empty(),
				can_redo: !wizard.project.future.is_empty(),
				email: wizard.email,
				email_tone: email.tone,
				email_note: email.text,
				budget: wizard.budget.draft,
				budget_problem: wizard.budget.problem,
				allocation: "Allocation: ${Format.fixed(wizard.budget.value, 0, Format.us)} credits",
				wizard_note: wizard.note,
			}
		},
	)
	.with_slots(
		|{ state, slots, .. }, slot| {
			if slot == Next and state.wizard.step == last_step {
				slots.send!(gallery, toast("Workspace provisioned", "Created ${state.wizard.project.text.trim()}.", "success"))
			}
			Ok((change_basics(state, slot), []))
		},
	)

# ---- Text & Pickers

lookup_options = [
	{ key: "data-grid", label: "DataGrid", detail: "Rows and columns" },
	{ key: "tree-grid", label: "TreeGrid", detail: "A tree with columns" },
	{ key: "number-box", label: "NumberBox", detail: "Numbers and sums" },
	{ key: "date-range", label: "DateRangePicker", detail: "From one day to another" },
	{ key: "command-palette", label: "CommandPalette", detail: "Ctrl+K" },
	{ key: "line-chart", label: "LineChart", detail: "Values over time" },
]

tag_options = [
	{ key: "fluent2", label: "Fluent 2" },
	{ key: "uia", label: "UI Automation" },
	{ key: "dcomp", label: "DirectComposition" },
	{ key: "zero-grant", label: "Zero-Grant" },
	{ key: "high-contrast", label: "High Contrast" },
]

pickers_start = {
	name: "Fluent 2 Gallery",
	passphrase: "fluent",
	notes: "Fluent 2 brings rounded geometry, layered surfaces,\nand Segoe Fluent Icons across every control.",
	command: "",
	submitted: "Press Enter to run a command.",
	release: "2026-12-09",
	deploy: "14:30",
	copied: "",
	owner_email: "ada@fluent.example",
	phone: "5552345678",
	sku: "FL2040",
	lookup: "",
	found: "Type to filter controls...",
	region: "us-west",
	tags: ["fluent2", "uia"],
	first_day: "2026-12-01",
	last_day: "2026-12-15",
}

schedule = |model|
	match (Forms.parse_date(model.release), Forms.parse_time(model.deploy)) {
		(Ok(date), Ok(time)) => "Scheduled: ${Forms.date(date)} at ${Forms.time(time)}"
		_ => "Not scheduled"
	}

sprint = |model|
	match (Forms.parse_date(model.first_day), Forms.parse_date(model.last_day)) {
		(Ok(first), Ok(last)) => {
			days = Forms.days(first, last)
			if days < 1 {
				"The last day is before the first"
			} else {
				"Selected window: ${Forms.date(first)} to ${Forms.date(last)} (${plural(days, "day")})"
			}
		}
		_ => "No date range selected"
	}

date_problem = |text| if Forms.parse_date(text).is_ok() {
	""
} else {
	"Enter a date like 2027-03-15"
}

time_problem = |text| if Forms.parse_time(text).is_ok() {
	""
} else {
	"Enter a time like 14:30"
}

lookup_matches = |text| {
	needle = text.trim().with_ascii_lowercased()
	if needle.is_empty() or lookup_options.any(|option| option.label == text) {
		[]
	} else {
		lookup_options.keep_if(|option| option.label.with_ascii_lowercased().contains(needle))
	}
}

change_pickers = |model, slot|
	match slot {
		SetName(name) => { ..model, name }
		SetPassphrase(passphrase) => { ..model, passphrase }
		SetNotes(notes) => { ..model, notes }
		SetCommand(command) => { ..model, command }
		Submit => {
			command = model.command.trim()
			{
				..model,
				submitted: if command.is_empty() {
					"Cleared command query."
				} else {
					"Submitted command: ${command}"
				},
			}
		}
		SetRelease(release) => { ..model, release }
		SetDeploy(deploy) => { ..model, deploy }
		Copy(_) => { ..model, copied: "Copied token string to clipboard." }
		SetOwnerEmail(owner_email) => { ..model, owner_email }
		SetPhone(text) => { ..model, phone: Forms.phone_digits(text) }
		SetSku(text) => { ..model, sku: Forms.sku_raw(text) }
		SetLookup(lookup) => { ..model, lookup }
		ChooseLookup(label) => { ..model, lookup: label, found: "Selected control: ${label}" }
		SetRegion(region) => { ..model, region }
		AddTag(key) => { ..model, tags: model.tags.append(key) }
		RemoveTag(key) => { ..model, tags: model.tags.drop_if(|tag| tag == key) }
		SetFirstDay(first_day) => { ..model, first_day }
		SetLastDay(last_day) => { ..model, last_day }
	}

qt_pickers = QtObject.create(pickers, "/pickers")
	.with_public_props(
		|model| {
			owner = Forms.email(model.owner_email)
			{
				name: model.name,
				passphrase: model.passphrase,
				passphrase_problem: Forms.passphrase(model.passphrase).text,
				notes: model.notes,
				notes_note: "${plural(model.notes.count_utf8_bytes(), "byte")}, ${plural(model.notes.split_on("\n").len(), "line")}",
				command: model.command,
				submitted: model.submitted,
				release: model.release,
				release_problem: date_problem(model.release),
				deploy: model.deploy,
				deploy_problem: time_problem(model.deploy),
				schedule: schedule(model),
				copied: model.copied,
				owner_email: model.owner_email,
				owner_tone: owner.tone,
				owner_note: owner.text,
				phone: Forms.phone(model.phone),
				sku: Forms.sku(model.sku),
				masked: "Masked raw: phone=${model.phone} · sku=${model.sku}",
				lookup: model.lookup,
				lookup_matches: lookup_matches(model.lookup),
				found: model.found,
				region: model.region,
				tags: tag_options.keep_if(|tag| List.contains(model.tags, tag.key)),
				more_tags: tag_options.drop_if(|tag| List.contains(model.tags, tag.key)),
				first_day: model.first_day,
				first_day_problem: date_problem(model.first_day),
				last_day: model.last_day,
				last_day_problem: date_problem(model.last_day),
				sprint: sprint(model),
			}
		},
	)
	.with_slots(
		|{ state, .. }, slot| {
			match slot {
				Copy(text) => Clipboard.write!(text)
				_ => {}
			}
			Ok((change_pickers(state, slot), []))
		},
	)

# ---- Collections & Data

collections_start = {
	palette: "default",
	control: "button",
	control_sort: { column: "", order: "" },
	node: "file-colors",
	open: ["root-design", "dir-tokens", "dir-controls"],
	system_node: "tg-viz",
	system_open: ["tg-root", "tg-tokens", "tg-controls"],
	metrics: Data.metrics,
	metric_sort: { column: "", order: "" },
	export_note: "Export the rows as CSV.",
	queue: Data.queue,
	queue_note: "Drag a row to another, or use the arrows.",
	flyout: Bool.False,
}

control_row = |{ key, name, category, status, version }| { key, name, category, status, version, tone: Data.status_tone(status) }

## A score that wasn't accepted stays in its cell, as it was typed.
metric_row = |row| {
	health = Data.health(row.score)
	{
		id: row.id,
		component: row.component,
		group: row.group,
		score: if row.problem == "" {
			row.score.to_str()
		} else {
			row.draft
		},
		problem: row.problem,
		coverage: row.coverage,
		health: health.label,
		tone: health.tone,
	}
}

average_score = |metrics| metrics.fold(0.Dec, |sum, row| sum + row.score.to_dec()) / metrics.len().to_dec()

change_collections = |model, slot|
	match slot {
		SetPalette(palette) => { ..model, palette }
		SetControl(control) => { ..model, control }
		SortControls(column) => { ..model, control_sort: Data.next_sort(model.control_sort, column) }
		SetNode(node) => { ..model, node }
		ToggleNode(key) => { ..model, open: Data.toggle(model.open, key) }
		SetSystemNode(system_node) => { ..model, system_node }
		ToggleSystemNode(key) => { ..model, system_open: Data.toggle(model.system_open, key) }
		EditScore(id, text) => { ..model, metrics: Data.edit_score(model.metrics, id, text) }
		SortMetrics(column) => { ..model, metric_sort: Data.next_sort(model.metric_sort, column) }
		Export(_) => { ..model, export_note: "Saved ${plural(model.metrics.len(), "row")}." }
		ExportFailed(problem) => { ..model, export_note: "Couldn't export: ${problem}" }
		MoveInQueue(key, target) =>
			if key == target {
				model
			} else {
				{ ..model, queue: Data.move(model.queue, key, target), queue_note: "Moved ${key} to the place of ${target}." }
			}
		StepInQueue(key, by) => {
			direction = if by < 0 {
				"up"
			} else {
				"down"
			}
			{ ..model, queue: Data.step(model.queue, key, by), queue_note: "Moved ${key} ${direction}." }
		}
		SetFlyout(flyout) => { ..model, flyout }
	}

qt_collections = QtObject.create(collections, "/collections")
	.with_public_props(
		|model| {
			palette: model.palette,
			control: model.control,
			controls: Data.sorted(Data.controls, model.control_sort, Data.compare_controls).map(control_row),
			control_sort: model.control_sort.column,
			control_order: model.control_sort.order,
			node: model.node,
			nodes: Data.visible(Data.project, model.open),
			system_node: model.system_node,
			system_nodes: Data.visible(Data.system, model.system_open),
			metrics: Data.sorted(model.metrics, model.metric_sort, Data.compare_metrics).map(metric_row),
			metric_sort: model.metric_sort.column,
			metric_order: model.metric_sort.order,
			average: "Average score ${Format.fixed(average_score(model.metrics), 1, Format.us)}",
			export_note: model.export_note,
			queue: model.queue,
			queue_order: "Queue order: ${Str.join_with(model.queue.map(|row| row.key), " > ")}",
			queue_note: model.queue_note,
			flyout: model.flyout,
		},
	)
	.with_slots(
		|{ state, .. }, slot| {
			match slot {
				Export(path) => Files.write!(path, Data.csv(state.metrics))?
				_ => {}
			}
			Ok((change_collections(state, slot), []))
		},
	)
	.handle_errors(
		|{ slots, .. }, err|
			match err {
				WriteFailed(problem) => Ok(slots.trigger!(ExportFailed(problem)))
				other => Err(other)
			},
	)

# ---- Layout & Navigation

start_docs = [
	{ key: "doc-tokens", title: "Tokens.roc", dirty: Bool.True, summary: "Unsaved semantic color & density token overrides." },
	{ key: "doc-shell", title: "Shell.roc", dirty: Bool.False, summary: "Adaptive NavigationView & BreadcrumbBar configuration." },
	{ key: "doc-charts", title: "Charts.roc", dirty: Bool.False, summary: "Line, bar, and donut analytics." },
]

layouts_start = {
	period: "24h",
	chips: ["mica", "rounded"],
	page: 1.I64,
	tab: "overview",
	view: "desktop",
	docs: start_docs,
	doc: "doc-tokens",
	next_doc: 4.U64,
	note: "Ready — choose a toolbar action.",
	refreshes: 0.U64,
	expanded: Bool.True,
	dropped: "Drop any files here.",
}

chip_options = [{ key: "mica", label: "Mica" }, { key: "rounded", label: "Rounded" }, { key: "dpi", label: "Per-Monitor DPI" }]

last_page = 12.I64

## Samples for each period: what the cards and the gauge show.
figures = |period|
	match period {
		"1h" => { frames: "3.8 ms", change: "-4% vs the hour before", parity: 96.I64 }
		"7d" => { frames: "4.6 ms", change: "+3% vs the week before", parity: 91 }
		_ => { frames: "4.1 ms", change: "-18% vs the day before", parity: 94 }
	}

## Closing the document on screen shows the next one, or else the last.
close_doc = |model, key| {
	index = model.docs.find_first_index(|doc| doc.key == key) ?? 0
	docs = model.docs.drop_if(|doc| doc.key == key)
	neighbour = docs.get(index).map_ok(|doc| doc.key) ?? (docs.last().map_ok(|doc| doc.key) ?? "")
	{
		..model,
		docs,
		doc: if model.doc == key {
			neighbour
		} else {
			model.doc
		},
	}
}

## "file:///C:/a/sample.txt" is sample.txt.
file_name = |url|
	match Str.split_last(url, "/") {
		Ok({ after, .. }) => after
		Err(_) => url
	}

change_layouts = |model, slot|
	match slot {
		SetPeriod(period) => { ..model, period }
		ToggleChip(key) => { ..model, chips: Data.toggle(model.chips, key) }
		SetPage(page) => if page < 1 or page > last_page {
			model
		} else {
			{ ..model, page }
		}
		SetTab(tab) => { ..model, tab }
		SetView(view) => { ..model, view }
		SetDoc(doc) => { ..model, doc }
		CloseDoc(key) => close_doc(model, key)
		RestoreDocs => { ..model, docs: start_docs, doc: "doc-tokens" }
		NewDoc => {
			n = model.next_doc.to_str()
			title = "Scratch-${n}.roc"
			{
				..model,
				docs: model.docs.append({ key: "doc-${n}", title, dirty: Bool.True, summary: "Newly created document tab #${n}." }),
				doc: "doc-${n}",
				next_doc: model.next_doc + 1,
				note: "Created ${title}.",
			}
		}
		SaveDoc =>
			match model.docs.find_first(|doc| doc.key == model.doc) {
				Ok({ title, .. }) => {
					..model,
					docs: model.docs.map(
						|doc| if doc.key == model.doc {
							{ ..doc, dirty: Bool.False }
						} else {
							doc
						},
					),
					note: "Saved ${title}.",
				}
				Err(_) => { ..model, note: "No active document tab to save." }
			}
		Refresh => { ..model, refreshes: model.refreshes + 1, note: "Refreshed preview (#${(model.refreshes + 1).to_str()})." }
		SetExpanded(expanded) => { ..model, expanded }
		Drop(urls) => {
			..model,
			dropped: if List.is_empty(urls) {
				"No files dropped."
			} else {
				"Received ${urls.len().to_str()} file(s): ${Str.join_with(List.map(urls, file_name), ", ")}"
			},
		}
	}

qt_layouts = QtObject.create(layouts, "/layouts")
	.with_public_props(
		|model| {
			shown = figures(model.period)
			{
				period: model.period,
				frames: shown.frames,
				change: shown.change,
				parity: shown.parity,
				chips: chip_options.map(|{ key, label }| { key, label, on: List.contains(model.chips, key) }),
				page: model.page,
				page_note: "Page ${model.page.to_str()} of ${last_page.to_str()}",
				first_page: model.page == 1,
				last_page: model.page == last_page,
				tab: model.tab,
				tab_note: match model.tab {
					"specs" => "Underline tabs highlight the active section with a 3 DIP accent pill."
					"tokens" => "Every tab strip follows the theme, light or dark."
					_ => "Overview content under a row of tabs."
				},
				view: model.view,
				view_note: if model.view == "compact" {
					"Compact layout tightens stack gaps to 4/8 DIP."
				} else {
					"Desktop layout uses 16/20 DIP card spacing on the 4 DIP grid."
				},
				docs: model.docs.map(|{ key, title, dirty, .. }| { key, title, dirty }),
				doc: model.doc,
				doc_note: match model.docs.find_first(|doc| doc.key == model.doc) {
					Ok({ title, summary, .. }) => "${title}: ${summary}"
					Err(_) => "All document tabs closed."
				},
				note: model.note,
				expanded: model.expanded,
				dropped: model.dropped,
			}
		},
	)
	.with_slots(|{ state, .. }, slot| Ok((change_layouts(state, slot), [])))

# ---- Status & Overlays

overlays_start = {
	banner: Bool.True,
	note: "Inspect banners, menus, tooltips, or open the ContentDialog.",
	progress: 68.I64,
	animate: Bool.True,
	tip: Bool.False,
	dialog: Bool.False,
	keep_rounded: Bool.True,
	alert: "",
}

change_overlays = |model, slot|
	match slot {
		SetBanner(banner) => { ..model, banner }
		SetProgress(progress) => { ..model, progress }
		SetAnimate(animate) => { ..model, animate }
		SetKeepRounded(keep_rounded) => { ..model, keep_rounded }
		PushSuccess => { ..model, note: "Pushed passive Success toast." }
		TriggerAlert => { ..model, alert: "Alert: Contrast check failed on custom override." }
		SetTip(tip) => {
			..model,
			tip,
			note: if tip {
				"Opened TeachingTip."
			} else {
				"Closed TeachingTip."
			},
		}
		OpenDialog => { ..model, dialog: Bool.True }
		CancelDialog => { ..model, dialog: Bool.False, note: "ContentDialog cancelled." }
		ApplyDialog => { ..model, dialog: Bool.False, note: "Applied Fluent 2 preset from ContentDialog." }
		# From the menus.
		ChooseTheme(theme) => { ..model, note: "Menu: ${Theme.find(theme).label}." }
		ChooseMode(mode) => { ..model, note: "Context menu: ${Theme.mode_label(mode)} mode." }
	}

qt_overlays = QtObject.create(overlays, "/overlays")
	.with_public_props(
		|model| {
			banner: model.banner,
			note: model.note,
			progress: model.progress,
			progress_note: "Determinate progress (${model.progress.to_str()}%)",
			animate: model.animate,
			tip: model.tip,
			dialog: model.dialog,
			keep_rounded: model.keep_rounded,
			alert: model.alert,
		},
	)
	.with_slots(
		|{ state, slots, .. }, slot| {
			# What the others are told.
			match slot {
				PushSuccess => slots.send!(gallery, toast("Tokens synchronized", "Applied Fluent 2 tokens across surfaces.", "success"))
				TriggerAlert => slots.send!(gallery, toast("Contrast violation", "Override contrast dropped below 4.5:1.", "critical"))
				ApplyDialog => slots.send!(gallery, toast("Preset applied", "Updated active Fluent 2 preset.", "success"))
				ChooseTheme(theme) => slots.send!(look, ApplyTheme(theme))
				ChooseMode(mode) => slots.send!(look, SetMode(mode))
				_ => {}
			}
			Ok((change_overlays(state, slot), []))
		},
	)

# ---- Graphics & Surfaces

graph_nodes = [
	{ id: 0.I64, label: "Tokens", role: "Palette & Type", value: "42 tokens", x: 90.I64, y: 120.I64 },
	{ id: 1, label: "Primitives", role: "Scene graph", value: "60 FPS", x: 250, y: 70 },
	{ id: 2, label: "Controls", role: "Fluent 2 UI", value: "36 widgets", x: 410, y: 140 },
	{ id: 3, label: "Surfaces", role: "Mica & Shaders", value: "5 backdrops", x: 570, y: 95 },
]

graphics_start = { zoom: 1.Dec, x: 0.I64, y: 0.I64, node: 0.I64, locale: "en-US" }

## Zooming keeps the point (180, 72) in its place, as the original does.
zoom_to = |model, zoom| {
	place = |center| (center * (1 - zoom)).round_to_i64_try() ?? 0
	{ ..model, zoom, x: place(180), y: place(72) }
}

change_graphics = |model, slot|
	match slot {
		ZoomTo(zoom) => zoom_to(model, zoom)
		# With the wheel: between a half and four times.
		ZoomBy(factor) => zoom_to(
			model,
			if model.zoom * factor < 0.5 {
				0.5
			} else if model.zoom * factor > 4 {
				4
			} else {
				model.zoom * factor
			},
		)
		PanTo(x, y) => { ..model, x, y }
		ResetView => { ..model, zoom: 1, x: 0, y: 0 }
		SetNode(node) => { ..model, node }
		SetLocale(locale) => { ..model, locale }
	}

donut = [{ label: "Roc", value: 68.I64 }, { label: "Scene graph", value: 22 }, { label: "Windows", value: 10 }]

qt_graphics = QtObject.create(graphics, "/graphics")
	.with_public_props(
		|model| {
			place = Format.locale(model.locale)
			{
				zoom: model.zoom,
				x: model.x,
				y: model.y,
				view: "Viewport: ${Format.fixed(model.zoom, 2, Format.us)}x · Pan (${model.x.to_str()}, ${model.y.to_str()})",
				nodes: graph_nodes,
				node: model.node,
				selected: match graph_nodes.find_first(|node| node.id == model.node) {
					Ok({ label, role, value, .. }) => "Selected: ${label} — ${role} (${value})"
					Err(_) => "Nothing selected"
				},
				locale: model.locale,
				amounts: "Compact: ${Format.compact(1480000, place)} · Currency: ${Format.currency(84250.75, place)}",
				sizes: "Delta: ${Format.percent_change(0.142, place)} · Size: ${Format.fixed(6.5, 1, place)} MiB · Build: ${Format.fixed(4.12, 1, place)} s",
				frame_rates: [58.2, 59.4, 60.0, 59.8, 60.0, 59.6, 60.0, 60.0, 59.9, 60.0],
				frame_times: [5.1, 4.4, 3.9, 4.2, 3.6, 3.8, 3.4, 3.7],
				throughput: [42.Dec, 51, 57, 60, 60, 60],
				throughput_before: [24.Dec, 29, 31, 34, 33, 35],
				bar_groups: ["Input", "Forms", "Data", "Shell", "Charts"],
				bar_controls: [14.Dec, 11, 9, 16, 12],
				bar_specs: [12.Dec, 9, 11, 13, 10],
				donut: donut,
			}
		},
	)
	.with_slots(|{ state, .. }, slot| Ok((change_graphics(state, slot), [])))

main = |{}|
	QApp.new({})
		.register(qt_gallery.init(QtSingleton(gallery_start)))
		.register(qt_look.init(QtSingleton(look_start)))
		.register(qt_samples.init(QtSingleton(samples_start)))
		.register(qt_basics.init(QtSingleton(basics_start)))
		.register(qt_pickers.init(QtSingleton(pickers_start)))
		.register(qt_collections.init(QtSingleton(collections_start)))
		.register(qt_layouts.init(QtSingleton(layouts_start)))
		.register(qt_overlays.init(QtSingleton(overlays_start)))
		.register(qt_graphics.init(QtSingleton(graphics_start)))
		.load_qml("qml/Main.qml")
		.handle_errors(
			|{ object, message, logger, .. }, err|
				match err {
					BadMessage(text) => logger.log_error!("${object} ${message}: bad message ${text}")
					_ => {}
				},
		)
		.run()

# Revert goes back to what was saved, not to the defaults.
expect {
	saved = look_start |> change_look(SetTheme("library")) |> change_look(Save)
	changed = saved |> change_look(SetHue(120)) |> change_look(SetBorder("custom"))
	reverted = changed |> change_look(Revert)
	saved.note == "Saved Library for this session." and frame_of(changed).border == "#38C838" and frame_of(reverted).border == "" and reverted.choice.theme == "library"
}

# Undo brings back the theme from before `ApplyTheme`, once.
expect {
	undone = look_start |> change_look(SetTheme("forest")) |> change_look(ApplyTheme("iris")) |> change_look(UndoTheme)
	undone.choice.theme == "forest" and (undone |> change_look(SetTheme("rose")) |> change_look(UndoTheme)).choice.theme == "rose"
}

# The swatch counts how often it was opened, not closed.
expect {
	twice = samples_start |> change_samples(SetSwatchOpen(Bool.True)) |> change_samples(SetSwatchOpen(Bool.False)) |> change_samples(SetSwatchOpen(Bool.True))
	twice.swatch_count == 2
}

# The wizard stays on a step until it is good, and Finish starts it again.
expect {
	stuck = basics_start |> change_basics(SetEmail("nobody")) |> change_basics(Next)
	finished = basics_start |> change_basics(SetProject(" Fluent 0.4 ")) |> change_basics(Next) |> change_basics(Next) |> change_basics(Next)
	stuck.wizard.step == 0 and finished.wizard.step == 0 and finished.wizard.note == "Provisioned workspace: Fluent 0.4." and finished.wizard.project.text == "Fluent 0.4"
}

expect (basics_start |> change_basics(ToggleEffects) |> change_basics(SetMotion(Bool.False)) |> change_basics(ToggleEffects)).motion

expect lookup_matches("gr").map(|option| option.label) == ["DataGrid", "TreeGrid"]
expect sprint(pickers_start) == "Selected window: 2026-12-01 to 2026-12-15 (15 days)"
expect sprint({ ..pickers_start, last_day: "2026-11-30" }) == "The last day is before the first"
expect (pickers_start |> change_pickers(SetCommand("  open  ")) |> change_pickers(Submit)).submitted == "Submitted command: open"
expect (pickers_start |> change_pickers(AddTag("dcomp")) |> change_pickers(RemoveTag("fluent2"))).tags == ["uia", "dcomp"]

expect {
	moved = collections_start |> change_collections(StepInQueue("default", 1))
	moved.queue_note == "Moved default down." and moved.queue.map(|row| row.key) == ["iris", "default", "forest", "amber"]
}

expect average_score(Data.metrics) == 80

# Closing the document on screen shows its neighbour.
expect {
	closed = layouts_start |> change_layouts(SetDoc("doc-shell")) |> change_layouts(CloseDoc("doc-shell"))
	none = closed |> change_layouts(CloseDoc("doc-tokens")) |> change_layouts(CloseDoc("doc-charts"))
	closed.doc == "doc-charts" and none.doc == "" and (none |> change_layouts(SaveDoc)).note == "No active document tab to save."
}

expect (layouts_start |> change_layouts(Drop(["file:///C:/a/sample.txt"]))).dropped == "Received 1 file(s): sample.txt"

expect (overlays_start |> change_overlays(OpenDialog) |> change_overlays(ApplyDialog)).dialog == Bool.False

expect {
	view = graphics_start |> change_graphics(ZoomTo(1.5))
	(view.x, view.y) == (-90, -36) and (view |> change_graphics(ResetView)) == graphics_start
}
