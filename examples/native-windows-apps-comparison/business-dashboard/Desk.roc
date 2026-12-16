import Harbourline
import Ledger

## What the window says about a quarter: texts, and the numbers of its charts.
## The wording follows the original's src/Operations.roc and src/Outlook.roc.
Desk := [].{
	## Basis points: 9536 is 95.36%.
	percent : I32 -> Str
	percent = |rate| {
		size = rate.abs()
		rest = size % 100
		sign = if rate < 0 { "−" } else { "" }
		"${sign}${(size // 100).to_str()}.${if rest < 10 { "0" } else { "" }}${rest.to_str()}%"
	}

	money : I32 -> Str
	money = |amount| Ledger.money(amount.to_i64())

	## With commas between thousands.
	number : I32 -> Str
	number = |value| Ledger.group_digits(value.to_i64())

	project_name : Str -> Str
	project_name = |key| initiative(key).map_ok(|i| i.name) ?? "No purchase"

	scenario_label : Harbourline.Game -> Str
	scenario_label = |game| {
		closed = game.history.len()
		"Scenario ${game.seed.to_str()}  ·  ${closed.to_str()} ${if closed == 1 { "week" } else { "weeks" }} closed"
	}

	metrics : Harbourline.Report -> List({ name : Str, value : Str, note : Str })
	metrics = |r| [
		{ name: "Service level", value: Desk.percent(r.service), note: "${Desk.number(r.delivered)} of ${Desk.number(r.demand)} pallets delivered" },
		{ name: "Operating margin", value: Desk.percent(r.margin), note: "${Desk.money(r.profit)} profit on ${Desk.money(r.revenue)} revenue" },
		{ name: "Spoilage", value: "${Desk.number(r.losses)} pallets", note: "${Desk.money(r.write_off)} written off" },
		{ name: "Service risk", value: Desk.percent(r.risk), note: "${(r.risk // 250).to_str()} of 40 scenarios miss 95% service" },
	]

	## One point per week: what was ordered in closed weeks, what is booked in
	## the others, where demand ends up in 8 of 10 scenarios.
	weeks : Harbourline.Game, List(Harbourline.Band) -> List({ week : I32, closed : Bool, demand : I32, low : I32, high : I32 })
	weeks = |game, outlook|
		game.history.map(|r| { week: r.week, closed: Bool.True, demand: r.demand, low: r.demand, high: r.demand })
			.concat(outlook.map(|b| { week: b.week, closed: Bool.False, demand: b.demand, low: b.low, high: b.high }))

	## About the week that was clicked, or else about the forecast.
	week_note : Harbourline.Game, Harbourline.Report, List(Harbourline.Band), I32 -> Str
	week_note = |game, report, outlook, week|
		match (game.history.find_first(|r| r.week == week), outlook.find_first(|b| b.week == week)) {
			(Ok(r), _) => "Week ${r.week.to_str()} actual    ${Desk.number(r.demand)} ordered   ·   ${Desk.number(r.delivered)} delivered   ·   ${Desk.money(r.profit)} profit"
			(_, Ok(b)) => "Week ${b.week.to_str()}    ${Desk.number(b.demand)} booked   ·   P10–P90    ${Desk.number(b.low)}–${Desk.number(b.high)} pallets"
			_ => "40 scenarios    ·    P10–P90    ${Desk.number(report.low)}–${Desk.number(report.high)} pallets   ·   SD ${Desk.number(report.deviation)}"
		}

	depots : Harbourline.Report -> List({ key : Str, name : Str, demand : I32, delivered : I32, capacity : I32, service : Str, met : Bool })
	depots = |report|
		report.routes.map(
			|r| {
				key: r.key,
				name: r.name,
				demand: r.demand,
				delivered: r.delivered,
				capacity: r.capacity,
				service: Desk.percent(r.service),
				met: r.service >= Harbourline.service_target,
			},
		)

	depot_note : Harbourline.Report, Str -> Str
	depot_note = |report, key|
		match report.routes.find_first(|r| r.key == key) {
			Ok(r) => "${r.lane}    ·    ${Desk.number(r.capacity)} spaces    ·    ${Desk.number(r.losses)} lost    ·    ${Desk.money(r.profit)} profit"
			Err(_) => ""
		}

	response_note : Str -> Str
	response_note = |response|
		match response {
			"reroute" => "Halve lost capacity and spoilage from the incident."
			"expedite" => "Avoid both incident losses this week."
			_ => "Accept the disruption without extra operating expense."
		}

	## The projects that can still be bought; after the last week also the one
	## bought in it, which the plan still names.
	projects : Harbourline.Game -> List({ key : Str, label : Str })
	projects = |game| {
		last = game.history.last().map_ok(|r| r.plan.project) ?? "none"
		open = Harbourline.initiatives.keep_if(|i| !game.funded.contains(i.key) or (game.finished and last == i.key))
		[{ key: "none", label: "Hold capital" }].concat(open.map(|i| { key: i.key, label: "${i.name}  ·  ${Desk.money(i.cost)}" }))
	}

	project_note : Str -> Str
	project_note = |key| initiative(key).map_ok(|i| i.effect) ?? "Invest once for benefits from this week through quarter end."

	## Once the quarter is over nothing is spent, though the plan still names
	## the last purchase.
	capital_after : Harbourline.Game, Harbourline.Report -> Str
	capital_after = |game, report| {
		spend = if game.finished { 0 } else { report.spend }
		"Capital after close    ${Desk.money(game.budget - spend)}"
	}

	## Why the plan can't go ahead, or nothing.
	problem : Harbourline.Report -> Str
	problem = |report|
		match report.approval {
			Approved => ""
			Rejected(InvalidShifts) => "Choose between zero and three extra shifts."
			Rejected(InvalidPriority) => "Choose a dispatch priority."
			Rejected(InvalidResponse) => "Choose an incident response."
			Rejected(UnknownProject) => "Choose an available initiative."
			Rejected(AlreadyFunded(name)) => "${name} is already funded."
			Rejected(OverBudget(name)) => "${name} exceeds the remaining capital budget."
		}

	## The three targets. `met` is whether they are so far, which a week in
	## which nothing happened yet can't say.
	goals : Harbourline.Game -> List({ name : Str, value : Str, target : Str, met : Bool, known : Bool })
	goals = |game| {
		known = !game.history.is_empty()
		[
			{ name: "Service", value: Desk.percent(game.service), target: "at least 95%", met: game.service >= Harbourline.service_target, known },
			{ name: "Margin", value: Desk.percent(game.margin), target: "at least 14%", met: game.margin >= Harbourline.margin_target, known },
			{ name: "Lost pallets", value: Desk.number(game.losses), target: "at most 145", met: game.losses <= Harbourline.loss_limit, known },
		]
	}

	quarter_title : Harbourline.Game -> Str
	quarter_title = |game| if game.won { "Quarter won" } else if game.finished { "Quarter closed · targets missed" } else { "Quarter targets" }

	to_date : Harbourline.Game -> Str
	to_date = |game|
		if game.history.is_empty() {
			"Targets   95% service   ·   14% margin   ·   ≤145 lost"
		} else {
			"To date    ${Desk.percent(game.service)} service   ·   ${Desk.percent(game.margin)} margin   ·   ${game.losses.to_str()} lost"
		}

	closed_weeks : Harbourline.Game -> List({ week : I32, incident : Str, demand : Str, delivered : Str, service : Str, margin : Str, losses : Str, profit : Str, capital : Str })
	closed_weeks = |game|
		game.history.map(
			|r| {
				week: r.week,
				incident: r.incident,
				demand: Desk.number(r.demand),
				delivered: Desk.number(r.delivered),
				service: Desk.percent(r.service),
				margin: Desk.percent(r.margin),
				losses: Desk.number(r.losses),
				profit: Desk.money(r.profit),
				capital: Desk.money(r.spend),
			},
		)

	## The closed week that was clicked, or else the last one.
	review : Harbourline.Game, I32 -> { week : I32, title : Str, detail : Str, choices : Str, result : Str }
	review = |game, week|
		match game.history.last() {
			Ok(last) => week_review(game.history.find_first(|r| r.week == week) ?? last)
			Err(_) => { week: 0, title: "", detail: "", choices: "", result: "" }
		}
}

initiative : Str -> Try(Harbourline.Initiative, [NotFound])
initiative = |key| Harbourline.initiatives.find_first(|i| i.key == key)

week_review : Harbourline.Report -> { week : I32, title : Str, detail : Str, choices : Str, result : Str }
week_review = |r| {
	week: r.week,
	title: "Week ${r.week.to_str()}   ·   ${r.incident}",
	detail: r.detail,
	choices: "Priority ${r.plan.priority}    ·    Response ${r.plan.response}    ·    ${r.plan.overtime.to_str()} extra shifts    ·    ${Desk.project_name(r.plan.project)}",
	result: "Revenue ${Desk.money(r.revenue)}    ·    Operating costs ${Desk.money(r.cost)}    ·    Profit ${Desk.money(r.profit)}    ·    Service risk at close ${Desk.percent(r.risk)}",
}

expect [9536, 10000, 1604, -250, 5].map(Desk.percent) == ["95.36%", "100.00%", "16.04%", "−2.50%", "0.05%"]
expect Desk.number(1025) == "1,025"

# A new quarter shows 13 booked weeks; a closed one takes the place of its forecast.
expect {
	game = Harbourline.start(2026)
	next = Harbourline.advance(game, Harbourline.default_plan)
	before = Desk.weeks(game, Harbourline.outlook(game))
	after = Desk.weeks(next, Harbourline.outlook(next))
	closed = |points| points.keep_if(|p| p.closed).len()
	before.len() == 13 and closed(before) == 0 and after.len() == 13 and closed(after) == 1 and after.map(|p| p.week) == before.map(|p| p.week)
}

# What was bought isn't offered again.
expect {
	next = Harbourline.advance(Harbourline.start(2026), { ..Harbourline.default_plan, project: "fleet" })
	Desk.projects(next).map(|p| p.key) == ["none", "chillers", "routing", "standby"]
}

expect Desk.scenario_label(Harbourline.start(2026)) == "Scenario 2026  ·  0 weeks closed"
expect Desk.scenario_label(Harbourline.advance(Harbourline.start(2026), Harbourline.default_plan)) == "Scenario 2026  ·  1 week closed"

# The log shows the week that was clicked, or else the last one.
expect {
	one = Harbourline.advance(Harbourline.start(2026), Harbourline.default_plan)
	two = Harbourline.advance(one, Harbourline.default_plan)
	[0, 1, 2, 9].map(|week| Desk.review(two, week).week) == [2, 1, 2, 2] and Desk.review(Harbourline.start(2026), 1).title == ""
}
