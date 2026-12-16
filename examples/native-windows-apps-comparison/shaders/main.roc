app [main] { pf: platform "../../../platform/main.roc" }

import pf.QtObject
import pf.QApp
import pf.Motion
import Studio

# roc-native-windows' shader studio on Qt. The shaders are GLSL in shaders/;
# every value they get comes from here, but for the pointer.

shader_studio = QtObject.address(ShaderStudio)

# Model : {
# 	study : Studio.Study,
# 	pacing : Studio.Pacing,
# 	paused : Bool,
# 	reduced : Bool,
# 	pointer : Bool,
# 	speed : I64,
# 	gloss : I64,
# 	hue : I64,
# 	clock : Studio.Clock,
# }
initial = {
	study: Field,
	pacing: DisplaySync,
	paused: Bool.False,
	reduced: Bool.False,
	pointer: Bool.True,
	speed: 50.I64,
	gloss: 45.I64,
	hue: 58.I64,
	clock: Studio.clock,
}

playback = |model| Studio.playback({ paused: model.paused, reduced: model.reduced, study: model.study })

## The sample so far was for something else.
measure_again = |model| { ..model, clock: Studio.measure_again(model.clock) }

# update : Model, _ -> Model
update = |model, slot|
	match slot {
		Select(study) => if study == model.study { model } else { measure_again({ ..model, study }) }
		ChoosePacing(pacing) => if pacing == model.pacing { model } else { measure_again({ ..model, pacing }) }
		TogglePlay => measure_again({ ..model, paused: !model.paused })
		SetPointer(pointer) => measure_again({ ..model, pointer })
		# Windows' setting for animations, at the start and when it changes.
		MotionChanged({ answer, .. }) => if answer == model.reduced { model } else { measure_again({ ..model, reduced: answer }) }
		Start => model
		SetSpeed(speed) => { ..model, speed }
		SetGloss(gloss) => { ..model, gloss }
		SetHue(hue) => { ..model, hue }
		# A frame can still arrive after Pause.
		Frame(ms) => if playback(model) == Running { { ..model, clock: Studio.tick(model.clock, model.pacing, ms) } } else { model }
	}

# The uniforms of the shaders are among the props: `time`, and the sliders
# as `uniforms`.
props = |model| {
	about = Studio.about(model.study)
	state = playback(model)
	{
		study: about.title,
		shader: about.shader,
		hint: about.hint,
		studies: Studio.studies.map(|study| { study, title: Studio.about(study).title, selected: study == model.study }),
		pacing: Studio.pacing_label(model.pacing),
		pacing_hint: Studio.pacing_hint(model.pacing),
		pacings: Studio.pacings.map(|pacing| { pacing, label: Studio.pacing_label(pacing), hint: Studio.pacing_hint(pacing), selected: pacing == model.pacing }),
		running: state == Running,
		can_play: state != Reduced,
		play_label: if state == Running { "Pause" } else { "Play" },
		meter: match state {
			Running => model.clock.rate
			Paused => "Paused"
			Reduced => "Reduced motion"
		},
		pointer: model.pointer,
		speed: model.speed,
		gloss: model.gloss,
		hue: model.hue,
		time: model.clock.time,
		uniforms: { speed: Studio.percent(model.speed) * 2, gloss: Studio.percent(model.gloss), hue: Studio.percent(model.hue) },
	}
}

qt_shader_studio = QtObject.create(shader_studio, "/studio")
	.with_public_props(props)
	.with_slots(
		|{ state, .. }, slot| {
			if slot == Start {
				Motion.watch!(shader_studio, 1)
			}
			Ok((update(state, slot), []))
		},
	)

main = |{}|
	QApp.new({})
		.register(qt_shader_studio.init(QtSingleton(initial)))
		.load_qml("qml/Main.qml")
		.handle_errors(
			|{ logger, .. }, err|
				match err {
					BadMessage(text) => logger.log_error!("bad message ${text}")
				},
		)
		.run()

# Midpoint speed runs at real time.
expect props(initial).uniforms == { speed: 1, gloss: 0.45, hue: 0.58 }

# Pause stops the clock, and the animation goes on from there.
expect {
	model = initial |> update(Frame(500)) |> update(TogglePlay) |> update(Frame(500))
	later = model |> update(TogglePlay) |> update(Frame(250))
	model.clock.time == 0.5 and props(model).meter == "Paused" and later.clock.time == 0.75
}

# A new pacing starts a fresh sample without overriding Pause; choosing the
# same again doesn't.
expect {
	model = initial |> update(Frame(500))
	same = model |> update(ChoosePacing(DisplaySync))
	capped = model |> update(ChoosePacing(Cap(30)))
	paused = model |> update(TogglePlay) |> update(ChoosePacing(Cap(60)))
	props(same).meter == "Render rate: 2 fps · 500 ms/frame" and props(capped).meter == Studio.measuring and props(paused).meter == "Paused"
}

# Reduced motion: the mesh is still and can't be played, the others can.
expect {
	mesh = initial |> update(MotionChanged({ id: 1, answer: Bool.True })) |> update(Select(Mesh)) |> update(Frame(500))
	torus = mesh |> update(Select(Torus)) |> update(Frame(500))
	mesh.clock.time == 0 and !props(mesh).can_play and torus.clock.time == 0.5
}

expect Studio.studies.map(|study| props(initial |> update(Select(study))).shader) == ["field.frag.qsb", "torus.frag.qsb", "ripple.frag.qsb", "mesh.frag.qsb"]
