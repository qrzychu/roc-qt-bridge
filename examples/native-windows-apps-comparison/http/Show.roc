import pf.Text

## Times as a person would write them, and the start of a long text.
Show := [].{
	## "180ms", "2.6s"
	duration : U64 -> Str
	duration = |ms| if ms < 1000 { "${ms.to_str()}ms" } else { "${Text.fixed(ms.to_f64() / 1000, 1)}s" }

	## At most `limit` bytes of a text.
	start : Str, U64 -> Str
	start = |text, limit| if text.count_utf8_bytes() <= limit { text } else { Str.from_utf8_lossy(text.to_utf8().take_first(limit)) }
}

expect Show.duration(180) == "180ms"
expect Show.duration(2_599) == "2.6s"
expect Show.start("a\n  b", 200) == "a\n  b"
expect Show.start("abc", 2) == "ab"
