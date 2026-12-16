app [main] { pf: platform "../../platform/main.roc" }

import pf.QtObject
import pf.QApp

# Roc next to a C++ library: Roc works out how savings grow, and Qt Graphs, a C++
# library with QML components, draws it. Roc's lists go straight into its bars,
# and a click on a bar comes back to Roc.

savings = QtObject.address(Savings)

# Model : { monthly : Dec, rate : Dec, years : U64, selected : U64 }

# initial : Model
initial = { monthly: 200, rate: 5, years: 10.U64, selected: 10.U64 }

# Before the first payment.
nothing = { paid: 0, total: 0 }

## A month later: interest on what is there, then the payment.
# next_month : Dec, Model -> Dec
next_month = |total, { monthly, rate, .. }| total * (1 + rate / 1200) + monthly

## A year later: twelve more payments, and twelve months of interest.
# next_year : { paid : Dec, total : Dec }, Model -> { paid : Dec, total : Dec }
next_year = |{ paid, total }, model| {
	paid: paid + model.monthly * 12,
	total: (1..=12).iter().fold(total, |sum, _| next_month(sum, model)),
}

## What was paid and what it grew to, at the end of each year.
# by_year : Model -> List({ paid : Dec, total : Dec })
by_year = |model| {
	add_year = |rows, _| rows.append(next_year(rows.last() ?? nothing, model))
	(1..=model.years).iter().fold([], add_year)
}

qt_savings = QtObject.create(savings, "/savings")
	.with_public_props(
		|model| {
			rows = by_year(model)
			chosen = rows.get(model.selected.minus_saturated(1)) ?? nothing
			{
				monthly: model.monthly,
				rate: model.rate,
				years: model.years,
				# One list per set of bars.
				paid: rows.map(|row| row.paid),
				interest: rows.map(|row| row.total - row.paid),
				labels: rows.map_with_index(|_, i| (i + 1).to_str()),
				highest: (rows.last() ?? nothing).total,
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
				BarClicked(index) => Ok(({ ..state, selected: index + 1 }, []))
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

# 1% a month on 100 a month: 100, 201, 303.01, ...
expect {
	model = { ..initial, monthly: 100, rate: 12 }
	next_month(0, model) == 100 and next_month(100, model) == 201 and next_month(201, model) == 303.01
}

# ... and 1268.25 after a year, of which 1200 was paid.
expect {
	rows = by_year({ ..initial, monthly: 100, rate: 12, years: 1 })
	rows.map(|row| (row.paid, row.total > 1268.25 and row.total < 1268.26)) == [(1200, Bool.True)]
}
