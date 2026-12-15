app [main] { pf: platform "../../../platform/main.roc" }

import pf.QtObject
import pf.QApp
import Levels
import Player

# roc-native-windows' media player, Aurora, on Qt. The queue and what should
# happen are here; Qt Multimedia plays, in qml/Media.qml.

aurora = QtObject.address(Aurora)

# Song : { title : Str, artist : Str, source : Str, kind : Player.Kind }
collection = [
	{ title: "Glass", artist: "Aurora Sessions", source: "../assets/glass.mp3", kind: Music },
	{ title: "Afterglow", artist: "Aurora Sessions", source: "../assets/afterglow.mp3", kind: Music },
	{ title: "Tidal", artist: "Aurora Sessions", source: "../assets/tidal.mp3", kind: Music },
	{ title: "A/V sync", artist: "Beep at zero  ·  60 fps", source: "../assets/sync-test.mp4", kind: Film },
]

## What was measured of the bundled recordings (Levels.roc).
levels = |song|
	match song.source {
		"../assets/glass.mp3" => Ok(Levels.glass)
		"../assets/afterglow.mp3" => Ok(Levels.afterglow)
		"../assets/tidal.mp3" => Ok(Levels.tidal)
		_ => Err(NotMeasured)
	}

## `turn` goes up with every choice, so choosing the same file again starts it
## again. `position` and `duration` are in milliseconds, and the duration is 0
## until the file is open. `rate` is in percent.
# Model : {
# 	songs : List(Song),
# 	index : U64,
# 	turn : U64,
# 	action : [Play, Pause, Stop],
# 	position : U64,
# 	duration : U64,
# 	size : { width : U64, height : U64, fps : F64 },
# 	volume : I64,
# 	muted : Bool,
# 	rate : I64,
# 	fit : Str,
# 	trails : Bool,
# 	time : F64,
# 	bands : Player.Bands,
# 	full : Bool,
# 	problem : Str,
# }
initial = {
	songs: collection,
	index: 0.U64,
	turn: 1.U64,
	action: Stop,
	position: 0.U64,
	duration: 0.U64,
	size: { width: 0.U64, height: 0.U64, fps: 0.F64 },
	volume: 70.I64,
	muted: Bool.False,
	rate: 100.I64,
	fit: "Contain",
	trails: Bool.True,
	time: 0.F64,
	bands: Player.silence,
	full: Bool.False,
	problem: "",
}

nothing = { title: "", artist: "", source: "", kind: Music }

current = |model| model.songs.get(model.index) ?? nothing

choose = |model, index, action| {
	..model,
	index,
	turn: model.turn + 1,
	action,
	position: 0,
	duration: 0,
	size: initial.size,
	bands: Player.silence,
	problem: "",
}

skip = |model, direction|
	match Player.step({ index: model.index, count: model.songs.len() }, direction) {
		Select(index) => choose(model, index, Play)
		Finish => { ..model, action: Pause }
	}

go_to = |model, position| ({ ..model, position, action: if model.action == Stop { Pause } else { model.action } }, [SeekTo(position)])

## The new state and the signals for the player.
# update : Model, _ -> (Model, List([SeekTo(U64)]))
update = |model, slot|
	match slot {
		Choose(index) =>
			if index == model.index and model.duration > 0 {
				({ ..model, action: Play }, [])
			} else if index < model.songs.len() {
				(choose(model, index, Play), [])
			} else {
				(model, [])
			}
		Toggle => ({ ..model, action: if model.action == Play { Pause } else { Play } }, [])
		Halt => ({ ..model, action: Stop, position: 0, bands: Player.silence }, [])
		Next => (skip(model, Next), [])
		Previous => (skip(model, Previous), [])
		Seek(tick) =>
			match Player.seek({ position: model.position, duration: model.duration }, tick) {
				Stay => (model, [])
				To(position) => go_to(model, position)
			}
		# One frame on or back, for a film.
		StepFrame(direction) =>
			if model.size.fps > 0 {
				frame = (1000 / model.size.fps).round_to_u64_try() ?? 1
				position = if direction < 0 { model.position.minus_saturated(frame) } else { (model.position + frame).min(model.duration) }
				go_to({ ..model, action: Pause }, position)
			} else {
				(model, [])
			}

		Open(urls) => {
			songs = List.keep_oks(
				urls,
				|url| {
					title = Player.file_name(url)
					Player.kind(title).map_ok(|kind| { title, artist: if kind == Film { "Local video" } else { "Local audio" }, source: url, kind })
				},
			)
			if songs.is_empty() {
				({ ..model, problem: "No supported audio or video files selected." }, [])
			} else {
				(choose({ ..model, songs: model.songs.concat(songs) }, model.songs.len(), Play), [])
			}
		}
		RemoveCurrent =>
			if model.songs.len() < 2 {
				(model, [])
			} else {
				songs = model.songs.drop_at(model.index)
				(choose({ ..model, songs }, model.index.min(songs.len() - 1), Stop), [])
			}
		Restore => (choose({ ..model, songs: collection }, 0, Stop), [])

		SetVolume(volume) => ({ ..model, volume: I64.max(volume, 0).min(100) }, [])
		ToggleMute => ({ ..model, muted: !model.muted }, [])
		SetRate(rate) => ({ ..model, rate: I64.max(rate, 50).min(200) }, [])
		SetFit(fit) => ({ ..model, fit }, [])
		ToggleView => ({ ..model, trails: !model.trails }, [])
		SetFull(full) => ({ ..model, full }, [])
		DismissProblem => ({ ..model, problem: "" }, [])

		# What the player reports.
		Loaded(duration) => ({ ..model, duration }, [])
		Moved(position) => if model.action == Stop { (model, []) } else { ({ ..model, position }, []) }
		Measured(size) => ({ ..model, size }, [])
		Ended => (if model.action == Play { skip(model, Ended) } else { model }, [])
		Failed(reason) => ({ ..model, action: Pause, problem: "Cannot play ${current(model).title}. ${reason}" }, [])
		Frame(ms) => {
			target = match levels(current(model)) {
				Ok(track) => Player.bands_at(track, model.position)
				Err(_) => Player.silence
			}
			({ ..model, time: model.time + ms / 1000, bands: Player.approach(model.bands, target, ms) }, [])
		}
	}

stage = |model|
	match (current(model).kind, model.trails, levels(current(model))) {
		(Film, _, _) => "Film"
		(Music, Bool.True, _) => "Trails"
		(Music, Bool.False, Ok(_)) => "Waveform"
		(Music, Bool.False, Err(_)) => "Cover"
	}

rate_label = |rate|
	match rate {
		50 => "0.5×"
		150 => "1.5×"
		200 => "2×"
		_ => "1×"
	}

props = |model| {
	song = current(model)
	clock = if song.kind == Film { Player.film_clock } else { Player.clock }
	showing = stage(model)
	{
		songs: model.songs.map_with_index(|{ title, artist, kind, .. }, index| { title, artist, film: kind == Film, selected: index == model.index }),
		place: "${(model.index + 1).to_str()}  /  ${model.songs.len().to_str()}",
		can_remove: model.songs.len() > 1,
		title: song.title,
		artist: song.artist,
		film: song.kind == Film,
		# What qml/Media.qml has to do.
		source: song.source,
		turn: model.turn,
		action: model.action,
		rate: model.rate,
		fit: model.fit,
		volume: model.volume,
		muted: model.muted,
		playing: model.action == Play,
		ready: model.duration > 0,
		progress: Player.progress({ position: model.position, duration: model.duration }),
		elapsed: clock(model.position),
		total: clock(model.duration),
		rate_label: rate_label(model.rate),
		resolution: if model.size.width == 0 { "" } else { "${model.size.width.to_str()} × ${model.size.height.to_str()}" },
		stage: showing,
		view_label: match (model.trails, levels(song)) {
			(Bool.False, _) => "Visualize"
			(Bool.True, Ok(_)) => "Waveform"
			(Bool.True, Err(_)) => "Cover"
		},
		animating: showing == "Trails" and model.action == Play and model.duration > 0,
		time: model.time,
		bands: model.bands,
		peaks: match levels(song) {
			Ok(track) => track.peaks.map(Player.level)
			Err(_) => []
		},
		full: model.full,
		problem: model.problem,
	}
}

qt_aurora = QtObject.create(aurora, "/aurora")
	.with_public_props(props)
	.with_signals([SeekTo(0.U64)])
	.with_slots(|{ state, .. }, slot| Ok(update(state, slot)))

main = |{}|
	QApp.new({})
		.register(qt_aurora.init(QtSingleton(initial)))
		.load_qml("qml/Main.qml")
		.handle_errors(
			|{ logger, .. }, err|
				match err {
					BadMessage(text) => logger.log_error!("bad message ${text}")
				},
		)
		.run()

after = |model, slots| slots.fold(model, |now, slot| update(now, slot).0)

# The queue plays to its end, and stops there.
expect {
	last = initial |> after([Toggle, Loaded(8000), Ended, Ended, Ended])
	done = last |> after([Loaded(10_000), Moved(10_000), Ended])
	current(last).title == "A/V sync" and last.action == Play and last.position == 0 and done.index == 3 and done.action == Pause
}

# Next goes round; volume and mute stay.
expect {
	model = initial |> after([SetVolume(30), ToggleMute, Next, Next, Next, Next])
	model.index == 0 and model.volume == 30 and model.muted
}

# Seeking tells the player, and leaves a stopped player paused there.
expect {
	(model, signals) = initial |> after([Loaded(8000)]) |> update(Seek(500))
	model.action == Pause and model.position == 4000 and signals == [SeekTo(4000)]
}

# Until the file is open there is nowhere to go.
expect update(initial, Seek(500)) == (initial, [])

# A frame of a 60 Hz film is 17 ms. Stepping pauses, and stays inside the film.
expect {
	film = initial |> after([Choose(3), Loaded(10_000), Measured({ width: 1280, height: 720, fps: 60 }), Moved(5000)])
	(on, signals) = film |> update(StepFrame(1))
	start = film |> after([Moved(5), StepFrame(-1)])
	on.action == Pause and signals == [SeekTo(5017)] and start.position == 0
}

# Opened files go to the end and the first of them plays.
expect {
	model = initial |> after([Open(["file:///C:/a%20song.mp3", "file:///C:/notes.txt", "file:///C:/clip.mkv"])])
	model.songs.len() == 6 and current(model).title == "a song.mp3" and model.action == Play and props(model).view_label == "Cover"
}
expect (initial |> after([Open(["file:///C:/notes.txt"])])).problem == "No supported audio or video files selected."

# Removing the last item selects the one before; one item always stays.
expect {
	model = initial |> after([Choose(3), RemoveCurrent])
	one = model |> after([RemoveCurrent, RemoveCurrent, RemoveCurrent])
	model.index == 2 and model.action == Stop and one.songs.len() == 1 and (one |> after([Restore])).songs == collection
}

# Choosing the current item plays it, without starting again.
expect {
	model = initial |> after([Loaded(8000), Moved(0), Toggle, Moved(3000), Toggle, Choose(0)])
	model.action == Play and model.position == 3000
}

# A position that arrives after Stop doesn't count.
expect (initial |> after([Toggle, Moved(2000), Halt, Moved(2050)])).position == 0

# The trails follow what was measured of the recording, and are calm for others.
expect {
	model = initial |> after([Toggle, Loaded(8000), Moved(4000), Frame(1000)])
	local = initial |> after([Open(["file:///C:/a.mp3"]), Loaded(8000), Moved(4000), Frame(1000)])
	model.bands == Player.bands_at(Levels.glass, 4000) and model.bands.bass > 0.3 and model.time == 1 and local.bands == Player.silence
}

# Every bundled recording has levels for all of it: 8, 16 and 12 seconds.
expect [Levels.glass, Levels.afterglow, Levels.tidal].map(|track| (track.bass.len() // 20, track.peaks.len())) == [(8, 128), (16, 128), (12, 128)]
