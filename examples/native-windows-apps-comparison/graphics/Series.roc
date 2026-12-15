import pf.Drawing
import Format

## 12,000 made-up sensor readings, and how the part on screen is drawn.
##
## The world is the chart itself, 720 by 260. Only `x` is zoomed.
Series := [].{
	count : U64
	count = 12_000

	width : F64
	width = 720

	height : F64
	height = 260

	## The strip with the numbers above the plot.
	axis_height : F64
	axis_height = 26

	spark_height : F64
	spark_height = 48

	## Two slow waves, a ripple, jitter, and a spike every 2,333 samples.
	samples : List(F64)
	samples = generate(Series.count)

	navigation : Drawing.Navigation
	navigation = Drawing.Navigation.{ max: 40, axes: Horizontal, wheel: Ignored, pan: Within({ w: Series.width, h: Series.height }) }

	## The samples at the left and right edge.
	visible : Drawing.View -> { first : U64, last : U64 }
	visible = |{ x, scale_x, .. }| { first: sample_at(-x / scale_x), last: sample_at((Series.width - x) / scale_x) }

	## The view of what is between two places, for zooming with a brush.
	view_between : F64, F64 -> Drawing.View
	view_between = |a, b| {
		from = a.min(b).max(0)
		to = a.max(b).min(Series.width)
		scale_x = (Series.width / (to - from).max(0.001)).min(Series.navigation.max)
		middle = (from + to) / 2
		Drawing.keep_within({ ..Drawing.at_rest, x: Series.width / 2 - middle * scale_x, scale_x }, Series.navigation.pan)
	}

	## The lowest and highest sample of each bucket, so spikes survive at any
	## zoom. Short ranges keep every sample.
	decimate : U64, U64, U64 -> { xs : List(F64), ys : List(F64) }
	decimate = |first, last, buckets| {
		span = last - first + 1
		var $xs = List.with_capacity(buckets * 2)
		var $ys = List.with_capacity(buckets * 2)
		if span <= buckets * 2 {
			for index in first.range_inclusive_to(last) {
				$xs = $xs.append(world_x(index))
				$ys = $ys.append(world_y(value_at(index)))
			}
		} else {
			for bucket in 0.U64.range_exclusive_to(buckets) {
				from = first + span * bucket // buckets
				to = first + span * (bucket + 1) // buckets
				var $low = from
				var $high = from
				for index in from.range_exclusive_to(to) {
					value = value_at(index)
					if value < value_at($low) {
						$low = index
					}
					if value > value_at($high) {
						$high = index
					}
				}
				for index in [$low.min($high), $low.max($high)] {
					$xs = $xs.append(world_x(index))
					$ys = $ys.append(world_y(value_at(index)))
				}
			}
		}
		{ xs: $xs, ys: $ys }
	}

	## Numbers of samples for the axis, and where they are on screen.
	ticks : Drawing.View -> List({ sample : U64, x : F64 })
	ticks = |view| {
		{ first, last } = Series.visible(view)
		step = [100, 200, 500, 1000, 2000].find_first(|s| (last - first) // s <= 6) ?? 5000
		var $ticks = []
		var $sample = (first + step - 1) // step * step
		while $sample <= last {
			$ticks = $ticks.append({ sample: $sample, x: world_x($sample) * view.scale_x + view.x })
			$sample = $sample + step
		}
		$ticks
	}

	shapes : Drawing.View -> List(Drawing.Shape)
	shapes = |view| {
		w = Series.width
		top = Series.axis_height
		plot = Clip({ x: 0, y: top, w, h: Series.height - top })
		{ first, last } = Series.visible(view)
		values = [30, 60, 90, 120]
		grid = values.map(|value| Polyline({ xs: [0, w], ys: [world_y(value), world_y(value)] }, [Stroke("grid", 1), Fixed]))
		scale = values.map(
			|value| Text({ x: 6, y: world_y(value), text: Format.whole(value) }, [Fill("label"), Stroke("card", 3), Size(10), Anchor(Left), Offset(0, 8), Fixed]),
		)
		numbers = Series.ticks(view).join_map(
			|{ sample, x }| [
				Rect({ x, y: top - 6, w: 1, h: 6 }, [Fill("axis"), Fixed]),
				Text({ x, y: top - 12, text: Format.commas(sample.to_i64_wrap()) }, [Fill("label"), Size(11), Anchor(Left), Offset(4, 0), Fixed]),
			],
		)
		grid
			.append(Rect({ x: 0, y: 120, w, h: 50 }, [Gradient([(0, "viz3*0.24"), (0.5, "viz3*0.12"), (1, "viz3*0.03")]), plot, Fixed]))
			.append(Polyline(Series.decimate(first, last, 360), [Stroke("viz5", 1.5), plot]))
			.append(Polyline({ xs: [0, w], ys: [top, top] }, [Stroke("axis", 1), Fixed]))
			.concat(scale)
			.concat(numbers)
	}

	## The whole series in small, and the part on screen.
	overview : Drawing.View -> List(Drawing.Shape)
	overview = |{ x, scale_x, .. }| [
		Rect({ x: -x / scale_x, y: 0, w: (Series.width / scale_x).max(2), h: Series.spark_height }, [Fill("brush"), Stroke("accent", 1)]),
		Polyline({ xs: spark.xs, ys: spark.ys.map(|y| y * Series.spark_height / Series.height) }, [Stroke("viz5", 1)]),
	]

	## The sample at a place on screen.
	nearest : F64, Drawing.View -> { x : F64, y : F64, text : Str }
	nearest = |x, view| {
		index = sample_at((x - view.x) / view.scale_x)
		value = value_at(index)
		difference = value - 52
		sign = if difference < 0 "" else "+"
		{
			x: world_x(index) * view.scale_x + view.x,
			y: world_y(value),
			text: "Sample #${Format.commas(index.to_i64_wrap())} · ${Format.fixed1(value)} (${sign}${Format.fixed1(difference)})",
		}
	}

	## What is painted over the chart: the crosshair and the brush.
	pointer : [Nowhere, At(F64)], [NoBrush, Brushing(F64, F64), Brushed(F64, F64)], Drawing.View -> List(Drawing.Shape)
	pointer = |place, brush, view| {
		top = Series.axis_height
		cross = match place {
			At(x) => {
				near = Series.nearest(x, view)
				[
					Polyline({ xs: [near.x, near.x], ys: [top, Series.height] }, [Stroke("crosshair", 1), Dash([4, 3])]),
					Circle({ x: near.x, y: near.y, r: 4 }, [Fill("viz5"), Stroke("card", 2)]),
				]
			}
			Nowhere => []
		}
		match brush {
			Brushing(a, b) => {
				left = a.min(b) * view.scale_x + view.x
				[Rect({ x: left, y: top, w: (a - b).abs() * view.scale_x, h: Series.height - top }, [Fill("brush"), Stroke("accent", 1)])].concat(cross)
			}
			_ => cross
		}
	}
}

spark : { xs : List(F64), ys : List(F64) }
spark = Series.decimate(0, Series.count - 1, 180)

world_x : U64 -> F64
world_x = |index| index.to_f64() * Series.width / Series.count.to_f64()

## 0 to 120, from the bottom up.
world_y : F64 -> F64
world_y = |value| {
	top = Series.axis_height + 8
	bottom = Series.height - 8
	bottom - value * (bottom - top) / 120
}

sample_at : F64 -> U64
sample_at = |x| (x * Series.count.to_f64() / Series.width).max(0).round_to_u64_try().ok_or(0).min(Series.count - 1)

value_at : U64 -> F64
value_at = |index| Series.samples.get(index) ?? 0

generate : U64 -> List(F64)
generate = |n| {
	var $values = List.with_capacity(n)
	var $seed = 2_463_534_242.U64
	for index in 0.U64.range_exclusive_to(n) {
		t = index.to_f64()
		$seed = ($seed * 1_103_515_245 + 12_345) % 2_147_483_648
		jitter = ($seed.to_f64() / 2_147_483_648 - 0.5) * 6
		spike = if index % 2_333 == 1_200 28 else 0
		$values = $values.append(52 + 18 * (t / 700).sin() + 7 * (t / 95).sin() + 3 * (t / 13).sin() + jitter + spike)
	}
	$values
}

expect Series.samples.len() == 12_000 and Series.samples.all(|v| v > 0 and v < 120)

# Decimation keeps the spikes, and short ranges whole.
expect {
	line = Series.decimate(0, 11_999, 360)
	line.xs.len() == 720 and line.ys.any(|y| y.is_approx_eq(world_y(value_at(1_200)), { rel: 0.000001, abs: 0.000001 })) and Series.decimate(10, 19, 360).xs.len() == 10
}

expect {
	zoomed = { ..Drawing.at_rest, x: -360, scale_x: 2 }
	Series.visible(Drawing.at_rest) == { first: 0, last: 11_999 } and Series.visible(zoomed) == { first: 3_000, last: 9_000 }
}

expect Series.ticks(Drawing.at_rest).map(|t| t.sample) == [0, 2000, 4000, 6000, 8000, 10000]

# A brush: in either direction, and not closer than the limit.
expect {
	view = Series.view_between(540, 180)
	close = Series.view_between(719, 720)
	Series.visible(view) == { first: 3_000, last: 9_000 } and close.scale_x.is_approx_eq(40, { rel: 0.0001, abs: 0.0001 }) and Series.visible(close).last == 11_999
}

expect Series.nearest(360, Drawing.at_rest).text.contains("#6,000")
