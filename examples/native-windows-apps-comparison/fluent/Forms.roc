import Format

## What the gallery's forms accept, and how they show it.
Forms := [].{

	## A message under a field, and how bad it is: "error", "warning", "success" or "".
	Note : { tone : Str, text : Str }

	required : Str, Str -> Forms.Note
	required = |text, problem| if text.trim().is_empty() {
		{ tone: "error", text: problem }
	} else {
		none
	}

	email : Str -> Forms.Note
	email = |text|
		if text.trim().is_empty() {
			{ tone: "error", text: "Owner email is required" }
		} else {
			match text.split_first("@") {
				Ok({ before, after }) if !before.is_empty() and after.contains(".") and !after.contains("@") and !after.ends_with(".") => { tone: "success", text: "Looks like an email address" }
				_ => { tone: "warning", text: "Include a domain like @fluent.example" }
			}
		}

	passphrase : Str -> Forms.Note
	passphrase = |text| if !text.is_empty() and text.count_utf8_bytes() < 8 {
		{ tone: "error", text: "Use at least 8 characters" }
	} else {
		none
	}

	## Keeps the digits only, ten of them.
	phone_digits : Str -> Str
	phone_digits = |text| Str.from_utf8_lossy(text.to_utf8().keep_if(is_digit).take_first(10))

	## "5552345678" is shown as "(555) 234-5678".
	phone : Str -> Str
	phone = |digits| {
		bytes = digits.to_utf8()
		part = |start, len| Str.from_utf8_lossy(bytes.sublist({ start, len }))
		if bytes.len() <= 3 {
			digits
		} else if bytes.len() <= 6 {
			"(${part(0, 3)}) ${part(3, 3)}"
		} else {
			"(${part(0, 3)}) ${part(3, 3)}-${part(6, 4)}"
		}
	}

	## Two letters and four digits.
	sku_raw : Str -> Str
	sku_raw = |text| {
		bytes = text.with_ascii_uppercased().to_utf8()
		letters = bytes.keep_if(|b| b >= 'A' and b <= 'Z').take_first(2)
		Str.from_utf8_lossy(
			if letters.len() < 2 {
				letters
			} else {
				letters.concat(bytes.keep_if(is_digit).take_first(4))
			},
		)
	}

	sku : Str -> Str
	sku = |raw| {
		bytes = raw.to_utf8()
		if bytes.len() <= 2 {
			raw
		} else {
			"${Str.from_utf8_lossy(bytes.take_first(2))}-${Str.from_utf8_lossy(bytes.drop_first(2))}"
		}
	}

	Date : { year : I64, month : I64, day : I64 }

	parse_date : Str -> Try(Forms.Date, [NotADate])
	parse_date = |text|
		match text.trim().split_on("-").map(I64.from_str) {
			[Ok(year), Ok(month), Ok(day)] if year >= 1 and year <= 9999 and month >= 1 and month <= 12 and day >= 1 and day <= days_in(year, month) => Ok({ year, month, day })
			_ => Err(NotADate)
		}

	date : Forms.Date -> Str
	date = |{ year, month, day }| "${padded(year, 4)}-${padded(month, 2)}-${padded(day, 2)}"

	## How many days it is from the first to the last, with both.
	days : Forms.Date, Forms.Date -> I64
	days = |first, last| day_number(last) - day_number(first) + 1

	Time : { hour : I64, minute : I64 }

	parse_time : Str -> Try(Forms.Time, [NotATime])
	parse_time = |text|
		match text.trim().split_on(":").map(I64.from_str) {
			[Ok(hour), Ok(minute)] if hour >= 0 and hour <= 23 and minute >= 0 and minute <= 59 => Ok({ hour, minute })
			_ => Err(NotATime)
		}

	time : Forms.Time -> Str
	time = |{ hour, minute }| "${padded(hour, 2)}:${padded(minute, 2)}"

	## A number box: what was typed is kept, and `value` is the last good number.
	NumberBox : { draft : Str, value : Dec, problem : Str }

	## `text` can be a sum. It must be from `low` to `high`.
	number : Forms.NumberBox, Str, { low : Dec, high : Dec } -> Forms.NumberBox
	number = |box, text, { low, high }|
		match Format.evaluate(text) {
			Ok(value) if value >= low and value <= high => { draft: text, value, problem: "" }
			Ok(_) => { ..box, draft: text, problem: "From ${Format.fixed(low, 0, Format.us)} to ${Format.fixed(high, 0, Format.us)}" }
			Err(_) => { ..box, draft: text, problem: "Enter a number, or a sum like 12 * 2" }
		}

	## With the arrows at its side.
	step : Forms.NumberBox, Dec, { low : Dec, high : Dec } -> Forms.NumberBox
	step = |box, by, limits| {
		value = box.value + by
		Forms.number(box, Format.fixed(value, 0, { ..Format.us, group: "" }), limits)
	}

	## A text with undo. Typing on is one change, until `pause`.
	History : { past : List(Str), text : Str, future : List(Str), typing : Bool }

	history : Str -> Forms.History
	history = |text| { past: [], text, future: [], typing: Bool.False }

	edit : Forms.History, Str -> Forms.History
	edit = |h, text|
		if text == h.text {
			h
		} else {
			{
				past: if h.typing {
					h.past
				} else {
					h.past.append(h.text)
				},
				text,
				future: [],
				typing: Bool.True,
			}
		}

	pause : Forms.History -> Forms.History
	pause = |h| { ..h, typing: Bool.False }

	undo : Forms.History -> Forms.History
	undo = |h|
		match h.past.last() {
			Ok(before) => { past: h.past.drop_last(1), text: before, future: h.future.append(h.text), typing: Bool.False }
			Err(_) => h
		}

	redo : Forms.History -> Forms.History
	redo = |h|
		match h.future.last() {
			Ok(after) => { past: h.past.append(h.text), text: after, future: h.future.drop_last(1), typing: Bool.False }
			Err(_) => h
		}
}

none = { tone: "", text: "" }

is_digit = |b| b >= '0' and b <= '9'

padded : I64, U64 -> Str
padded = |n, width| {
	text = n.to_str()
	"${Str.repeat("0", width.minus_saturated(text.count_utf8_bytes()))}${text}"
}

is_leap : I64 -> Bool
is_leap = |year| year.mod_by(4) == 0 and (year.mod_by(100) != 0 or year.mod_by(400) == 0)

days_in : I64, I64 -> I64
days_in = |year, month|
	match month {
		2 => if is_leap(year) {
			29
		} else {
			28
		}
		4 | 6 | 9 | 11 => 30
		_ => 31
	}

day_number : Forms.Date -> I64
day_number = |{ year, month, day }| {
	before = year - 1
	var $sum = before * 365 + before // 4 - before // 100 + before // 400 + day
	var $month = 1
	while $month < month {
		$sum = $sum + days_in(year, $month)
		$month = $month + 1
	}
	$sum
}

expect Forms.email("invalid-email").tone == "warning"
expect Forms.email("release@fluent.example").tone == "success"
expect Forms.email("").tone == "error"
expect Forms.passphrase("fluent").tone == "error" and Forms.passphrase("fluent-2-valid").tone == ""
expect Forms.phone(Forms.phone_digits("555 234 56789")) == "(555) 234-5678"
expect Forms.sku(Forms.sku_raw("fl-2040x")) == "FL-2040"
expect Forms.sku_raw("2f3l") == "FL23"
expect Forms.parse_date("2027-03-15") == Ok({ year: 2027, month: 3, day: 15 })
expect Forms.parse_date("2027-02-29") == Err(NotADate) and Forms.parse_date("2028-02-29") != Err(NotADate)
expect Forms.date({ year: 2027, month: 3, day: 5 }) == "2027-03-05"
expect Forms.days({ year: 2026, month: 12, day: 1 }, { year: 2026, month: 12, day: 15 }) == 15
expect Forms.days({ year: 2026, month: 12, day: 31 }, { year: 2027, month: 1, day: 1 }) == 2
expect Forms.parse_time("9:45").map_ok(Forms.time) == Ok("09:45")
expect Forms.parse_time("24:00") == Err(NotATime)

expect {
	box = { draft: "24", value: 24, problem: "" }
	sum = Forms.number(box, "12 * 3", { low: 1, high: 100 })
	bad = Forms.number(sum, "12 * ", { low: 1, high: 100 })
	sum.value == 36 and bad.value == 36 and bad.problem != "" and Forms.number(box, "500", { low: 1, high: 100 }).problem == "From 1 to 100"
}

# Typing three letters is one change; undo and redo go through it.
expect {
	typed = Forms.history("Fluent Studio") |> Forms.edit("F") |> Forms.edit("Fl") |> Forms.edit("Flu")
	undone = typed |> Forms.undo
	undone.text == "Fluent Studio" and (undone |> Forms.redo).text == "Flu" and (undone |> Forms.undo).text == "Fluent Studio"
}

expect {
	twice = Forms.history("a") |> Forms.edit("b") |> Forms.pause |> Forms.edit("c")
	(twice |> Forms.undo).text == "b"
}
