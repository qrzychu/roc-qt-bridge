app [main] { pf: platform "../../../../platform/main.roc" }

import pf.Drawing
import pf.QApp
import pf.QtObject

# How fast can QML show a list of shapes from Roc? Compares three ways to paint
# it (see ../README.md):
#
#     roc cli/roc-qt.roc -- run examples/native-windows-apps-comparison/graphics/bench

bench = QtObject.address(Bench)

# What changes with every step: a line of 1,440 points, 500 or 2,000 circles, or
# one of 2,000 circles.
initial = { scene: "line", step: 0.U64 }

float : U64 -> F64
float = |n| n.to_f64()

line : U64 -> List(Drawing.Shape)
line = |step| {
	points = List.from_iter(0.U64.range_exclusive_to(1440).iter())
	[
		Polyline(
			{
				xs: points.map(|i| float(i) / 2),
				ys: points.map(|i| 130 + 100 * (float(i + step * 5) / 20).sin()),
			},
			[Stroke("#0072b2", 1.5)],
		),
	]
}

circles : U64, (U64 -> U64) -> List(Drawing.Shape)
circles = |count, shift|
	List.from_iter(0.U64.range_exclusive_to(count).iter()).map(
		|i|
			Circle(
				{ x: float(8 + (i * 37 + shift(i)) % 700), y: float(8 + (i * 53) % 244), r: 4 },
				[Fill("#009a70"), Stroke("white", 1)],
			),
	)

shapes = |{ scene, step }|
	match scene {
		"line" => line(step)
		"500 circles" => circles(500, |_| step)
		"2000 circles" => circles(2000, |_| step)
		_ => circles(2000, |i| if i == 1000 step else 0)
	}

qt_bench = QtObject.create(bench, "/bench")
	.with_public_props(|state| { shapes: shapes(state) })
	.with_slots(
		|{ state, .. }, slot|
			match slot {
				Choose(scene) => Ok(({ ..state, scene }, []))
				Step => Ok(({ ..state, step: state.step + 1 }, []))
			},
	)

main = |{}|
	QApp.new({})
		.register(qt_bench.init(QtSingleton(initial)))
		.load_qml("qml/Main.qml")
		.handle_errors(
			|{ logger, .. }, err|
				match err {
					BadMessage(text) => logger.log_error!("bad message ${text}")
				},
		)
		.run()
