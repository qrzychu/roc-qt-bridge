#include "Translations.h"

#include "Host.h"

#include <QCoreApplication>
#include <QDir>
#include <QFileInfo>
#include <QLibraryInfo>
#include <QLocale>
#include <QQmlEngine>
#include <QTranslator>

namespace {

// Qt's own texts. A text its catalog lacks (English has almost none: it is the
// source) is answered with itself, so the translator that the engine installed
// for the system's language is never asked: an English app on a Polish computer
// says "Cancel", not "Anuluj".
//
// Its catalogs are qtbase (dialog buttons and the like) and qtdeclarative (Qt
// Quick's), not the catalog `qt_<lang>.qm` that loads those and every other
// module's: a package has only these two (`roc-qt package`).
class QtTexts : public QTranslator
{
public:
    void load(const QString &language)
    {
        const QString path = QLibraryInfo::path(QLibraryInfo::TranslationsPath);
        m_base.load(QLocale(language), "qtbase", "_", path);
        m_quick.load(QLocale(language), "qtdeclarative", "_", path);
    }

    QString translate(const char *context, const char *sourceText, const char *disambiguation,
                      int n) const override
    {
        // The app's ids have no context, and are asked here too when the app's
        // translator lacks them: answer those with nothing, as Qt would.
        if (!context || !*context)
            return {};
        for (const QTranslator *catalog : {&m_quick, &m_base})
            if (QString text = catalog->translate(context, sourceText, disambiguation, n); !text.isEmpty())
                return text;
        return QString::fromUtf8(sourceText);
    }

    bool isEmpty() const override { return false; }

private:
    QTranslator m_base, m_quick;
};

struct State
{
    QString language; // as chosen, or the default once QML loaded
    bool chosen = false;
    QTranslator app;
    QtTexts qt;
    bool installed = false;
};

State &state()
{
    static State s;
    return s;
}

QString i18nDir()
{
    const QString qml = Host::instance() ? Host::instance()->qmlFile() : QString();
    return qml.isEmpty() ? QString() : QDir(QFileInfo(qml).absolutePath()).filePath("i18n");
}

bool hasLanguage(const QString &dir, const QString &language)
{
    return !language.isEmpty() && QFileInfo::exists(QDir(dir).filePath("app_" + language + ".qm"));
}

// The system's language if the app has it, else English, else the first one it has.
QString defaultLanguage(const QString &dir)
{
    if (hasLanguage(dir, translations::systemLanguage()))
        return translations::systemLanguage();
    if (hasLanguage(dir, "en"))
        return "en";
    const QStringList files = QDir(dir).entryList({"app_*.qm"}, QDir::Files, QDir::Name);
    return files.isEmpty() ? QString() : files.first().mid(4).chopped(3);
}

// Loads and installs the translators of `s.language`, after any others.
void install(State &s)
{
    if (s.installed) {
        QCoreApplication::removeTranslator(&s.app);
        QCoreApplication::removeTranslator(&s.qt);
        s.installed = false;
    }
    const QString dir = i18nDir();
    if (!s.chosen)
        s.language = defaultLanguage(dir);
    if (s.language.isEmpty())
        return;
    if (!s.app.load("app_" + s.language, dir) && QFileInfo::exists(dir))
        qWarning("roc-qt: the app has no texts in the language '%s' (no app_%s.qm in %s)", qPrintable(s.language),
                 qPrintable(s.language), qPrintable(QDir::toNativeSeparators(dir)));
    s.qt.load(s.language);
    // The last installed is asked first: Qt's texts, then the app's.
    QCoreApplication::installTranslator(&s.qt);
    QCoreApplication::installTranslator(&s.app);
    s.installed = true;
    QLocale::setDefault(QLocale(s.language));
}

class Translations : public Service
{
public:
    // `set(lang)`, answering whether the app has texts in it; or "system".
    void call(const qtvalue::Nodes &request, qtvalue::Builder &answer) override
    {
        if (request.count == 0 || qtvalue::kind(request[0]) != qtvalue::Tag) {
            answer.add(qtvalue::Str, translations::systemLanguage());
            return;
        }
        size_t pos = 1;
        State &s = state();
        s.language = qtvalue::read(request, pos).toString();
        s.chosen = true;
        if (!i18nDir().isEmpty()) {
            install(s);
            if (Host *host = Host::instance())
                host->retranslate(s.language);
        }
        answer.add(qtvalue::Bool, {}, hasLanguage(i18nDir(), s.language));
    }
};

} // namespace

std::unique_ptr<Service> makeTranslations() { return std::make_unique<Translations>(); }

namespace translations {

void prepare(QQmlEngine &engine)
{
    State &s = state();
    install(s);
    if (!s.language.isEmpty())
        engine.setUiLanguage(s.language);
}

void reload()
{
    State &s = state();
    if (i18nDir().isEmpty())
        return;
    install(s); // QTranslator::load replaces what it had
    if (Host *host = Host::instance(); host && !s.language.isEmpty())
        host->retranslate(s.language);
}

QString systemLanguage()
{
    if (qEnvironmentVariableIsSet("ROC_QT_LANGUAGE"))
        return qEnvironmentVariable("ROC_QT_LANGUAGE");
    return QLocale::languageToCode(QLocale::system().language());
}

} // namespace translations
