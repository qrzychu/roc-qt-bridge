# Calculator

A pocket calculator where `1 + 2 × 3` is 7, with memory.

**Original:** Qt's calculator example
([page](https://doc.qt.io/qt-6/qtwidgets-widgets-calculator-example.html),
[source](https://github.com/qt/qtbase/tree/6.8/examples/widgets/widgets/calculator)).
It uses Qt Widgets, with the buttons made in C++ too, so it can't be compared with a QML app.
The C++ here (`cpp/`) is written for this comparison: the same buttons and rules, in current C++,
behind the same QML.

| | Logic | QML |
| --- | --- | --- |
| C++ | 188 lines (header 53) | 56 |
| Roc | 114 lines | 55 |

The two QML files differ in one `import`. Both versions pass `tests/calculator.scm`.

## The same shape

The two read side by side: C++'s `calculate`, `total`, `sumOperator`, `productOperator` and
`showResult` are Roc's `calculate`, `total`, `sum_operator`, `product_operator` and `show`.

## What waits for the next number

Both versions keep a waiting operation together with its left side. C++:

```cpp
enum class Operator { Plus, Minus, Times, Divide };
struct Pending { double left; Operator op; };
std::optional<Pending> m_sum;
std::optional<Pending> m_product;
```

Roc:

```roc
sum : [Nothing, Plus(Dec), Minus(Dec), Times(Dec), Divide(Dec)]
product : [Nothing, Plus(Dec), Minus(Dec), Times(Dec), Divide(Dec)]
```

The type isn't written in the code: Roc works it out from the tags the code uses. In both, the sum
could hold a `Times` without a complaint; the code just never puts one there.

## Changing the state

A C++ slot changes the object, so the order matters: `sumOperator` has to calculate before it
clears the product, and `showResult` clears everything on an error before the slot continues.
In Roc a slot gets the old state and returns the new one:

```roc
sum_operator = |model, wait| {
	result = total(model)
	match result {
		Ok(left) => { ..show(model, result), sum: wait(left), product: Nothing }
		Err(_) => show(model, result)
	}
}
```

## To be fair

- **The C++ is easy to read.** `std::optional` gives it the same shape as the Roc. About a third of
  it is the header: the declarations, the property and its signal.
- Simple slots such as `point` are as clear in C++.
- The numbers are `double` in C++ and `Dec` in Roc. That is a choice, not a difference between the
  languages: Roc has `F64` too. `Dec` is why the Roc has `fits`.
- Roc tests the logic directly (`expect press([...]) == "7"`). C++ can too, with Qt Test; that
  needs a project of its own, so it isn't here.

## Running it

    roc cli/roc-qt.roc -- dev examples/qt-comparison/calculator
    roc cli/roc-qt.roc -- package examples/qt-comparison/calculator

`package` makes `examples\qt-comparison\calculator\build\package\calculator\`, a folder that runs on a Windows computer
without Qt; see [the main README](../../../README.md#giving-an-app-to-someone-package).
