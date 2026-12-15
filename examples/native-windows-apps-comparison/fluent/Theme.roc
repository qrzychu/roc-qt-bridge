## The gallery's themes, and the colors they give the window.
Theme := [].{

	## As in the original: an accent, and for light and for dark the window behind
	## everything, the cards on it, and the text.
	Theme : { key : Str, label : Str, accent : Rgb, summary : Str, light : Surfaces, dark : Surfaces }

	Surfaces : { window : Rgb, card : Rgb, text : Rgb }

	Rgb : { red : I64, green : I64, blue : I64 }

	all : List(Theme.Theme)
	all = [
		theme("default", "Windows 11 Default", rgb(0, 120, 212), "Windows 11's neutral greys with the Communication Blue accent.", windows_light, windows_dark),
		theme("iris", "Iris", rgb(99, 91, 255), "Electric indigo accent paired with cool lavender-tinted Fluent surfaces.", surfaces(rgb(244, 243, 251), rgb(252, 252, 255), rgb(28, 26, 46)), surfaces(rgb(26, 25, 38), rgb(36, 35, 54), rgb(244, 243, 255))),
		theme("forest", "Forest", rgb(16, 124, 16), "Botanical green accent over calm sage and deep pine layers.", surfaces(rgb(241, 246, 242), rgb(250, 253, 250), rgb(23, 35, 25)), surfaces(rgb(25, 34, 27), rgb(34, 46, 37), rgb(239, 248, 240))),
		theme("amber", "Amber", rgb(202, 80, 16), "Terracotta accent on sandstone paper and espresso dark cards.", surfaces(rgb(248, 244, 239), rgb(255, 253, 249), rgb(40, 29, 22)), surfaces(rgb(35, 29, 25), rgb(48, 39, 33), rgb(250, 243, 236))),
		theme("rose", "Rose", rgb(194, 57, 179), "Orchid accent with soft blush and plum-charcoal grounds.", surfaces(rgb(248, 243, 247), rgb(255, 252, 254), rgb(39, 26, 37)), surfaces(rgb(35, 26, 34), rgb(48, 35, 46), rgb(251, 240, 249))),
		theme("slate", "Slate", rgb(76, 90, 103), "Steel accent paired with neutral monochrome surfaces.", surfaces(rgb(242, 244, 247), rgb(250, 251, 252), rgb(26, 32, 38)), surfaces(rgb(27, 32, 38), rgb(37, 44, 52), rgb(236, 240, 244))),
		theme("library", "Library", rgb(122, 31, 43), "Warm paper, ink and an oxblood accent.", surfaces(rgb(251, 246, 236), rgb(243, 234, 217), rgb(43, 33, 24)), surfaces(rgb(34, 29, 25), rgb(46, 39, 33), rgb(237, 227, 207))),
		theme("planner", "Planner", rgb(63, 81, 181), "Cool blue-grey with an indigo accent.", surfaces(rgb(244, 246, 251), rgb(232, 236, 245), rgb(30, 36, 51)), surfaces(rgb(26, 29, 41), rgb(36, 40, 56), rgb(227, 231, 242))),
		theme("terminal", "Terminal", rgb(38, 208, 224), "Near-black panes and a cyan prompt.", surfaces(rgb(243, 241, 234), rgb(232, 229, 219), rgb(30, 35, 38)), surfaces(rgb(12, 15, 18), rgb(21, 26, 31), rgb(214, 226, 231))),
		theme("ledger", "Ledger", rgb(214, 138, 18), "Slate surfaces with an amber accent.", surfaces(rgb(243, 245, 248), rgb(230, 234, 240), rgb(24, 32, 43)), surfaces(rgb(19, 24, 31), rgb(29, 36, 46), rgb(226, 232, 240))),
		theme("darkroom", "Darkroom", rgb(230, 126, 44), "Graphite and a safelight orange.", surfaces(rgb(242, 241, 239), rgb(230, 228, 225), rgb(31, 30, 29)), surfaces(rgb(24, 24, 26), rgb(35, 35, 38), rgb(232, 229, 224))),
	]

	find : Str -> Theme.Theme
	find = |key| Theme.all.find_first(|t| t.key == key) ?? theme("default", "Windows 11 Default", rgb(0, 120, 212), "", windows_light, windows_dark)

	## What the user chose on the Appearance page.
	Choice : { mode : Str, theme : Str, backdrop : Str, density : Str, accent_title : Bool, custom_palette : Bool, custom_accent : Bool, hue : I64, border : Str, corners : Str }

	defaults : Theme.Choice
	defaults = { mode: "system", theme: "default", backdrop: "mica", density: "standard", accent_title: Bool.False, custom_palette: Bool.True, custom_accent: Bool.False, hue: 210, border: "system", corners: "rounded" }

	accent : Theme.Choice -> Theme.Rgb
	accent = |choice| if choice.custom_accent {
		Theme.hue_color(choice.hue)
	} else {
		Theme.find(choice.theme).accent
	}

	summary : Theme.Choice -> Str
	summary = |choice| {
		about = if choice.custom_accent {
			"Custom hue at ${choice.hue.to_str()}°."
		} else {
			Theme.find(choice.theme).summary
		}
		"Accent ${Theme.hex(Theme.accent(choice))} — ${about}"
	}

	## The colors for QML, for light and for dark. The accent is changed until
	## white (in light) or black (in dark) text on it can be read, as Windows does
	## with its accent shades.
	colors : Theme.Choice -> { light : { window : Str, card : Str, text : Str, accent : Str }, dark : { window : Str, card : Str, text : Str, accent : Str } }
	colors = |choice| {
		base = if choice.custom_palette {
			Theme.find(choice.theme)
		} else {
			Theme.find("default")
		}
		strings = |from, shade| { window: Theme.hex(from.window), card: Theme.hex(from.card), text: Theme.hex(from.text), accent: Theme.hex(shade) }
		{
			light: strings(base.light, toward(Theme.accent(choice), rgb(0, 0, 0), |c| Theme.contrast(c, rgb(255, 255, 255)) >= 4)),
			dark: strings(base.dark, toward(Theme.accent(choice), rgb(255, 255, 255), |c| Theme.contrast(c, rgb(0, 0, 0)) >= 7.5)),
		}
	}

	## Around the color wheel, at one saturation and brightness.
	hue_color : I64 -> Theme.Rgb
	hue_color = |degrees| {
		hue = degrees.mod_by(360)
		high = 200
		low = 56
		step = (high - low) * hue.mod_by(60) // 60
		rise = low + step
		fall = high - step
		match hue // 60 {
			0 => rgb(high, rise, low)
			1 => rgb(fall, high, low)
			2 => rgb(low, high, rise)
			3 => rgb(low, fall, high)
			4 => rgb(rise, low, high)
			_ => rgb(high, low, fall)
		}
	}

	hex : Theme.Rgb -> Str
	hex = |{ red, green, blue }| {
		digits = "0123456789ABCDEF".to_utf8()
		pair = |n| [digits.get((n // 16).to_u64_wrap()) ?? '0', digits.get(n.mod_by(16).to_u64_wrap()) ?? '0']
		"#".concat(Str.from_utf8_lossy(pair(red).concat(pair(green)).concat(pair(blue))))
	}

	## How well two colors can be told apart, from 1 to 21, as in WCAG but with a
	## gamma of 2 instead of 2.4: close, and without powers.
	contrast : Theme.Rgb, Theme.Rgb -> Dec
	contrast = |a, b| {
		x = luminance(a) + 0.05
		y = luminance(b) + 0.05
		if x > y {
			x / y
		} else {
			y / x
		}
	}

	mode_label : Str -> Str
	mode_label = |mode|
		match mode {
			"light" => "Light"
			"dark" => "Dark"
			_ => "System"
		}

	backdrop_label : Str -> Str
	backdrop_label = |backdrop|
		match backdrop {
			"mica" => "Mica"
			"mica-alt" => "Mica Alt"
			"acrylic" => "Acrylic"
			"glow" => "Ambient Glow"
			_ => "Solid"
		}

	density_label : Str -> Str
	density_label = |density|
		match density {
			"compact" => "Compact"
			"comfortable" => "Comfortable"
			_ => "Standard"
		}

	## How high a row is, and the space between things.
	density_sizes : Str -> { row : I64, gap : I64 }
	density_sizes = |density|
		match density {
			"compact" => { row: 28, gap: 8 }
			"comfortable" => { row: 40, gap: 16 }
			_ => { row: 32, gap: 12 }
		}

	## WinUI's widths for a navigation pane that is a drawer, icons only, or open.
	breakpoint : I64 -> Str
	breakpoint = |width| if width < 641 {
		"Compact"
	} else if width < 1008 {
		"Medium"
	} else {
		"Expanded"
	}
}

rgb = |red, green, blue| { red, green, blue }

surfaces = |window, card, text| { window, card, text }

theme = |key, label, accent, summary, light, dark| { key, label, accent, summary, light, dark }

windows_light = surfaces(rgb(243, 243, 243), rgb(251, 251, 251), rgb(27, 27, 27))

windows_dark = surfaces(rgb(32, 32, 32), rgb(43, 43, 43), rgb(255, 255, 255))

luminance : Theme.Rgb -> Dec
luminance = |{ red, green, blue }| {
	square = |channel| {
		part = channel.to_dec() / 255
		part * part
	}
	0.2126 * square(red) + 0.7152 * square(green) + 0.0722 * square(blue)
}

## Mixes more and more of `target` into the color, until it is good.
toward : Theme.Rgb, Theme.Rgb, (Theme.Rgb -> Bool) -> Theme.Rgb
toward = |from, target, good| {
	mix = |a, b, percent| a + (b - a) * percent // 100
	var $best = from
	var $percent = 0.I64
	while !good($best) and $percent < 100 {
		$percent = $percent + 4
		$best = rgb(mix(from.red, target.red, $percent), mix(from.green, target.green, $percent), mix(from.blue, target.blue, $percent))
	}
	$best
}

expect Theme.find("iris").label == "Iris"
expect Theme.find("no such theme").key == "default"
expect Theme.hex(Theme.hue_color(120)) == "#38C838"
expect Theme.hue_color(-120) == Theme.hue_color(240)
expect Theme.summary({ ..Theme.defaults, custom_accent: Bool.True, hue: 120 }) == "Accent #38C838 — Custom hue at 120°."
expect Theme.contrast(rgb(0, 0, 0), rgb(255, 255, 255)) == 21
expect Theme.colors(Theme.defaults).light.accent == "#0078D4"

# Text on the accent can be read in every theme.
expect
	Theme.all.all(
		|t| {
			shades = Theme.colors({ ..Theme.defaults, theme: t.key })
			shades.light.accent != "" and shades.dark.accent != shades.light.accent
		},
	)

# Without the theme's palette only its accent is left.
expect {
	colors = Theme.colors({ ..Theme.defaults, theme: "library", custom_palette: Bool.False })
	colors.light.window == "#F3F3F3" and colors.light.accent == "#7A1F2B"
}
expect [640, 800, 1120].map(Theme.breakpoint) == ["Compact", "Medium", "Expanded"]
