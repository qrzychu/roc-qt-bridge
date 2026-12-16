import Desk
import Harbourline

## The four projects compared. Follows the committee's part of the original's
## src/Analytics.roc.
Investment := [].{
	Settings : { weight : I32, threshold : I32, filter : Str }

	initial : Investment.Settings
	initial = { weight: 50, threshold: 76, filter: "all" }

	## A score in hundredths of a point: 7950 is 79.5.
	points : I32 -> Str
	points = |score| {
		whole = (score // 100).to_str()
		rest = score % 100
		if rest == 0 {
			whole
		} else if rest % 10 == 0 {
			"${whole}.${(rest // 10).to_str()}"
		} else {
			"${whole}.${if rest < 10 { "0" } else { "" }}${rest.to_str()}"
		}
	}

	summary : Investment.Settings -> Str
	summary = |settings| {
		score = |project| "${Investment.points(Harbourline.score(project, settings.weight))}/100"
		ranked = Harbourline.ranked(settings)
		match ranked {
			[] => "No proposal in this quadrant. Try another threshold."
			[only] => "1 proposal · ${only.name} at ${score(only)}"
			[leader, ..] => "${ranked.len().to_str()} proposals · ${leader.name} leads at ${score(leader)}"
		}
	}

	## The weight 20 points lower and higher, for how much it matters.
	other_weights : Investment.Settings -> { low : I32, high : I32 }
	other_weights = |{ weight, .. }| { low: (weight - 20).max(0), high: (weight + 20).min(100) }

	## The best first. `low_change` and `high_change` are what the score does
	## with the other weights, in points; `per_pallet` is in dollars.
	proposals : Investment.Settings, Harbourline.Game, Harbourline.Plan -> List({ key : Str, name : Str, score : Str, impact : I32, readiness : I32, cost : Str, status : Str, low_change : F64, high_change : F64, per_pallet : F64 })
	proposals = |settings, game, plan| {
		weights = Investment.other_weights(settings)
		Harbourline.ranked(settings).map(
			|p| {
				score = Harbourline.score(p, settings.weight)
				change = |weight| (Harbourline.score(p, weight) - score).to_f64() / 100
				{
					key: p.key,
					name: p.name,
					score: Investment.points(score),
					impact: p.impact,
					readiness: p.readiness,
					cost: Desk.money(p.cost),
					status: status_text(status_of(p, game, plan)),
					low_change: change(weights.low),
					high_change: change(weights.high),
					per_pallet: p.cost.to_f64() / annual_pallets(p.key),
				}
			},
		)
	}

	## About the project that was picked, if it is among those shown.
	picked : Investment.Settings, Harbourline.Game, Harbourline.Plan, Str -> { note : Str, can_add : Bool }
	picked = |settings, game, plan, key|
		match Harbourline.ranked(settings).find_first(|p| p.key == key) {
			Err(_) => { note: "Select a proposal to review its cost and effect.", can_add: Bool.False }
			Ok(p) => {
				status = status_of(p, game, plan)
				{
					note: "${p.name}  ·  ${p.owner}  ·  ${Desk.money(p.cost)}  ·  ${status_text(status)}    ${p.effect}",
					can_add: !game.finished and status == Available,
				}
			}
		}
}

Status : [Funded, InWeeklyPlan, OverBudget, Available]

status_of : Harbourline.Initiative, Harbourline.Game, Harbourline.Plan -> Status
status_of = |project, game, plan|
	if game.funded.contains(project.key) {
		Funded
	} else if plan.project == project.key {
		InWeeklyPlan
	} else if game.budget < project.cost {
		OverBudget
	} else {
		Available
	}

status_text : Status -> Str
status_text = |status|
	match status {
		Funded => "Funded"
		InWeeklyPlan => "In weekly plan"
		OverBudget => "Over budget"
		Available => "Available"
	}

## Pallets a year in the original's pilot study.
annual_pallets : Str -> F64
annual_pallets = |key|
	match key {
		"fleet" => 24000
		"chillers" => 41000
		"routing" => 48000
		_ => 12000
	}

expect [7950, 9190, 8000, 8025, 7505].map(Investment.points) == ["79.5", "91.9", "80", "80.25", "75.05"]

# With more weight on impact, the trailers move ahead.
expect Investment.summary(Investment.initial) == "4 proposals · Cooling retrofit leads at 81.5/100"
expect Investment.summary({ ..Investment.initial, weight: 90 }) == "4 proposals · Refrigerated trailers leads at 91.9/100"

expect {
	game = Harbourline.advance(Harbourline.start(2026), { ..Harbourline.default_plan, project: "fleet" })
	plan = { ..Harbourline.default_plan, project: "routing" }
	states = Investment.proposals(Investment.initial, game, plan).map(|p| (p.key, p.status))
	states == [("chillers", "Over budget"), ("routing", "In weekly plan"), ("fleet", "Funded"), ("standby", "Available")]
		and Investment.picked(Investment.initial, game, plan, "standby").can_add and !Investment.picked(Investment.initial, game, plan, "fleet").can_add
}
