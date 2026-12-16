## What is in the gallery: its pages, the search, the command palette, and the
## queue of toasts.
Catalog := [].{
	Page : { key : Str, label : Str, icon : Str, summary : Str, words : Str }

	## The icons are characters of the Segoe Fluent Icons font.
	pages : List(Catalog.Page)
	pages = [
		{ key: "tokens", label: "Tokens & Themes", icon: "\u(E80F)", summary: "Type, surfaces, density and the colors that everything else is made of.", words: "tokens themes typography display title body caption monospace surfaces elevation accent tint border radius swatch palette light dark colors density scope custom control" },
		{ key: "appearance", label: "Appearance", icon: "\u(E713)", summary: "Try a palette, change the title bar and set limits on window size.", words: "accent hue theme palette border corners resize sizing compact density preview progress ring mica" },
		{ key: "basic-input", label: "Basic Input", icon: "\u(E70F)", summary: "Buttons, checkboxes, switches, sliders, number boxes and a form in three steps.", words: "basic input button standard accent subtle critical disabled checkbox aggregate mixed toggle switch radio group slider range combo box link hyperlink number box wizard stepper undo redo" },
		{ key: "text-pickers", label: "Text & Pickers", icon: "\u(E787)", summary: "Validated fields, masks, suggestions, tags, dates and times.", words: "text pickers field password validation error disabled area multiline search date calendar time clock copy clipboard mask auto suggest combo tag range" },
		{ key: "collections", label: "Collections & Data", icon: "\u(E8B7)", summary: "Lists, trees, sortable and editable tables, and rows to drag.", words: "collections data list box view sortable columns pill tree grid folder file inline edit heat drag drop reorder flyout csv export" },
		{ key: "layout", label: "Layout & Navigation", icon: "\u(E71C)", summary: "Cards with figures, gauges, tabs, a toolbar, an expander and split panes.", words: "layout navigation tabs underline segmented document closable toolbar separator expander accordion split pane file drop target kpi gauge chip pagination" },
		{ key: "status-overlays", label: "Status & Overlays", icon: "\u(E946)", summary: "Info bars, badges, progress, placeholders, toasts, menus and dialogs.", words: "status overlays info bar banner informational success warning critical badge progress bar ring menu context tooltip dialog modal skeleton empty state teaching tip toast" },
		{ key: "graphics", label: "Graphics & Surfaces", icon: "\u(E9D9)", summary: "A canvas to pan and zoom, small charts, and numbers per locale.", words: "graphics surfaces canvas vector gradient pan zoom viewport marks chart sparkline bullet line bar donut format locale" },
	]

	find : Str -> Catalog.Page
	find = |key| Catalog.pages.find_first(|page| page.key == key) ?? { key, label: "", icon: "", summary: "", words: "" }

	search : Str -> List(Catalog.Page)
	search = |query| Catalog.pages.keep_if(|page| matches(query, "${page.label} ${page.summary} ${page.words}"))

	## What a command does; the gallery sends it to the object that can.
	Command : { key : Str, title : Str, group : Str, detail : Str }

	## `themes`: theirs are commands too.
	commands : List({ key : Str, label : Str }) -> List(Catalog.Command)
	commands = |themes|
		Catalog.pages.map(|page| { key: "page:${page.key}", title: "Go to ${page.label}", group: "Categories", detail: page.summary })
			.concat([
				{ key: "mode:light", title: "Switch to Light Mode", group: "Appearance", detail: "Alt+L" },
				{ key: "mode:dark", title: "Switch to Dark Mode", group: "Appearance", detail: "Alt+D" },
				{ key: "density:compact", title: "Density: Compact", group: "Density", detail: "Rows of 28 pixels" },
				{ key: "density:standard", title: "Density: Standard", group: "Density", detail: "Rows of 32 pixels" },
				{ key: "density:comfortable", title: "Density: Comfortable", group: "Density", detail: "Rows of 40 pixels, for touch" },
				{ key: "open:inspector", title: "Toggle Theme Inspector", group: "Window", detail: "Ctrl+I" },
				{ key: "open:dialog", title: "Open ContentDialog", group: "Window", detail: "On Status & Overlays" },
			])
			.concat(themes.map(|theme| { key: "theme:${theme.key}", title: "Theme: ${theme.label}", group: "Themes", detail: "" }))

	find_commands : Str, List(Catalog.Command) -> List(Catalog.Command)
	find_commands = |query, all| all.keep_if(|command| matches(query, "${command.title} ${command.group} ${command.detail}"))

	## `action` is the text of its button, or "".
	Toast : { toast_id : U64, title : Str, message : Str, severity : Str, action : Str }

	Toasts : { next_id : U64, waiting : List(Catalog.Toast) }

	## So many are on screen at once; `toasts_kept` are kept in all.
	toasts_shown : U64
	toasts_shown = 3

	push : Catalog.Toasts, { title : Str, message : Str, severity : Str, action : Str } -> Catalog.Toasts
	push = |{ next_id, waiting }, { title, message, severity, action }|
		if waiting.len() >= toasts_kept {
			{ next_id, waiting }
		} else {
			{ next_id: next_id + 1, waiting: waiting.append({ toast_id: next_id, title, message, severity, action }) }
		}

	dismiss : Catalog.Toasts, U64 -> Catalog.Toasts
	dismiss = |toasts, id| { ..toasts, waiting: toasts.waiting.drop_if(|toast| toast.toast_id == id) }

	dismiss_actions : Catalog.Toasts -> Catalog.Toasts
	dismiss_actions = |toasts| { ..toasts, waiting: toasts.waiting.drop_if(|toast| toast.action != "") }
}

toasts_kept = 9.U64

## Every word of the query is in the text.
matches : Str, Str -> Bool
matches = |query, text| {
	words = query.with_ascii_lowercased().split_on(" ")
	words.all(|word| text.with_ascii_lowercased().contains(word))
}

expect Catalog.search("").len() == 8
expect Catalog.search("  DIALOG ").map(|page| page.key) == ["status-overlays"]
expect Catalog.search("range slider").map(|page| page.key) == ["basic-input"]
expect Catalog.search("gradient").map(|page| page.key) == ["graphics"]
expect Catalog.search("no such control") == []
expect Catalog.find_commands("iris", Catalog.commands([{ key: "iris", label: "Iris" }])).map(|command| command.key) == ["theme:iris"]

# A toast too many is dropped; the others keep their order.
expect {
	toast = { title: "a", message: "", severity: "success", action: "" }
	full = List.repeat(toast, 12).fold({ next_id: 1, waiting: [] }, Catalog.push)
	full.waiting.len() == 9 and (full |> Catalog.dismiss(1)).waiting.first().map_ok(|t| t.toast_id) == Ok(2)
}
