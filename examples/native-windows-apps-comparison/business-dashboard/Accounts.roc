import Harbourline
import Ledger

## The finance page: the ledger, how it adds up, and the copy to export.
## Follows the original's src/Review.roc.
Accounts := [].{
	Frozen : { caption : Str, csv : Str, rows : List(Accounts.Line) }

	Line : { key : Str, label : Str, reference : Str, plan : Str, forecast : Str, impact : Str, plan_value : I64, forecast_value : I64, missing : Bool }

	lines : List(Ledger.Row) -> List(Accounts.Line)
	lines = |rows|
		rows.map(
			|row| {
				key: row.key,
				label: row.label,
				reference: row.reference,
				plan: Ledger.money(row.plan),
				forecast: Ledger.display(row.forecast),
				impact: Ledger.display(Ledger.impact(row)),
				plan_value: row.plan,
				forecast_value: match row.forecast {
					Known(value) => value
					NotReceived => 0
				},
				missing: row.forecast == NotReceived,
			},
		)

	headline : Ledger.Review -> Str
	headline = |review|
		match review.profit {
			Known(profit) => "Forecast profit ${Ledger.money(profit)}  ·  ${Ledger.money(profit - review.baseline)} vs plan"
			NotReceived => "Forecast unavailable"
		}

	## From the planned profit to the forecast, one step a driver: where each
	## bar starts and ends. Err says what doesn't add up.
	bridge : Ledger.Review -> Try(List({ label : Str, from : I64, to : I64, text : Str, kind : [Total, Gain, Loss] }), [InvoiceMissing, Unbalanced({ reported : I64, drivers : I64 })])
	bridge = |review| {
		whole = |label, value| { label, from: 0, to: value, text: Ledger.money(value), kind: Total }
		var $at = review.baseline
		var $steps = [whole("Plan", review.baseline)]
		for row in review.rows {
			match Ledger.impact(row) {
				NotReceived => {
					return Err(InvoiceMissing)
				}
				Known(change) => {
					$steps = $steps.append({ label: row.label, from: $at, to: $at + change, text: if change > 0 { "+${Ledger.money(change)}" } else { Ledger.money(change) }, kind: if change < 0 { Loss } else { Gain } })
					$at = $at + change
				}
			}
		}
		match review.reported {
			Known(reported) if reported == $at => Ok($steps.append(whole("Forecast", $at)))
			Known(reported) => Err(Unbalanced({ reported, drivers: $at }))
			NotReceived => Err(InvoiceMissing)
		}
	}

	problem : Ledger.Review -> Str
	problem = |review|
		match Accounts.bridge(review) {
			Ok(_) => ""
			Err(InvoiceMissing) => "F04 is missing. Forecast profit is unknown until the freight invoice arrives."
			Err(Unbalanced({ reported, drivers })) => "Check profit. The ledger reports ${Ledger.money(reported)} but the drivers total ${Ledger.money(drivers)}."
		}

	## Where a driver's numbers come from.
	source : Ledger.Review, Str -> { heading : Str, amount : Str, impact : Str, reference : Str }
	source = |review, key|
		match review.rows.find_first(|row| row.key == key) {
			Ok(row) => {
				heading: row.label,
				amount: "${Ledger.money(row.plan)} planned → ${Ledger.display(row.forecast)} forecast",
				impact: "Profit impact  ${Ledger.display(Ledger.impact(row))}",
				reference: if key == "freight" and row.forecast != NotReceived { "${row.reference}  ·  ${Accounts.recovered(review)}" } else { row.reference },
			}
			Err(_) => {
				heading: "Operating profit",
				amount: "${Ledger.money(review.baseline)} planned → ${Ledger.display(review.profit)} forecast",
				impact: match review.profit {
					Known(profit) => "Variance  ${Ledger.money(profit - review.baseline)}"
					NotReceived => "Variance unavailable"
				},
				reference: "P05 · Revenue less spoilage, operations and freight",
			}
		}

	## A copy that later changes don't touch. Not while the ledger doesn't add
	## up; a missing invoice is named as missing.
	freeze : Ledger.Review, [All, Only(Str)] -> Try(Accounts.Frozen, [ReconcileFirst, NoSelection])
	freeze = |review, filter| {
		rows = Ledger.visible(review, filter)
		scope = match filter {
			All => "All drivers"
			Only(key) => key
		}
		if review.scenario.source == BadTotal {
			Err(ReconcileFirst)
		} else if rows.is_empty() {
			Err(NoSelection)
		} else {
			caption = "Week ${review.week.to_str()}  ·  ${scope}  ·  ${Accounts.recovered(review)}  ·  Revision ${review.scenario.revision.to_str()}"
			Ok({ caption, csv: csv(rows), rows: Accounts.lines(rows) })
		}
	}

	## What the freight recovery takes off the invoice, at $100 a step.
	recovered : Ledger.Review -> Str
	recovered = |review| "${Ledger.money(review.scenario.recovery.to_i64() * 100)} recovered"
}

## Plain numbers, for a spreadsheet.
csv : List(Ledger.Row) -> Str
csv = |rows| {
	cell = |amount|
		match amount {
			Known(value) => value.to_str()
			NotReceived => "Missing: Invoice"
		}
	line = |row| Str.join_with([row.key, row.label, row.reference, row.plan.to_str(), cell(row.forecast), cell(Ledger.impact(row))], ",")
	Str.join_with(["Key,Driver,Source,Plan (USD),Forecast (USD),Profit impact (USD)"].concat(rows.map(line)), "\r\n").concat("\r\n")
}

reviewed : Ledger.Scenario, Harbourline.Plan -> Ledger.Review
reviewed = |scenario, plan| {
	game = Harbourline.start(2026)
	Ledger.for_week(game, Harbourline.forecast(game, plan), scenario)
}

# The bridge ends at the forecast, and every bar starts where the one before ended.
expect {
	review = reviewed(Ledger.no_changes, { ..Harbourline.default_plan, response: "reroute" })
	steps = Accounts.bridge(review)?
	changes = steps.drop_first(1).drop_last(1)
	joined = changes.fold(review.baseline, |at, step| if step.from == at { step.to } else { -1 })
	review.profit == Known(joined) and steps.last().map_ok(|s| s.to) == Ok(joined) and steps.len() == 6
}

expect {
	missing = reviewed({ ..Ledger.no_changes, source: MissingFreight }, Harbourline.default_plan)
	bad = reviewed({ ..Ledger.no_changes, source: BadTotal }, Harbourline.default_plan)
	frozen = Accounts.freeze(missing, Only("freight"))?
	Accounts.problem(missing).starts_with("F04 is missing")
		and frozen.csv.ends_with(",Missing: Invoice,Missing: Invoice\r\n")
		and Accounts.freeze(bad, All) == Err(ReconcileFirst)
		and Accounts.problem(bad) == "Check profit. The ledger reports $17,999 but the drivers total $17,799."
}

expect {
	frozen = Accounts.freeze(reviewed({ ..Ledger.no_changes, recovery: 9, revision: 3 }, Harbourline.default_plan), Only("freight"))?
	frozen.caption == "Week 1  ·  freight  ·  $900 recovered  ·  Revision 3" and frozen.csv.ends_with(",64143,63243,900\r\n")
}
