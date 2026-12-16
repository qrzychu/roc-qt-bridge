# Subscription

The price of a subscription follows from the country, the interval and the age.

**Original:** Qt's bindable properties example
([page](https://doc.qt.io/qt-6/qtcore-bindableproperties-example.html),
[source](https://github.com/qt/qtbase/tree/6.8/examples/corelib/bindableproperties)).
Its window is Qt Widgets, so the C++ here (`cpp/`) is written for this comparison: the same rules
and the same technique, bindable properties, behind QML.

| | Logic | QML |
| --- | --- | --- |
| C++ | 84 lines | 55 |
| Roc | 56 lines | 54 |

Both versions pass `tests/subscription.scm`.

## Keeping the price right

C++ states each rule once, and Qt finds out what it depends on:

```cpp
m_valid.setBinding([this] { return m_country != Country::None && m_age > 12; });
```

In Roc a rule is a function of the state, and the platform compares the results:

```roc
is_valid = |{ country, age, .. }| country != NoCountry and age > 12
```

## To be fair

- **The rules are equally clear.** Qt finds out by itself what a rule depends on, and recalculates
  only that. Roc calculates every prop after every message, which doesn't matter for a price. For
  something slow there is `with_computed`, where you list what it depends on:

  ```roc
  .with_computed(
  	|{ country, duration, .. }| (country, duration),
  	|_model, (country, duration)| { price_per_month: discount(duration) * base_price(country) },
  )
  ```
- What C++ adds is around the rules: each property is declared four times (`Q_PROPERTY`, the
  signal, the accessor, the member).
- The C++ QML compares with real enum values (`Subscription.Norway`), where ours compares with
  text (`"Norway"`). A typo in that text isn't caught before the app runs.
- A new interval without a discount is a compile error in Roc, and a compiler warning at best in
  C++.
- The currency is formatted in QML in both. Roc itself has nothing like `QLocale`.

## Running it

    roc cli/roc-qt.roc -- dev examples/qt-comparison/subscription
    roc cli/roc-qt.roc -- package examples/qt-comparison/subscription

`package` makes `examples\qt-comparison\subscription\build\package\subscription\`, a folder that runs on a Windows computer
without Qt; see [the main README](../../../README.md#giving-an-app-to-someone-package).
