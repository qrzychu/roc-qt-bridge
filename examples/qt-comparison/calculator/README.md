# Calculator

Qt's [calculator example](https://doc.qt.io/qt-6/qtwidgets-widgets-calculator-example.html):
a pocket calculator where `1 + 2 × 3` is 7.

The 343 lines of C++ include about 80 that create and lay out the buttons, so compare them
with Roc and QML together: 117 + 55.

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

## The numbers

| Keys | C++ | Roc |
| --- | --- | --- |
| `.1 + .2 - .3 =` | `5.55112e-17` | `0` |
| `1234567 =` | `1.23457e+06` | `1234567` |
| then `- 1234567 =` | `3` | `0` |
| `5 = 0 7` | `07` | `7` |
| `1 ÷ 3 × 3 =` | `1` | `0.999999999999999999` |
| fifteen 9s, squared | `1e+30` | `####` |

**The last two are better in C++.** Doubles round a third back to 1, and reach far larger
numbers. A Roc `Dec` ends at about 1.7 × 10²⁰ and stops the program past that, so `checked`
in `main.roc` has to ask first. That is easy to forget.

**Rows two and three are the display, not the doubles:** `QString::number(x)` shows six
digits, and the calculator reads its own display back. `QString::number(x, 'g', 15)` fixes
them. The first row stays wrong even then.

## To be fair

- The C++ is old widgets code. `std::variant` and `enum class` come close to the Roc types.
- Simple slots such as `pointClicked` are as clear in C++.
- The Roc tests press keys on a plain value, without a window. The C++ class can only be
  tested through its buttons.
