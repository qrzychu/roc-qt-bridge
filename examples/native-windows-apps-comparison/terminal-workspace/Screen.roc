## What a terminal shows: a grid of characters with colours, and a cursor.
## `feed` gives it the output of a program, with the escape sequences in it.
##
## It knows what shells use: moving the cursor, erasing, inserting and deleting,
## colours, scrolling, and the second screen of programs like `more` and `vim`.
Screen := [].{
	## The numbers are those of the usual 256 colours.
	Color : [Theme, Indexed(U8), Rgb(U8, U8, U8)]

	Ink : { fg : Screen.Color, bg : Screen.Color, bold : Bool, inverse : Bool }

	## `char` is a Unicode code point. One that is two columns wide, like a
	## Chinese character, has a cell with 0 after it.
	Cell : { char : U32, ink : Screen.Ink }

	Cursor : { x : U64, y : U64 }

	State : {
		columns : U64,
		rows : U64,
		# Always `rows` of them. What is missing at the end of a line is empty.
		lines : List(List(Screen.Cell)),
		# The lines that scrolled off at the top, and how many there ever were.
		above : List(List(Screen.Cell)),
		scrolled : U64,
		# While a program uses the second screen: the lines of the first.
		first_screen : List(List(Screen.Cell)),
		# `x` is `columns` after a character in the last column: the line only
		# wraps if another one comes.
		cursor : Screen.Cursor,
		saved : Screen.Cursor,
		visible : Bool,
		ink : Screen.Ink,
		# The rows that scroll: from `top` to before `bottom`.
		top : U64,
		bottom : U64,
		# An escape sequence of which the rest hasn't come yet.
		held : List(U8),
		# What the program asked the terminal, answered: send it back.
		reply : Str,
		title : Str,
	}

	new : { columns : U64, rows : U64 } -> Screen.State
	new = |{ columns, rows }| {
		columns,
		rows,
		lines: List.repeat([], rows),
		above: [],
		scrolled: 0,
		first_screen: [],
		cursor: { x: 0, y: 0 },
		saved: { x: 0, y: 0 },
		visible: Bool.True,
		ink: plain_ink,
		top: 0,
		bottom: rows,
		held: [],
		reply: "",
		title: "",
	}

	## The pseudoconsole sends the lines again in the new width, if need be.
	resize : Screen.State, { columns : U64, rows : U64 } -> Screen.State
	resize = |s, { columns, rows }| {
		inside = |{ x, y }| { x: x.min(columns - 1), y: y.min(rows - 1) }
		{
			..s,
			columns,
			rows,
			lines: fit(s.lines, columns, rows),
			first_screen: if s.first_screen.is_empty() { [] } else { fit(s.first_screen, columns, rows) },
			cursor: inside(s.cursor),
			saved: inside(s.saved),
			top: 0,
			bottom: rows,
		}
	}

	feed : Screen.State, Str -> Screen.State
	feed = |before, output| {
		bytes = before.held.concat(output.to_utf8())
		var $s = { ..before, held: [], reply: "" }
		var $pos = 0
		while $pos < bytes.len() {
			byte = bytes.get($pos) ?? 0
			if byte == 27 {
				match sequence(bytes, $pos + 1) {
					Complete({ next, what }) => {
						$s = apply($s, what)
						$pos = next
					}
					Cut => {
						# One that never ends is dropped.
						rest = bytes.drop_first($pos)
						$s = { ..$s, held: if rest.len() > 4096 { [] } else { rest } }
						$pos = bytes.len()
					}
				}
			} else if byte < 32 or byte == 127 {
				$s = control($s, byte)
				$pos = $pos + 1
			} else {
				# Everything up to the next control character at once.
				{ cells, next } = printable(bytes, $pos, $s.ink)
				$s = put($s, cells)
				$pos = next
			}
		}
		$s
	}

	## The lines on screen when scrolled back by that many.
	window : Screen.State, U64 -> List(List(Screen.Cell))
	window = |s, back|
		if back == 0 {
			s.lines
		} else {
			s.above.take_last(back).take_first(s.rows).concat(s.lines.take_first(s.rows.minus_saturated(back)))
		}

	text : List(Screen.Cell) -> Str
	text = |line| utf8(line).trim_end()

	## The whole screen, without the empty lines at its end.
	copy : Screen.State -> Str
	copy = |s| Str.join_with(s.lines.map(Screen.text), "\n").trim_end()

	Run : { x : U64, width : U64, text : Str, fg : Str, bg : Str, bold : Bool }

	## A line as pieces that look the same, for QML. Colours are `#rrggbb`, and
	## `bg` is "" where nothing has to be drawn.
	##
	## A character that the font may not have gets a piece of its own: if another
	## font shows it wider or narrower, the rest of the line stays in its columns.
	runs : List(Screen.Cell) -> List(Screen.Run)
	runs = |line| {
		var $runs = []
		var $start = 0
		for { index, ends } in run_ends(line) {
			if ends {
				cells = line.sublist({ start: $start, len: index + 1 - $start })
				ink = (cells.first() ?? blank(plain_ink)).ink
				text_of = utf8(cells)
				painted = shown(ink)
				if painted.bg != "" or !text_of.trim().is_empty() {
					$runs = $runs.append({ x: $start, width: cells.len(), text: text_of, fg: painted.fg, bg: painted.bg, bold: ink.bold })
				}
				$start = index + 1
			}
		}
		$runs
	}
}

plain_ink : Screen.Ink
plain_ink = { fg: Theme, bg: Theme, bold: Bool.False, inverse: Bool.False }

blank : Screen.Ink -> Screen.Cell
blank = |ink| { char: 32, ink }

# Erased cells keep the background colour that is set.
erased : Screen.Ink, U64 -> List(Screen.Cell)
erased = |ink, count| List.repeat(blank({ ..plain_ink, bg: ink.bg }), count)

fit : List(List(Screen.Cell)), U64, U64 -> List(List(Screen.Cell))
fit = |lines, columns, rows| {
	kept = lines.take_first(rows).map(|line| line.take_first(columns))
	kept.concat(List.repeat([], rows - kept.len()))
}

## Escape sequences, after the ESC at `pos - 1`.
Sequence : [Csi({ private : Bool, params : List(U64), final : U8 }), Osc(List(U8)), Esc(U8), Nothing]

sequence : List(U8), U64 -> [Cut, Complete({ next : U64, what : Sequence })]
sequence = |bytes, pos|
	match bytes.get(pos) {
		Err(_) => Cut
		Ok('[') => csi(bytes, pos + 1)
		Ok(']') => string(bytes, pos + 1, Bool.True)
		Ok('P') | Ok('X') | Ok('^') | Ok('_') => string(bytes, pos + 1, Bool.False)
		# These have one more character, like the choice of a character set.
		Ok(byte) if byte >= 32 and byte <= 47 => if pos + 1 < bytes.len() { Complete({ next: pos + 2, what: Nothing }) } else { Cut }
		Ok(byte) => Complete({ next: pos + 1, what: Esc(byte) })
	}

csi : List(U8), U64 -> [Cut, Complete({ next : U64, what : Sequence })]
csi = |bytes, start| {
	var $pos = start
	var $params = []
	var $number = 0.U64
	# Sequences with one of < = > ? are those of one kind of terminal.
	var $private = Bool.False
	var $other = Bool.False
	while $pos < bytes.len() {
		byte = bytes.get($pos) ?? 0
		if byte >= '0' and byte <= '9' {
			$number = ($number * 10 + (byte - '0').to_u64()).min(100000)
		} else if byte == ';' or byte == ':' {
			$params = $params.append($number)
			$number = 0
		} else if byte == '?' {
			$private = Bool.True
		} else if byte >= 64 and byte <= 126 {
			what = if $other { Nothing } else { Csi({ private: $private, params: $params.append($number), final: byte }) }
			return Complete({ next: $pos + 1, what })
		} else if byte == 27 {
			# Broken off by another one.
			return Complete({ next: $pos, what: Nothing })
		} else {
			$other = Bool.True
		}
		$pos = $pos + 1
	}
	Cut
}

## A string ends with BEL or with ESC \.
string : List(U8), U64, Bool -> [Cut, Complete({ next : U64, what : Sequence })]
string = |bytes, start, osc| {
	var $pos = start
	while $pos < bytes.len() {
		byte = bytes.get($pos) ?? 0
		what = if osc { Osc(bytes.sublist({ start, len: $pos - start })) } else { Nothing }
		if byte == 7 {
			return Complete({ next: $pos + 1, what })
		}
		if byte == 27 {
			return match bytes.get($pos + 1) {
				Err(_) => Cut
				Ok('\\') => Complete({ next: $pos + 2, what })
				Ok(_) => Complete({ next: $pos, what: Nothing })
			}
		}
		$pos = $pos + 1
	}
	Cut
}

apply : Screen.State, Sequence -> Screen.State
apply = |s, what|
	match what {
		Csi({ private: Bool.True, params, final }) => modes(s, params, final)
		Csi({ params, final, .. }) => command(s, params, final)
		# 0 and 2 set the title of the window.
		Osc(['0', ';', .. as title]) | Osc(['2', ';', .. as title]) => { ..s, title: Str.from_utf8_lossy(title) }
		Esc('7') => { ..s, saved: s.cursor }
		Esc('8') => { ..s, cursor: s.saved }
		Esc('D') => line_feed(s)
		Esc('E') => line_feed({ ..s, cursor: { ..s.cursor, x: 0 } })
		Esc('M') => line_up(s)
		Esc('c') => { ..Screen.new({ columns: s.columns, rows: s.rows }), above: s.above, scrolled: s.scrolled }
		_ => s
	}

control : Screen.State, U8 -> Screen.State
control = |s, byte| {
	{ x, y } = s.cursor
	match byte {
		'\r' => { ..s, cursor: { x: 0, y } }
		'\n' | 11 | 12 => line_feed(s)
		8 => { ..s, cursor: { x: x.min(s.columns - 1).minus_saturated(1), y } }
		9 => { ..s, cursor: { x: (x // 8 * 8 + 8).min(s.columns - 1), y } }
		_ => s
	}
}

line_feed : Screen.State -> Screen.State
line_feed = |s|
	if s.cursor.y + 1 == s.bottom {
		scroll_up(s, s.top, 1)
	} else {
		{ ..s, cursor: { ..s.cursor, y: (s.cursor.y + 1).min(s.rows - 1) } }
	}

## The other way: at the top of the rows that scroll, they move down.
line_up : Screen.State -> Screen.State
line_up = |s|
	if s.cursor.y == s.top {
		scroll_down(s, s.top, 1)
	} else {
		{ ..s, cursor: { ..s.cursor, y: s.cursor.y.minus_saturated(1) } }
	}

## How many lines that scrolled off are kept.
history = 1000.U64

## The rows from `from` to the end of the scrolling ones move up.
scroll_up : Screen.State, U64, U64 -> Screen.State
scroll_up = |s, from, wanted| {
	count = wanted.min(s.bottom.minus_saturated(from))
	empty = List.repeat(erased_line(s), count)
	if from == 0 and s.bottom == s.rows {
		next = { ..s, lines: s.lines.drop_first(count).concat(empty) }
		if s.first_screen.is_empty() {
			above = s.above.concat(s.lines.take_first(count))
			# Not every time, as it copies the list.
			kept = if above.len() > history + 500 { above.take_last(history) } else { above }
			{ ..next, above: kept, scrolled: s.scrolled + count }
		} else {
			next
		}
	} else {
		moved = s.lines.sublist({ start: from + count, len: s.bottom.minus_saturated(from + count) })
		{ ..s, lines: s.lines.take_first(from).concat(moved).concat(empty).concat(s.lines.drop_first(s.bottom)) }
	}
}

scroll_down : Screen.State, U64, U64 -> Screen.State
scroll_down = |s, from, wanted| {
	height = s.bottom.minus_saturated(from)
	count = wanted.min(height)
	moved = s.lines.sublist({ start: from, len: height - count })
	{ ..s, lines: s.lines.take_first(from).concat(List.repeat(erased_line(s), count)).concat(moved).concat(s.lines.drop_first(from + height)) }
}

erased_line : Screen.State -> List(Screen.Cell)
erased_line = |s| if s.ink.bg == Theme { [] } else { erased(s.ink, s.columns) }

## The cells for the text from `start` to the next control character.
printable : List(U8), U64, Screen.Ink -> { cells : List(Screen.Cell), next : U64 }
printable = |bytes, start, ink| {
	var $pos = start
	var $cells = []
	while $pos < bytes.len() {
		byte = bytes.get($pos) ?? 0
		if byte < 32 or byte == 127 {
			return { cells: $cells, next: $pos }
		}
		if byte < 128 {
			$cells = $cells.append({ char: byte.to_u32(), ink })
			$pos = $pos + 1
		} else {
			# `text.to_utf8()` is always valid UTF-8.
			at = $pos
			next = |offset| (bytes.get(at + offset) ?? 128).to_u32().minus_saturated(128)
			first = byte.to_u32()
			{ char, length } =
				if byte < 224 {
					{ char: (first - 192) * 64 + next(1), length: 2.U64 }
				} else if byte < 240 {
					{ char: (first - 224) * 4096 + next(1) * 64 + next(2), length: 3 }
				} else {
					{ char: (first - 240) * 262144 + next(1) * 4096 + next(2) * 64 + next(3), length: 4 }
				}
			$cells = match width(char) {
				0 => $cells
				1 => $cells.append({ char, ink })
				_ => $cells.append({ char, ink }).append({ char: 0, ink })
			}
			$pos = $pos + length
		}
	}
	{ cells: $cells, next: $pos }
}

## In columns. Marks that go on top of the character before them are left out.
width : U32 -> U64
width = |char| {
	between = |from, to| char >= from and char <= to
	if char < 0x300 {
		1
	} else if between(0x300, 0x36F) or between(0x200B, 0x200F) or between(0xFE00, 0xFE0F) {
		0
	} else if between(0x1100, 0x115F) or between(0x2E80, 0xA4CF) or between(0xAC00, 0xD7A3) or between(0xF900, 0xFAFF) or between(0xFE30, 0xFE6F) or between(0xFF00, 0xFF60) or between(0xFFE0, 0xFFE6) or between(0x1F300, 0x1F64F) or between(0x1F680, 0x1F6FF) or between(0x1F900, 0x1F9FF) or between(0x20000, 0x3FFFD) {
		2
	} else {
		1
	}
}

put : Screen.State, List(Screen.Cell) -> Screen.State
put = |before, all| {
	var $s = before
	var $left = all
	while !$left.is_empty() {
		if $s.cursor.x >= $s.columns {
			$s = line_feed({ ..$s, cursor: { ..$s.cursor, x: 0 } })
		}
		{ x, y } = $s.cursor
		room = $s.columns - x
		# A wide character isn't cut in half at the edge.
		splits = match $left.get(room) {
			Ok({ char: 0, .. }) => $s.columns > 1
			_ => Bool.False
		}
		part = $left.take_first(if splits { room - 1 } else { room })
		lines = $s.lines.update(y, |line| replace(line, x, part)) ?? $s.lines
		$s = { ..$s, lines, cursor: { x: if splits { $s.columns } else { x + part.len() }, y } }
		$left = $left.drop_first(part.len())
	}
	$s
}

replace : List(Screen.Cell), U64, List(Screen.Cell) -> List(Screen.Cell)
replace = |line, x, part|
	if line.len() == x {
		line.concat(part)
	} else if line.len() < x {
		line.concat(List.repeat(blank(plain_ink), x - line.len())).concat(part)
	} else {
		line.take_first(x).concat(part).concat(line.drop_first(x + part.len()))
	}

modes : Screen.State, List(U64), U8 -> Screen.State
modes = |s, params, final|
	params.fold(
		s,
		|now, mode|
			match (mode, final) {
				(25, 'h') => { ..now, visible: Bool.True }
				(25, 'l') => { ..now, visible: Bool.False }
				# To the second screen, and back to the first as it was.
				(1049, 'h') if now.first_screen.is_empty() => { ..now, first_screen: now.lines, lines: List.repeat([], now.rows), saved: now.cursor }
				(1049, 'l') if !now.first_screen.is_empty() => { ..now, lines: now.first_screen, first_screen: [], cursor: now.saved, top: 0, bottom: now.rows }
				_ => now
			},
	)

command : Screen.State, List(U64), U8 -> Screen.State
command = |s, params, final| {
	first = params.first() ?? 0
	second = params.get(1) ?? 0
	count = first.max(1)
	right = s.columns - 1
	x = s.cursor.x.min(right)
	y = s.cursor.y
	to = |column, row| { ..s, cursor: { x: column.min(right), y: row.min(s.rows - 1) } }
	edit = |change| { ..s, lines: s.lines.update(y, |line| change(line).take_first(s.columns)) ?? s.lines }
	match final {
		'A' => to(x, y.minus_saturated(count))
		'B' | 'e' => to(x, y + count)
		'C' | 'a' => to(x + count, y)
		'D' => to(x.minus_saturated(count), y)
		'E' => to(0.U64, y + count)
		'F' => to(0.U64, y.minus_saturated(count))
		'G' | '`' => to(count - 1, y)
		'd' => to(x, count - 1)
		'H' | 'f' => to(second.max(1) - 1, count - 1)
		's' => { ..s, saved: s.cursor }
		'u' => { ..s, cursor: s.saved }
		'm' => { ..s, ink: colors(s.ink, params) }
		'K' => edit(|line| erase_in(s, line, x, first))
		'X' => edit(|line| if line.len() <= x and s.ink.bg == Theme { line } else { replace(line, x, erased(s.ink, count.min(s.columns - x))) })
		'@' => edit(|line| if line.len() <= x { line } else { line.take_first(x).concat(erased(s.ink, count.min(s.columns - x))).concat(line.drop_first(x)) })
		'P' => edit(|line| line.take_first(x).concat(line.drop_first(x + count)))
		'J' => {
			here = erase_in(s, s.lines.get(y) ?? [], x, first)
			empty = |n| List.repeat(erased_line(s), n)
			match first {
				0 => { ..s, lines: s.lines.take_first(y).append(here).concat(empty(s.rows - y - 1)) }
				1 => { ..s, lines: empty(y).append(here).concat(s.lines.drop_first(y + 1)) }
				2 => { ..s, lines: empty(s.rows) }
				# Also what scrolled off.
				3 => { ..s, above: [] }
				_ => s
			}
		}
		'L' => if y >= s.top and y < s.bottom { scroll_down(s, y, count) } else { s }
		'M' => if y >= s.top and y < s.bottom { delete_lines(s, y, count) } else { s }
		'S' => scroll_up(s, s.top, count)
		'T' => scroll_down(s, s.top, count)
		'r' => {
			top = count - 1
			bottom = if second == 0 { s.rows } else { second.min(s.rows) }
			if top + 1 < bottom { { ..s, top, bottom, cursor: { x: 0, y: 0 } } } else { s }
		}
		# Questions: what are you, and where is the cursor.
		'c' => { ..s, reply: s.reply.concat("\u(1B)[?1;0c") }
		'n' if first == 6 => { ..s, reply: s.reply.concat("\u(1B)[${(y + 1).to_str()};${(x + 1).to_str()}R") }
		_ => s
	}
}

## Like scrolling, but what is deleted isn't kept.
delete_lines : Screen.State, U64, U64 -> Screen.State
delete_lines = |s, from, count| { ..scroll_up(s, from, count), above: s.above, scrolled: s.scrolled }

## 0: from the cursor on, 1: up to and with the cursor, 2: all.
erase_in : Screen.State, List(Screen.Cell), U64, U64 -> List(Screen.Cell)
erase_in = |s, line, x, which| {
	after = if s.ink.bg == Theme { [] } else { erased(s.ink, s.columns - x) }
	match which {
		0 => if line.len() <= x and after.is_empty() { line } else { replace(line.take_first(x), x, after) }
		1 => erased(s.ink, x + 1).concat(line.drop_first(x + 1))
		2 => erased_line(s)
		_ => line
	}
}

colors : Screen.Ink, List(U64) -> Screen.Ink
colors = |ink, params| {
	byte = |n| n.min(255).to_u8_wrap()
	match params {
		[] => ink
		[38, 5, n, .. as rest] => colors({ ..ink, fg: Indexed(byte(n)) }, rest)
		[48, 5, n, .. as rest] => colors({ ..ink, bg: Indexed(byte(n)) }, rest)
		[38, 2, r, g, b, .. as rest] => colors({ ..ink, fg: Rgb(byte(r), byte(g), byte(b)) }, rest)
		[48, 2, r, g, b, .. as rest] => colors({ ..ink, bg: Rgb(byte(r), byte(g), byte(b)) }, rest)
		[n, .. as rest] => {
			next = match n {
				0 => plain_ink
				1 => { ..ink, bold: Bool.True }
				22 => { ..ink, bold: Bool.False }
				7 => { ..ink, inverse: Bool.True }
				27 => { ..ink, inverse: Bool.False }
				39 => { ..ink, fg: Theme }
				49 => { ..ink, bg: Theme }
				_ if n >= 30 and n <= 37 => { ..ink, fg: Indexed(byte(n - 30)) }
				_ if n >= 40 and n <= 47 => { ..ink, bg: Indexed(byte(n - 40)) }
				# The bright ones are 8 to 15.
				_ if n >= 90 and n <= 97 => { ..ink, fg: Indexed(byte(n - 82)) }
				_ if n >= 100 and n <= 107 => { ..ink, bg: Indexed(byte(n - 92)) }
				_ => ink
			}
			colors(next, rest)
		}
	}
}

## For every cell, whether a piece (`Screen.runs`) ends with it.
run_ends : List(Screen.Cell) -> List({ index : U64, ends : Bool })
run_ends = |line|
	line.map_with_index(
		|cell, index|
			match line.get(index + 1) {
				Err(_) => { index, ends: Bool.True }
				Ok(next) => { index, ends: next.char != 0 and (next.ink != cell.ink or unusual(next.char) or unusual(cell.char) or cell.char == 0) }
			},
	)

## Not in every font for programmers. Lines and blocks (2500 to 259F) are.
unusual : U32 -> Bool
unusual = |char| char >= 0x250 and !(char >= 0x2500 and char <= 0x259F)

shown : Screen.Ink -> { fg : Str, bg : Str }
shown = |ink| {
	# Bold makes the first eight colours bright.
	fg = match ink.fg {
		Theme => foreground
		Indexed(n) if ink.bold and n < 8 => color(Indexed(n + 8))
		other => color(other)
	}
	if ink.inverse {
		{ fg: if ink.bg == Theme { background } else { color(ink.bg) }, bg: fg }
	} else {
		{ fg, bg: if ink.bg == Theme { "" } else { color(ink.bg) } }
	}
}

foreground = "#dde6f2"

background = "#10151e"

color : Screen.Color -> Str
color = |code|
	match code {
		Theme => foreground
		Rgb(r, g, b) => "#${hex(r)}${hex(g)}${hex(b)}"
		Indexed(n) =>
			if n < 16 {
				palette.get(n.to_u64()) ?? foreground
			} else if n >= 232 {
				grey = hex(8 + (n - 232) * 10)
				"#${grey}${grey}${grey}"
			} else {
				# A cube of 6 x 6 x 6 colours.
				level = |v| hex(if v == 0 { 0 } else { 55 + v * 40 })
				at = n - 16
				"#${level(at // 36)}${level((at // 6).rem_by(6))}${level(at.rem_by(6))}"
			}
	}

palette = ["#242731", "#f45e66", "#57c985", "#eebe4a", "#609efd", "#c980da", "#49c3ca", "#d4d9e2", "#707e97", "#ff7e86", "#99ebb4", "#ffda86", "#8fc2ff", "#eab4ff", "#8eeef4", "#ffffff"]

hex : U8 -> Str
hex = |byte| {
	digit = |n| if n < 10 { '0' + n } else { 'a' + n - 10 }
	Str.from_utf8_lossy([digit(byte // 16), digit(byte.rem_by(16))])
}

utf8 : List(Screen.Cell) -> Str
utf8 = |cells| {
	var $bytes = List.with_capacity(cells.len())
	for { char, .. } in cells {
		tail = |by| 128 + (char // by).rem_by(64).to_u8_wrap()
		if char == 0 {
			{}
		} else if char < 128 {
			$bytes = $bytes.append(char.to_u8_wrap())
		} else if char < 0x800 {
			$bytes = $bytes.append(192 + (char // 64).to_u8_wrap()).append(tail(1))
		} else if char < 0x10000 {
			$bytes = $bytes.append(224 + (char // 4096).to_u8_wrap()).append(tail(64)).append(tail(1))
		} else {
			$bytes = $bytes.append(240 + (char // 262144).to_u8_wrap()).append(tail(4096)).append(tail(64)).append(tail(1))
		}
	}
	Str.from_utf8_lossy($bytes)
}

small = Screen.new({ columns: 6, rows: 3 })

## What is on the screen after this output.
test_after : Str -> Str
test_after = |text| Screen.copy(Screen.feed(small, text))

# A long line wraps when the next character comes, and then everything scrolls.
expect test_after("abcdef") == "abcdef"
expect test_after("abcdefg") == "abcdef\ng"
expect test_after("1\r\n2\r\n3\r\n4") == "2\n3\n4"
expect Screen.feed(small, "1\r\n2\r\n3\r\n4").above.map(Screen.text) == ["1"]

# Moving and erasing.
expect test_after("abcde\u(1B)[1;3H\u(1B)[Kx") == "abx"
expect test_after("abcde\u(1B)[2D\u(1B)[1K!") == "   !e"
expect test_after("abcde\r\u(1B)[2X") == "  cde"
expect test_after("abc\u(8)\u(8)X") == "aXc"
expect test_after("1\r\n2\r\n3\u(1B)[2;1H\u(1B)[J") == "1"
expect test_after("abcde\u(1B)[3G\u(1B)[2P") == "abe"
expect test_after("abcde\u(1B)[3G\u(1B)[@") == "ab cde"

# Lines can be inserted, and a part of the screen can scroll by itself.
expect test_after("1\r\n2\r\n3\u(1B)[2;1H\u(1B)[L") == "1\n\n2"
expect test_after("1\r\n2\r\n3\u(1B)[1;1H\u(1B)[M") == "2\n3"
expect test_after("1\r\n2\r\n3\u(1B)[1;2r\u(1B)[2;1H\nx") == "2\nx\n3"

# The second screen goes away again.
expect test_after("first\u(1B)[?1049h\u(1B)[Hsecond\u(1B)[?1049l!") == "first!"

# Output can be cut anywhere, also in an escape sequence.
expect {
	text = "\u(1B)]0;title\u(7)\u(1B)[31mred\u(1B)[0m é\u(1B)[1;1H\u(1B)[2K\u(1B)]0;x\u(1B)\\ok"
	whole = Screen.feed(small, text)
	pieces = text.to_utf8().fold(
		{ screen: small, char: [] },
		|{ screen, char }, byte|
			match Str.from_utf8(char.append(byte)) {
				Ok(complete) => { screen: Screen.feed(screen, complete), char: [] }
				Err(_) => { screen, char: char.append(byte) }
			},
	).screen
	whole == pieces and Screen.copy(whole) == "ok" and whole.title == "x"
}

# Unknown and broken sequences leave nothing behind.
expect test_after("a\u(1B)[?9001h\u(1B)[>4;2m\u(1B)(B\u(1B)[999;999Hb") == "a\n\n     b"

# The colours of a line.
expect {
	line = Screen.feed(small, "a\u(1B)[1;31mb\u(1B)[0;48;2;1;2;255mc").lines.first() ?? []
	Screen.runs(line).map(|run| (run.x, run.text, run.fg, run.bg)) == [(0, "a", foreground, ""), (1, "b", "#ff7e86", ""), (2, "c", foreground, "#0102ff")]
}
expect color(Indexed(196)) == "#ff0000" and color(Indexed(244)) == "#808080"

# Bold and inverse are switched off again; 91 is bright red, 104 a bright blue background.
expect colors(plain_ink, [1, 7, 22, 27]) == plain_ink
expect colors(plain_ink, [91, 104, 39]) == { ..plain_ink, bg: Indexed(12) }

# A wide character has two columns, and moves to the next line as a whole.
expect {
	screen = Screen.feed(small, "abcde漢b")
	Screen.copy(screen) == "abcde\n漢b" and screen.cursor == { x: 3, y: 1 }
}

# Programs ask where the cursor is.
expect Screen.feed(small, "ab\u(1B)[6n").reply == "\u(1B)[1;3R"

# Scrolled back by one line.
expect Screen.window(Screen.feed(small, "1\r\n2\r\n3\r\n4"), 1).map(Screen.text) == ["1", "2", "3"]

expect Screen.resize(Screen.feed(small, "abcdef\r\n2"), { columns: 4, rows: 1 }).cursor == { x: 1, y: 0 }
