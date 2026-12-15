## Numbers as a person would write them, and the start of a long text.
Show := [].{
	## "23 B", "2.0 KiB", "3.4 MiB"
	bytes : U64 -> Str
	bytes = |n|
		if n < 1024 {
			"${n.to_str()} B"
		} else if n < 1024 * 1024 {
			"${Show.tenths(n, 1024)} KiB"
		} else {
			"${Show.tenths(n, 1024 * 1024)} MiB"
		}

	## "180ms", "2.5s"
	duration : U64 -> Str
	duration = |ms| if ms < 1000 { "${ms.to_str()}ms" } else { "${Show.tenths(ms, 1000)}s" }

	## `n / unit` with one decimal, rounded down.
	tenths : U64, U64 -> Str
	tenths = |n, unit| {
		all = n * 10 // unit
		"${(all // 10).to_str()}.${(all % 10).to_str()}"
	}

	## At most `limit` bytes of a text.
	start : Str, U64 -> Str
	start = |text, limit| if text.count_utf8_bytes() <= limit { text } else { Str.from_utf8_lossy(text.to_utf8().take_first(limit)) }
}

expect Show.bytes(23) == "23 B"
expect Show.bytes(2048) == "2.0 KiB"
expect Show.bytes(3_670_016) == "3.5 MiB"
expect Show.duration(180) == "180ms"
expect Show.duration(2_599) == "2.5s"
expect Show.start("a\n  b", 200) == "a\n  b"
expect Show.start("abc", 2) == "ab"
