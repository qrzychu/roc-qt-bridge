#include "Clipboard.h"

#include <QClipboard>
#include <QGuiApplication>

namespace {

class Clipboard : public Service
{
public:
    // "read", or `write(text)`.
    void call(const qtvalue::Nodes &request, qtvalue::Builder &answer) override
    {
        size_t pos = 1;
        if (request[0].kind == qtvalue::Tag)
            QGuiApplication::clipboard()->setText(qtvalue::read(request, pos).toString());
        answer.add(qtvalue::Str, QGuiApplication::clipboard()->text());
    }

    void start(quint64 id, const qtvalue::Nodes &, const Reply &reply) override
    {
        QClipboard *clipboard = QGuiApplication::clipboard();
        m_watching.insert(id, QObject::connect(clipboard, &QClipboard::dataChanged, clipboard, [reply, clipboard] {
            reply([&](qtvalue::Builder &answer) { answer.add(qtvalue::Str, clipboard->text()); });
        }));
    }

    void stop(quint64 id) override { QObject::disconnect(m_watching.take(id)); }

private:
    QHash<quint64, QMetaObject::Connection> m_watching;
};

} // namespace

std::unique_ptr<Service> makeClipboard() { return std::make_unique<Clipboard>(); }
