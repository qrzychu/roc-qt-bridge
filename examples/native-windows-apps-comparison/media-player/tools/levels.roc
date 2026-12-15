app [main!] { cli: platform "https://github.com/roc-lang/basic-cli/releases/download/0.28.1/7brgwR8YUqfeGrkdfF1V4GPPN7DnP7ftqub9KcrTEZtr.tar.zst" }

## Measures the recordings and prints Levels.roc. The README has the command.
##
##     roc tools/levels.roc -- <name> <file> ...
##
## Each file is sound as ffmpeg's `-ac 1 -ar 44100 -f u8` writes it.

import cli.Path
import cli.Stdout

rate = 44100.F32

## 50 ms, as in the original.
window = 2205.U64

main! = |raw_args| {
	args = raw_args.map(|arg| arg.display()).keep_if(|arg| arg != "--")
	Stdout.line!("## How loud each bundled recording is. Made by tools/levels.roc, see the README.")?
	Stdout.line!("##")?
	Stdout.line!("## A letter is a level from 0 (A) to 1 (z). `bass`, `middle` and `treble` have one")?
	Stdout.line!("## for every 50 ms, `peaks` has 128 for the whole recording.")?
	Stdout.line!("Levels := [].{")?
	Stdout.line!("\tTrack : { bass : List(U8), middle : List(U8), treble : List(U8), peaks : List(U8) }")?
	for pair in args.chunks_of(2) {
		match pair {
			[name, file] => {
				samples = Path.read_bytes!(Path.utf8(file))?
				levels = samples.chunks_of(window).map(bands)
				Stdout.line!("\n\t${name} : Track\n\t${name} = {")?
				Stdout.line!("\t\tbass: \"${letters(levels.map(|l| l.bass))}\".to_utf8(),")?
				Stdout.line!("\t\tmiddle: \"${letters(levels.map(|l| l.middle))}\".to_utf8(),")?
				Stdout.line!("\t\ttreble: \"${letters(levels.map(|l| l.treble))}\".to_utf8(),")?
				Stdout.line!("\t\tpeaks: \"${letters(samples.chunks_of(samples.len() // 128 + 1).map(peak))}\".to_utf8(),")?
				Stdout.line!("\t}")?
			}
			_ => {}
		}
	}
	Stdout.line!("}")
}

## The original's `Player.bands`: two low-pass filters, at 180 Hz and 2.4 kHz,
## and the average of what each leaves.
bands : List(U8) -> { bass : F32, middle : F32, treble : F32 }
bands = |samples| {
	slow = 1131 / (rate + 1131)
	fast = 15080 / (rate + 15080)
	var $low = 0.F32
	var $wide = 0.F32
	var $bass = 0.F32
	var $middle = 0.F32
	var $treble = 0.F32
	for sample in samples {
		x = (sample.to_f32() - 128) / 128
		$low = $low + slow * (x - $low)
		$wide = $wide + fast * (x - $wide)
		$bass = $bass + $low.abs()
		$middle = $middle + ($wide - $low).abs()
		$treble = $treble + (x - $wide).abs()
	}
	n = samples.len().max(1).to_f32()
	level = |sum| sum / (sum + 0.09 * n)
	{ bass: level($bass), middle: level($middle), treble: level($treble) }
}

peak : List(U8) -> F32
peak = |samples| samples.fold(0, |most, sample| most.max((sample.to_f32() - 128).abs() / 128))

letters : List(F32) -> Str
letters = |levels|
	Str.from_utf8_lossy(
		levels.map(
			|level| {
				step = (level.max(0).min(1) * 51).round_to_u8_try() ?? 0
				if step < 26 { 'A' + step } else { 'a' + (step - 26) }
			},
		),
	)

expect letters([0, 0.5, 1]) == "Aaz"

# Silence stays dark. Slow and fast signals light different bands.
expect bands(List.repeat(128, 512)) == { bass: 0, middle: 0, treble: 0 }
expect {
	low = bands(List.repeat(230, 1024))
	high = bands(List.repeat([32.U8, 224], 512).join())
	low.bass > low.middle and low.middle > low.treble and high.treble > high.middle and high.middle > high.bass
}
