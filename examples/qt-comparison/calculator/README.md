# Calculator

Qt's [calculator example](https://doc.qt.io/qt-6/qtwidgets-widgets-calculator-example.html):
a pocket calculator where `1 + 2 × 3` is 7.

The original uses Qt Widgets: the buttons and their layout are C++ as well, about 80 of its
343 lines. Ours are QML, so compare those 343 lines with Roc and QML together: 117 + 55.
(Qt's own QML calculator, Calqlatr, has its logic in JavaScript.)

## What waits for the next number

In C++, a waiting operator is the text of its button, and its left side is in
another variable:

```cpp
double sumSoFar;
double factorSoFar;
QString pendingAdditiveOperator;
QString pendingMultiplicativeOperator;

bool Calculator::calculate(double rightOperand, const QString &pendingOperator)
{
    if (pendingOperator == tr("+")) {
        sumSoFar += rightOperand;
    } else if (pendingOperator == tr("-")) {
        sumSoFar -= rightOperand;
    } else if (pendingOperator == tr("\303\227")) {
        factorSoFar *= rightOperand;
    } else if (pendingOperator == tr("\303\267")) {
        if (rightOperand == 0.0)
            return false;
        factorSoFar /= rightOperand;
    }
    return true;
}
```

In Roc, a waiting operator carries its left side, so one can't be there without
the other. The compiler checks that every operator is handled:

```roc
finish_product = |pending, right|
	match pending {
		NoProduct => Ok(right)
		Times(left) => multiply(left, right)
		Divide(left) => divide(left, right)
	}
```

`=`, `+` and `-` in C++ each repeat "if a product waits, work it out, or abort; then if a
sum waits, ...", and reset the variables in the right order. In Roc that is one
function, `total`, and a failure is a value that travels up to `show_result`.

## To be fair

- The numbers differ, but that is a choice of type and not of language: the original uses
  `double`, this uses `Dec`. Roc has `F64` too. A `Dec` has a smaller range and stops the
  program past it, which is what `checked` in `main.roc` is for.
- The C++ is old widgets code. `std::variant` and `enum class` come close to the Roc types.
- Simple slots such as `pointClicked` are as clear in C++.
- The Roc tests press keys on a plain value, without a window. The C++ class can only be
  tested through its buttons.
