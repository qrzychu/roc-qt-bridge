import pf.Drawing

## The stages of a compiler, and how they are drawn.
Graph := [].{
	width : F64
	width = 720

	height : F64
	height = 300

	## A stage's number is its place in this list. `color` is a name the QML has.
	Stage : { name : Str, color : Str, x : F64, y : F64 }

	stages : List(Stage)
	stages = [
		{ name: "Source", color: "viz1", x: 60, y: 150 },
		{ name: "Lexer", color: "viz2", x: 160, y: 90 },
		{ name: "Parser", color: "viz2", x: 260, y: 90 },
		{ name: "Docs", color: "viz5", x: 260, y: 230 },
		{ name: "Canonicalize", color: "viz3", x: 360, y: 150 },
		{ name: "Type check", color: "viz3", x: 460, y: 90 },
		{ name: "Warnings", color: "viz5", x: 460, y: 230 },
		{ name: "Specialize", color: "viz4", x: 560, y: 90 },
		{ name: "Codegen", color: "viz4", x: 560, y: 190 },
		{ name: "Host", color: "viz1", x: 460, y: 40 },
		{ name: "Link", color: "viz6", x: 660, y: 150 },
		{ name: "Executable", color: "viz6", x: 660, y: 250 },
	]

	edges : List((U64, U64))
	edges = [(0, 1), (1, 2), (2, 4), (2, 3), (4, 5), (4, 6), (5, 7), (5, 6), (7, 8), (8, 10), (9, 10), (10, 11)]

	## No stage, or the number of one.
	Pick : [NoStage, Stage(U64)]

	name_of : Pick, Str -> Str
	name_of = |pick, otherwise|
		match pick {
			Stage(id) => Graph.stages.get(id).map_ok(|stage| stage.name) ?? otherwise
			NoStage => otherwise
		}

	## The stage the arrow keys go to from this one.
	neighbour : Pick, [Next, Previous] -> Pick
	neighbour = |pick, direction| {
		last = Graph.stages.len() - 1
		match (pick, direction) {
			(NoStage, _) => Stage(0)
			(Stage(id), Next) => Stage((id + 1).min(last))
			(Stage(id), Previous) => Stage(id.minus_saturated(1))
		}
	}

	shapes : { selected : Pick, focused : Pick, hovered : Pick } -> List(Drawing.Shape)
	shapes = |{ selected, focused, hovered }| {
		lines = Graph.edges.keep_oks(
			|(from, to)| {
				a = Graph.stages.get(from)?
				b = Graph.stages.get(to)?
				Ok(Polyline({ xs: [a.x, b.x], ys: [a.y, b.y] }, [Stroke("axis", 2)]))
			},
		)
		ring = |pick, style|
			match pick {
				Stage(id) => Graph.stages.get(id).map_ok(|{ x, y, .. }| [Circle({ x, y, r: 20 }, [style])]) ?? []
				NoStage => []
			}
		dots = Graph.stages.map_with_index(
			|{ name, color, x, y }, id|
				Circle(
					{ x, y, r: 13 },
					[
						Fill(color),
						Stroke(if hovered == Stage(id) { "accent" } else { "card" }, 2),
						Mark({ layer: "nodes", id, label: name }),
					],
				),
		)
		names = Graph.stages.map(|{ name, x, y, .. }| Text({ x, y, text: name }, [Fill("title"), Stroke("card", 3), Anchor(Top), Offset(0, 16)]))
		# A click selects without moving the keyboard's place: show that one too.
		lines
			.concat(if focused == selected { [] } else { ring(focused, Stroke("axis", 1.5)) })
			.concat(ring(selected, Stroke("accent", 3)))
			.concat(dots)
			.concat(names)
	}
}

expect Graph.edges.all(|(a, b)| a < Graph.stages.len() and b < Graph.stages.len())
expect Graph.name_of(Stage(2), "") == "Parser" and Graph.name_of(Stage(99), "none") == "none"
expect Graph.neighbour(NoStage, Next) == Stage(0) and Graph.neighbour(Stage(0), Previous) == Stage(0) and Graph.neighbour(Stage(11), Next) == Stage(11)

# Edges, stages and names; a selected stage has a ring.
expect {
	nothing = { selected: NoStage, focused: NoStage, hovered: NoStage }
	Graph.shapes(nothing).len() == 36 and Graph.shapes({ ..nothing, selected: Stage(3), focused: Stage(3) }).len() == 37
}
