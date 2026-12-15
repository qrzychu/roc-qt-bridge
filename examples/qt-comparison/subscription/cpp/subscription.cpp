#include "subscription.h"

Subscription::Subscription(QObject *parent) : QObject(parent)
{
    m_pricePerMonth.setBinding([this] {
        const int months = static_cast<int>(m_duration.value());
        // The price of the whole interval is a whole number.
        return double(qRound(discount() * months * basePrice())) / months;
    });
    m_valid.setBinding([this] { return m_country != Country::None && m_age > 12; });
}

double Subscription::discount() const
{
    switch (m_duration) {
    case Duration::Monthly:
        return 1;
    case Duration::Quarterly:
        return 0.9;
    case Duration::Yearly:
        return 0.6;
    }
    Q_UNREACHABLE_RETURN(1);
}

int Subscription::basePrice() const
{
    switch (m_country) {
    case Country::None:
        return 0;
    case Country::Norway:
        return 100;
    case Country::Germany:
    case Country::Finland:
        return 80;
    }
    Q_UNREACHABLE_RETURN(0);
}
