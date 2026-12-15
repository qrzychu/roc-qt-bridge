app [main!] { cli: platform "https://github.com/roc-lang/basic-cli/releases/download/0.28.1/7brgwR8YUqfeGrkdfF1V4GPPN7DnP7ftqub9KcrTEZtr.tar.zst" }

## How fast Screen.roc reads output. No program runs; the output is made up here.
##
##     roc build --opt=speed --output=build/bench.exe bench.roc

import cli.Monotonic
import cli.Stdout
import Screen

plain_line = |n| "line ${n.to_str()} of a long and boring log file, with nothing in it but text\r\n"

colored_line = |n| "\u(1B)[32m2026-01-01\u(1B)[0m \u(1B)[1;34mdir${n.to_str()}\u(1B)[0m \u(1B)[38;2;200;100;${n.rem_by(255).to_str()}m${(n * 7919).to_str()}\u(1B)[K\u(1B)[0m  é\r\n"

repeat = |line| Str.join_with(List.repeat({}, 8000).map_with_index(|_, n| line(n)), "")

# As the host passes it on.
chunks = |text| {
	bytes = text.to_utf8()
	List.repeat({}, bytes.len() // 65536 + 1).map_with_index(|_, n| Str.from_utf8_lossy(bytes.sublist({ start: n * 65536, len: 65536 })))
}

start_screen = Screen.new({ columns: 120, rows: 30 })

measure! = |name, line| {
	input = chunks(repeat(line))
	size = input.fold(0.U64, |sum, chunk| sum + chunk.count_utf8_bytes())
	before = Monotonic.now!()
	screen = input.fold(start_screen, Screen.feed)
	passed = before.elapsed!()
	again = Monotonic.now!()
	pieces = screen.lines.map(Screen.runs)
	drawn = again.elapsed!()
	Stdout.line!("${name}: ${(size // 1024).to_str()} KB, 8000 lines in ${passed.to_str()}; the pieces of a screen in ${Str.inspect(drawn)} (${pieces.len().to_str()} lines, scrolled ${screen.scrolled.to_str()})")
}

main! = |_| {
	measure!("plain text", plain_line)?
	measure!("colours", colored_line)?
	Ok({})
}
