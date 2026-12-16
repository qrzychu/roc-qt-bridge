app [main] { pf: platform "../../../platform/main.roc" }

import pf.QtObject
import pf.QApp

# Qt's calculator example, in Roc. The C++ version is in cpp/; the buttons do the
# same; the numbers are decimals instead of doubles.

calculator = QtObject.address(Calculator)

## `1 + 2 × 3`: the sum waits while the product is worked out. An operation that
## waits for its right side carries its left side, so neither can be there
## without the other.
# Model : {
# 	display : Str,
# 	typing : Bool,
# 	sum : [NoSum, Plus(Dec), Minus(Dec)],
# 	product : [NoProduct, Times(Dec), Divide(Dec)],
# 	memory : Dec,
# }

# initial : Model
initial = { display: "0", typing: Bool.False, sum: NoSum, product: NoProduct, memory: 0.Dec }

max_digits = 15

# number : Dec -> Str
number = |value| value.to_str().drop_suffix(".0")

## What the display says; `####` counts as 0, as in the original.
# operand : Model -> Dec
operand = |model| Dec.from_str(model.display) ?? 0

## A Dec holds about 170 quintillion, and Roc stops the program past that. A sum
## can be asked for with `plus_try`; for a product or a quotient, estimate first
## whether it fits.
# fits : F64 -> Bool
fits = |estimate| estimate.abs() < 1.7e20

multiply = |a, b| if fits(a.to_f64() * b.to_f64()) { Ok(a * b) } else { Err(Overflow) }

divide = |a, b|
	if b == 0.Dec {
		Err(DivByZero)
	} else if fits(a.to_f64() / b.to_f64()) {
		Ok(a / b)
	} else {
		Err(Overflow)
	}

finish_product = |pending, right|
	match pending {
		NoProduct => Ok(right)
		Times(left) => multiply(left, right)
		Divide(left) => divide(left, right)
	}

finish_sum = |pending, right|
	match pending {
		NoSum => Ok(right)
		Plus(left) => Dec.plus_try(left, right)
		Minus(left) => Dec.minus_try(left, right)
	}

## Everything that waits, worked out with the display as the last number.
total = |model| {
	product = finish_product(model.product, operand(model))?
	finish_sum(model.sum, product)
}

show = |model, value| { ..model, display: number(value), typing: Bool.False }

## There is no result: `####`, and start over. The memory stays.
failed = |model| { ..initial, memory: model.memory, display: "####" }

show_result = |model, result|
	match result {
		Ok(value) => show(model, value)
		Err(_) => failed(model)
	}

## `+` or `-` was pressed: the total so far is shown, and waits as the left side.
sum_operator = |model, wait|
	match total(model) {
		Ok(left) => { ..show(model, left), sum: wait(left), product: NoProduct }
		Err(_) => failed(model)
	}

## `×` or `÷` was pressed: only the product is worked out; the sum goes on waiting.
product_operator = |model, wait|
	match finish_product(model.product, operand(model)) {
		Ok(left) => { ..show(model, left), product: wait(left) }
		Err(_) => failed(model)
	}

equals = |model| show_result({ ..model, sum: NoSum, product: NoProduct }, total(model))

update = |model, slot| {
	value = operand(model)
	match slot {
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
				show(model, 0)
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
		Clear => if model.typing { show(model, 0) } else { model }
		ClearAll => { ..initial, memory: model.memory }

		Plus => sum_operator(model, |left| Plus(left))
		Minus => sum_operator(model, |left| Minus(left))
		Times => product_operator(model, |left| Times(left))
		Divide => product_operator(model, |left| Divide(left))
		Equals => equals(model)

		SquareRoot => show_result(model, value.sqrt_try())
		Square => show_result(model, multiply(value, value))
		Reciprocal => show_result(model, divide(1, value))

		ClearMemory => { ..model, memory: 0 }
		ReadMemory => show(model, model.memory)
		# Both press `=` first, and take what it shows.
		SetMemory => {
			shown = equals(model)
			{ ..shown, memory: operand(shown) }
		}
		AddToMemory => {
			shown = equals(model)
			{ ..shown, memory: shown.memory.plus_try(operand(shown)) ?? shown.memory }
		}
	}
}

qt_calculator = QtObject.create(calculator, "/calculator")
	.with_public_props(|model| { display: model.display })
	.with_slots(|{ state, .. }, slot| Ok((update(state, slot), [])))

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
press = |slots| slots.fold(initial, update).display

expect press([Digit(1), Plus, Digit(2), Times, Digit(3), Equals]) == "7"
expect press([Digit(1), Digit(0), Minus, Digit(4), Minus, Digit(3), Equals]) == "3"
expect press([Point, Digit(1), Plus, Point, Digit(2), Minus, Point, Digit(3), Equals]) == "0"

# A third has no end in decimals.
expect press([Digit(1), Divide, Digit(3), Times, Digit(3), Equals]) == "0.999999999999999999"

expect press([Digit(5), Divide, Digit(0), Equals]) == "####"
expect press([Digit(4), ChangeSign, SquareRoot]) == "####"
expect press([Digit(9), SquareRoot]) == "3"

# Too large: an error, not a crash.
expect {
	nines = List.repeat(Digit(9), 15)
	press(nines.concat([Times]).concat(nines).concat([Equals])) == "####"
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
