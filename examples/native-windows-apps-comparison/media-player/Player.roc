## The queue's order, time and file names. Like the original's logic/Player.roc
## and logic/Transport.roc.
Player := [].{
	## At the end of the last item playing stops. Next and Previous go round.
	step : { index : U64, count : U64 }, [Next, Previous, Ended] -> [Select(U64), Finish]
	step = |{ index, count }, action|
		if index >= count {
			Finish
		} else {
			match action {
				Previous => Select(if index == 0 { count - 1 } else { index - 1 })
				Next => Select((index + 1) % count)
				Ended => if index + 1 == count { Finish } else { Select(index + 1) }
			}
		}

	Kind : [Music, Film]

	kind : Str -> Try(Kind, [NotPlayable])
	kind = |name| {
		lower = name.with_ascii_lowercased()
		if [".wav", ".mp3", ".flac", ".aac", ".m4a", ".wma", ".ogg"].any(|suffix| lower.ends_with(suffix)) {
			Ok(Music)
		} else if [".mp4", ".m4v", ".mov", ".mkv", ".webm", ".wmv"].any(|suffix| lower.ends_with(suffix)) {
			Ok(Film)
		} else {
			Err(NotPlayable)
		}
	}

	## The seek bar has 1000 steps.
	progress : { position : U64, duration : U64 } -> U64
	progress = |{ position, duration }| if duration == 0 { 0 } else { position.min(duration) * 1000 // duration }

	## Where to go for a step of the seek bar. Nowhere if it is at that step
	## already: that would jump back a little.
	seek : { position : U64, duration : U64 }, U64 -> [Stay, To(U64)]
	seek = |now, tick|
		if now.duration == 0 or tick == progress(now) {
			Stay
		} else {
			To((tick.min(1000) * now.duration + 999) // 1000)
		}

	clock : U64 -> Str
	clock = |ms| "${(ms // 60000).to_str()}:${pad(ms // 1000 % 60)}"

	## With tenths of a second, for films.
	film_clock : U64 -> Str
	film_clock = |ms| "${pad(ms // 60000)}:${pad(ms // 1000 % 60)}.${(ms // 100 % 10).to_str()}"

	Bands : { bass : F64, middle : F64, treble : F64 }

	silence : Bands
	silence = { bass: 0, middle: 0, treble: 0 }

	## How strong the low, middle and high notes are in a moment of sound, from 0
	## to 1. `samples` is as the player gives it: a character for each, 64 is
	## silence. Two low-pass filters, at 180 Hz and 2.4 kHz, split it, and the
	## average of each part is compressed.
	bands : Str, U32 -> Bands
	bands = |samples, rate| {
		slow = 1131.F32 / (rate.to_f32() + 1131)
		fast = 15080.F32 / (rate.to_f32() + 15080)
		var $low = 0.F32
		var $wide = 0.F32
		var $bass = 0.F32
		var $middle = 0.F32
		var $treble = 0.F32
		for sample in samples.to_utf8() {
			x = (sample.to_f32() - 64) / 63
			$low = $low + slow * (x - $low)
			$wide = $wide + fast * (x - $wide)
			$bass = $bass + $low.abs()
			$middle = $middle + ($wide - $low).abs()
			$treble = $treble + (x - $wide).abs()
		}
		n = samples.count_utf8_bytes().max(1).to_f32()
		level = |sum| (sum / (sum + 0.09 * n)).to_f64()
		{ bass: level($bass), middle: level($middle), treble: level($treble) }
	}

	## Some way from `now` to `target`: nearly all of it after 200 ms.
	approach : Bands, Bands, F64 -> Bands
	approach = |now, target, ms| {
		part = (ms / 60).min(1)
		move = |from, to| from + (to - from) * part
		{ bass: move(now.bass, target.bass), middle: move(now.middle, target.middle), treble: move(now.treble, target.treble) }
	}

	Wave : [Sine, Triangle, Square]

	## The first 5 ms of a tone, as the synthesizer plays it, to draw.
	shape : Wave, I64 -> List(F64)
	shape = |wave, frequency| {
		var $points = []
		for i in 0.U64..<240 {
			cycles = i.to_f64() * frequency.to_f64() / 48000
			phase = cycles - cycles.div_floor_by(1)
			$points = $points.append(
				match wave {
					Sine => (phase * F64.tau).sin()
					Triangle => 1 - 4 * (phase - 0.5).abs()
					Square => if phase < 0.5 { 1 } else { -1 }
				},
			)
		}
		$points
	}
}

pad = |number| if number < 10 { "0${number.to_str()}" } else { number.to_str() }

expect Player.step({ index: 0, count: 0 }, Previous) == Finish
expect Player.step({ index: 0, count: 3 }, Previous) == Select(2)
expect Player.step({ index: 2, count: 3 }, Next) == Select(0)
expect Player.step({ index: 2, count: 3 }, Ended) == Finish
expect Player.step({ index: 1, count: 3 }, Ended) == Select(2)

# Only the last extension counts.
expect ["night.Mp4", "echo.M4A", "notes.wav.txt", "rain.mp3.wmv"].map(Player.kind) == [Ok(Film), Ok(Music), Err(NotPlayable), Ok(Film)]

expect Player.clock(3_661_234) == "61:01"
expect [59_999, 60_000].map(Player.film_clock) == ["00:59.9", "01:00.0"]

expect Player.progress({ position: 33, duration: 0 }) == 0
expect [0, 250, 1000, 1001].map(|tick| Player.seek({ position: 4500, duration: 9001 }, tick)) == [To(0), To(2251), To(9001), To(9001)]
expect Player.seek({ position: 17_999, duration: 180_000 }, 99) == Stay

# Silence stays dark. Slow and fast signals light different bands.
expect Player.bands("", 48000) == Player.silence and Player.bands("@".repeat(512), 48000) == Player.silence
expect {
	low = Player.bands("q".repeat(1024), 44100)
	high = Player.bands("\u(10)p".repeat(512), 44100)
	low.bass > low.middle and low.middle > low.treble and high.treble > high.middle and high.middle > high.bass
}

# 100 Hz: half a cycle in 5 ms. All stay in their range.
expect {
	square = Player.shape(Square, 100)
	square.len() == 240 and square.all(|y| y == 1)
}
expect [Sine, Triangle, Square].all(|wave| Player.shape(wave, 1760).all(|y| y >= -1 and y <= 1))
