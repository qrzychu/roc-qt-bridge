#pragma once

#include <QObject>
#include <QObjectBindableProperty>
#include <QtQml/qqmlregistration.h>

class Subscription : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(Country country READ default WRITE default NOTIFY countryChanged BINDABLE bindableCountry)
    Q_PROPERTY(Duration duration READ default WRITE default NOTIFY durationChanged BINDABLE bindableDuration)
    Q_PROPERTY(int age READ default WRITE default NOTIFY ageChanged BINDABLE bindableAge)
    Q_PROPERTY(double pricePerMonth READ default NOTIFY pricePerMonthChanged BINDABLE bindablePricePerMonth)
    Q_PROPERTY(bool valid READ default NOTIFY validChanged BINDABLE bindableValid)

public:
    enum class Country { None, Germany, Finland, Norway };
    Q_ENUM(Country)
    enum class Duration { Monthly = 1, Quarterly = 3, Yearly = 12 };
    Q_ENUM(Duration)

    explicit Subscription(QObject *parent = nullptr);

    QBindable<Country> bindableCountry() { return &m_country; }
    QBindable<Duration> bindableDuration() { return &m_duration; }
    QBindable<int> bindableAge() { return &m_age; }
    QBindable<double> bindablePricePerMonth() const { return &m_pricePerMonth; }
    QBindable<bool> bindableValid() const { return &m_valid; }

signals:
    void countryChanged();
    void durationChanged();
    void ageChanged();
    void pricePerMonthChanged();
    void validChanged();

private:
    double discount() const;
    int basePrice() const;

    Q_OBJECT_BINDABLE_PROPERTY_WITH_ARGS(Subscription, Country, m_country, Country::None, &Subscription::countryChanged)
    Q_OBJECT_BINDABLE_PROPERTY_WITH_ARGS(Subscription, Duration, m_duration, Duration::Monthly,
                                         &Subscription::durationChanged)
    Q_OBJECT_BINDABLE_PROPERTY_WITH_ARGS(Subscription, int, m_age, 0, &Subscription::ageChanged)
    Q_OBJECT_BINDABLE_PROPERTY(Subscription, double, m_pricePerMonth, &Subscription::pricePerMonthChanged)
    Q_OBJECT_BINDABLE_PROPERTY(Subscription, bool, m_valid, &Subscription::validChanged)
};
