app [main] { pf: platform "../../../platform/main.roc" }

import pf.QtObject
import pf.QApp

# Qt's bindable properties example, in Roc: the price of a subscription follows
# from the country, the duration and the age.

subscription = QtObject.address(Subscription)

Model : { country : [NoCountry, Germany, Finland, Norway], duration : [Monthly, Quarterly, Yearly], age : U64 }

# initial : Model
initial = { country: NoCountry, duration: Monthly, age: 0.U64 }

months = |duration|
	match duration {
		Monthly => 1
		Quarterly => 3
		Yearly => 12
	}

discount = |duration|
	match duration {
		Monthly => 1.Dec
		Quarterly => 0.9
		Yearly => 0.6
	}

base_price = |country|
	match country {
		NoCountry => 0.Dec
		Norway => 100
		Germany => 80
		Finland => 80
	}

price = |{ country, duration, .. }| discount(duration) * months(duration) * base_price(country)

price_per_month = |model| price(model) / months(model.duration)

is_valid = |{ country, age, .. }| country != NoCountry and age > 12

## The compiler finds that this reads the country and the duration, so it is not
## calculated again when the age changes.
Costs := [Calc].{
	props : Model -> { price_per_month : Dec }
	props = |model| { price_per_month: price_per_month(model) }
}

qt_subscription = QtObject.create(subscription, "/subscription")
	.with_public_props(
		|model| {
			country: model.country,
			duration: model.duration,
			age: model.age,
			valid: is_valid(model),
		},
	)
	.with_tracked(Costs.Calc)
	.with_slots(
		|{ state, .. }, slot|
			match slot {
				SetCountry(country) => Ok(({ ..state, country }, []))
				SetDuration(duration) => Ok(({ ..state, duration }, []))
				SetAge(age) => Ok(({ ..state, age }, []))
			},
	)

main = |{}|
	QApp.new({})
		.register(qt_subscription.init(QtSingleton(initial)))
		.load_qml("qml/Main.qml")
		.handle_errors(
			|{ logger, .. }, err|
				match err {
					BadMessage(text) => logger.log_error!("bad message ${text}")
				},
		)
		.run()

expect price({ country: Germany, duration: Quarterly }) == 216
expect price({ country: Norway, duration: Yearly }) == 720
expect price(initial) == 0
expect price_per_month({ country: Norway, duration: Yearly }) == 60
expect is_valid({ country: Norway, age: 13 })
expect !is_valid({ country: Norway, age: 12 })
expect !is_valid({ country: NoCountry, age: 40 })
