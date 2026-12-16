#include "WindowFrame.h"

#include <QColor>
#include <QGuiApplication>
#include <QLibrary>
#include <QWindow>

#ifndef Q_OS_WIN
#define __stdcall // nothing is called there, see below
#endif

namespace {

// From dwmapi.h. The library is loaded by name, so that apps don't link to it.
enum Attribute : unsigned long { Corners = 33, BorderColor = 34, TitleColor = 35, TitleTextColor = 36 };
constexpr unsigned SystemColor = 0xFFFFFFFF, NoColor = 0xFFFFFFFE;
using SetAttribute = long(__stdcall *)(void *window, unsigned long attribute, const void *value, unsigned long size);

unsigned colorRef(const QString &text)
{
    if (text == "none")
        return NoColor;
    const QColor color(text);
    return color.isValid() ? unsigned(color.red() | color.green() << 8 | color.blue() << 16) : SystemColor;
}

unsigned cornersOf(const QString &text)
{
    return text == "square" ? 1 : text == "rounded" ? 2 : text == "small" ? 3 : 0;
}

class WindowFrame : public Service
{
public:
    // A list of four texts: title bar, title text, border, corners.
    void call(const qtvalue::Nodes &request, qtvalue::Builder &answer) override
    {
        size_t pos = 0;
        const QVariantList given = qtvalue::read(request, pos).toList();
        answer.add(qtvalue::Bool, {}, 0);
        if (given.size() != 4 || QGuiApplication::platformName() != "windows")
            return;
        const std::pair<Attribute, unsigned> values[] = {{TitleColor, colorRef(given[0].toString())},
                                                         {TitleTextColor, colorRef(given[1].toString())},
                                                         {BorderColor, colorRef(given[2].toString())},
                                                         {Corners, cornersOf(given[3].toString())}};
        const auto set = reinterpret_cast<SetAttribute>(QLibrary::resolve("dwmapi", "DwmSetWindowAttribute"));
        if (!set)
            return;
        // Windows 10 doesn't know these, and answers with an error: no harm.
        for (QWindow *window : QGuiApplication::topLevelWindows())
            if (window->type() == Qt::Window && window->handle())
                for (const auto &[attribute, value] : values)
                    set(reinterpret_cast<void *>(window->winId()), attribute, &value, sizeof value);
    }
};

} // namespace

std::unique_ptr<Service> makeWindowFrame() { return std::make_unique<WindowFrame>(); }
