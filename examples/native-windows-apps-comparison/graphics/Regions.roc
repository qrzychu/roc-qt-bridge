import pf.Drawing
import Format

## Twelve made-up regions with their rainfall, and how the map is drawn. Their
## outlines share the points of a grid that is bent a little, so neighbours meet.
Regions := [].{
	world : { w : F64, h : F64 }
	world = { w: 520, h: 400 }

	## The ids count up from here, in the order of `all`.
	first_id : U64
	first_id = 101

	last_id : U64
	last_id = Regions.first_id + Regions.all.len() - 1

	Region : { id : U64, name : Str, rainfall : I64, xs : List(F64), ys : List(F64), center : { x : F64, y : F64 } }

	all : List(Region)
	all = [
		("Ashby", 612),
		("Brightwater", 748),
		("Calder", 905),
		("Dunmore", 1120),
		("Elmstead", 540),
		("Fairholme", 688),
		("Glenrock", 830),
		("Harwick", 1010),
		("Ironbridge", 470),
		("Juniper Vale", 590),
		("Kestrel Bay", 1240),
		("Longmarsh", 760),
	].map_with_index(
		|(name, rainfall), index| {
			points = outline(index)
			xs = points.map(|p| p.x)
			ys = points.map(|p| p.y)
			{ id: Regions.first_id + index, name, rainfall, xs, ys, center: { x: xs.sum() / 8, y: ys.sum() / 8 } }
		},
	)

	find : U64 -> Try(Region, [NotFound])
	find = |id| Regions.all.find_first(|region| region.id == id)

	describe : Region -> Str
	describe = |region| "${region.name}, ${region.rainfall.to_str()} mm"

	band_name : I64 -> Str
	band_name = |rainfall|
		if rainfall < 600 {
			"Dry"
		} else if rainfall < 700 {
			"Moderate"
		} else if rainfall < 850 {
			"Damp"
		} else if rainfall < 1000 {
			"Wet"
		} else {
			"Very wet"
		}

	## The places the buttons go to.
	jumps : List({ name : Str, area : { x : F64, y : F64, w : F64, h : F64 } })
	jumps = [
		{ name: "All regions", area: { x: 0, y: 0, w: 520, h: 400 } },
		{ name: "Northern uplands", area: { x: 140, y: 10, w: 360, h: 150 } },
		{ name: "Wet coast", area: { x: 250, y: 130, w: 260, h: 260 } },
	]

	## The rectangle around a region.
	area : Region -> { x : F64, y : F64, w : F64, h : F64 }
	area = |{ xs, ys, .. }| {
		x = xs.min() ?? 0
		y = ys.min() ?? 0
		{ x, y, w: (xs.max() ?? 0) - x, h: (ys.max() ?? 0) - y }
	}

	## Five classes with as many regions in each as possible, driest first.
	classes : List({ from : I64, to : I64, color : Str })
	classes = {
		sorted = Regions.all.map(|region| region.rainfall).sort()
		[0, 1, 2, 3, 4].keep_oks(
			|class| {
				start = sorted.len() * class // 5
				end = sorted.len() * (class + 1) // 5
				Ok({ from: sorted.get(start)?, to: sorted.get(end - 1)?, color: "seq${(class + 1).to_str()}" })
			},
		)
	}

	color_of : I64 -> Str
	color_of = |rainfall| Regions.classes.find_first(|class| rainfall <= class.to).map_ok(|class| class.color) ?? "seq5"

	## The regions whose centre is between two corners.
	inside_rect : Drawing.Point, Drawing.Point -> List(U64)
	inside_rect = |a, b|
		Regions.all.keep_if(
			|{ center, .. }|
				center.x >= a.world_x.min(b.world_x) and center.x <= a.world_x.max(b.world_x)
					and center.y >= a.world_y.min(b.world_y) and center.y <= a.world_y.max(b.world_y),
		).map(|region| region.id)

	inside_lasso : List(Drawing.Point) -> List(U64)
	inside_lasso = |corners| Regions.all.keep_if(|{ center, .. }| surrounds(corners, center)).map(|region| region.id)

	## What the user is drawing around regions.
	Gesture : [NoGesture, Rect(Drawing.Point, Drawing.Point), Lasso(List(Drawing.Point))]

	shapes : { selected : List(U64), low : I64, high : I64, gesture : Gesture, size : { w : F64, h : F64 }, view : Drawing.View } -> List(Drawing.Shape)
	shapes = |{ selected, low, high, gesture, size, view }| {
		areas = Regions.all.map(
			|region|
				Polygon(
					{ xs: region.xs, ys: region.ys },
					[
						Fill(Regions.color_of(region.rainfall)),
						Stroke("border", 1),
						Opacity(if region.rainfall >= low and region.rainfall <= high 1 else 0.22),
						Mark({ layer: "regions", id: region.id, label: Regions.describe(region) }),
					],
				),
		)
		stations = Regions.all.map(
			|{ rainfall, center, .. }| Circle({ x: center.x, y: center.y, r: 8.5 * (rainfall.to_f64() / 1240).sqrt() }, [Fill("viz1*0.85"), Stroke("border", 1)]),
		)
		outlines = Regions.all.keep_if(|region| selected.contains(region.id)).map(
			|{ xs, ys, .. }| Polygon({ xs, ys }, [Stroke("accent", 2.5)]),
		)
		names = Regions.all.map(
			|{ name, center, .. }| Text({ x: center.x, y: center.y, text: name }, [Fill("title"), Stroke("halo", 3), Size(11), Anchor(Top), Offset(0, 9)]),
		)
		around = match gesture {
			NoGesture => []
			Rect(a, b) => [Rect({ x: a.x.min(b.x), y: a.y.min(b.y), w: (a.x - b.x).abs(), h: (a.y - b.y).abs() }, [Fill("brush"), Stroke("accent", 1), Fixed])]
			Lasso(corners) => [Polygon({ xs: corners.map(|p| p.x), ys: corners.map(|p| p.y) }, [Fill("brush"), Stroke("accent", 1), Fixed])]
		}
		areas.concat(flows).concat(stations).concat(outlines).concat(names).concat(scale_bar(size, view)).concat(around)
	}
}

## Rivers: curves between two regions, wider for more water.
flows : List(Drawing.Shape)
flows = [(111, 108, 420, []), (104, 103, 340, []), (103, 107, 260, [6, 4]), (108, 112, 210, [6, 4]), (107, 106, 150, [2, 3])].join_map(
	|(from_id, to_id, water, dash)|
		match (Regions.find(from_id), Regions.find(to_id)) {
			(Ok(from), Ok(to)) => flow(from.center, to.center, 1.4 + 3.6 * (water - 150) / 270, dash)
			_ => []
		},
)

flow : { x : F64, y : F64 }, { x : F64, y : F64 }, F64, List(F64) -> List(Drawing.Shape)
flow = |a, b, width, dash| {
	dx = b.x - a.x
	dy = b.y - a.y
	# A curve with one control point, beside the middle.
	control = { x: (a.x + b.x) / 2 - dy * 0.18, y: (a.y + b.y) / 2 + dx * 0.18 }
	# It stops before the dot in the middle of the region.
	points = List.from_iter(0.U64.range_inclusive_to(16).iter()).map(
		|i| {
			t = i.to_f64() / 16 * 0.9
			mix = |p, c, q| (1 - t) * (1 - t) * p + 2 * t * (1 - t) * c + t * t * q
			{ x: mix(a.x, control.x, b.x), y: mix(a.y, control.y, b.y) }
		},
	)
	end = points.last() ?? b
	length = ((b.x - control.x).pow(2) + (b.y - control.y).pow(2)).sqrt().max(0.001)
	ux = (b.x - control.x) / length * 9
	uy = (b.y - control.y) / length * 9
	[
		Polyline({ xs: points.map(|p| p.x), ys: points.map(|p| p.y) }, [Stroke("viz6", width), Dash(dash), Opacity(0.75)]),
		Polygon(
			{ xs: [end.x + ux, end.x - uy * 0.6, end.x + uy * 0.6], ys: [end.y + uy, end.y + ux * 0.6, end.y - ux * 0.6] },
			[Fill("viz6"), Opacity(0.75)],
		),
	]
}

## A world unit is 250 metres. The bar is a round number of kilometres, at most
## 120 pixels long.
scale_bar : { w : F64, h : F64 }, Drawing.View -> List(Drawing.Shape)
scale_bar = |size, view| {
	pixels = 4 * view.scale_x * (size.w / Regions.world.w).min(size.h / Regions.world.h) # per km
	km = [50, 20, 10, 5, 2].find_first(|length| length * pixels <= 120) ?? 1
	right = size.w - 12
	y = size.h - 10
	[
		Polyline({ xs: [right - km * pixels, right - km * pixels, right, right], ys: [y - 5, y, y, y - 5] }, [Stroke("label", 1.5), Fixed]),
		Text({ x: right - km * pixels / 2, y: y - 2, text: "${Format.whole(km)} km" }, [Fill("label"), Size(10), Anchor(Bottom), Fixed]),
	]
}

surrounds : List(Drawing.Point), { x : F64, y : F64 } -> Bool
surrounds = |corners, { x, y }| {
	# Where a line to the right crosses the outline an odd number of times.
	others = corners.drop_first(1).concat(corners.take_first(1))
	crossings = corners.map2(
		others,
		|a, b| (a.world_y > y) != (b.world_y > y) and x < a.world_x + (y - a.world_y) * (b.world_x - a.world_x) / (b.world_y - a.world_y),
	)
	crossings.count_if(|crosses| crosses) % 2 == 1
}

## A point of the grid; those inside the map are moved by up to 14.
lattice : U64, U64 -> { x : F64, y : F64 }
lattice = |i, j| {
	x = 20 + 60 * i.to_f64()
	y = 20 + 60 * j.to_f64()
	if i > 0 and i < 8 and j > 0 and j < 6 {
		hash = ((i * 73 + j * 151 + i * j * 37) * 2_654_435_761) % 4_294_967_296
		{ x: x + (hash % 29).to_f64() - 14, y: y + ((hash // 29) % 29).to_f64() - 14 }
	} else {
		{ x, y }
	}
}

## Clockwise from the top left corner.
outline : U64 -> List({ x : F64, y : F64 })
outline = |index| {
	i = 2 * (index % 4)
	j = 2 * (index // 4)
	[lattice(i, j), lattice(i + 1, j), lattice(i + 2, j), lattice(i + 2, j + 1), lattice(i + 2, j + 2), lattice(i + 1, j + 2), lattice(i, j + 2), lattice(i, j + 1)]
}

# Neighbours share their points.
expect outline(0).get(2) == outline(1).get(0) and outline(0).get(4) == outline(5).get(0)

expect Regions.find(107).map_ok(Regions.describe) == Ok("Glenrock, 830 mm") and Regions.find(7) == Err(NotFound)

# Every region is in one of the classes.
expect Regions.classes.len() == 5 and Regions.color_of(470) == "seq1" and Regions.color_of(1240) == "seq5"

expect {
	at = |x, y| { x, y, world_x: x, world_y: y }
	corner = Regions.inside_lasso([at(10, 10), at(150, 10), at(150, 150), at(10, 150)])
	corner == [101] and Regions.inside_rect(at(520, 400), at(0, 0)).len() == 12 and Regions.inside_lasso([]) == []
}
