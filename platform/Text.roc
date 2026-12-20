## Numbers and sizes as a person reads them, and an order for text. Roc 0.1.0
## has neither, so without this each app writes its own.
Text := [].{
	## `number` with exactly `decimals` digits after the point, rounded to the
	## nearest: `fixed(2.345, 1) == "2.3"`, `fixed(4, 2) == "4.00"`.
	fixed : F64, U64 -> Str
	fixed = |number, decimals| {
		scale = 10.U64.pow(decimals)
		scaled = (number.abs() * scale.to_f64()).round_to_u64_try() ?? 0
		sign = if number < 0 and scaled != 0 { "-" } else { "" }
		whole = (scaled // scale).to_str()
		if decimals == 0 {
			"${sign}${whole}"
		} else {
			"${sign}${whole}.${Text.padded(scaled % scale, decimals)}"
		}
	}

	## Like `fixed`, without the zeros at the end: `rounded(2.50, 2) == "2.5"`,
	## `rounded(40.02, 1) == "40"`.
	rounded : F64, U64 -> Str
	rounded = |number, decimals| {
		text = Text.fixed(number, decimals)
		if decimals == 0 { text } else { drop_zeros(text.to_utf8()) }
	}

	## At least `width` digits, with zeros in front: `padded(7, 2) == "07"`.
	padded : U64, U64 -> Str
	padded = |number, width| {
		digits = number.to_str()
		length = digits.count_utf8_bytes()
		missing = if length < width { width - length } else { 0 }
		"${Str.repeat("0", missing)}${digits}"
	}

	## With a comma between each three digits: `grouped(-12000) == "-12,000"`.
	grouped : I64 -> Str
	grouped = |number| {
		digits = number.abs().to_str().to_utf8()
		sign = if number < 0 { "-" } else { "" }
		first = match digits.len() % 3 {
			0 => 3
			n => n
		}
		var $out = digits.take_first(first)
		var $at = first
		while $at < digits.len() {
			$out = $out.append(',').concat(digits.sublist({ start: $at, len: 3 }))
			$at = $at + 3
		}
		"${sign}${Str.from_utf8_lossy($out)}"
	}

	## A count of bytes with binary units and at most one decimal: "23 B",
	## "1.5 KiB", "40 MiB", "8.1 GiB". 1 KiB is 1024 bytes.
	bytes : U64 -> Str
	bytes = |count|
		if count < 1024 {
			"${count.to_str()} B"
		} else {
			scale = |value, units|
				match units {
					[unit, .. as larger] =>
						# 1023.97 KiB would show as "1024 KiB": that is 1 MiB.
						if value * 10 >= 10239.5 and !larger.is_empty() {
							scale(value / 1024, larger)
						} else {
							"${Text.rounded(value, 1)} ${unit}"
						}
					[] => ""
				}
			scale(count.to_f64() / 1024, ["KiB", "MiB", "GiB", "TiB", "PiB"])
		}

	## The order of two texts, capital or not: "apple" before "Banana" before
	## "cherry". Only the ASCII letters A to Z are the same as their small
	## letters; everything else goes by its UTF-8 bytes, so "É" comes after "z",
	## and digits go one by one ("10" before "9"). Real alphabetical order
	## needs a language: Qt's `QCollator`, not here yet. The same order as
	## `QtCache.SortKey`'s `Text`.
	compare : Str, Str -> [Before, Same, After]
	compare = |a, b| order_bytes(a.with_ascii_lowercased().to_utf8(), b.with_ascii_lowercased().to_utf8())

	## The order of two texts by their UTF-8 bytes, so "Zebra" comes before
	## "apple". The order of `QtCache.SortKey`'s `TextExact`, and the order of
	## Qt's `QString` `<` (outside of the rare letters that UTF-16 writes as two
	## units).
	compare_exact : Str, Str -> [Before, Same, After]
	compare_exact = |a, b| order_bytes(a.to_utf8(), b.to_utf8())
}

drop_zeros : List(U8) -> Str
drop_zeros = |bytes|
	match bytes {
		[.. as rest, '0'] => drop_zeros(rest)
		[.. as rest, '.'] => Str.from_utf8_lossy(rest)
		_ => Str.from_utf8_lossy(bytes)
	}

order_bytes : List(U8), List(U8) -> [Before, Same, After]
order_bytes = |a, b| {
	shared = a.len().min(b.len())
	var $at = 0
	while $at < shared {
		x = a.get($at) ?? 0
		y = b.get($at) ?? 0
		if x != y {
			return if x < y { Before } else { After }
		}
		$at = $at + 1
	}
	a.len().order_relative_to(b.len())
}

expect Text.fixed(2.345, 1) == "2.3"
expect Text.fixed(4, 2) == "4.00"
expect Text.fixed(3.96, 1) == "4.0"
expect Text.fixed(-0.05, 2) == "-0.05"
expect Text.fixed(-0.04, 1) == "0.0"
expect Text.fixed(-119.6, 0) == "-120"
expect Text.fixed(1.2214, 2) == "1.22"
expect Text.rounded(2.50, 2) == "2.5"
expect Text.rounded(40.02, 1) == "40"
expect Text.rounded(1250, 1) == "1250"
expect Text.rounded(16.05, 2) == "16.05"
expect Text.padded(7, 2) == "07"
expect Text.padded(123, 2) == "123"
expect Text.padded(0, 3) == "000"
expect Text.grouped(0) == "0"
expect Text.grouped(999) == "999"
expect Text.grouped(12000) == "12,000"
expect Text.grouped(1000007) == "1,000,007"
expect Text.grouped(-1500) == "-1,500"
expect Text.grouped(-123456) == "-123,456"
expect Text.bytes(0) == "0 B"
expect Text.bytes(1023) == "1023 B"
expect Text.bytes(1024) == "1 KiB"
expect Text.bytes(1536) == "1.5 KiB"
expect Text.bytes(3_670_016) == "3.5 MiB"
expect Text.bytes(1_048_575) == "1 MiB"
expect Text.bytes(8_697_308_774) == "8.1 GiB"
expect Text.bytes(17_179_869_184) == "16 GiB"
expect Text.compare("apple", "Banana") == Before
expect Text.compare("Cherry", "banana") == After
expect Text.compare("ABC", "abc") == Same
expect Text.compare("ab", "abc") == Before
expect Text.compare("É", "z") == After
expect Text.compare_exact("Zebra", "apple") == Before
expect Text.compare_exact("abc", "abc") == Same
expect Text.compare_exact("abc", "ab") == After
expect ["b", "C", "a"].sort_with(Text.compare) == ["a", "b", "C"]
