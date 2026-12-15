#pragma once

#include <QObject>
#include <QtQml/qqmlregistration.h>

#include <optional>

class Calculator : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(QString display READ display NOTIFY displayChanged)

public:
    QString display() const { return m_display; }

public slots:
    void digit(int digit);
    void point();
    void changeSign();
    void backspace();
    void clear();
    void clearAll();

    void plus() { sumOperator(Operator::Plus); }
    void minus() { sumOperator(Operator::Minus); }
    void times() { productOperator(Operator::Times); }
    void divide() { productOperator(Operator::Divide); }
    void equals();

    void squareRoot();
    void square();
    void reciprocal();

    void clearMemory() { m_memory = 0; }
    void readMemory() { showResult(m_memory); }
    void setMemory();
    void addToMemory();

signals:
    void displayChanged();

private:
    enum class Operator { Plus, Minus, Times, Divide };
    // An operation that waits for its right side.
    struct Pending
    {
        double left;
        Operator op;
    };

    static std::optional<double> calculate(const std::optional<Pending> &pending, double right);
    std::optional<double> total() const;
    double operand() const { return m_display.toDouble(); }

    void sumOperator(Operator op);
    void productOperator(Operator op);
    void setDisplay(const QString &text, bool typing);
    void showResult(std::optional<double> result);

    QString m_display = QStringLiteral("0");
    bool m_typing = false;
    std::optional<Pending> m_sum;
    std::optional<Pending> m_product;
    double m_memory = 0;
};
