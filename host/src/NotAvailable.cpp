// Devices and Pty where they aren't written yet, which is everywhere but on
// Windows. An app gets the answer it gets when one fails.

#include "Devices.h"
#include "Pty.h"

#include <QSysInfo>

namespace {

QString notAvailable(const char *what)
{
    return QString("%1 not available on %2 yet").arg(QLatin1String(what), QSysInfo::kernelType() == "linux" ? "Linux" : "this system");
}

class NoDevices : public Service
{
public:
    void start(quint64 id, const qtvalue::Nodes &request, const Reply &reply) override
    {
        // "Watch": a list of devices has no place for an error.
        if (qtvalue::kind(request[0]) == qtvalue::Str) {
            qWarning("roc-qt: %s", qPrintable(notAvailable("Devices: serial ports and HID devices are")));
            reply([](qtvalue::Builder &answer) {
                answer.add(qtvalue::List);
                answer.add(qtvalue::End);
            });
            return;
        }
        m_opened.insert(id, reply);
        fail(reply);
    }
    // Each command gets an answer.
    void tell(quint64 id, const qtvalue::Nodes &) override
    {
        if (const auto opened = m_opened.constFind(id); opened != m_opened.cend())
            fail(*opened);
    }
    void stop(quint64 id) override { m_opened.remove(id); }

private:
    static void fail(const Reply &reply)
    {
        reply([](qtvalue::Builder &answer) {
            answer.tag("Failed", 1);
            answer.tag("Other", 1);
            answer.add(qtvalue::Str, notAvailable("serial ports and HID devices are"));
        });
    }
    QHash<quint64, Reply> m_opened;
};

class NoPty : public Service
{
public:
    void start(quint64, const qtvalue::Nodes &, const Reply &reply) override
    {
        reply([](qtvalue::Builder &answer) {
            answer.tag("Failed", 1);
            answer.add(qtvalue::Str, notAvailable("programs in a terminal are"));
        });
    }
};

} // namespace

std::unique_ptr<Service> makeDevices() { return std::make_unique<NoDevices>(); }
std::unique_ptr<Service> makePty() { return std::make_unique<NoPty>(); }
