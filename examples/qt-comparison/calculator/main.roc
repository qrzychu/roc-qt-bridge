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

## A Dec holds about 170 quintillion, and Roc stops the program past that, so
## ask first whether a result fits.
# checked : F64, ({} -> Dec) -> Try(Dec, [Overflow, ..])
checked = |estimate, calculate| if estimate.abs() < 1.7e20 { Ok(calculate({})) } else { Err(Overflow) }

multiply = |a, b| checked(a.to_f64() * b.to_f64(), |{}| a * b)

divide = |a, b|
	if b == 0.Dec {
		Err(DivByZero)
	} else {
		checked(a.to_f64() / b.to_f64(), |{}| a / b)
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
		Plus(left) => checked(left.to_f64() + right.to_f64(), |{}| left + right)
		Minus(left) => checked(left.to_f64() - right.to_f64(), |{}| left - right)
	}

## Everything that waits, worked out with `right` as the last number.
total = |model, right|
	match finish_product(model.product, right) {
		Ok(product) => finish_sum(model.sum, product)
		Err(problem) => Err(problem)
	}

# number : Dec -> Str
number = |value| value.to_str().drop_suffix(".0")

## What the display says; `####` counts as 0, as in the original.
# operand : Model -> Dec
operand = |model| Dec.from_str(model.display) ?? 0

show = |model, value| { ..model, display: number(value), typing: Bool.False }

## Show a result, or `####` and start over if there is none.
show_result = |model, result|
	match result {
		Ok(value) => show(model, value)
		Err(_) => { ..initial, memory: model.memory, display: "####" }
	}

## An operator was pressed: show what is worked out so far, and let `wait` say
## what waits for the next number.
then_wait = |model, result, wait|
	match result {
		Ok(value) => wait(show(model, value), value)
		Err(_) => show_result(model, result)
	}

equals = |model| show_result({ ..model, sum: NoSum, product: NoProduct }, total(model, operand(model)))

plus = |model, wait| then_wait(model, total(model, operand(model)), |next, value| { ..next, product: NoProduct, sum: wait(value) })

times = |model, wait| then_wait(model, finish_product(model.product, operand(model)), |next, value| { ..next, product: wait(value) })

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
				{ ..model, display: "0", typing: Bool.False }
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
		Clear => if model.typing { { ..model, display: "0", typing: Bool.False } } else { model }
		ClearAll => { ..initial, memory: model.memory }

		Plus => plus(model, |left| Plus(left))
		Minus => plus(model, |left| Minus(left))
		Times => times(model, |left| Times(left))
		Divide => times(model, |left| Divide(left))
		Equals => equals(model)

		SquareRoot => show_result(model, value.sqrt_try())
		Square => show_result(model, multiply(value, value))
		Reciprocal => show_result(model, divide(1, value))

		ClearMemory => { ..model, memory: 0 }
		ReadMemory => show(model, model.memory)
		SetMemory => remember(equals(model), |_, shown| Ok(shown))
		AddToMemory => remember(equals(model), |memory, shown| finish_sum(Plus(memory), shown))
	}
}

remember = |model, combine|
	match combine(model.memory, operand(model)) {
		Ok(memory) => { ..model, memory }
		Err(_) => model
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

# Doubles say 5.55112e-17 here.
expect press([Point, Digit(1), Plus, Point, Digit(2), Minus, Point, Digit(3), Equals]) == "0"

# Doubles say 1 here: a third has no end in decimals either.
expect press([Digit(1), Divide, Digit(3), Times, Digit(3), Equals]) == "0.999999999999999999"

expect press([Digit(5), Divide, Digit(0), Equals]) == "####"
expect press([Digit(4), ChangeSign, SquareRoot]) == "####"
expect press([Digit(9), SquareRoot]) == "3"

# Too large: an error, not a crash.
expect {
	nines = List.repeat(Digit(9), 15)
	press(nines.concat([Times]).concat(nines).concat([Equals])) == "####"
}

expect press([Digit(0), Digit(0), Digit(7)]) == "7"
expect press([Digit(1), Digit(2), Backspace, Backspace]) == "0"
expect press([Digit(2), SetMemory, Digit(3), AddToMemory, ClearAll, ReadMemory]) == "5"
