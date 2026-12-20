app [main] { pf: platform "../../../platform/main.roc" }

import pf.QtObject
import pf.QApp
import pf.Files
import pf.Motion
import pf.Taskbar
import Peaks
import Player

# roc-native-windows' media player, Aurora, on Qt. The queue and what should
# happen are here; Qt Multimedia plays, in qml/Media.qml, and makes the test tone.

aurora = QtObject.address(Aurora)

## `peaks` are what the waveform shows. `note` and `link` say where an item is
## from; the licence of the first one asks for that.
# Song : { title : Str, artist : Str, source : Str, kind : Player.Kind, peaks : List(F64), colors : { from : Str, to : Str }, note : Str, link : Str }
music = |title, source, peaks, colors| { title, artist: "Aurora Sessions", source: "../assets/${source}", kind: Music, peaks, colors, note: "Made for roc-native-windows, under the UPL.", link: "" }

film = |title, artist, source, colors, note| { title, artist, source: "../assets/${source}", kind: Film, peaks: [], colors, note, link: "" }

collection = [
	{
		..music("Polymorphic Defunctionalization", "polymorphic-defunctionalization.mp3", Peaks.polymorphic, { from: "#28cdd8", to: "#a445e8" }),
		artist: "Luke Boswell  ·  CC BY 4.0",
		note: "“Polymorphic Defunctionalization Through Lambda Set Specialization” by Luke Boswell, under the Creative Commons Attribution 4.0 licence (creativecommons.org/licenses/by/4.0). The recording is unchanged, the title is shortened.",
		link: "https://gist.github.com/lukewilliamboswell/be88b49154f602495f2821a01f995d1f",
	},
	music("Tidal", "tidal.mp3", Peaks.tidal, { from: "#214d99", to: "#31d2cf" }),
	music("Glass", "glass.mp3", Peaks.glass, { from: "#7c3de1", to: "#e67fcb" }),
	music("Afterglow", "afterglow.mp3", Peaks.afterglow, { from: "#ffbf73", to: "#662075" }),
	film("Signal", "Aurora Films  ·  30 fps", "signal.mp4", { from: "#28535e", to: "#256ba6" }, "One flash and one note each second. Made for roc-native-windows, under the UPL."),
]

## Not in the collection, but added to the end of the queue when asked for.
sync_test = film("A/V sync", "Beep at zero  ·  60 fps", "sync-test.mp4", { from: "#137275", to: "#bc8731" }, "Beep left of zero: the sound is early. Right: it is late.")

# from_file : Files.File -> Try(Song, _)
from_file = |file| {
	kind = Player.kind(file.name)?
	(artist, colors) = match kind {
		Film => ("Local video", sync_test.colors)
		Music => ("Local audio", { from: "#207199", to: "#5043a0" })
	}
	Ok(
		{
			title: file.name,
			artist,
			source: file.url,
			kind,
			peaks: [],
			colors,
			note: "${U64.to_str(file.size)} bytes, a file on this computer.",
			link: "",
		},
	)
}

## Folders are read up to this many files, without what is in folders in them.
folder_limit = 256.U64

# What an answer of `Files` is for.
add_folder = 1.U64

replace_folder = 2.U64

open_files = 3.U64

## `turn` goes up with every choice, so choosing the same file again starts it
## again. `position` and `duration` are in milliseconds, and the duration is 0
## until the file is open. `rate` is in percent. `output` is the id of the chosen
## one, "" for Windows' default. `heard` is what the player last reported, and
## `bands` follow it smoothly.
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
# 	reduced : Bool,
# 	time : F64,
# 	heard : Player.Bands,
# 	bands : Player.Bands,
# 	full : Bool,
# 	outputs : List({ id : Str, name : Str }),
# 	output : Str,
# 	panel : [Closed, Details, Tone, Output],
# 	tone : { on : Bool, frequency : I64, wave : Player.Wave },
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
	reduced: Bool.False,
	time: 0.F64,
	heard: Player.silence,
	bands: Player.silence,
	full: Bool.False,
	outputs: [],
	output: "",
	panel: Closed,
	tone: { on: Bool.False, frequency: 440.I64, wave: Sine },
	problem: "",
}

nothing = { ..sync_test, title: "" }

current = |model| model.songs.get(model.index) ?? nothing

choose = |model, index, action| {
	..model,
	index,
	turn: model.turn + 1,
	action,
	position: 0,
	duration: 0,
	size: initial.size,
	heard: Player.silence,
	bands: Player.silence,
	problem: "",
}

skip = |model, direction|
	match Player.step({ index: model.index, count: model.songs.len() }, direction) {
		Select(index) => choose(model, index, Play)
		Finish => { ..model, action: Pause }
	}

## Puts the songs at the end, and plays the first of them.
play_added = |model, songs| choose({ ..model, songs: model.songs.concat(songs) }, model.songs.len(), Play)

silent = |model| { ..model, tone: { ..model.tone, on: Bool.False } }

## Pauses what plays, and leaves the rest as it is.
interrupted = |model| { ..model, action: if model.action == Play { Pause } else { model.action } }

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
		Halt => ({ ..model, action: Stop, position: 0, heard: Player.silence, bands: Player.silence }, [])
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

		# The answers come as `FilesFound` and `FolderListed`.
		Open(_) => (model, [])
		AddFolder(_) => (model, [])
		ReplaceFolder(_) => (model, [])
		FilesFound({ answer: { files, .. }, .. }) => {
			songs = List.keep_oks(files, from_file)
			if songs.is_empty() {
				({ ..model, problem: "No supported audio or video files selected." }, [])
			} else {
				(play_added(model, songs), [])
			}
		}
		FolderListed({ answer: Failed(reason), .. }) => ({ ..model, problem: "Cannot list the folder. ${reason}" }, [])
		FolderListed({ id, answer: Listing({ files, more, .. }) }) => {
			songs = List.keep_oks(files, from_file)
			if songs.is_empty() {
				({ ..model, problem: "No playable files in the first ${folder_limit.to_str()} files." }, [])
			} else {
				next = if id == replace_folder { choose({ ..model, songs }, 0, Stop) } else { { ..model, songs: model.songs.concat(songs) } }
				({ ..next, problem: if more { "Only the first ${folder_limit.to_str()} files of the folder were looked at. Some may be missing." } else { "" } }, [])
			}
		}
		# Adds the clip once, at the end, so that playing stops after it.
		SyncTest => {
			songs = model.songs.drop_if(|song| song.source == sync_test.source).append(sync_test)
			ready = { ..model, songs, rate: 100, fit: "Contain" }
			if current(model).source == sync_test.source and model.duration > 0 {
				({ ..ready, index: songs.len() - 1, action: Play, position: 0, problem: "" }, [SeekTo(0)])
			} else {
				(choose(ready, songs.len() - 1, Play), [])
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
		MotionChanged({ answer, .. }) => ({ ..model, reduced: answer }, [])
		Show(panel) => {
			# A tone only sounds while its panel is open, and not over music.
			quiet = match panel {
				Tone => interrupted(model)
				Closed | Details | Output => silent(model)
			}
			({ ..quiet, panel }, [])
		}

		# The sound outputs of this computer, and the one to use.
		FoundOutputs(outputs) =>
			if model.output.is_empty() or List.any(outputs, |output| output.id == model.output) {
				({ ..model, outputs }, [])
			} else {
				# Don't go on in a loudspeaker when the headphones are pulled out.
				({ ..interrupted(silent(model)), outputs, output: "", problem: "The chosen output was disconnected. Play goes on with the Windows default." }, [])
			}
		SetOutput(output) => ({ ..model, output }, [])

		StartTone => ({ ..model, tone: { ..model.tone, on: model.panel == Tone }, problem: "" }, [])
		StopTone => (silent(model), [])
		ResetTone => ({ ..model, tone: { ..initial.tone, on: model.tone.on } }, [])
		SetFrequency(frequency) => ({ ..model, tone: { ..model.tone, frequency: I64.max(frequency, 110).min(1760) } }, [])
		ChooseWave(wave) => ({ ..model, tone: { ..model.tone, wave } }, [])
		ToneFailed(reason) => ({ ..silent(model), problem: "Tone interrupted. ${reason}" }, [])

		DismissProblem => ({ ..model, problem: "" }, [])

		# What the player reports.
		Loaded(duration) => ({ ..model, duration }, [])
		Moved(position) => if model.action == Stop { (model, []) } else { ({ ..model, position }, []) }
		Measured(size) => ({ ..model, size }, [])
		Ended => (if model.action == Play { skip(model, Ended) } else { model }, [])
		Failed(reason) => ({ ..model, action: Pause, problem: "Cannot play ${current(model).title}. ${reason}" }, [])
		Heard({ samples, rate }) => ({ ..model, heard: Player.bands(samples, U32.max(rate, 1)) }, [])
		Frame(ms) => ({ ..model, time: model.time + ms / 1000, bands: Player.approach(model.bands, model.heard, ms) }, [])
	}

## What fills the middle of the window.
stage = |model| {
	song = current(model)
	if song.kind == Film {
		Film
	} else if model.trails {
		Trails
	} else if song.peaks.is_empty() {
		Cover
	} else {
		Waveform
	}
}

## For the taskbar button.
taskbar = |model|
	if model.action == Play and model.duration > 0 {
		Normal(model.position.min(model.duration).to_f64() / model.duration.to_f64())
	} else {
		None
	}

rate_label = |rate|
	match rate {
		50 => "0.5×"
		150 => "1.5×"
		200 => "2×"
		_ => "1×"
	}

## The rows of the queue.
queue = |songs, selected|
	songs.map_with_index(|{ title, artist, kind, colors, .. }, index| { title, artist, colors, film: kind == Film, selected: index == selected })

props = |model| {
	song = current(model)
	clock = if song.kind == Film { Player.film_clock } else { Player.clock }
	# Like the original, the trails stand still when Windows' animations are off.
	moving = stage(model) == Trails and model.action == Play and !model.reduced
	{
		place: "${(model.index + 1).to_str()}  /  ${model.songs.len().to_str()}",
		can_remove: model.songs.len() > 1,
		title: song.title,
		artist: song.artist,
		film: song.kind == Film,
		note: song.note,
		link: song.link,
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
		stage: stage(model),
		view_label: if !model.trails { "Visualize" } else if song.peaks.is_empty() { "Cover" } else { "Waveform" },
		listening: moving,
		following: model.heard != Player.silence,
		animating: moving and model.duration > 0,
		time: model.time,
		bands: model.bands,
		peaks: song.peaks,
		outputs: [{ id: "", name: "Windows default" }].concat(model.outputs),
		output: model.output,
		panel: model.panel,
		tone_on: model.tone.on,
		frequency: model.tone.frequency,
		wave: model.tone.wave,
		full: model.full,
		problem: model.problem,
	}
}

qt_aurora = QtObject.create(aurora, "/aurora")
	.with_public_props(props)
	# `Frame` comes 60 times a second, and changes neither of these.
	.with_computed(|{ songs, index, .. }| (songs, index), |_model, (songs, index)| { songs: queue(songs, index) })
	.with_computed(|model| model.tone, |_model, { wave, frequency, .. }| { tone_shape: Player.shape(wave, frequency) })
	.with_slots(
		|{ state, .. }, slot| {
			match slot {
				Open(urls) => Files.describe!(aurora, open_files, urls)
				AddFolder(folder) => Files.list!(aurora, add_folder, { folder, limit: folder_limit })
				ReplaceFolder(folder) => Files.list!(aurora, replace_folder, { folder, limit: folder_limit })
				_ => {}
			}
			(next, signals) = update(state, slot)
			if taskbar(next) != taskbar(state) {
				Taskbar.show!(taskbar(next))
			}
			Ok((next, signals))
		},
	)

main = |{}|
	QApp.new({})
		# Whether Windows wants less motion: asked once, then told of changes.
		.register(qt_aurora.init!(QtSingleton(initial), |{ state, .. }| {
			Motion.watch!(aurora, 1)
			state
		}))
		.load_qml("qml/Main.qml")
		.handle_errors(
			|{ logger, .. }, err|
				match err {
					BadMessage(text) => logger.log_error!("bad message ${text}")
				},
		)
		.run()

after = |model, slots| slots.fold(model, |now, slot| update(now, slot).0)

file = |name| { name, path: "C:/${name}", size: 12.U64, url: "file:///C:/${name}" }

# Stopped at first, on the first of five. The queue plays to its end, and stops there.
expect initial.action == Stop and props(initial).place == "1  /  5"
expect {
	last = initial |> after([Toggle, Loaded(8000), Ended, Ended, Ended, Ended])
	done = last |> after([Loaded(10_000), Moved(10_000), Ended])
	current(last).title == "Signal" and last.action == Play and last.position == 0 and done.index == 4 and done.action == Pause
}

# The queue shows which item is chosen, and which are films.
expect queue(collection, 4).map(|row| (row.title, row.film, row.selected)).take_last(2) == [("Afterglow", Bool.False, Bool.False), ("Signal", Bool.True, Bool.True)]

# Next goes round; volume and mute stay.
expect {
	model = initial |> after([SetVolume(30), ToggleMute, Next, Next, Next, Next, Next])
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
	clip = initial |> after([Choose(4), Loaded(10_000), Measured({ width: 1280, height: 720, fps: 60 }), Moved(5000)])
	(on, signals) = clip |> update(StepFrame(1))
	start = clip |> after([Moved(5), StepFrame(-1)])
	on.action == Pause and signals == [SeekTo(5017)] and start.position == 0
}

# Opened files go to the end and the first of them plays.
found = |files| FilesFound({ id: open_files, answer: { files, refused: [] } })

expect {
	model = initial |> after([found([file("a song.mp3"), file("notes.txt"), file("clip.mkv")])])
	model.songs.len() == 7 and current(model).title == "a song.mp3" and model.action == Play and props(model).view_label == "Cover"
}
expect (initial |> after([found([file("notes.txt")])])).problem == "No supported audio or video files selected."

# A folder is added without interrupting what plays, or replaces the queue.
listed = |id, names, more| FolderListed({ id, answer: Listing({ files: names.map(file), folders: [], more, name: "Music" }) })

expect {
	playing = initial |> after([Toggle, Loaded(8000), Moved(3000)])
	added = playing |> after([listed(add_folder, ["a.mp3", "b.txt"], Bool.False)])
	replaced = playing |> after([listed(replace_folder, ["a.mp3", "b.wav"], Bool.True)])
	added.songs.len() == 6 and added.position == 3000 and added.action == Play and replaced.songs.len() == 2 and replaced.action == Stop and replaced.problem.starts_with("Only the first 256")
}
expect (initial |> after([listed(replace_folder, ["b.txt"], Bool.False)])).songs == collection

# The sync test is in the queue once, at the end, and starts again when asked again.
expect {
	once = initial |> after([SetRate(200), SyncTest, Loaded(10_000), Moved(4000)])
	(twice, signals) = once |> after([found([file("a.mp3")]), Choose(5), Loaded(10_000)]) |> update(SyncTest)
	once.songs.len() == 6 and once.rate == 100 and twice.songs.len() == 7 and twice.index == 6 and signals == [SeekTo(0)]
}

# Removing the last item selects the one before; one item always stays.
expect {
	model = initial |> after([Choose(4), RemoveCurrent])
	one = model |> after([RemoveCurrent, RemoveCurrent, RemoveCurrent, RemoveCurrent])
	model.index == 3 and model.action == Stop and one.songs.len() == 1 and (one |> after([Restore])).songs == collection
}

# Choosing the current item plays it, without starting again.
expect {
	model = initial |> after([Loaded(8000), Moved(0), Toggle, Moved(3000), Toggle, Choose(0)])
	model.action == Play and model.position == 3000
}

# A position that arrives after Stop doesn't count.
expect (initial |> after([Toggle, Moved(2000), Halt, Moved(2050)])).position == 0

# The trails follow what is heard, and stand still when animations are off.
expect {
	model = initial |> after([Toggle, Loaded(8000), Heard({ samples: "q".repeat(1024), rate: 44100 }), Frame(1000)])
	still = model |> after([MotionChanged({ id: 1, answer: Bool.True })])
	model.bands.bass > 0.5 and model.time == 1 and props(model).animating and !props(still).animating and !props(still).listening
}

# The tone needs its panel, pauses the music, and stops with the panel.
expect {
	open = initial |> after([Toggle, Show(Tone), StartTone, SetFrequency(9999)])
	closed = open |> after([Show(Closed), StartTone])
	open.action == Pause and open.tone == { on: Bool.True, frequency: 1760, wave: Sine } and !closed.tone.on
}

# When the chosen output is gone, nothing goes on by itself in another.
expect {
	phones = { id: "p", name: "Headphones" }
	speakers = { id: "s", name: "Speakers" }
	playing = initial |> after([FoundOutputs([speakers, phones]), SetOutput("p"), Toggle])
	same = playing |> after([FoundOutputs([phones])])
	gone = playing |> after([FoundOutputs([speakers])])
	same.action == Play and same.output == "p" and gone.action == Pause and gone.output == "" and !gone.problem.is_empty()
}

# The taskbar shows progress only while something plays.
expect {
	playing = initial |> after([Toggle, Loaded(8000), Moved(2000)])
	taskbar(playing) == Normal(0.25) and taskbar(playing |> after([Toggle])) == None
}
