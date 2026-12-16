## Pictures made in Roc. An object has a prop with a list of shapes, and QML shows
## it with a `Drawing`, a type every app has:
##
##     Drawing {
##         shapes: Graph.shapes
##         view: Graph.view                      // optional: pan and zoom
##         colors: ({ axis: palette.mid })       // names the shapes can use
##         onInput: event => Graph.canvas(event) // optional
##     }
##
## Clicks, drags, the wheel and keys come back as an `Event`, in a slot
## `Canvas(Drawing.Event)`. `Drawing.navigate` turns the usual ones into panning
## and zooming.
##
## Only shapes that changed are sent to Qt. Roc makes the list again for every
## message to the object, unless it is in `with_computed`: then only when its
## key changed. Do that for a large picture, with what it is drawn from as key:
##
##     .with_computed(|{ view, .. }| view, |_state, view| { shapes: Series.shapes(view) })
Drawing := [].{

	## The geometry, then how it looks. Later shapes are painted over earlier ones.
	##
	## Positions (and the sides of a `Rect`) are in the world: they follow the view.
	## Radii, line widths and text sizes are in pixels and stay as they are.
	Shape : [
		Rect({ x : F64, y : F64, w : F64, h : F64 }, List(Style)),
		Circle({ x : F64, y : F64, r : F64 }, List(Style)),
		Polyline({ xs : List(F64), ys : List(F64) }, List(Style)),
		Polygon({ xs : List(F64), ys : List(F64) }, List(Style)),
		Text({ x : F64, y : F64, text : Str }, List(Style)),
	]

	## A colour is a name from `colors` in QML, which can follow light and dark,
	## or one Qt knows: "#0072b2", "steelblue". "axis*0.5" is half as opaque.
	Style : [
		Fill(Str),

		## From top to bottom: `Gradient([(0, "red"), (1, "red*0.1")])`.
		Gradient(List((F64, Str))),

		## Colour and width. Around text it is a halo.
		Stroke(Str, F64),

		## Lengths of the dashes and gaps.
		Dash(List(F64)),
		Opacity(F64),

		## The radius of a rectangle's corners.
		Corner(F64),

		## Of text.
		Size(F64),
		Bold,

		## Which side of the text is at its position.
		Anchor([Center, Left, Right, Top, Bottom]),

		## Degrees, clockwise.
		Rotate(F64),

		## Pixels from the position.
		Offset(F64, F64),

		## The position is in pixels: the view doesn't move it.
		Fixed,

		## In pixels.
		Clip({ x : F64, y : F64, w : F64, h : F64 }),

		## Events say when they are on this shape. With a label, screen readers
		## find it; leave it empty if there are thousands.
		Mark({ layer : Str, id : U64, label : Str }),
	]

	## `x` and `y` are pixels in the item, the others the same place in the world.
	Point : { x : F64, y : F64, world_x : F64, world_y : F64 }

	Keys : { ctrl : Bool, shift : Bool, alt : Bool }

	Hit : [NoMark, Mark({ layer : Str, id : U64 })]

	Event : [
		Click({ at : Point, mark : Hit }),

		## `dx` and `dy` are since the last one.
		Drag({ phase : [Begin, Update, End, Cancel], from : Point, at : Point, dx : F64, dy : F64, keys : Keys }),

		## In pixels: positive is down and right, and 48 is one notch.
		Wheel({ at : Point, dx : F64, dy : F64, keys : Keys }),
		Pinch({ at : Point, scale : F64 }),
		Hover({ at : Point, mark : Hit }),
		Leave,

		## "ArrowLeft", "Enter", "Escape", "+", "A"...
		Key({ name : Str, keys : Keys, center : Point }),

		## The item's size: once at the start, then when it changes.
		Resize({ w : F64, h : F64 }),
	]

	## A position `p` is shown at `p * scale + pan`.
	View : { x : F64, y : F64, scale_x : F64, scale_y : F64 }

	at_rest : View
	at_rest = { x: 0, y: 0, scale_x: 1, scale_y: 1 }

	## What `navigate` does.
	Navigation := {
		min : F64 ?? 1,
		max : F64 ?? 8,
		axes : [Both, Horizontal] ?? Both,

		## Without Ctrl, which always zooms.
		wheel : [Zooms, Pans, Ignored] ?? Zooms,

		## `Within` the item's size, the drawing always covers the item.
		pan : [Free, Within({ w : F64, h : F64 })] ?? Free,
	}

	## The view after an event: a drag pans, the wheel and a pinch zoom, and so do
	## `+`, `-`, `0` and Ctrl with the arrows. Drags with Shift or Alt are left for
	## the app.
	navigate : View, Event, Navigation -> View
	navigate = |view, event, how|
		match event {
			Drag({ dx, dy, keys, .. }) if !keys.shift and !keys.alt => Drawing.pan(view, dx, dy, how)
			Wheel({ at, dx, dy, keys }) =>
				if keys.ctrl or how.wheel == Zooms {
					Drawing.zoom(view, F64.e.pow(dy / -240), at, how)
				} else if how.wheel == Pans {
					Drawing.pan(view, -dx, -dy, how)
				} else {
					view
				}
			Pinch({ at, scale }) => Drawing.zoom(view, scale, at, how)
			Key({ name, keys, center }) =>
				match name {
					"+" | "=" => Drawing.zoom(view, 1.25, center, how)
					"-" => Drawing.zoom(view, 0.8, center, how)
					"0" => Drawing.at_rest
					"ArrowLeft" if keys.ctrl => Drawing.pan(view, 64, 0, how)
					"ArrowRight" if keys.ctrl => Drawing.pan(view, -64, 0, how)
					"ArrowUp" if keys.ctrl => Drawing.pan(view, 0, 64, how)
					"ArrowDown" if keys.ctrl => Drawing.pan(view, 0, -64, how)
					_ => view
				}
			_ => view
		}

	pan : View, F64, F64, Navigation -> View
	pan = |view, dx, dy, how|
		Drawing.keep_within({ ..view, x: view.x + dx, y: if how.axes == Horizontal view.y else view.y + dy }, how.pan)

	## What is at the place stays there.
	zoom : View, F64, { x : F64, y : F64, .. }, Navigation -> View
	zoom = |view, by, at, how| {
		limited = |scale| (scale * by).max(how.min).min(how.max)
		scale_x = limited(view.scale_x)
		scale_y = if how.axes == Horizontal view.scale_y else limited(view.scale_y)
		moved = {
			x: at.x - (at.x - view.x) * scale_x / view.scale_x,
			y: at.y - (at.y - view.y) * scale_y / view.scale_y,
			scale_x,
			scale_y,
		}
		Drawing.keep_within(moved, how.pan)
	}

	keep_within : View, [Free, Within({ w : F64, h : F64 })] -> View
	keep_within = |view, limit|
		match limit {
			Free => view
			Within({ w, h }) => {
				..view,
				x: view.x.max(w * (1 - view.scale_x)).min(0),
				y: view.y.max(h * (1 - view.scale_y)).min(0),
			}
		}

	## The view that shows an area of the world as large as it fits, with some room
	## around it. `world` is what the `Drawing` in QML has, and `size` comes from
	## `Resize`.
	show : { world : { w : F64, h : F64 }, size : { w : F64, h : F64 } }, { x : F64, y : F64, w : F64, h : F64 }, Navigation -> View
	show = |{ world, size }, area, how| {
		rest = (size.w / world.w).min(size.h / world.h)
		scale = (0.84 * (size.w / (area.w * rest)).min(size.h / (area.h * rest))).max(how.min).min(how.max)
		middle_x = (size.w - world.w * rest) / 2 + (area.x + area.w / 2) * rest
		middle_y = (size.h - world.h * rest) / 2 + (area.y + area.h / 2) * rest
		Drawing.keep_within({ x: size.w / 2 - middle_x * scale, y: size.h / 2 - middle_y * scale, scale_x: scale, scale_y: scale }, how.pan)
	}

	## The same picture as an SVG file. `colors` are the names QML would know.
	to_svg : { w : F64, h : F64, title : Str, view : View, colors : List((Str, Str)) }, List(Shape) -> Str
	to_svg = |{ w, h, title, view, colors }, shapes| {
		drawn = shapes.map_with_index(|shape, index| svg_shape(shape, index, view, colors))
		\\<svg xmlns="http://www.w3.org/2000/svg" width="${num(w)}" height="${num(h)}" viewBox="0 0 ${num(w)} ${num(h)}" font-family="Segoe UI, sans-serif">
		\\<title>${escape(title)}</title>
		\\${Str.join_with(drawn, "\n")}
		\\</svg>
		\\
	}
}

# ---- SVG ----

num : F64 -> Str
num = |x| {
	hundredths = (x * 100).round_to_i64_try() ?? 0
	whole = hundredths.abs() // 100
	rest = hundredths.abs() % 100
	sign = if hundredths < 0 "-" else ""
	if rest == 0 {
		"${sign}${whole.to_str()}"
	} else {
		"${sign}${whole.to_str()}.${if rest < 10 "0" else ""}${rest.to_str()}"
	}
}

expect num(-0.05) == "-0.05" and num(12.5) == "12.50" and num(3) == "3"

escape : Str -> Str
escape = |text| text.replace_each("&", "&amp;").replace_each("<", "&lt;").replace_each(">", "&gt;").replace_each("\"", "&quot;")

expect escape("a < \"b\" & c") == "a &lt; &quot;b&quot; &amp; c"

## `fill="#123456" fill-opacity="0.5"`.
svg_paint : Str, Str, List((Str, Str)) -> Str
svg_paint = |attribute, color, colors| {
	{ name, opacity } = match color.split_first("*") {
		Ok({ before, after }) => { name: before, opacity: " ${attribute}-opacity=\"${escape(after)}\"" }
		Err(_) => { name: color, opacity: "" }
	}
	known = colors.find_first(|(own, _)| own == name).map_ok(|(_, value)| value) ?? name
	"${attribute}=\"${escape(known)}\"${opacity}"
}

expect svg_paint("fill", "axis*0.5", [("axis", "#888888")]) == "fill=\"#888888\" fill-opacity=\"0.5\""

svg_shape : Drawing.Shape, U64, Drawing.View, List((Str, Str)) -> Str
svg_shape = |shape, index, view, colors| {
	styles = match shape {
		Rect(_, list) => list
		Circle(_, list) => list
		Polyline(_, list) => list
		Polygon(_, list) => list
		Text(_, list) => list
	}
	fixed = styles.any(
		|style| match style {
			Fixed => Bool.True
			_ => Bool.False
		},
	)
	(offset_x, offset_y) = styles.fold(
		(0, 0),
		|found, style| match style {
			Offset(x, y) => (x, y)
			_ => found
		},
	)
	place_x = |x| offset_x + (if fixed x else x * view.scale_x + view.x)
	place_y = |y| offset_y + (if fixed y else y * view.scale_y + view.y)
	places = |xs, ys| Str.join_with(xs.map2(ys, |x, y| "${num(place_x(x))},${num(place_y(y))}"), " ")

	id = index.to_str()
	filled = styles.any(
		|style| match style {
			Fill(_) | Gradient(_) => Bool.True
			_ => Bool.False
		},
	)
	is_text = match shape {
		Text(_, _) => Bool.True
		_ => Bool.False
	}
	attributes = Str.join_with(
		(if filled or is_text [] else ["fill=\"none\""]).concat(
			styles.keep_oks(
				|style| match style {
					Fill(color) => Ok(svg_paint("fill", color, colors))
					Gradient(_) => Ok("fill=\"url(#g${id})\"")
					Stroke(color, width) => Ok("${svg_paint("stroke", color, colors)} stroke-width=\"${num(width)}\" stroke-linejoin=\"round\"${if is_text " paint-order=\"stroke\"" else ""}")
					Dash(lengths) => Ok("stroke-dasharray=\"${Str.join_with(lengths.map(num), " ")}\"")
					Opacity(opacity) => Ok("opacity=\"${num(opacity)}\"")
					Corner(radius) => Ok("rx=\"${num(radius)}\"")
					Size(size) => Ok("font-size=\"${num(size)}\"")
					Bold => Ok("font-weight=\"600\"")
					Clip(_) => Ok("clip-path=\"url(#c${id})\"")
					_ => Err(NoAttribute)
				},
			),
		),
		" ",
	)
	defined = Str.join_with(
		styles.keep_oks(
			|style| match style {
				Gradient(stops) => {
					drawn = stops.map(|(at, color)| "<stop offset=\"${num(at)}\" ${svg_paint("stop", color, colors).replace_first("stop=", "stop-color=")}/>")
					Ok("<linearGradient id=\"g${id}\" x2=\"0\" y2=\"1\">${Str.join_with(drawn, "")}</linearGradient>")
				}
				Clip({ x, y, w, h }) => Ok("<clipPath id=\"c${id}\"><rect x=\"${num(x)}\" y=\"${num(y)}\" width=\"${num(w)}\" height=\"${num(h)}\"/></clipPath>")
				_ => Err(NoDefinition)
			},
		),
		"",
	)
	definitions = if defined.is_empty() "" else "<defs>${defined}</defs>"
	drawn = match shape {
		Rect({ x, y, w, h }, _) => {
			left = place_x(x).min(place_x(x + w))
			top = place_y(y).min(place_y(y + h))
			"<rect x=\"${num(left)}\" y=\"${num(top)}\" width=\"${num((place_x(x + w) - place_x(x)).abs())}\" height=\"${num((place_y(y + h) - place_y(y)).abs())}\" ${attributes}/>"
		}
		Circle({ x, y, r }, _) => "<circle cx=\"${num(place_x(x))}\" cy=\"${num(place_y(y))}\" r=\"${num(r)}\" ${attributes}/>"
		Polyline({ xs, ys }, _) => "<polyline points=\"${places(xs, ys)}\" ${attributes}/>"
		Polygon({ xs, ys }, _) => "<polygon points=\"${places(xs, ys)}\" ${attributes}/>"
		Text({ x, y, text }, _) => {
			anchor = styles.fold(
				Center,
				|found, style| match style {
					Anchor(side) => side
					_ => found
				},
			)
			turn = styles.fold(
				0,
				|found, style| match style {
					Rotate(degrees) => degrees
					_ => found
				},
			)
			side = match anchor {
				Left => "text-anchor=\"start\" dominant-baseline=\"central\""
				Right => "text-anchor=\"end\" dominant-baseline=\"central\""
				Top => "text-anchor=\"middle\" dominant-baseline=\"hanging\""
				Bottom => "text-anchor=\"middle\""
				Center => "text-anchor=\"middle\" dominant-baseline=\"central\""
			}
			"<text transform=\"translate(${num(place_x(x))} ${num(place_y(y))}) rotate(${num(turn)})\" ${side} ${attributes}>${escape(text)}</text>"
		}
	}
	"${definitions}${drawn}"
}

expect {
	svg = Drawing.to_svg(
		{ w: 100, h: 50, title: "A & B", view: { ..Drawing.at_rest, x: 10, scale_x: 2 }, colors: [("ink", "#111111")] },
		[
			Rect({ x: 5, y: 5, w: 10, h: 10 }, [Fill("ink")]),
			Polyline({ xs: [0, 10], ys: [1, 2] }, [Stroke("ink", 1)]),
			Text({ x: 5, y: 5, text: "<" }, [Fixed, Anchor(Left)]),
		],
	)
	svg.contains("<title>A &amp; B</title>")
		and svg.contains("<rect x=\"20\" y=\"5\" width=\"20\" height=\"10\" fill=\"#111111\"/>")
		and svg.contains("<polyline points=\"10,1 30,2\"")
		and svg.contains("translate(5 5)")
		and svg.contains("&lt;</text>")
}

# ---- Views ----

near : F64, F64 -> Bool
near = |a, b| a.is_approx_eq(b, { rel: 0.000001, abs: 0.000001 })

test_place : F64, F64 -> Drawing.Point
test_place = |x, y| { x, y, world_x: x, world_y: y }

# Zooming in and out at the same place changes nothing.
expect {
	how = Drawing.Navigation.{ max: 40 }
	view = Drawing.zoom(Drawing.zoom(Drawing.at_rest, 2, test_place(100, 30), how), 0.5, test_place(100, 30), how)
	near(view.x, 0) and near(view.y, 0) and near(view.scale_x, 1)
}

# Limits: the scale, and the edge of the picture.
expect {
	how = Drawing.Navigation.{ max: 4, axes: Horizontal, pan: Within({ w: 100, h: 50 }) }
	zoomed = Drawing.zoom(Drawing.at_rest, 10, test_place(50, 0), how)
	dragged = Drawing.pan(zoomed, -1000, 30, how)
	near(zoomed.scale_x, 4) and near(zoomed.scale_y, 1) and near(dragged.x, -300) and near(dragged.y, 0)
}

expect {
	no_keys = { ctrl: Bool.False, shift: Bool.False, alt: Bool.False }
	turn = |dy| Wheel({ at: test_place(0, 0), dx: 0, dy, keys: no_keys })
	in_ = Drawing.navigate(Drawing.at_rest, turn(-48), Drawing.Navigation.{})
	panned = Drawing.navigate(Drawing.at_rest, turn(48), Drawing.Navigation.{ wheel: Pans })
	in_.scale_x > 1.2 and in_.scale_x < 1.23 and near(panned.y, -48) and near(panned.scale_x, 1)
}

# All of the world is the view at rest; a part of it ends up in the middle.
expect {
	how = Drawing.Navigation.{ max: 6 }
	place = { world: { w: 100, h: 100 }, size: { w: 200, h: 100 } }
	part = Drawing.show(place, { x: 0, y: 0, w: 20, h: 20 }, how)
	Drawing.show(place, { x: 0, y: 0, w: 100, h: 100 }, how) == Drawing.at_rest and near(part.scale_x, 4.2) and near(60 * part.scale_x + part.x, 100)
}
