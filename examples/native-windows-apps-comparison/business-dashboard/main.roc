app [main] { pf: platform "../../../platform/main.roc" }

import pf.QtObject
import pf.QApp
import pf.Files
import Accounts
import Desk
import Harbourline
import Investment
import Ledger

# Harbourline, roc-native-windows' business dashboard, on Qt: run three
# refrigerated depots for 13 weeks. Harbourline.roc is the original's
# simulation; this object has the game, the plan for the week, and what is
# chosen on the pages.

quarter = QtObject.address(Quarter)

# Model : {
# 	game : Harbourline.Game,
# 	plan : Harbourline.Plan,
# 	report : Harbourline.Report,			what the plan would bring this week
# 	outlook : List(Harbourline.Band),
# 	section : Str,
# 	week : I32,								clicked in a chart or the log, or 0
# 	depot : Str,
# 	settings : Investment.Settings,
# 	lens : Str,
# 	project : Str,
# 	scenario : Ledger.Scenario,
# 	driver : Str,
# 	subset : Bool,
# 	frozen : Accounts.Frozen,				the caption is empty if there is none
# 	status : Str,
# }
start = |seed| {
	game = Harbourline.start(seed)
	{
		game,
		plan: Harbourline.default_plan,
		report: Harbourline.forecast(game, Harbourline.default_plan),
		outlook: Harbourline.outlook(game),
		section: "overview",
		week: 0.I32,
		depot: "central",
		settings: Investment.initial,
		lens: "priority",
		project: "routing",
		scenario: Ledger.no_changes,
		driver: "freight",
		subset: Bool.False,
		frozen: nothing_frozen,
		status: "Select a driver to inspect its effect on profit.",
	}
}

nothing_frozen : Accounts.Frozen
nothing_frozen = { caption: "", csv: "", rows: [] }

## Each forecast runs 40 scenarios, so only when the plan changes.
with_plan = |model, plan| { ..model, plan, report: Harbourline.forecast(model.game, plan) }

## A plan can only change while there are weeks left.
change_plan = |model, plan| if model.game.finished { model } else { with_plan(model, plan) }

can_advance = |model| !model.game.finished and model.report.approval == Approved

## Close the week. The policy stays for the next one, a purchase is made once.
advance = |model|
	if can_advance(model) {
		game = Harbourline.advance(model.game, model.plan)
		closed = {
			..model,
			game,
			outlook: Harbourline.outlook(game),
			week: model.game.week,
			section: if game.finished { "history" } else { "overview" },
		}
		with_plan(closed, if game.finished { model.plan } else { { ..model.plan, project: "none" } })
	} else {
		model
	}

## Any change of the ledger's scenario is a new revision of it.
revise = |model, scenario| { ..model, scenario: { ..scenario, revision: model.scenario.revision + 1 } }

## The ledger's sources, by the names QML has for them.
source_name = |source|
	match source {
		Posted => "posted"
		MissingFreight => "missing"
		BadTotal => "bad"
	}

source_named = |name|
	match name {
		"missing" => MissingFreight
		"bad" => BadTotal
		_ => Posted
	}

review_of = |model| Ledger.for_week(model.game, model.report, model.scenario)

selected_rows = |model| if model.subset { Only(model.driver) } else { All }

## Keep a copy of the ledger as it is now, or say why not.
freeze = |model|
	match Accounts.freeze(review_of(model), selected_rows(model)) {
		Ok(frozen) => { ..model, frozen, status: "Snapshot ready. Changes to the ledger will leave this export unchanged." }
		Err(ReconcileFirst) => { ..model, status: "Cannot freeze until the ledger adds up." }
		Err(NoSelection) => { ..model, status: "Select a driver to freeze." }
	}

file_name = |path| path.split_last("/").map_ok(|parts| parts.after) ?? path

qt_quarter = QtObject.create(quarter, "/quarter")
	.with_public_props(
		|model| {
			{ game, plan, report, outlook, settings, scenario, .. } = model
			log = Desk.review(game, model.week)
			picked = Investment.picked(settings, game, plan, model.project)
			weights = Investment.other_weights(settings)
			review = review_of(model)
			source = Accounts.source(review, model.driver)
			{
				section: model.section,
				# The header
				week: game.week,
				finished: game.finished,
				won: game.won,
				week_label: if game.finished { "Quarter complete" } else { "Week ${game.week.to_str()} of 13" },
				to_date: Desk.to_date(game),
				capital: Desk.money(game.budget),
				scenario_label: Desk.scenario_label(game),
				seed: game.seed,
				can_advance: can_advance(model),
				# Weekly plan
				metrics: Desk.metrics(report),
				weeks: Desk.weeks(game, outlook),
				picked_week: model.week,
				week_note: Desk.week_note(game, report, outlook, model.week),
				capacity: report.capacity,
				capacity_label: "Capacity    ${Desk.number(report.capacity)} pallets",
				depots: Desk.depots(report),
				depot: model.depot,
				depot_note: Desk.depot_note(report, model.depot),
				incident: report.incident,
				incident_detail: report.detail,
				response: plan.response,
				response_note: Desk.response_note(plan.response),
				priority: plan.priority,
				overtime: plan.overtime,
				overtime_label: "${report.plan.overtime.to_str()}  ·  ${Desk.money(report.overtime_cost)}",
				projects: Desk.projects(game),
				project: plan.project,
				project_note: Desk.project_note(plan.project),
				capital_after: Desk.capital_after(game, report),
				problem: Desk.problem(report),
				quarter_title: Desk.quarter_title(game),
				goals: Desk.goals(game),
				quarter_profit: Desk.money(game.profit),
				# Quarter log
				closed_weeks: Desk.closed_weeks(game),
				week_names: game.history.map(|r| "W${r.week.to_str()}"),
				week_profits: game.history.map(|r| r.profit),
				log_week: log.week,
				log_title: log.title,
				log_detail: log.detail,
				log_choices: log.choices,
				log_result: log.result,
				# Investment
				lens: model.lens,
				weight: settings.weight,
				threshold: settings.threshold,
				filter: settings.filter,
				investment_summary: Investment.summary(settings),
				proposals: Investment.proposals(settings, game, plan),
				low_weight: weights.low,
				high_weight: weights.high,
				proposal: model.project,
				proposal_note: picked.note,
				can_add: picked.can_add,
				# Finance
				ledger_week: "Week ${review.week.to_str()} · USD",
				ledger_headline: Accounts.headline(review),
				ledger_problem: Accounts.problem(review),
				ledger: Accounts.lines(review.rows),
				bridge: Accounts.bridge(review) ?? [],
				source: source_name(scenario.source),
				recovery: scenario.recovery,
				recovery_label: Accounts.recovered(review),
				by_impact: scenario.order == ImpactOrder,
				driver: model.driver,
				driver_heading: source.heading,
				driver_amount: source.amount,
				driver_impact: source.impact,
				driver_source: source.reference,
				subset: model.subset,
				can_freeze: scenario.source != BadTotal,
				frozen: model.frozen.caption,
				frozen_rows: model.frozen.rows,
				finance_status: model.status,
			}
		},
	)
	.with_slots(
		|{ state, .. }, slot| {
			next = match slot {
				SetSection(section) => { ..state, section }
				Advance => advance(state)
				Replay => start(state.game.seed)
				NewScenario => start(state.game.seed + 1)

				SetResponse(response) => change_plan(state, { ..state.plan, response })
				SetPriority(priority) => change_plan(state, { ..state.plan, priority })
				SetOvertime(overtime) => change_plan(state, { ..state.plan, overtime })
				SetProject(project) => change_plan(state, { ..state.plan, project })
				ClearPlan => change_plan(state, Harbourline.default_plan)
				SetPickedWeek(week) => { ..state, week }
				SetDepot(depot) => { ..state, depot }

				SetLens(lens) => { ..state, lens }
				SetWeight(weight) => { ..state, settings: { ..state.settings, weight } }
				SetThreshold(threshold) => { ..state, settings: { ..state.settings, threshold } }
				SetFilter(filter) => { ..state, settings: { ..state.settings, filter } }
				ResetWeights => { ..state, settings: Investment.initial, project: "routing" }
				SetProposal(project) => { ..state, project }
				AddToPlan =>
					if state.game.finished {
						state
					} else {
						with_plan({ ..state, section: "overview" }, { ..state.plan, project: state.project })
					}

				SetSource(name) => revise(state, { ..state.scenario, source: source_named(name) })
				SetRecovery(recovery) => revise(state, { ..state.scenario, recovery })
				SetByImpact(by_impact) => revise(state, { ..state.scenario, order: if by_impact { ImpactOrder } else { LedgerOrder } })
				ResetLedger => { ..revise(state, Ledger.no_changes), driver: "freight", subset: Bool.False, status: "Ledger reset. Any frozen export is unchanged." }
				SetDriver(driver) => { ..state, driver }
				SetSubset(subset) => { ..state, subset }
				Freeze => freeze(state)
				ExportCsv(path) => {
					Files.write!(path, state.frozen.csv)?
					{ ..state, status: "Saved ${file_name(path)}" }
				}
				ShowStatus(status) => { ..state, status }
			}
			Ok((next, []))
		},
	)
	.handle_errors(
		|{ slots, .. }, err|
			match err {
				WriteFailed(message) => Ok(slots.trigger!(ShowStatus("Could not save: ${message}")))
				other => Err(other)
			},
	)

main = |{}|
	QApp.new({})
		.register(qt_quarter.init(QtSingleton(start(Harbourline.default_seed))))
		.load_qml("qml/Main.qml")
		.handle_errors(
			|{ logger, .. }, err|
				match err {
					BadMessage(text) => logger.log_error!("bad message ${text}")
					_ => {}
				},
		)
		.run()

# Closing a week keeps the policy, drops the purchase, and picks the week that closed.
expect {
	planned = with_plan(start(2026), { ..Harbourline.default_plan, response: "reroute", project: "fleet" })
	next = advance(planned)
	next.game.week == 2 and next.week == 1 and next.game.funded == ["fleet"] and next.plan == { ..planned.plan, project: "none" }
}

# A plan that costs more than there is doesn't close the week.
expect {
	bought = advance(with_plan(start(2026), { ..Harbourline.default_plan, project: "fleet" }))
	too_much = with_plan(bought, { ..bought.plan, project: "chillers" })
	!can_advance(too_much) and advance(too_much) == too_much
}

# After 13 weeks the log opens, and nothing changes any more.
expect {
	var $model = start(2026)
	for _ in 1.I32..<14 {
		$model = advance($model)
	}
	done = $model
	done.game.finished and done.section == "history" and advance(done) == done
		and change_plan(done, { ..done.plan, overtime: 3 }) == done
}

# Freezing copies the rows that are selected; a ledger that doesn't add up can't be frozen.
expect {
	model = start(2026)
	one = freeze({ ..model, subset: Bool.True })
	bad = freeze(revise(model, { ..model.scenario, source: BadTotal }))
	one.frozen.rows.map(|row| row.key) == ["freight"] and freeze(model).frozen.rows.len() == 4
		and bad.scenario.revision == 2 and bad.frozen == nothing_frozen and bad.status == "Cannot freeze until the ledger adds up."
}

expect ["posted", "missing", "bad", "other"].map(|name| source_name(source_named(name))) == ["posted", "missing", "bad", "posted"]

expect file_name("C:/Users/me/week 1.csv") == "week 1.csv"
expect file_name("week 1.csv") == "week 1.csv"
