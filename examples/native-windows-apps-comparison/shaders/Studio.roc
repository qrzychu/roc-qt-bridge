## The studies, and when they move. Like the original's logic/Studio.roc, plus
## the clock and the frame meter, which the original's platform provides.
Studio := [].{
	Study : [Field, Torus, Ripple, Mesh]

	studies : List(Study)
	studies = [Field, Torus, Ripple, Mesh]

	about : Study -> { title : Str, shader : Str, hint : Str }
	about = |study|
		match study {
			Field => { title: "Cursor Field", shader: "field.frag.qsb", hint: "Move the pointer through the field. Press to draw nearby lights together." }
			Torus => { title: "Raymarched SDF", shader: "torus.frag.qsb", hint: "Adjust the speed of the morph and the gloss of the surface." }
			Ripple => { title: "Ripple Waves", shader: "ripple.frag.qsb", hint: "Hold the mouse button to tighten the rings." }
			Mesh => { title: "Ambient Mesh", shader: "mesh.frag.qsb", hint: "This gradient stands still when Windows' animations are off." }
		}

	Pacing : [DisplaySync, Cap(U32)]

	pacings : List(Pacing)
	pacings = [DisplaySync, Cap(30), Cap(60)]

	pacing_label : Pacing -> Str
	pacing_label = |pacing|
		match pacing {
			DisplaySync => "Display sync"
			Cap(fps) => "${fps.to_str()} fps"
		}

	pacing_hint : Pacing -> Str
	pacing_hint = |pacing|
		match pacing {
			DisplaySync => "A new frame with every refresh of the display."
			Cap(fps) => "At most ${fps.to_str()} frames per second. A demanding shader can run below that limit."
		}

	## Reduced motion stops only the ambient mesh. Pause stops every study.
	playback : { paused : Bool, reduced : Bool, study : Study } -> [Running, Paused, Reduced]
	playback = |{ paused, reduced, study }|
		if reduced and study == Mesh {
			Reduced
		} else if paused {
			Paused
		} else {
			Running
		}

	## A slider's percentage as the shader gets it.
	percent : I64 -> F64
	percent = |value| value.max(0).min(100).to_f64() / 100

	## `time` is what the shader sees, in seconds. `waiting` is how long ago it
	## last changed and `credit` how much of the next capped frame has passed.
	## The meter counts `frames` over `measured`. All but `time` in milliseconds.
	Clock : { time : F64, waiting : F64, credit : F64, frames : U64, measured : F64, rate : Str }

	measuring : Str
	measuring = "Measuring…"

	clock : Clock
	clock = { time: 0, waiting: 0, credit: 0, frames: 0, measured: 0, rate: measuring }

	## A new sample; the animation goes on from where it was.
	measure_again : Clock -> Clock
	measure_again = |now| { ..clock, time: now.time }

	## The display showed a frame, `ms` after the one before.
	tick : Clock, Pacing, F64 -> Clock
	tick = |now, pacing, ms| {
		waiting = now.waiting + ms
		credit = now.credit + ms
		measured = now.measured + ms
		# A frame may come a little early, or a 60 Hz display would show 30 fps
		# instead of 60. What it was early by counts for the next one.
		(draw, rest) =
			match pacing {
				DisplaySync => (Bool.True, 0)
				Cap(fps) => {
					interval = 1000 / fps.to_f64()
					left = credit - interval
					if left < -1 { (Bool.False, credit) } else if left > interval { (Bool.True, 0) } else { (Bool.True, left) }
				}
			}
		if draw {
			next = { ..now, time: now.time + waiting / 1000, waiting: 0, credit: rest, frames: now.frames + 1, measured }
			if measured >= 500 {
				{ ..next, frames: 0, measured: 0, rate: rate_label(next.frames, measured) }
			} else {
				next
			}
		} else {
			{ ..now, waiting, credit: rest, measured }
		}
	}

	rate_label : U64, F64 -> Str
	rate_label = |frames, ms| {
		count = frames.to_f64()
		"Render rate: ${decimals(count * 1000 / ms, 1)} fps · ${decimals(ms / count, 2)} ms/frame"
	}

	## At most `places` decimals, without zeros at the end.
	decimals : F64, U64 -> Str
	decimals = |value, places| {
		scale = if places == 1 { 10.U64 } else { 100 }
		scaled = (value * scale.to_f64()).round_to_u64_try() ?? 0
		rest = scaled % scale
		digits = if places == 2 and rest < 10 { "0${rest.to_str()}" } else { rest.to_str() }
		whole = (scaled // scale).to_str()
		if rest == 0 { whole } else if places == 2 and rest % 10 == 0 { "${whole}.${(rest // 10).to_str()}" } else { "${whole}.${digits}" }
	}
}

expect Studio.playback({ paused: Bool.False, reduced: Bool.True, study: Mesh }) == Reduced
expect Studio.playback({ paused: Bool.False, reduced: Bool.True, study: Torus }) == Running
expect Studio.playback({ paused: Bool.True, reduced: Bool.False, study: Mesh }) == Paused

# Sliders can't leave the range of the uniforms.
expect [-5, 0, 25, 100, 400].map(Studio.percent) == [0, 0, 0.25, 1, 1]

expect Studio.rate_label(1, 500) == "Render rate: 2 fps · 500 ms/frame"
expect Studio.rate_label(1250, 1000) == "Render rate: 1250 fps · 0.8 ms/frame"
expect Studio.decimals(59.94, 1) == "59.9"
expect Studio.decimals(16.05, 2) == "16.05"

## `count` frames of a display at `hertz`, and how many of them moved the shader.
drawn = |pacing, hertz, count| {
	var $now = Studio.clock
	var $drawn = 0.U64
	for _ in 0.U64..<count {
		next = Studio.tick($now, pacing, 1000 / hertz)
		if next.time != $now.time {
			$drawn = $drawn + 1
		}
		$now = next
	}
	{ drawn: $drawn, time: $now.time }
}

expect drawn(DisplaySync, 60, 60).drawn == 60
expect drawn(Cap(60), 60, 60).drawn == 60
expect drawn(Cap(30), 60, 60).drawn == 30
expect drawn(Cap(60), 144, 1440).drawn.abs_diff(600) <= 1

# A display slower than the limit isn't slowed down further.
expect drawn(Cap(30), 20, 20).drawn == 20

# The limit doesn't change the speed of the animation.
expect (drawn(Cap(30), 144, 1440).time - 10).abs() < 0.05

# A sample takes half a second.
expect Studio.tick(Studio.clock, DisplaySync, 250).rate == Studio.measuring
expect (Studio.clock |> Studio.tick(DisplaySync, 250) |> Studio.tick(DisplaySync, 250)).rate == "Render rate: 4 fps · 250 ms/frame"
expect (Studio.clock |> Studio.tick(DisplaySync, 500) |> Studio.measure_again) == { ..Studio.clock, time: 0.5 }
