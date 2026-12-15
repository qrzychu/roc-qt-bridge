# Subscription

Qt's [bindable properties example](https://doc.qt.io/qt-6/qtcore-bindableproperties-example.html):
the price of a subscription follows from the country, the interval and the age.

Qt wrote it twice to show what bindable properties are good for, so this is a three-way
comparison. Each version ends up with a price and a validity that are always right.

| | Lines |
| --- | --- |
| C++ with signals and slots (`original/subscription`) | 179 |
| C++ with bindable properties (`original/bindablesubscription`) | 148 |
| Roc | 55 |

The C++ counts leave out the window (a 280-line `.ui` file); ours is 54 lines of QML.

## Keeping the price right

**Signals and slots.** Every setter compares, assigns and emits, and `main.cpp` connects each
change to each calculation that needs it. Qt's own page on the example says what can go wrong:
forgetting one of those.

```cpp
QObject::connect(&user, &User::countryChanged, &subscription, [&] {
    subscription.calculatePrice();
    subscription.updateValidity();
});
```

**Bindable properties.** The rule is written once, and Qt finds out what it depends on:

```cpp
m_isValid.setBinding([this] {
    return m_user->country() != BindableUser::Country::AnyCountry && m_user->age() > 12;
});
```

**Roc.** The rule is a function of the state, and the platform compares the results:

```roc
is_valid = |model| model.country != NoCountry and model.age > 12
```

## To be fair

- **Bindable properties are about as clear as the Roc.** Qt also recalculates only what
  changed, where Roc calculates every prop after every message. For a price that doesn't
  matter; for something slow it would.
- Roc is shorter mostly because there is nothing around the rule: no accessors, no
  `bindablePrice()`, no deleted copy constructors, no `connect` per button.
- A new interval without a discount is a compile error in Roc. In C++ it is a compiler
  warning at best, and then `Q_UNREACHABLE_RETURN(-1)`.
- The currency is formatted in QML. Roc has nothing like `QLocale`.
