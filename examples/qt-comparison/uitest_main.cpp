// Runs the UI tests of the Roc versions on the C++ ones (host/src/UiScript.h).
#include <QFont>
#include <QGuiApplication>
#include <QQmlApplicationEngine>

#include "UiScript.h"

int main(int argc, char *argv[])
{
    UiScript::prepare();
    QGuiApplication app(argc, argv);
    QGuiApplication::setFont(QFont("Segoe UI", 9));
    const QStringList arguments = app.arguments();
    if (arguments.size() == 2)
        return UiScript::runAll(arguments[1], {});

    QQmlApplicationEngine engine;
    engine.loadFromModule(QML_MODULE, "Main");
    UiScript test(arguments.value(2), QDir::current());
    return test.start() ? app.exec() : 1;
}
