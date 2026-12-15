## Bytes as people type and read them. Like the original's logic/Protocol.roc.
Protocol := [].{
	Problem : [Empty, IncompleteByte, InvalidDigit, NonAscii, TooLong]

	parse_ascii : Str -> Try(List(U8), Protocol.Problem)
	parse_ascii = |text| {
		bytes = text.to_utf8()
		if bytes.any(|b| b > 127) { Err(NonAscii) } else { checked(bytes) }
	}

	## Hexadecimal bytes, with or without spaces between them.
	parse_hex : Str -> Try(List(U8), Protocol.Problem)
	parse_hex = |text| {
		var $bytes = []
		var $high = None
		for char in text.to_utf8() {
			$high = match ($high, char) {
				(None, ' ') => None
				(High(_), ' ') => return Err(IncompleteByte)
				(None, _) => High(digit(char)?)
				(High(value), _) => {
					$bytes = $bytes.append(value * 16 + digit(char)?)
					None
				}
			}
		}
		if $high == None { checked($bytes) } else { Err(IncompleteByte) }
	}

	## What is no printable ASCII character becomes a dot.
	ascii : List(U8) -> Str
	ascii = |bytes| Str.from_utf8_lossy(bytes.map(|b| if b >= 32 and b <= 126 { b } else { '.' }))

	hex : List(U8) -> Str
	hex = |bytes| Str.join_with(bytes.map(|b| Str.from_utf8_lossy([symbol(b // 16), symbol(b.rem_by(16))])), " ")

	## The ID of a vendor or a product: always four digits.
	id : U16 -> Str
	id = |n| Protocol.hex([(n // 256).to_u8_wrap(), n.to_u8_wrap()]).replace_each(" ", "")
}

checked : List(U8) -> Try(List(U8), Protocol.Problem)
checked = |bytes| if bytes.is_empty() { Err(Empty) } else if bytes.len() > 4096 { Err(TooLong) } else { Ok(bytes) }

digit : U8 -> Try(U8, Protocol.Problem)
digit = |char|
	if char >= '0' and char <= '9' {
		Ok(char - '0')
	} else if char >= 'a' and char <= 'f' {
		Ok(char - 'a' + 10)
	} else if char >= 'A' and char <= 'F' {
		Ok(char - 'A' + 10)
	} else {
		Err(InvalidDigit)
	}

symbol : U8 -> U8
symbol = |n| if n < 10 { '0' + n } else { 'A' + n - 10 }

expect Protocol.parse_hex(" 00 fF 410D ") == Ok([0, 255, 65, 13])
expect Protocol.parse_hex("0 1") == Err(IncompleteByte)
expect Protocol.parse_hex("0G") == Err(InvalidDigit)
expect Protocol.parse_hex(" ") == Err(Empty)
expect Protocol.parse_ascii("café") == Err(NonAscii)
expect Protocol.parse_ascii(Str.repeat("x", 4097)) == Err(TooLong)
expect Protocol.hex([0, 10, 255]) == "00 0A FF"
expect Protocol.ascii([0, 10, 'R', 255]) == "..R."
expect Protocol.id(0xA0) == "00A0"
