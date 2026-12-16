app [main] { pf: platform "../../../platform/main.roc" }

import pf.Drawing
import pf.Files
import pf.QApp
import pf.QtObject
import Charts
import Format
import Graph
import Regions
import Series

# roc-native-windows' graphics example on Qt. Each page is an object whose props
# say what to draw; what the user does with the drawing comes back as a message,
# `Canvas(event)`.

readings = QtObject.address(Readings)

stages = QtObject.address(Stages)

region_map = QtObject.address(RegionMap)

report = QtObject.address(Report)

no_tip = { shown: Bool.False, x: 0.F64, y: 0.F64, text: "" }

zoom_text = |view| "Zoom ${Format.fixed2(view.scale_x)}x"

# ---- Time series ----

# view : Drawing.View, pointer : [Nowhere, At(F64)],
# brush : [NoBrush, Brushing(F64, F64), Brushed(F64, F64)]
initial_readings = { view: Drawing.at_rest, pointer: Nowhere, brush: NoBrush, status: "Ready to export PNG or SVG" }

# The paper is white, whatever the window looks like.
paper_colors = [("card", "#ffffff"), ("grid", "#ebebeb"), ("axis", "#8892a0"), ("label", "#5b6370"), ("viz3", "#009a70"), ("viz5", "#0072b2")]

is_brushing = |brush|
	match brush {
		Brushing(_, _) => Bool.True
		_ => Bool.False
	}

paper = Rect({ x: 0, y: 0, w: Series.width, h: Series.height }, [Fill("card"), Fixed])

readings_event = |state, event|
	match event {
		# With Shift a drag marks what to zoom to.
		Drag({ phase, from, at, keys, .. }) if keys.shift or is_brushing(state.brush) =>
			match phase {
				Begin | Update => { ..state, brush: Brushing(from.world_x, at.world_x) }
				End => { ..state, brush: Brushed(from.world_x, at.world_x), view: Series.view_between(from.world_x, at.world_x) }
				Cancel => { ..state, brush: NoBrush }
			}
		Hover({ at, .. }) => { ..state, pointer: At(at.x) }
		Leave => { ..state, pointer: Nowhere }
		_ => { ..state, view: Drawing.navigate(state.view, event, Series.navigation) }
	}

qt_readings = QtObject.create(readings, "/readings")
	.with_public_props(
		|{ view, pointer, brush, status }| {
			{ first, last } = Series.visible(view)
			{
				over: Series.pointer(pointer, brush, view),
				view,
				moved: view != Drawing.at_rest,
				zoom: zoom_text(view),
				readout: "Chart: ${Format.view(view)}",
				samples: "Samples ${first.to_str()} to ${last.to_str()}",
				brush: match brush {
					NoBrush => "Shift+drag horizontally on the chart to brush-zoom"
					Brushing(_, _) => "Brushing sample window..."
					Brushed(_, _) => "Zoomed to the brushed samples"
				},
				tip: match pointer {
					At(x) => {
						near = Series.nearest(x, view)
						{ shown: Bool.True, x: near.x, y: near.y, text: near.text }
					}
					Nowhere => no_tip
				},
				status,
			}
		},
	)
	# The chart and the small one below it only follow the view, so a moving
	# pointer doesn't make them again.
	.with_computed(
		|{ view, .. }| view,
		|_state, view| { shapes: Series.shapes(view), overview: Series.overview(view) },
	)
	.with_slots(
		|{ state, .. }, slot|
			match slot {
				Canvas(event) => Ok((readings_event(state, event), []))
				Reset => Ok(({ ..state, view: Drawing.at_rest, brush: NoBrush }, []))
				ExportSvg(path) => {
					svg = Drawing.to_svg({ w: Series.width, h: Series.height, title: "Sensor readings", view: state.view, colors: paper_colors }, [paper].concat(Series.shapes(state.view)))
					Files.write!(path, svg)?
					Ok(({ ..state, status: "Saved as SVG" }, []))
				}
				PngSaved(ok) => Ok(({ ..state, status: if ok "Saved as PNG" else "The PNG couldn't be saved" }, []))
				ShowProblem(message) => Ok(({ ..state, status: message }, []))
			},
	)
	.handle_errors(
		|{ slots, .. }, err|
			match err {
				WriteFailed(message) => Ok(slots.trigger!(ShowProblem("Export failed: ${message}")))
				other => Err(other)
			},
	)

# ---- Node graph ----

# selected, focused, hovered : Graph.Pick
initial_stages = { view: Drawing.at_rest, selected: NoStage, focused: NoStage, hovered: NoStage }

graph_navigation = Drawing.Navigation.{ min: 0.5, max: 8, wheel: Pans }

stage_of = |mark|
	match mark {
		Mark({ id, .. }) => Stage(id)
		NoMark => NoStage
	}

# The arrow keys select as they go; Enter selects where they are.
stages_event = |state, event|
	match event {
		Click({ mark: Mark({ id, .. }), .. }) => { ..state, selected: Stage(id) }
		Hover({ mark, .. }) => { ..state, hovered: stage_of(mark) }
		Leave => { ..state, hovered: NoStage }
		Key({ name, keys, .. }) if !keys.ctrl and (name == "ArrowRight" or name == "ArrowDown") => focus_stage(state, Next)
		Key({ name, keys, .. }) if !keys.ctrl and (name == "ArrowLeft" or name == "ArrowUp") => focus_stage(state, Previous)
		Key({ name, .. }) if name == "Enter" or name == "Space" => { ..state, selected: state.focused }
		_ => { ..state, view: Drawing.navigate(state.view, event, graph_navigation) }
	}

focus_stage = |state, direction| {
	focused = Graph.neighbour(state.focused, direction)
	{ ..state, focused, selected: focused }
}

qt_stages = QtObject.create(stages, "/stages")
	.with_public_props(
		|{ view, selected, focused, hovered }| {
			shapes: Graph.shapes({ selected, focused, hovered }),
			view,
			moved: view != Drawing.at_rest,
			zoom: zoom_text(view),
			selected: "Selected stage: ${Graph.name_of(selected, "none")}",
			hovered: match hovered {
				NoStage => "Point at a stage to name it"
				_ => "Pointing at ${Graph.name_of(hovered, "")}"
			},
			readout: "Graph: ${Format.view(view)}",
		},
	)
	.with_slots(
		|{ state, .. }, slot|
			match slot {
				Canvas(event) => Ok((stages_event(state, event), []))
				Reset => Ok(({ ..state, view: Drawing.at_rest }, []))
			},
	)

# ---- Region map ----

# selected : List(U64), hovered : [NoRegion, At(F64, F64, U64)],
# gesture : Regions.Gesture, chosen_by : "none", "rect" or "lasso"
initial_map = {
	view: Drawing.at_rest,
	size: Regions.world,
	selected: [],
	hovered: NoRegion,
	gesture: NoGesture,
	chosen_by: "none",
	note: "Shift+drag a box or Alt+drag a lasso to select regions",
	low: 400.I64,
	high: 1300.I64,
}

map_navigation = Drawing.Navigation.{ max: 6 }

map_event = |state, event|
	match event {
		Drag({ phase, from, at, keys, .. }) if keys.shift or keys.alt or state.gesture != NoGesture => map_gesture(state, phase, from, at, keys)
		Click({ mark: Mark({ id, .. }), .. }) => { ..state, selected: [id] }
		Hover({ mark: Mark({ id, .. }), at }) => { ..state, hovered: At(at.x, at.y, id) }
		Hover(_) | Leave => { ..state, hovered: NoRegion }
		Key({ name: "Escape", .. }) => clear_selection(state)
		Resize(size) => { ..state, size }
		_ => { ..state, view: Drawing.navigate(state.view, event, map_navigation) }
	}

map_gesture = |state, phase, from, at, keys| {
	choose = |ids, kind, label| { ..state, gesture: NoGesture, selected: ids, chosen_by: kind, note: "${label} selected ${ids.len().to_str()} region(s)" }
	match phase {
		Begin => { ..state, gesture: if keys.alt Lasso([from, at]) else Rect(from, at) }
		Update =>
			match state.gesture {
				Rect(corner, _) => { ..state, gesture: Rect(corner, at) }
				Lasso(corners) => { ..state, gesture: Lasso(corners.append(at)) }
				NoGesture => state
			}
		End =>
			match state.gesture {
				Rect(corner, _) => choose(Regions.inside_rect(corner, at), "rect", "Box")
				Lasso(corners) => choose(Regions.inside_lasso(corners), "lasso", "Lasso")
				NoGesture => state
			}
		Cancel => { ..state, gesture: NoGesture, note: "Selection cancelled" }
	}
}

clear_selection = |state| { ..state, selected: [], note: "Selection cleared" }

# The table and "Selected region" are about the first selected one.
first_selected = |selected| Regions.find(selected.first()?)

show_area = |state, area| { ..state, view: Drawing.show({ world: Regions.world, size: state.size }, area, map_navigation) }

zoom_from_center = |state, by| { ..state, view: Drawing.zoom(state.view, by, { x: state.size.w / 2, y: state.size.h / 2 }, map_navigation) }

in_range = |state, region| region.rainfall >= state.low and region.rainfall <= state.high

map_update = |state, slot|
	match slot {
		Canvas(event) => map_event(state, event)
		Select(id) => { ..state, selected: [id] }

		# The arrow keys in the table.
		SelectNext(by) => {
			next = match state.selected.first() {
				Ok(id) => if by > 0 (id + 1).min(Regions.last_id) else (id - 1).max(Regions.first_id)
				Err(_) => Regions.first_id
			}
			{ ..state, selected: [next] }
		}
		ClearSelection => clear_selection(state)
		ShowSelected =>
			match first_selected(state.selected) {
				Ok(region) => show_area(state, Regions.area(region))
				Err(_) => state
			}
		Jump(name) =>
			match Regions.jumps.find_first(|jump| jump.name == name) {
				Ok({ area, .. }) => show_area(state, area)
				Err(_) => state
			}
		ZoomIn => zoom_from_center(state, 1.25)
		ZoomOut => zoom_from_center(state, 0.8)
		Reset => { ..state, view: Drawing.at_rest }
		SetLow(low) => { ..state, low }
		SetHigh(high) => { ..state, high }
	}

qt_region_map = QtObject.create(region_map, "/regions")
	.with_public_props(
		|state| {
			{ view, selected, hovered, chosen_by, note, low, high, .. } = state
			badge = "${Regions.all.count_if(|region| in_range(state, region)).to_str()}/${Regions.all.len().to_str()}"
			{
				view,
				moved: view != Drawing.at_rest,
				zoom: zoom_text(view),
				regions: Regions.all.map(
					|region| {
						id: region.id,
						name: region.name,
						rainfall: Format.commas(region.rainfall),
						band: Regions.band_name(region.rainfall),
						selected: selected.contains(region.id),
						shown: in_range(state, region),
					},
				),
				row: match first_selected(selected) {
					Ok({ id, .. }) => (id - Regions.first_id).to_i64_wrap()
					Err(_) => -1
				},
				jumps: Regions.jumps.map(|jump| jump.name),
				legend: Regions.classes.map(|{ from, to, color }| { color, text: "${Format.commas(from)}–${Format.commas(to)} mm" }),
				low,
				high,
				badge,
				range: "${low.to_str()}–${high.to_str()} mm (${badge})",
				note,
				chosen_by,
				selected: "Selected region: ${first_selected(selected).map_ok(Regions.describe) ?? "none"}",
				hovered: match hovered {
					At(_, _, id) => "Pointing at ${Regions.find(id).map_ok(|region| region.name) ?? "unknown"}"
					NoRegion => "Point at a region to name it"
				},
				readout: "Map: ${Format.view(view)}",
				tip: match hovered {
					At(x, y, id) =>
						match Regions.find(id) {
							Ok({ name, rainfall, .. }) => { shown: Bool.True, x, y, text: "${name} · ${Format.commas(rainfall)} mm (${Regions.band_name(rainfall)})" }
							Err(_) => no_tip
						}
					NoRegion => no_tip
				},
			}
		},
	)
	# The map only changes with what `Regions.shapes` gets, so pointing at a
	# region doesn't make it again.
	.with_computed(
		|{ selected, low, high, gesture, size, view, .. }| { selected, low, high, gesture, size, view },
		|_state, key| { shapes: Regions.shapes(key) },
	)
	.with_slots(|{ state, .. }, slot| Ok((map_update(state, slot), [])))

# ---- Analytics ----

# hidden : List(Str), the lines switched off in the legend
initial_report = { hidden: [], table_shown: Bool.False, row: "" }

qt_report = QtObject.create(report, "/report")
	.with_public_props(
		|{ hidden, table_shown, row }| {
			lines: Charts.lines(hidden),
			legend: Charts.telemetry.map(|{ name, color, .. }| { name, color, shown: !hidden.contains(name) }),
			table: Charts.table.map_with_index(|{ month, requests, hits }, i| { key: i.to_str(), month, requests, hits, selected: row == i.to_str() }),
			table_shown,
			areas: Charts.areas,
			bars: Charts.bars,
			histogram: Charts.histogram,
			scatter: Charts.scatter,
			heatmap: Charts.heatmap,
		},
	)
	.with_slots(
		|{ state, .. }, slot|
			match slot {
				ToggleLine(name) => {
					hidden = if state.hidden.contains(name) state.hidden.drop_if(|other| other == name) else state.hidden.append(name)
					Ok(({ ..state, hidden }, []))
				}
				ToggleTable => Ok(({ ..state, table_shown: !state.table_shown }, []))
				SelectRow(key) => Ok(({ ..state, row: key }, []))
			},
	)

main = |{}|
	QApp.new({})
		.register(qt_readings.init(QtSingleton(initial_readings)))
		.register(qt_stages.init(QtSingleton(initial_stages)))
		.register(qt_region_map.init(QtSingleton(initial_map)))
		.register(qt_report.init(QtSingleton(initial_report)))
		.load_qml("qml/Main.qml")
		.handle_errors(
			|{ logger, .. }, err|
				match err {
					BadMessage(text) => logger.log_error!("bad message ${text}")
					_ => {}
				},
		)
		.run()

# A drag with Shift marks samples, and zooms to them when it ends.
expect {
	at = |x| { x, y: 100, world_x: x, world_y: 100 }
	drag = |phase| Drag({ phase, from: at(180), at: at(540), dx: 0, dy: 0, keys: { ctrl: Bool.False, shift: Bool.True, alt: Bool.False } })
	brushing = readings_event(initial_readings, drag(Update))
	zoomed = readings_event(brushing, drag(End))
	brushing.brush == Brushing(180, 540) and brushing.view == Drawing.at_rest and Series.visible(zoomed.view) == { first: 3_000, last: 9_000 }
}

# The arrow keys select the stages one after the other.
expect {
	second = initial_stages |> focus_stage(Next) |> focus_stage(Next)
	second.selected == Stage(1) and (second |> focus_stage(Previous)).focused == Stage(0)
}

# The keys of the table start at the first region and stop at the last.
expect {
	first = initial_map |> map_update(SelectNext(1))
	last = { ..initial_map, selected: [Regions.last_id] } |> map_update(SelectNext(1))
	first.selected == [101] and (first |> map_update(SelectNext(-1))).selected == [101] and last.selected == [112]
}

# A box selects the regions whose centre is in it, and Escape lets them go.
expect {
	at = |x, y| { x, y, world_x: x, world_y: y }
	keys = { ctrl: Bool.False, shift: Bool.True, alt: Bool.False }
	drag = |phase| Canvas(Drag({ phase, from: at(10, 10), at: at(150, 150), dx: 0, dy: 0, keys }))
	boxed = initial_map |> map_update(drag(Begin)) |> map_update(drag(End))
	cleared = boxed |> map_update(Canvas(Key({ name: "Escape", keys, center: at(0, 0) })))
	boxed.selected == [101] and boxed.note == "Box selected 1 region(s)" and boxed.gesture == NoGesture and cleared.selected == []
}

# "Show selected" does nothing without a selection.
expect (initial_map |> map_update(ShowSelected)) == initial_map
