app [main] { pf: platform "../../platform/main.roc" }

import pf.QtObject
import pf.QApp

# Roc next to a C++ library: Roc works out how savings grow, and Qt Graphs, a C++
# library with QML components, draws it. Roc's lists go straight into its bars,
# and a click on a bar comes back to Roc.

savings = QtObject.address(Savings)

# Model : { monthly : Dec, rate : Dec, years : U64, selected : U64 }

# initial : Model
initial = { monthly: 200.Dec, rate: 5.Dec, years: 10.U64, selected: 10.U64 }

## The savings at the end of each year; interest is added every month.
# by_year : Model -> List({ paid : Dec, total : Dec })
by_year = |{ monthly, rate, years, .. }| {
	factor = 1 + rate / 1200
	add_month = |total, _| total * factor + monthly
	add_year = |rows, _| {
		last = rows.last() ?? { paid: 0, total: 0 }
		rows.append({ paid: last.paid + monthly * 12, total: List.repeat({}, 12).fold(last.total, add_month) })
	}
	List.repeat({}, years).fold([], add_year)
}

qt_savings = QtObject.create(savings, "/savings")
	.with_public_props(
		|model| {
			rows = by_year(model)
			chosen = rows.get(model.selected.minus_saturated(1)) ?? { paid: 0, total: 0 }
			{
				monthly: model.monthly,
				rate: model.rate,
				years: model.years,
				# One list per set of bars.
				paid: rows.map(|row| row.paid),
				interest: rows.map(|row| row.total - row.paid),
				labels: rows.map_with_index(|_, i| (i + 1).to_str()),
				highest: (rows.last() ?? { paid: 0, total: 0 }).total,
				selected: model.selected,
				selected_paid: chosen.paid,
				selected_total: chosen.total,
			}
		},
	)
	.with_slots(
		|{ state, .. }, slot|
			match slot {
				SetMonthly(monthly) => Ok(({ ..state, monthly }, []))
				SetRate(rate) => Ok(({ ..state, rate }, []))
				SetYears(years) => Ok(({ ..state, years, selected: years }, []))
				# The chart counts bars from 0.
				BarClicked(index) => Ok(({ ..state, selected: index + 1.U64 }, []))
			},
	)

main = |{}|
	QApp.new({})
		.register(qt_savings.init(QtSingleton(initial)))
		.load_qml("qml/Main.qml")
		.handle_errors(
			|{ logger, .. }, err|
				match err {
					BadMessage(text) => logger.log_error!("bad message ${text}")
				},
		)
		.run()

# Without interest, the savings are what was paid.
expect by_year({ ..initial, monthly: 100, rate: 0, years: 2 }) == [{ paid: 1200, total: 1200 }, { paid: 2400, total: 2400 }]

# 1% a month: 100, 201, 303.01, ...
expect {
	rows = by_year({ ..initial, monthly: 100, rate: 12, years: 1 })
	rows.map(|row| row.total > 1268.25 and row.total < 1268.26) == [Bool.True]
}
