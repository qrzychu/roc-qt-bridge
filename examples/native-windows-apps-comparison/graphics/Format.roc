import pf.Drawing

## Numbers as the page shows them.
Format := [].{
	## "Zoom 1.49x, pan -177, 0"
	view : Drawing.View -> Str
	view = |{ x, y, scale_x, .. }| "Zoom ${Format.fixed2(scale_x)}x, pan ${Format.whole(x)}, ${Format.whole(y)}"

	whole : F64 -> Str
	whole = |x| (x.round_to_i64_try() ?? 0).to_str()

	fixed1 : F64 -> Str
	fixed1 = |x| decimals(x, 10, 1)

	fixed2 : F64 -> Str
	fixed2 = |x| decimals(x, 100, 2)

	## "12,000"
	commas : I64 -> Str
	commas = |n|
		if n < 0 {
			"-${Format.commas(-n)}"
		} else if n < 1000 {
			n.to_str()
		} else {
			"${Format.commas(n // 1000)},${pad((n % 1000).to_str(), 3)}"
		}
}

decimals : F64, I64, U64 -> Str
decimals = |x, parts, digits| {
	n = (x * parts.to_f64()).round_to_i64_try() ?? 0
	sign = if n < 0 { "-" } else { "" }
	"${sign}${(n.abs() // parts).to_str()}.${pad((n.abs() % parts).to_str(), digits)}"
}

pad : Str, U64 -> Str
pad = |digits, length| if digits.count_utf8_bytes() < length { pad("0${digits}", length) } else { digits }

expect Format.fixed2(1) == "1.00" and Format.fixed2(1.2214) == "1.22" and Format.fixed2(-0.05) == "-0.05" and Format.fixed1(3.96) == "4.0"
expect Format.whole(-0.2) == "0" and Format.whole(-119.6) == "-120"
expect Format.commas(999) == "999" and Format.commas(12000) == "12,000" and Format.commas(1000007) == "1,000,007" and Format.commas(-1500) == "-1,500"
expect Format.view(Drawing.at_rest) == "Zoom 1.00x, pan 0, 0"
