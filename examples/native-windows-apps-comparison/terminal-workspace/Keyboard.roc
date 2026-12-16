## What a terminal sends for a key.
Keyboard := [].{
	## As QML's KeyEvent has it: `key` is a `Qt.Key`, `text` what it types.
	Key : { key : I64, text : Str, shift : Bool, ctrl : Bool, alt : Bool }

	## "" for a key that sends nothing.
	sends : Keyboard.Key -> Str
	sends = |{ key, text, shift, ctrl, alt }| {
		number = |pressed, value| if pressed { value } else { 0.U64 }
		modifiers = 1 + number(shift, 1) + number(alt, 2) + number(ctrl, 4)
		# With Shift, Alt or Ctrl the number of those goes along.
		letter = |end| if modifiers == 1 { "\u(1B)[${end}" } else { "\u(1B)[1;${modifiers.to_str()}${end}" }
		code = |n| if modifiers == 1 { "\u(1B)[${n}~" } else { "\u(1B)[${n};${modifiers.to_str()}~" }
		match key {
			0x01000000 => "\u(1B)" # Escape
			0x01000001 => "\t"
			0x01000002 => "\u(1B)[Z" # Shift+Tab
			0x01000003 => if ctrl { "\u(8)" } else { "\u(7F)" } # Backspace
			0x01000004 | 0x01000005 => "\r" # Return and Enter
			0x01000006 => code("2") # Insert
			0x01000007 => code("3") # Delete
			0x01000010 => letter("H") # Home
			0x01000011 => letter("F") # End
			0x01000012 => letter("D") # Left
			0x01000013 => letter("A") # Up
			0x01000014 => letter("C") # Right
			0x01000015 => letter("B") # Down
			0x01000016 => code("5") # Page Up
			0x01000017 => code("6") # Page Down
			_ if key >= 0x01000030 and key <= 0x0100003B =>
				# F1 to F12
				code(["11", "12", "13", "14", "15", "17", "18", "19", "20", "21", "23", "24"].get((key - 0x01000030).to_u64_wrap()) ?? "")
			# Ctrl+C is 3, as C is the third letter.
			_ if ctrl and !alt and key >= 'A' and key <= 'Z' => Str.from_utf8_lossy([(key - 64).to_u8_wrap()])
			_ =>
				match text.to_utf8().first() {
					Ok(byte) if byte >= 32 and byte != 127 =>
						# AltGr, which types characters, is Ctrl+Alt.
						if alt and !ctrl { "\u(1B)${text}" } else { text }
					_ => ""
				}
		}
	}

	## Line ends of the clipboard become Enter.
	pasted : Str -> Str
	pasted = |text| text.replace_each("\r\n", "\r").replace_each("\n", "\r")
}

plain = { key: 0, text: "", shift: Bool.False, ctrl: Bool.False, alt: Bool.False }

expect Keyboard.sends({ ..plain, key: 'C', text: "c" }) == "c"
expect Keyboard.sends({ ..plain, key: 'C', ctrl: Bool.True, text: "\u(3)" }) == "\u(3)"
expect Keyboard.sends({ ..plain, key: 'Q', ctrl: Bool.True, alt: Bool.True, text: "@" }) == "@"
expect Keyboard.sends({ ..plain, key: 0x01000013 }) == "\u(1B)[A"
expect Keyboard.sends({ ..plain, key: 0x01000012, ctrl: Bool.True }) == "\u(1B)[1;5D"
expect Keyboard.sends({ ..plain, key: 0x01000034 }) == "\u(1B)[15~"
# Shift by itself.
expect Keyboard.sends({ ..plain, key: 0x01000020, shift: Bool.True }) == ""
expect Keyboard.pasted("a\r\nb\nc") == "a\rb\rc"
