// The entry point of an app built with `roc build`: the Roc app is linked in.

#include <QGuiApplication>
#include <QQmlApplicationEngine>

#include "Host.h"
#include "PackageCheck.h"

int main(int argc, char **argv)
{
    if (argc > 1 && qstrcmp(argv[1], "--roc-qt-check") == 0)
        return packageCheck(argc, argv);
    QGuiApplication app(argc, argv);
    QQmlApplicationEngine engine;
    Host host(engine);
    if (!host.start(staticApp()))
        return 1;
    return app.exec();
}
