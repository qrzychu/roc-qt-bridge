#include "calculator.h"

#include <cmath>

constexpr int MaxDigits = 15;

void Calculator::digit(int digit)
{
    // Zeros in front of a number don't count.
    if (!m_typing)
        setDisplay(QString::number(digit), digit != 0);
    else if (m_display.size() < MaxDigits)
        setDisplay(m_display + QString::number(digit), true);
}

void Calculator::point()
{
    if (!m_typing)
        setDisplay(QStringLiteral("0."), true);
    else if (!m_display.contains('.'))
        setDisplay(m_display + '.', true);
}

void Calculator::changeSign()
{
    if (operand() > 0)
        setDisplay('-' + m_display, m_typing);
    else if (m_display.startsWith('-'))
        setDisplay(m_display.mid(1), m_typing);
}

void Calculator::backspace()
{
    if (!m_typing)
        return;
    const QString shorter = m_display.chopped(1);
    if (shorter.isEmpty() || shorter == '-')
        setDisplay(QStringLiteral("0"), false);
    else
        setDisplay(shorter, true);
}

void Calculator::clear()
{
    if (m_typing)
        setDisplay(QStringLiteral("0"), false);
}

void Calculator::clearAll()
{
    m_sum.reset();
    m_product.reset();
    setDisplay(QStringLiteral("0"), false);
}

// Nothing if there is no result. Without a pending operation it is `right`.
std::optional<double> Calculator::calculate(const std::optional<Pending> &pending, double right)
{
    if (!pending)
        return right;
    switch (pending->op) {
    case Operator::Plus:
        return pending->left + right;
    case Operator::Minus:
        return pending->left - right;
    case Operator::Times:
        return pending->left * right;
    case Operator::Divide:
        if (right == 0)
            return std::nullopt;
        return pending->left / right;
    }
    Q_UNREACHABLE_RETURN(std::nullopt);
}

// Everything that waits, worked out with the display as the last number.
std::optional<double> Calculator::total() const
{
    const std::optional<double> product = calculate(m_product, operand());
    return product ? calculate(m_sum, *product) : std::nullopt;
}

void Calculator::sumOperator(Operator op)
{
    const std::optional<double> result = total();
    showResult(result);
    if (result) {
        m_product.reset();
        m_sum = Pending{*result, op};
    }
}

void Calculator::productOperator(Operator op)
{
    const std::optional<double> result = calculate(m_product, operand());
    showResult(result);
    if (result)
        m_product = Pending{*result, op};
}

void Calculator::equals()
{
    const std::optional<double> result = total();
    m_sum.reset();
    m_product.reset();
    showResult(result);
}

void Calculator::squareRoot()
{
    const double value = operand();
    showResult(value < 0 ? std::nullopt : std::optional(std::sqrt(value)));
}

void Calculator::square() { showResult(operand() * operand()); }

void Calculator::reciprocal()
{
    const double value = operand();
    showResult(value == 0 ? std::nullopt : std::optional(1 / value));
}

void Calculator::setMemory()
{
    equals();
    m_memory = operand();
}

void Calculator::addToMemory()
{
    equals();
    m_memory += operand();
}

void Calculator::setDisplay(const QString &text, bool typing)
{
    m_typing = typing;
    if (m_display == text)
        return;
    m_display = text;
    emit displayChanged();
}

// Show a result, or `####` and start over if there is none.
void Calculator::showResult(std::optional<double> result)
{
    if (!result)
        clearAll();
    setDisplay(result ? QString::number(*result, 'g', MaxDigits) : QStringLiteral("####"), false);
}
