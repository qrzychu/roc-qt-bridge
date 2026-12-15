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

## Close the week. The policy stays for the next one, a purchase is made once.
advance = |model| {
	game = Harbourline.advance(model.game, model.plan)
	if game.history.len() == model.game.history.len() {
		model
	} else {
		next = {
			..model,
			game,
			outlook: Harbourline.outlook(game),
			week: model.game.week,
			section: if game.finished { "history" } else { "overview" },
		}
		with_plan(next, if game.finished { model.plan } else { { ..model.plan, project: "none" } })
	}
}

## Any change of the ledger's scenario is a new revision of it.
revise = |model, scenario| { ..model, scenario: { ..scenario, revision: model.scenario.revision + 1 } }

review_of = |model| Ledger.for_week(model.game, model.report, model.scenario)

selected_rows = |model| if model.subset { Only(model.driver) } else { All }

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
				scenario_label: "Scenario ${game.seed.to_str()}  ·  ${game.history.len().to_str()} ${if game.history.len() == 1 { "week" } else { "weeks" }} closed",
				seed: game.seed,
				can_advance: !game.finished and report.approval == Approved,
				# Weekly plan
				metrics: Desk.metrics(report),
				weeks: Desk.weeks(game, outlook),
				picked_week: model.week,
				week_note: Desk.week_note(game, report, outlook, model.week),
				capacity: report.capacity,
				capacity_label: "Capacity    ${Desk.number(report.capacity)} pallets",
				depots: report.routes.map(
					|r| {
						key: r.key,
						name: r.name,
						demand: r.demand,
						delivered: r.delivered,
						capacity: r.capacity,
						service: Desk.percent(r.service),
						met: r.service >= Harbourline.service_target,
					},
				),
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
				capital_after: "Capital after close    ${Desk.money(if game.finished { game.budget } else { game.budget - report.spend })}",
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
				source: match scenario.source {
					Posted => "posted"
					MissingFreight => "missing"
					BadTotal => "bad"
				},
				recovery: scenario.recovery,
				recovery_label: "${Desk.money(scenario.recovery * 100)} recovered",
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
			open = !state.game.finished
			# A plan can only change while there are weeks left.
			plan = |changed| Ok((if open { with_plan(state, changed) } else { state }, []))
			settings = |changed| Ok(({ ..state, settings: changed }, []))
			scenario = |changed| Ok((revise(state, changed), []))
			match slot {
				SetSection(section) => Ok(({ ..state, section }, []))
				Advance => Ok((advance(state), []))
				Replay => Ok((start(state.game.seed), []))
				NewScenario => Ok((start(state.game.seed + 1), []))

				SetResponse(response) => plan({ ..state.plan, response })
				SetPriority(priority) => plan({ ..state.plan, priority })
				SetOvertime(overtime) => plan({ ..state.plan, overtime })
				SetProject(project) => plan({ ..state.plan, project })
				ClearPlan => plan(Harbourline.default_plan)
				SetPickedWeek(week) => Ok(({ ..state, week }, []))
				SetDepot(depot) => Ok(({ ..state, depot }, []))

				SetLens(lens) => Ok(({ ..state, lens }, []))
				SetWeight(weight) => settings({ ..state.settings, weight })
				SetThreshold(threshold) => settings({ ..state.settings, threshold })
				SetFilter(filter) => settings({ ..state.settings, filter })
				ResetWeights => Ok(({ ..state, settings: Investment.initial, project: "routing" }, []))
				SetProposal(project) => Ok(({ ..state, project }, []))
				AddToPlan => Ok((if open { with_plan({ ..state, section: "overview" }, { ..state.plan, project: state.project }) } else { state }, []))

				SetSource(source) =>
					scenario(
						{
							..state.scenario,
							source: match source {
								"missing" => MissingFreight
								"bad" => BadTotal
								_ => Posted
							},
						},
					)
				SetRecovery(recovery) => scenario({ ..state.scenario, recovery })
				SetByImpact(by_impact) => scenario({ ..state.scenario, order: if by_impact { ImpactOrder } else { LedgerOrder } })
				ResetLedger => Ok(({ ..revise(state, Ledger.no_changes), driver: "freight", subset: Bool.False, status: "Ledger reset. Any frozen export is unchanged." }, []))
				SetDriver(driver) => Ok(({ ..state, driver }, []))
				SetSubset(subset) => Ok(({ ..state, subset }, []))
				Freeze =>
					match Accounts.freeze(review_of(state), selected_rows(state)) {
						Ok(frozen) => Ok(({ ..state, frozen, status: "Snapshot ready. Changes to the ledger will leave this export unchanged." }, []))
						Err(ReconcileFirst) => Ok(({ ..state, status: "Cannot freeze until the ledger adds up." }, []))
						Err(NoSelection) => Ok(({ ..state, status: "Select a driver to freeze." }, []))
					}
				ExportCsv(path) => {
					Files.write!(path, state.frozen.csv)?
					Ok(({ ..state, status: "Saved ${path.split_last("/").map_ok(|parts| parts.after) ?? path}" }, []))
				}
				ShowStatus(status) => Ok(({ ..state, status }, []))
			}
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
