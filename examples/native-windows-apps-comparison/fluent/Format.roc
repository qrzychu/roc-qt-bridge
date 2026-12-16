## Numbers as people write them, in three places of the world.
Format := [].{
	Locale : { group : Str, point : Str, currency : { before : Str, after : Str, decimals : U64 } }

	us : Format.Locale
	us = { group: ",", point: ".", currency: { before: "$", after: "", decimals: 2 } }

	locale : Str -> Format.Locale
	locale = |key|
		match key {
			"de-DE" => { group: ".", point: ",", currency: { before: "", after: " €", decimals: 2 } }
			"ja-JP" => { group: ",", point: ".", currency: { before: "¥", after: "", decimals: 0 } }
			_ => Format.us
		}

	## With this many decimals, rounded, and groups of three digits.
	fixed : Dec, U64, Format.Locale -> Str
	fixed = |number, decimals, { group, point, .. }| {
		scaled = (number.abs() * power(decimals)).round_to_i64_try() ?? 0
		all = scaled.to_str().to_utf8()
		digits = List.repeat('0', (decimals + 1).minus_saturated(all.len())).concat(all)
		whole = digits.drop_last(decimals)
		first = (whole.len() - 1) % 3 + 1
		groups = [whole.take_first(first)].concat(whole.drop_first(first).chunks_of(3))
		text = Str.join_with(groups.map(Str.from_utf8_lossy), group)
		sign = if number < 0 and scaled > 0 {
			"-"
		} else {
			""
		}
		if decimals == 0 {
			"${sign}${text}"
		} else {
			"${sign}${text}${point}${Str.from_utf8_lossy(digits.take_last(decimals))}"
		}
	}

	currency : Dec, Format.Locale -> Str
	currency = |amount, place| "${place.currency.before}${Format.fixed(amount, place.currency.decimals, place)}${place.currency.after}"

	compact : Dec, Format.Locale -> Str
	compact = |number, place|
		if number >= 1_000_000 {
			"${Format.fixed(number / 1_000_000, 1, place)}M"
		} else if number >= 1_000 {
			"${Format.fixed(number / 1_000, 1, place)}K"
		} else {
			Format.fixed(number, 0, place)
		}

	percent_change : Dec, Format.Locale -> Str
	percent_change = |part, place| {
		sign = if part >= 0 {
			"+"
		} else {
			""
		}
		"${sign}${Format.fixed(part * 100, 1, place)}%"
	}

	## As much of a sum as "12 * 2 + 1.5" needs: + - * / and no brackets. A
	## number box takes one.
	evaluate : Str -> Try(Dec, [NotANumber])
	evaluate = |text| {
		compacted = text.replace_each(" ", "").replace_each(",", "")
		terms = split_keeping(compacted, ['+', '-'])
		terms.fold_try(
			0,
			|total, { sign, text: term }| {
				factors = split_keeping(term, ['*', '/'])
				value = factors.fold_try(
					1.Dec,
					|product, { sign: operator, text: factor }| {
						number = Dec.from_str(factor).map_err(|_| NotANumber)?
						if operator == '/' {
							if number == 0 {
								Err(NotANumber)
							} else {
								Ok(product / number)
							}
						} else {
							Ok(product * number)
						}
					},
				)?
				Ok(
					if sign == '-' {
						total - value
					} else {
						total + value
					},
				)
			},
		)
	}
}

power : U64 -> Dec
power = |decimals| List.repeat(10.Dec, decimals).fold(1, |product, ten| product * ten)

## "-a+b" at + and - gives -a and +b. What comes before the first has sign 0.
split_keeping : Str, List(U8) -> List({ sign : U8, text : Str })
split_keeping = |text, signs| {
	pieces = text.to_utf8().fold(
		[{ sign: 0, bytes: [] }],
		|found, byte|
			if signs.contains(byte) {
				found.append({ sign: byte, bytes: [] })
			} else {
				last = found.last() ?? { sign: 0, bytes: [] }
				found.drop_last(1).append({ ..last, bytes: last.bytes.append(byte) })
			},
	)
	# Nothing before a sign at the start.
	used = if pieces.len() > 1 and (pieces.first().map_ok(|p| p.bytes.is_empty()) ?? Bool.False) {
		pieces.drop_first(1)
	} else {
		pieces
	}
	used.map(|{ sign, bytes }| { sign, text: Str.from_utf8_lossy(bytes) })
}

expect Format.fixed(1234567.891, 2, Format.us) == "1,234,567.89"
expect Format.fixed(0.05, 2, Format.us) == "0.05"
expect Format.fixed(-12, 0, Format.us) == "-12"
expect Format.currency(84250.75, Format.us) == "$84,250.75"
expect Format.currency(84250.75, Format.locale("de-DE")) == "84.250,75 €"
expect Format.currency(84250.75, Format.locale("ja-JP")) == "¥84,251"
expect Format.compact(1480000, Format.us) == "1.5M"
expect Format.compact(1480000, Format.locale("de-DE")) == "1,5M"
expect Format.percent_change(0.142, Format.us) == "+14.2%"
expect Format.evaluate("24") == Ok(24)
expect Format.evaluate("12 * 2 + 1.5") == Ok(25.5)
expect Format.evaluate("-3+10/4") == Ok(-0.5)
expect Format.evaluate("1/0") == Err(NotANumber)
expect Format.evaluate("two") == Err(NotANumber)
expect Format.evaluate("") == Err(NotANumber)
expect Format.evaluate("2+") == Err(NotANumber)
