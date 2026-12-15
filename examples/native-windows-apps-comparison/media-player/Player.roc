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

	## The file's name in a `file:` URL, as people write it.
	file_name : Str -> Str
	file_name = |url| {
		name = match url.split_last("/") {
			Ok({ after, .. }) => after
			Err(_) => url
		}
		decoded = name.to_utf8().fold(
			{ bytes: [], code: [] },
			|{ bytes, code }, byte|
				if byte == '%' and code.is_empty() {
					{ bytes, code: [byte] }
				} else if code.is_empty() {
					{ bytes: bytes.append(byte), code }
				} else if code.len() == 1 {
					{ bytes, code: code.append(byte) }
				} else {
					match (hex(code.last() ?? '0'), hex(byte)) {
						(Ok(high), Ok(low)) => { bytes: bytes.append(high * 16 + low), code: [] }
						_ => { bytes: bytes.concat(code).append(byte), code: [] }
					}
				},
		)
		Str.from_utf8_lossy(decoded.bytes.concat(decoded.code))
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

	## A letter of Levels.roc as a number from 0 to 1.
	level : U8 -> F64
	level = |letter| (if letter >= 'a' { letter - 'a' + 26 } else { letter - 'A' }).to_f64() / 51

	## How loud a recording is at a moment.
	bands_at : { bass : List(U8), middle : List(U8), treble : List(U8), ..others }, U64 -> Bands
	bands_at = |track, position| {
		at = |levels| level(levels.get(position // 50) ?? 'A')
		{ bass: at(track.bass), middle: at(track.middle), treble: at(track.treble) }
	}

	## Some way from `now` to `target`: nearly all of it after 200 ms.
	approach : Bands, Bands, F64 -> Bands
	approach = |now, target, ms| {
		part = (ms / 60).min(1)
		move = |from, to| from + (to - from) * part
		{ bass: move(now.bass, target.bass), middle: move(now.middle, target.middle), treble: move(now.treble, target.treble) }
	}
}

pad = |number| if number < 10 { "0${number.to_str()}" } else { number.to_str() }

hex = |digit|
	if digit >= '0' and digit <= '9' {
		Ok(digit - '0')
	} else if digit >= 'A' and digit <= 'F' {
		Ok(digit - 'A' + 10)
	} else if digit >= 'a' and digit <= 'f' {
		Ok(digit - 'a' + 10)
	} else {
		Err(NotHex)
	}

expect Player.step({ index: 0, count: 0 }, Previous) == Finish
expect Player.step({ index: 0, count: 3 }, Previous) == Select(2)
expect Player.step({ index: 2, count: 3 }, Next) == Select(0)
expect Player.step({ index: 2, count: 3 }, Ended) == Finish
expect Player.step({ index: 1, count: 3 }, Ended) == Select(2)

# Only the last extension counts.
expect ["night.Mp4", "echo.M4A", "notes.wav.txt", "rain.mp3.wmv"].map(Player.kind) == [Ok(Film), Ok(Music), Err(NotPlayable), Ok(Film)]

expect Player.file_name("file:///C:/My%20music/100%25%20za%C5%BC%C3%B3%C5%82%C4%87.mp3") == "100% zażółć.mp3"
expect Player.file_name("50% off.mp3") == "50% off.mp3"

expect Player.clock(3_661_234) == "61:01"
expect [59_999, 60_000].map(Player.film_clock) == ["00:59.9", "01:00.0"]

expect Player.progress({ position: 33, duration: 0 }) == 0
expect [0, 250, 1000, 1001].map(|tick| Player.seek({ position: 4500, duration: 9001 }, tick)) == [To(0), To(2251), To(9001), To(9001)]
expect Player.seek({ position: 17_999, duration: 180_000 }, 99) == Stay

expect Player.bands_at({ bass: ['A', 'z'], middle: ['z'], treble: [] }, 75) == { bass: 1, middle: 0, treble: 0 }
