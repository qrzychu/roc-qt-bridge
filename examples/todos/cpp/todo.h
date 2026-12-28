#pragma once

#include <QObject>
#include <QString>
#include <QtQml/qqmlregistration.h>

class Todo : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_UNCREATABLE("Todos are created by MainViewModel")

    Q_PROPERTY(QString title       READ title       WRITE setTitle       NOTIFY titleChanged)
    Q_PROPERTY(QString description READ description WRITE setDescription NOTIFY descriptionChanged)
    Q_PROPERTY(bool    done        READ done        WRITE setDone        NOTIFY doneChanged)

public:
    explicit Todo(const QString &title, QObject *parent = nullptr)
        : QObject(parent), m_title(title) {}

    QString title() const { return m_title; }
    void setTitle(const QString &v)
    {
        if (v == m_title) return;
        m_title = v;
        emit titleChanged();
    }

    QString description() const { return m_description; }
    void setDescription(const QString &v)
    {
        if (v == m_description) return;
        m_description = v;
        emit descriptionChanged();
    }

    bool done() const { return m_done; }
    void setDone(bool v)
    {
        if (v == m_done) return;
        m_done = v;
        emit doneChanged();
    }

signals:
    void titleChanged();
    void descriptionChanged();
    void doneChanged();

private:
    QString m_title;
    QString m_description;
    bool m_done = false;
};
