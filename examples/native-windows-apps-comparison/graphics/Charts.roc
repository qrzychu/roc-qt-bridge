import pf.Drawing
import Format

## Six charts, each a function from data to shapes. The data is that of the
## original.
Charts := [].{
	months : List(Str)
	months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]

	Line : { name : Str, color : Str, dash : List(F64), values : List(F64) }

	telemetry : List(Line)
	telemetry = [
		{ name: "Requests (k/s)", color: "viz5", dash: [], values: [124, 138, 152, 147, 169, 184, 196, 191, 214, 228, 241, 256] },
		{ name: "Cache hits (k/s)", color: "viz3", dash: [6, 3], values: [96, 108, 121, 118, 139, 153, 165, 162, 182, 195, 209, 224] },
		{ name: "Queue depth", color: "viz1", dash: [2, 2], values: [28, 31, 34, 29, 33, 38, 41, 36, 39, 42, 40, 37] },
	]

	## The same numbers for the table.
	table : List({ month : Str, requests : Str, hits : Str })
	table = Charts.months.map2([0.774, 0.783, 0.796, 0.803, 0.822, 0.832, 0.842, 0.848, 0.850, 0.855, 0.867, 0.875], |month, rate| (month, rate)).map_with_index(
		|(month, rate), index| {
			requests = match Charts.telemetry.first() {
				Ok({ values, .. }) => values.get(index) ?? 0
				Err(_) => 0
			}
			{ month, requests: "${Format.whole(requests)}K", hits: "${Format.fixed1(rate * 100)}%" }
		},
	)

	lines : List(Str) -> List(Drawing.Shape)
	lines = |hidden| {
		frame = { w: 860, h: 220, max: 300, step: 100, title: "Rate" }
		Charts.telemetry.drop_if(|line| hidden.contains(line.name)).fold(
			axes(frame, middles(Charts.months)),
			|shapes, { color, dash, values, .. }| {
				xs = values.map_with_index(|_, i| across(frame, (i.to_f64() + 0.5) / 12))
				ys = values.map(|value| up(frame, value))
				shapes
					.append(Polyline({ xs, ys }, [Stroke(color, 2), Dash(dash)]))
					.concat(if dash.is_empty() xs.map2(ys, |x, y| Circle({ x, y, r: 3.5 }, [Fill(color), Stroke("card", 1.5)])) else [])
			},
		)
	}

	## Each area on top of the ones before it.
	areas : List(Drawing.Shape)
	areas = {
		frame = { w: 420, h: 200, max: 100, step: 25, title: "Units" }
		layers = [
			("viz5", [32, 36, 39, 41, 44, 48, 52, 50]),
			("viz3", [18, 19, 21, 23, 24, 25, 27, 28]),
			("viz2", [10, 12, 14, 13, 15, 17, 18, 19]),
		]
		xs = List.repeat(0, 8).map_with_index(|_, i| across(frame, i.to_f64() / 7))
		layers.fold(
			{ shapes: axes(frame, []), below: List.repeat(0, 8) },
			|{ shapes, below }, (color, values)| {
				top = below.map2(values, |a, b| a + b)
				edge = top.map(|value| up(frame, value))
				{
					shapes: shapes.concat([
						Polygon({ xs: xs.concat(xs.rev()), ys: edge.concat(below.map(|value| up(frame, value)).rev()) }, [Fill("${color}*0.35")]),
						Polyline({ xs, ys: edge }, [Stroke(color, 2)]),
					]),
					below: top,
				}
			},
		).shapes
	}

	bars : List(Drawing.Shape)
	bars = {
		frame = { w: 420, h: 200, max: 120, step: 30, title: "Ops/s" }
		groups = [("North", 72, 78), ("East", 88, 84), ("South", 65, 71), ("West", 94, 102)]
		groups.map_with_index(|group, i| (group, i)).fold(
			axes(frame, middles(groups.map(|(name, _, _)| name))),
			|shapes, ((_, target, actual), i)| {
				middle = across(frame, (i.to_f64() + 0.5) / 4)
				bar = |x, value, color| [
					Rect({ x, y: up(frame, value), w: 28, h: up(frame, 0) - up(frame, value) }, [Fill(color), Corner(2)]),
					Text({ x: x + 14, y: up(frame, value), text: Format.whole(value) }, [Fill("label"), Size(10), Anchor(Bottom)]),
				]
				shapes.concat(bar(middle - 30, target, "viz2")).concat(bar(middle + 2, actual, "viz5"))
			},
		)
	}

	## Counts per 4 ms, and the mean.
	histogram : List(Drawing.Shape)
	histogram = {
		frame = { w: 420, h: 200, max: 20, step: 5, title: "Count" }
		starts = [12, 16, 20, 24, 28, 32, 36, 40]
		mean = latencies.sum() / latencies.len().to_f64()
		mean_x = across(frame, (mean - 12) / 32)
		columns = starts.map(
			|start| {
				count = latencies.count_if(|ms| ms >= start and ms < start + 4).to_f64()
				x = across(frame, (start - 12) / 32)
				Rect({ x: x + 1, y: up(frame, count), w: across(frame, 0.125) - across(frame, 0) - 2, h: up(frame, 0) - up(frame, count) }, [Fill("viz5")])
			},
		)
		axes(frame, starts.map(|start| ((start - 12) / 32, Format.whole(start))))
			.concat(columns)
			.concat([
				Polyline({ xs: [mean_x, mean_x], ys: [up(frame, 0), up(frame, 20)] }, [Stroke("viz6", 1.5), Dash([5, 3])]),
				Text({ x: mean_x, y: up(frame, 20), text: "Mean ${Format.fixed1(mean)} ms" }, [Fill("label"), Size(10), Anchor(Left), Offset(6, 6)]),
			])
	}

	## Two groups with their straight lines of best fit.
	scatter : List(Drawing.Shape)
	scatter = {
		frame = { w: 420, h: 200, max: 80, step: 20, title: "p95 ms" }
		x_of = |throughput| across(frame, throughput / 100)
		[("viz5", cluster(18, 0.35, 11)), ("viz6", cluster(26, 0.42, 37))].fold(
			axes(frame, [0, 25, 50, 75, 100].map(|x| (x / 100, Format.whole(x)))),
			|shapes, (color, points)| {
				{ slope, start } = fit(points)
				shapes
					.append(Polyline({ xs: [x_of(10), x_of(95)], ys: [up(frame, start + slope * 10), up(frame, start + slope * 95)] }, [Stroke("${color}*0.6", 1.5), Dash([5, 3])]))
					.concat(points.map(|{ x, y }| Circle({ x: x_of(x), y: up(frame, y), r: 3.5 }, [Fill(color), Stroke("card", 1)])))
			},
		)
	}

	heatmap : List(Drawing.Shape)
	heatmap = {
		hours = ["00h", "04h", "08h", "12h", "16h", "20h"]
		days = [
			("Mon", [18, 14, 54, 82, 76, 42]),
			("Tue", [16, 12, 61, 88, 84, 46]),
			("Wed", [19, 15, 64, 93, 89, 51]),
			("Thu", [17, 13, 59, 86, 81, 48]),
			("Fri", [20, 16, 52, 79, 68, 35]),
		]
		cell_w = 134
		cell_h = 38
		label = |x, y, text, color| Text({ x, y, text }, [Fill(color), Size(11)])
		head = hours.map_with_index(|hour, i| label(44 + (i.to_f64() + 0.5) * cell_w, 10, hour, "label"))
		days.map_with_index(|day, i| (day, i)).fold(
			head,
			|shapes, ((day, loads), row)| {
				y = 22 + row.to_f64() * cell_h
				cells = loads.map_with_index(|load, i| (load, i)).join_map(
					|(load, i)| {
						x = 44 + i.to_f64() * cell_w
						class = ((load / 20).floor_to_i64_try() ?? 0).min(4)
						[
							Rect({ x, y, w: cell_w - 2, h: cell_h - 2 }, [Fill("seq${(class + 1).to_str()}"), Corner(2)]),
							label(x + cell_w / 2, y + cell_h / 2 - 1, Format.whole(load), if class >= 3 "on_dark" else "on_light"),
						]
					},
				)
				shapes.append(label(22, y + cell_h / 2 - 1, day, "label")).concat(cells)
			},
		)
	}
}

## A chart's size in pixels, and its y axis.
Frame : { w : F64, h : F64, max : F64, step : F64, title : Str }

## 0 to 1 from left to right.
across : Frame, F64 -> F64
across = |frame, part| 44 + part * (frame.w - 56)

## A value on the y axis.
up : Frame, F64 -> F64
up = |frame, value| frame.h - 24 - value / frame.max * (frame.h - 42)

## Names in the middle of equal parts.
middles : List(Str) -> List((F64, Str))
middles = |names| names.map_with_index(|name, i| ((i.to_f64() + 0.5) / names.len().to_f64(), name))

axes : Frame, List((F64, Str)) -> List(Drawing.Shape)
axes = |frame, names| {
	count = (frame.max / frame.step).round_to_u64_try() ?? 1
	rows = List.from_iter(0.U64.range_inclusive_to(count).iter()).join_map(
		|i| {
			value = i.to_f64() * frame.step
			y = up(frame, value)
			[
				Polyline({ xs: [across(frame, 0), across(frame, 1)], ys: [y, y] }, [Stroke(if i == 0 "axis" else "grid", 1)]),
				Text({ x: 38, y, text: Format.whole(value) }, [Fill("label"), Size(10), Anchor(Right)]),
			]
		},
	)
	rows
		.concat(names.map(|(part, name)| Text({ x: across(frame, part), y: frame.h - 20, text: name }, [Fill("label"), Size(10), Anchor(Top)])))
		.append(Text({ x: 4, y: 7, text: frame.title }, [Fill("label"), Size(10), Anchor(Left)]))
}

## Made-up numbers that are the same every time, from 0 to 1.
random : U64, U64 -> List(F64)
random = |seed, count| {
	var $seed = seed
	var $numbers = []
	for _ in 0.U64.range_exclusive_to(count) {
		$seed = ($seed * 1_103_515_245 + 12_345) % 2_147_483_648
		$numbers = $numbers.append($seed.to_f64() / 2_147_483_648)
	}
	$numbers
}

latencies : List(F64)
latencies = random(98_765, 128).chunks_of(2).map(|pair| 12 + pair.sum() * 16)

cluster : F64, F64, U64 -> List({ x : F64, y : F64 })
cluster = |start, slope, salt|
	random(4_242 + salt * 997, 16).map_with_index(
		|jitter, i| {
			x = 10 + i.to_f64() * 5.5
			{ x, y: start + x * slope + (jitter - 0.5) * 8 }
		},
	)

## The straight line with the smallest squared error.
fit : List({ x : F64, y : F64 }) -> { slope : F64, start : F64 }
fit = |points| {
	n = points.len().to_f64()
	mean_x = points.map(|p| p.x).sum() / n
	mean_y = points.map(|p| p.y).sum() / n
	slope = points.map(|p| (p.x - mean_x) * (p.y - mean_y)).sum() / points.map(|p| (p.x - mean_x).pow(2)).sum()
	{ slope, start: mean_y - slope * mean_x }
}

expect {
	{ slope, start } = fit([{ x: 1, y: 5 }, { x: 2, y: 7 }, { x: 3, y: 9 }])
	slope.is_approx_eq(2, { rel: 0.0001, abs: 0.0001 }) and start.is_approx_eq(3, { rel: 0.0001, abs: 0.0001 })
}

expect latencies.len() == 64 and latencies.all(|ms| ms >= 12 and ms < 44)

# Hiding a line takes its shapes away.
expect Charts.lines([]).len() == Charts.lines(["Queue depth"]).len() + 1

expect Charts.table.first() == Ok({ month: "Jan", requests: "124K", hits: "77.4%" })
