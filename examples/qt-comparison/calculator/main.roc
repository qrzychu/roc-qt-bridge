app [main] { pf: platform "../../../platform/main.roc" }

import pf.QtObject
import pf.QApp

# Qt's calculator example, in Roc. The C++ version is in cpp/; the buttons do the
# same; the numbers are decimals instead of doubles.

calculator = QtObject.address(Calculator)

## `1 + 2 × 3`: the sum waits while the product is worked out. An operation that
## waits for its right side carries its left side.
# Model : { display : Str, typing : Bool, sum : Pending, product : Pending, memory : Dec }
# Pending : [Nothing, Plus(Dec), Minus(Dec), Times(Dec), Divide(Dec)]

initial = { display: "0", typing: Bool.False, sum: Nothing, product: Nothing, memory: 0.Dec }

max_digits = 15

## The number on the display; `####` counts as 0, as in the original.
operand = |model| Dec.from_str(model.display) ?? 0

## A Dec holds about 1.7e20, and Roc stops the program past that. A sum is checked
## with `plus_try`; a product or a quotient is estimated with F64 first.
fits = |estimate| estimate.abs() < 1.7e20

## An error if there is no result. Without a waiting operation it is `right`.
calculate = |pending, right|
	match pending {
		Nothing => Ok(right)
		Plus(left) => Dec.plus_try(left, right)
		Minus(left) => Dec.minus_try(left, right)
		Times(left) => if fits(left.to_f64() * right.to_f64()) { Ok(left * right) } else { Err(Overflow) }
		Divide(left) =>
			if right == 0 {
				Err(DivByZero)
			} else if fits(left.to_f64() / right.to_f64()) {
				Ok(left / right)
			} else {
				Err(Overflow)
			}
	}

## Everything that waits, worked out with the display as the last number.
total = |model| calculate(model.sum, calculate(model.product, operand(model))?)

## Show a result, or `####` and start over if there is none. The memory stays.
show = |model, result|
	match result {
		Ok(value) => { ..model, display: value.to_str().drop_suffix(".0"), typing: Bool.False }
		Err(_) => { ..initial, memory: model.memory, display: "####" }
	}

## `+` or `-`: everything is worked out, and waits as the left side.
sum_operator = |model, wait| {
	result = total(model)
	match result {
		Ok(left) => { ..show(model, result), sum: wait(left), product: Nothing }
		Err(_) => show(model, result)
	}
}

## `×` or `÷`: only the product is worked out; the sum goes on waiting.
product_operator = |model, wait| {
	result = calculate(model.product, operand(model))
	match result {
		Ok(left) => { ..show(model, result), product: wait(left) }
		Err(_) => show(model, result)
	}
}

update = |model, key| {
	value = operand(model)
	match key {
		Digit(digit) =>
			if !model.typing {
				# Zeros in front of a number don't count.
				{ ..model, display: digit.to_str(), typing: digit != 0.U64 }
			} else if model.display.to_utf8().len() >= max_digits {
				model
			} else {
				{ ..model, display: "${model.display}${digit.to_str()}" }
			}
		Point =>
			if !model.typing {
				{ ..model, display: "0.", typing: Bool.True }
			} else if model.display.contains(".") {
				model
			} else {
				{ ..model, display: "${model.display}." }
			}
		Backspace => {
			shorter = Str.from_utf8(model.display.to_utf8().drop_last(1)) ?? ""
			if !model.typing {
				model
			} else if shorter.is_empty() or shorter == "-" {
				show(model, Ok(0))
			} else {
				{ ..model, display: shorter }
			}
		}
		# On the text, so that typing can go on after it.
		ChangeSign =>
			if value > 0 {
				{ ..model, display: "-${model.display}" }
			} else {
				{ ..model, display: model.display.drop_prefix("-") }
			}
		Clear => if model.typing { show(model, Ok(0)) } else { model }
		ClearAll => { ..initial, memory: model.memory }

		Plus => sum_operator(model, |left| Plus(left))
		Minus => sum_operator(model, |left| Minus(left))
		Times => product_operator(model, |left| Times(left))
		Divide => product_operator(model, |left| Divide(left))
		Equals => show({ ..model, sum: Nothing, product: Nothing }, total(model))

		SquareRoot => show(model, value.sqrt_try())
		Square => show(model, calculate(Times(value), value))
		Reciprocal => show(model, calculate(Divide(1), value))

		ClearMemory => { ..model, memory: 0 }
		ReadMemory => show(model, Ok(model.memory))
		# Both press `=` first, and take what it shows.
		SetMemory => {
			shown = update(model, Equals)
			{ ..shown, memory: operand(shown) }
		}
		AddToMemory => {
			shown = update(model, Equals)
			{ ..shown, memory: shown.memory.plus_try(operand(shown)) ?? shown.memory }
		}
	}
}

qt_calculator = QtObject.create(calculator, "/calculator")
	.with_public_props(|model| { display: model.display })
	.with_slots(|{ state, .. }, key| Ok((update(state, key), [])))

main = |{}|
	QApp.new({})
		.register(qt_calculator.init(QtSingleton(initial)))
		.load_qml("qml/Main.qml")
		.handle_errors(
			|{ logger, .. }, err|
				match err {
					BadMessage(text) => logger.log_error!("bad message ${text}")
				},
		)
		.run()

## Press keys on a new calculator and read the display.
press = |keys| keys.fold(initial, update).display

expect press([Digit(1), Plus, Digit(2), Times, Digit(3), Equals]) == "7"
expect press([Digit(1), Digit(0), Minus, Digit(4), Minus, Digit(3), Equals]) == "3"
expect press([Point, Digit(1), Plus, Point, Digit(2), Minus, Point, Digit(3), Equals]) == "0"

# A third has no end in decimals.
expect press([Digit(1), Divide, Digit(3), Times, Digit(3), Equals]) == "0.999999999999999999"

expect press([Digit(5), Divide, Digit(0), Equals]) == "####"
expect press([Digit(4), ChangeSign, SquareRoot]) == "####"
expect press([Digit(9), SquareRoot]) == "3"
expect press([Digit(4), Reciprocal]) == "0.25"
expect press([Digit(0), Reciprocal]) == "####"

# Too large: an error, not a crash.
expect {
	nines = List.repeat(Digit(9), 15)
	press(nines.concat([Times]).concat(nines).concat([Equals])) == "####"
	and press(nines.concat([Square])) == "####"
}

# A sum can be too large as well, and then the memory keeps what it had.
expect {
	large = List.repeat(Digit(9), 15).concat([Times, Digit(1), Digit(0), Digit(0), Digit(0), Digit(0), Digit(0), SetMemory])
	press(large.concat([Plus, ReadMemory, Equals])) == "####"
	and press(large.concat([AddToMemory, ReadMemory])) == "99999999999999900000"
}

expect press([Digit(0), Digit(0), Digit(7)]) == "7"
expect press([Digit(1), Digit(2), Backspace, Backspace]) == "0"
expect press([Digit(2), SetMemory, Digit(3), AddToMemory, ClearAll, ReadMemory]) == "5"
