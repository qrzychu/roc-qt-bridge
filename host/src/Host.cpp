#include "Host.h"

#include <QCoreApplication>
#include <QDirIterator>
#include <QFile>
#include <QFileInfo>
#include <QGuiApplication>
#include <QHash>
#include <QJSEngine>
#include <QJSValue>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QQmlApplicationEngine>
#include <QQmlComponent>
#include <QQmlContext>
#include <QQmlAbstractUrlInterceptor>
#include <QQmlError>
#include <QPointer>
#include <QResource>
#include <QSqlError>
#include <QSqlQuery>
#include <QStandardPaths>
#include <QTimer>
#include <QUrl>
#include <QWindow>

#include <algorithm>

#include "Drawing.h"
#include "QmlTypes.h"
#include "QtValue.h"
#include "RocListModel.h"
#include "RowType.h"
#include "Service.h"
#include "Sqlite.h"
#include "Translations.h"
#include "roc_rt.h"

#ifdef Q_OS_WIN
#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#include <windows.h>
#endif

namespace {

Host *g_host = nullptr;

using OwnedNodes = std::vector<qtvalue::OwnedNode>;

bool isFieldKind(uint8_t kind) { return kind == qtvalue::Field || kind == qtvalue::Prop; }
bool opensKind(uint8_t kind) { return kind == qtvalue::List || kind == qtvalue::WholeList || kind == qtvalue::Record; }
// The id of a group's object in its snapshot.
bool isIdKind(uint8_t kind) { return kind == qtvalue::Member || kind == qtvalue::Int; }

// The same as qtvalue::skip.
size_t skipOwned(const OwnedNodes &nodes, size_t pos)
{
    int64_t values = 1; // still to skip; a list or record counts until its End
    for (; values > 0 && pos < nodes.size(); ++pos) {
        const qtvalue::OwnedNode &node = nodes[pos];
        if (opensKind(node.kind)) {
            for (++pos; pos < nodes.size() && nodes[pos].kind != qtvalue::End;)
                pos = isFieldKind(nodes[pos].kind) ? pos + 1 : skipOwned(nodes, pos);
            --values;
        } else {
            values += (node.kind == qtvalue::Tag ? node.value : 0) - 1;
        }
    }
    return pos;
}

// Appends the value at `oldPos`. A record also gets the fields that only the one at `freshPos` has.
void appendWithNewFields(OwnedNodes &out, const OwnedNodes &old, size_t oldPos, const OwnedNodes &fresh, size_t freshPos)
{
    const size_t oldEnd = skipOwned(old, oldPos);
    const bool records = oldPos < old.size() && freshPos < fresh.size() && old[oldPos].kind == qtvalue::Record
        && fresh[freshPos].kind == qtvalue::Record;
    out.insert(out.end(), old.begin() + oldPos, old.begin() + oldEnd - (records ? 1 : 0));
    if (!records)
        return;
    QList<QByteArray> known;
    for (size_t pos = oldPos + 1; pos < oldEnd - 1; pos = skipOwned(old, pos + 1))
        known.append(old[pos].text);
    for (size_t pos = freshPos + 1, next; pos < fresh.size() && isFieldKind(fresh[pos].kind); pos = next) {
        next = skipOwned(fresh, pos + 1);
        if (!known.contains(fresh[pos].text))
            out.insert(out.end(), fresh.begin() + pos, fresh.begin() + next);
    }
    out.push_back(old[oldEnd - 1]); // End
}

// A snapshot with the fields that are new in the fresh one. Of a group, each
// member takes them from the fresh one with its id, or else from the first.
OwnedNodes withNewFields(const OwnedNodes &old, const OwnedNodes &fresh, bool group)
{
    OwnedNodes out;
    if (!group) {
        appendWithNewFields(out, old, 0, fresh, 0);
        return out;
    }
    // A list of an id and a state for each member.
    if (old.empty() || fresh.size() < 2 || !isIdKind(fresh[1].kind))
        return old;
    out.push_back(old[0]);
    size_t pos = 1;
    for (; pos < old.size() && isIdKind(old[pos].kind); pos = skipOwned(old, pos + 1)) {
        size_t from = 1;
        while (from < fresh.size() && isIdKind(fresh[from].kind) && fresh[from].value != old[pos].value)
            from = skipOwned(fresh, from + 1);
        if (from >= fresh.size() || !isIdKind(fresh[from].kind))
            from = 1;
        out.push_back(old[pos]);
        appendWithNewFields(out, old, pos + 1, fresh, from + 1);
    }
    out.insert(out.end(), old.begin() + pos, old.end());
    return out;
}

// Deleting the only window would otherwise quit the app mid-reload.
void deleteWindow(QObject *root)
{
    const bool quitOnClose = QGuiApplication::quitOnLastWindowClosed();
    QGuiApplication::setQuitOnLastWindowClosed(false);
    delete root;
    QTimer::singleShot(0, QCoreApplication::instance(),
                       [quitOnClose] { QGuiApplication::setQuitOnLastWindowClosed(quitOnClose); });
}

// Directly under `above` in the z-order, so it shows up behind it.
void placeBelow(QWindow *window, QWindow *above)
{
#ifdef Q_OS_WIN
    SetWindowPos(reinterpret_cast<HWND>(window->winId()), reinterpret_cast<HWND>(above->winId()), 0, 0, 0, 0,
                 SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE);
#else
    Q_UNUSED(window);
    Q_UNUSED(above);
#endif
}

// Recursive copy, skipping `skip` (a directory); false on the first failure.
bool copyDir(const QString &from, const QString &to, const QString &skip)
{
    if (!QDir().mkpath(to))
        return false;
    QDirIterator it(from, QDir::AllEntries | QDir::NoDotAndDotDot | QDir::Hidden, QDirIterator::Subdirectories);
    const QDir source(from);
    while (it.hasNext()) {
        const QFileInfo entry = it.nextFileInfo();
        const QString path = entry.absoluteFilePath();
        if (path == skip || path.startsWith(skip + '/'))
            continue;
        const QString target = QDir(to).filePath(source.relativeFilePath(path));
        if (entry.isDir() ? !QDir().mkpath(target) : !QFile::copy(path, target))
            return false;
    }
    return true;
}

QHash<QString, QPointer<QObject>> &singletons()
{
    static QHash<QString, QPointer<QObject>> objects;
    return objects;
}

// Makes `object` the singleton `name` of the QML module `Roc`, for engines that
// haven't used the name yet. Types can't be taken back, so each is registered once.
void exposeSingleton(const QString &name, QObject *object)
{
    const bool known = singletons().contains(name);
    singletons()[name] = object;
    QJSEngine::setObjectOwnership(object, QJSEngine::CppOwnership);
    if (!known)
        qmlRegisterSingletonType<QObject>("Roc", 1, 0, name.toUtf8().constData(),
                                          [name](QQmlEngine *, QJSEngine *) -> QObject * { return singletons().value(name); });
}

// `At(id, message)`: for one object of a group. Takes ownership of `message`.
RocList addressed(quint64 id, RocList message)
{
    const std::vector<qtvalue::OwnedNode> body = qtvalue::copy(qtvalue::Nodes(message));
    qtvalue::release(message);
    std::vector<qtvalue::OwnedNode> nodes{{qtvalue::Tag, 2, "At"}, {qtvalue::Int, static_cast<int64_t>(id), {}}};
    nodes.insert(nodes.end(), body.begin(), body.end());
    return qtvalue::toRoc(nodes);
}

} // namespace

Host *Host::instance() { return g_host; }

Host::Host(QQmlApplicationEngine &engine) : m_engine(engine)
{
    qRegisterMetaType<QJSValue>();
    RowType::registerModule();
    Drawing::registerType(RowType::Module);
    g_host = this;
    qtvalue::setObjectResolver(
        [](const QString &name, int64_t id) -> QObject * { return g_host ? g_host->objectFor(name, id) : nullptr; },
        [](const QObject *object, QString &name, int64_t &id) {
            const auto *roc = dynamic_cast<const RocObject *>(object);
            if (!roc)
                return false;
            name = roc->name();
            id = roc->id();
            return true;
        });
    roc::tokens::onGone([](uint64_t kind, uint64_t id) {
        if (g_host)
            g_host->objectGone(kind, id);
    });
}

Host::~Host()
{
    sqlite::shutDown();
    Services::instance().shutDown();
    // The roots first: they bind to the objects.
    if (m_retiring)
        delete m_retiring->root.data();
    m_retiring.reset();
    delete m_root.data();
    m_objects.clear();
    if (!m_qmlCopy.isEmpty())
        QDir(qmlCopiesRoot()).removeRecursively();
    g_host = nullptr;
}

QString Host::resolveQml(const QString &path, QDir &baseDir)
{
    // A packaged app (`roc-qt package`) has its QML in qml.rcc next to the
    // exe and no source there: then nothing else counts, so it runs the same
    // from any working directory.
    const QDir exe(QCoreApplication::applicationDirPath());
    m_packaged = QFileInfo::exists(exe.filePath(PackageResources)) && !QFileInfo::exists(exe.filePath("main.roc"));
    if (m_packaged) {
        baseDir = exe;
        usePackage(exe);
        const QString file = ":/" + path;
        return QFileInfo::exists(file) ? file : QString();
    }
    // The app names its QML relative to the project (`qml/Main.qml`): try
    // ROC_QT_PROJECT, the working directory, then the executable's directory
    // and its parents.
    QStringList bases;
    if (qEnvironmentVariableIsSet("ROC_QT_PROJECT"))
        bases.append(qEnvironmentVariable("ROC_QT_PROJECT"));
    bases.append(QDir::currentPath());
    QDir exeDir(QCoreApplication::applicationDirPath());
    for (int up = 0; up < 3; ++up) {
        bases.append(exeDir.absolutePath());
        if (!exeDir.cdUp())
            break;
    }
    for (const QString &base : bases) {
        const QFileInfo candidate(QDir(base), path);
        if (candidate.exists()) {
            baseDir = QDir(base);
            return candidate.absoluteFilePath();
        }
    }
    return {};
}

namespace {

// A URL the app's QML makes from its own (`Qt.resolvedUrl("../assets/a.qsb")`)
// is a qrc: URL in a package. What qml.rcc doesn't have is a file of the
// package: the same path from the exe's folder (`assets\a.qsb`).
class PackageFiles : public QQmlAbstractUrlInterceptor
{
public:
    explicit PackageFiles(const QDir &dir) : m_dir(dir) {}
    QUrl intercept(const QUrl &url, DataType type) override
    {
        if (type != UrlString || url.scheme() != "qrc" || QFileInfo::exists(':' + url.path()))
            return url;
        const QString file = m_dir.filePath(url.path().mid(1));
        return QFileInfo::exists(file) ? QUrl::fromLocalFile(file) : url;
    }

private:
    const QDir m_dir;
};

} // namespace

// The package's layout (`roc-qt package`): the app's QML and every qmldir in
// qml.rcc, the QML modules' DLLs in qt\qml-plugins, what Qt can't read from
// resources (schema.sql, assets, licences) as files.
void Host::usePackage(const QDir &exe)
{
    static bool registered = false;
    if (!registered && !QResource::registerResource(exe.filePath(PackageResources)))
        qCritical("roc-qt: cannot read %s", qPrintable(QDir::toNativeSeparators(exe.filePath(PackageResources))));
    registered = true;
    // Qt looks there by itself too; this puts it first.
    m_engine.addImportPath("qrc:/qt/qml");
    // A qmldir in resources names its plugin; Qt looks for the DLL here.
    m_engine.addPluginPath(exe.filePath("qt/qml-plugins"));
    static PackageFiles files(exe);
    m_engine.addUrlInterceptor(&files);
}

QUrl Host::qmlUrl(const QString &file)
{
    return file.startsWith(":/") ? QUrl("qrc" + file) : QUrl::fromLocalFile(file);
}

QString Host::filePath(const QString &path) const
{
    const QUrl url(path);
    return url.isLocalFile() ? url.toLocalFile() : m_projectDir.absoluteFilePath(path);
}

// In development the database is next to the app. A packaged app's folder may
// be read-only (Program Files), so its database is in the user's local app
// data: %LOCALAPPDATA%\<exe name>\roc_qt.sqlite.
QString Host::databaseFile() const
{
    if (qEnvironmentVariableIsSet("ROC_QT_SQLITE"))
        return qEnvironmentVariable("ROC_QT_SQLITE");
    QDir dir = m_projectDir;
    if (!m_dataDir.isEmpty())
        dir = QDir(m_dataDir);
    else if (m_packaged)
        dir = QDir(QStandardPaths::writableLocation(QStandardPaths::AppLocalDataLocation));
    if (!dir.mkpath("."))
        qWarning("roc-qt: cannot create %s", qPrintable(QDir::toNativeSeparators(dir.absolutePath())));
    return dir.filePath("roc_qt.sqlite");
}

QStringList Host::objectSummaries() const
{
    QStringList lines;
    for (const Exposed &exposed : m_objects) {
        if (exposed.group) {
            lines.append(QString("%1: a group of %2").arg(exposed.group->modelName()).arg(exposed.group->count()));
            continue;
        }
        const RocObject *object = exposed.object.get();
        QStringList props;
        for (const QString &prop : object->propNames()) {
            const RocListModel *model = object->model(prop);
            const QVariant value = object->property(prop.toUtf8());
            QString text = model ? QString("%1 rows").arg(model->count()) : value.toString();
            if (!model && value.typeId() == QMetaType::QString)
                text = '"' + text + '"';
            else if (!model && !value.canConvert<QString>())
                text = value.typeName();
            props.append(prop + " = " + (text.size() > 40 ? text.left(40) + "..." : text));
        }
        lines.append(QString("%1: %2 (%3 slot methods)")
                         .arg(object->name(), props.join(", "))
                         .arg(object->slotMethods().size()));
    }
    return lines;
}

void Host::openDatabase()
{
    const QString path = databaseFile();
    m_db = QSqlDatabase::addDatabase("QSQLITE");
    m_db.setDatabaseName(path);
    if (!m_db.open()) {
        qWarning("roc-qt: cannot open %s: %s", qPrintable(path), qPrintable(m_db.lastError().text()));
        return;
    }
    // Optional schema next to the project, run when the database is opened
    // (`create table if not exists ...`).
    QFile schema(m_projectDir.filePath("schema.sql"));
    if (schema.open(QIODevice::ReadOnly)) {
        for (const QString &statement : QString::fromUtf8(schema.readAll()).split(';', Qt::SkipEmptyParts)) {
            if (statement.trimmed().isEmpty())
                continue;
            QSqlQuery query(m_db);
            if (!query.exec(statement))
                qWarning("roc-qt: schema.sql: %s", qPrintable(query.lastError().text()));
        }
    }
}

Host::Described Host::describe()
{
    // Provided functions take ownership of their arguments; keep ours.
    roc::incref(m_app);
    DescribeForHost described = m_api->describe(m_app);

    Described result;
    result.qml = roc::strToQString(described.qml);
    const auto *objects = roc::listElements<DescribeForHostObjects>(described.objects);
    const auto texts = [](const RocList &list) {
        QStringList out;
        const auto *elements = roc::listElements<RocStr>(list);
        for (size_t i = 0; i < list.length; ++i)
            out.append(roc::strToQString(elements[i]));
        return out;
    };
    for (size_t i = 0; i < described.objects.length; ++i) {
        const DescribeForHostObjects &o = objects[i];
        ObjectInfo info{roc::strToQString(o.object), roc::strToQString(o.uri), o.many, o.creatable, o.properties, {}, {}, {}};
        roc::incref(roc::listAllocation(o.properties)); // outlive `described`
        const auto *writeSpecs = roc::listElements<DescribeForHostObjectsWrites>(o.writes);
        for (size_t w = 0; w < o.writes.length; ++w)
            info.writeSpecs.append({roc::strToQString(writeSpecs[w].prop), roc::strToQString(writeSpecs[w].slot)});
        info.parts = texts(o.parts);
        info.problems = texts(o.problems);
        info.listens = qtvalue::copy(qtvalue::Nodes(o.listens));
        result.objects.append(info);
    }
    roc::strDecref(described.qml);
    roc::listDecref<DescribeForHostObjects>(described.objects, [](const DescribeForHostObjects &o) {
        roc::strDecref(o.object);
        qtvalue::release(o.properties);
        qtvalue::release(o.listens);
        roc::listDecref<DescribeForHostObjectsWrites>(o.writes, [](const DescribeForHostObjectsWrites &w) {
            roc::strDecref(w.prop);
            roc::strDecref(w.slot);
        });
        for (const RocList &texts : {o.parts, o.problems})
            roc::listDecref<RocStr>(texts, [](const RocStr &text) { roc::strDecref(text); });
        roc::strDecref(o.uri);
    });
    return result;
}

void Host::release(Described &described)
{
    for (ObjectInfo &info : described.objects) {
        qtvalue::release(info.props);
        qtvalue::release(info.example);
    }
    described.objects.clear();
}

void Host::buildObjects(const Described &described)
{
    std::vector<Exposed> objects;
    QHash<QString, quint64> indexByName;
    for (qsizetype i = 0; i < described.objects.size(); ++i) {
        const ObjectInfo &info = described.objects[i];
        const quint64 index = static_cast<quint64>(i);
        Exposed exposed;
        const RocObject *object = nullptr; // the object, or what those of a group look like
        if (info.many) {
            exposed.group = std::make_unique<RocGroup>(
                info.name, qtvalue::Nodes(info.props), qtvalue::Nodes(info.example), info.signalSpecs, info.writeSpecs,
                info.types, info.creatable, [this, index](quint64 id, RocList message) { invoke(index, addressed(id, message)); },
                [this, index](RocList message) { invoke(index, message); });
            object = exposed.group->shape();
            if (!object)
                qCritical("roc-qt: the group %s has no objects and its types have no props, so QML can't use the type",
                          qPrintable(info.name));
        } else {
            exposed.object = std::make_unique<RocObject>(info.name, qtvalue::Nodes(info.props),
                                                         qtvalue::Nodes(info.example), info.signalSpecs,
                                                         info.writeSpecs, info.types,
                                                         [this, index](RocList message) { invoke(index, message); });
            object = exposed.object.get();
        }
        indexByName.insert(info.name, index);
        QStringList signalNames;
        for (const SignalSpec &spec : info.signalSpecs)
            signalNames.append(QString::fromUtf8(spec.qmlName));
        QStringList writable;
        for (const WriteSpec &spec : info.writeSpecs)
            writable.append(spec.prop + " -> " + spec.slot);
        qInfo("roc-qt: %s%s (%s): props [%s] signals [%s]%s", qPrintable(info.name), info.many ? " (many)" : "",
              qPrintable(info.uri), qPrintable(object ? object->propNames().join(", ") : QString()), qPrintable(signalNames.join(", ")),
              writable.isEmpty() ? "" : qPrintable(" writable [" + writable.join(", ") + "]"));
        for (const QString &prop : object ? object->propNames() : QStringList()) {
            const RocListModel *model = object->model(prop);
            // Only rows that are records have a type: a List(Str) has none, and needs none.
            if (model && model->count() == 0 && info.types.rows.contains(prop) && !RowType::latest(model->rowTypeName()))
                qCritical("roc-qt: %s.%s is empty and its row type %s isn't in the types, so QML can't use it",
                          qPrintable(info.name), qPrintable(prop), model->rowTypeName().constData());
        }
        objects.push_back(std::move(exposed));
    }
    // The QML still binds to the old objects: they must outlive it. In dev the
    // old window stays up until the new one has drawn (see loadQml); otherwise
    // drop it now, and callers load the QML again right after.
    if (m_dev && m_root)
        retire().objects = std::move(m_objects);
    else
        destroyRoot();
    m_objects = std::move(objects);
    m_indexByName = std::move(indexByName);
    if (!m_typesFile.isEmpty())
        writeTypes();
}

bool Host::writeTypes() const
{
    QList<const RocObject *> objects;
    QList<const RocGroup *> groups;
    for (const Exposed &exposed : m_objects) {
        if (exposed.group)
            groups.append(exposed.group.get());
        else
            objects.append(exposed.object.get());
    }
    return writeQmlTypes(m_typesFile, QFileInfo(m_qmlFile).absolutePath(), objects, groups);
}

void Host::destroyRoot()
{
    if (auto *window = qobject_cast<QWindow *>(m_root.data()))
        m_geometry = window->geometry();
    deleteWindow(m_root.data());
}

Host::Retiring &Host::retire()
{
    if (!m_retiring) {
        m_retiring = std::make_unique<Retiring>();
        m_retiring->root = m_root;
        m_retiring->engine = std::move(m_ownedEngine); // null for the engine main() owns
        m_root = nullptr;
    }
    return *m_retiring;
}

// The new window is up and has drawn: drop the old one, its engine and the
// objects only it used.
void Host::finishSwap()
{
    if (!m_retiring)
        return;
    std::unique_ptr<Retiring> retiring = std::move(m_retiring);
    if (auto *window = qobject_cast<QWindow *>(m_root.data())) {
        window->setProperty("_q_showWithoutActivating", QVariant());
        if (retiring->wasActive)
            window->requestActivate();
    }
    deleteWindow(retiring->root.data());
    retiring.reset();
    // Copies only the old engine loaded from.
    if (!m_qmlCopy.isEmpty()) {
        QDir root(qmlCopiesRoot());
        for (const QString &copy : root.entryList(QDir::Dirs | QDir::NoDotAndDotDot))
            if (root.filePath(copy) != m_qmlCopy)
                QDir(root.filePath(copy)).removeRecursively();
    }
}

// Dev: the QML directory copied to a new path, so Qt compiles it afresh;
// returns the copied main file, or the original if the copy failed.
QString Host::copyQml()
{
    const QFileInfo main(m_qmlFile);
    if (m_qmlCopy.isEmpty())
        QDir(qmlCopiesRoot()).removeRecursively(); // left by an earlier session
    const QString copy = QDir(qmlCopiesRoot()).filePath(QString::number(m_qmlLoads));
    if (!copyDir(main.absolutePath(), copy, QDir::cleanPath(m_projectDir.absoluteFilePath("build")))) {
        qWarning("roc-qt dev: couldn't copy the QML to %s, the reload may show stale QML", qPrintable(copy));
        QDir(copy).removeRecursively();
        return m_qmlFile;
    }
    m_qmlCopy = copy;
    return QDir(copy).filePath(main.fileName());
}

// Error messages name the copy: point them back at the files being edited.
QString Host::realQmlPaths(QString text) const
{
    if (m_qmlCopy.isEmpty())
        return text;
    const QString real = QFileInfo(m_qmlFile).absolutePath();
    text.replace(QUrl::fromLocalFile(m_qmlCopy).toString(), QUrl::fromLocalFile(real).toString());
    text.replace(QDir::toNativeSeparators(m_qmlCopy), QDir::toNativeSeparators(real));
    return text.replace(m_qmlCopy, real);
}

// Creates the root object through QQmlComponent rather than engine.load, so a
// reloaded window gets the old one's geometry before it is shown.
bool Host::loadQml()
{
    if (m_dev && m_root)
        retire();
    QWindow *old = m_retiring ? qobject_cast<QWindow *>(m_retiring->root.data()) : nullptr;
    if (old)
        m_geometry = old->geometry();
    QQmlApplicationEngine *engine = &qml();
    QString file = m_qmlFile;
    if (m_dev && m_qmlLoads > 0) {
        // The old window (if any) still uses its compiled types: compile the
        // edited QML from a new path, in a fresh engine.
        m_ownedEngine = std::make_unique<QQmlApplicationEngine>();
        m_ownedEngine->setImportPathList(m_engine.importPathList());
        engine = m_ownedEngine.get();
        file = copyQml();
        engine->setOutputWarningsToStandardError(false);
        QObject::connect(engine, &QQmlEngine::warnings, engine, [this](const QList<QQmlError> &warnings) {
            for (const QQmlError &warning : warnings)
                qWarning("%s", qPrintable(realQmlPaths(warning.toString())));
        });
    } else {
        // Without this the engine keeps the compiled types and an edit is
        // ignored. Only safe once the old root is gone.
        engine->clearComponentCache();
    }
    ++m_qmlLoads;
    // A fresh engine starts in the system's language, with a translator of its own.
    translations::prepare(*engine);
    for (const Exposed &exposed : m_objects) {
        QObject *object = exposed.group ? static_cast<QObject *>(exposed.group.get()) : exposed.object.get();
        const QString name = exposed.group ? exposed.group->modelName() : exposed.object->name();
        exposeSingleton(name, object);
        // For QML that doesn't see the types: in a folder without `import Roc` in
        // its qmldir. QML looks it up by name each time, which is slow.
        engine->rootContext()->setContextProperty(name, object);
    }

    QQmlComponent main(engine, qmlUrl(file));
    QQmlComponent errorWindow(engine);
    QQmlComponent *component = &main;
    QObject *root = main.isReady() ? main.beginCreate(engine->rootContext()) : nullptr;
    QString errors;
    if (!root) {
        errors = realQmlPaths(main.errorString());
        qWarning("roc-qt: QML error:\n%s", qPrintable(errors));
        if (!m_dev) {
            finishSwap();
            return false;
        }
        // Dev: show the errors until the next save fixes them.
        component = &errorWindow;
        errorWindow.setData("import QtQuick\nimport QtQuick.Controls\n"
                            "ApplicationWindow { property string errors; visible: true; width: 720; height: 260;"
                            " title: 'QML error (fix and save to reload)'; ScrollView { anchors.fill: parent;"
                            " TextArea { readOnly: true; wrapMode: Text.Wrap; font.family: 'Consolas'; text: errors } } }",
                            QUrl::fromLocalFile(QDir(QDir::tempPath()).filePath("roc-qt-error.qml")));
        root = errorWindow.isReady() ? errorWindow.beginCreate(engine->rootContext()) : nullptr;
        if (!root) {
            qWarning("roc-qt dev: couldn't show the error window:\n%s", qPrintable(errorWindow.errorString()));
            finishSwap();
            return false;
        }
        root->setProperty("errors", errors);
    }
    auto *window = qobject_cast<QWindow *>(root);
    if (window && m_geometry.isValid())
        window->setGeometry(m_geometry);
    const bool swap = window && old && old->isVisible() && old->windowState() != Qt::WindowMinimized;
    if (swap) {
        // Shown (by completeCreate) behind the old window, without taking focus.
        window->setProperty("_q_showWithoutActivating", true);
        window->create();
        placeBelow(window, old);
        m_retiring->wasActive = QGuiApplication::focusWindow() == old;
    }
    component->completeCreate();
    m_root = root;

    if (swap) {
        // frameSwapped is QQuickWindow's (the host doesn't link Qt Quick):
        // connect by name. The timeout covers a window that never draws.
        auto *drawn = new QTimer(window);
        drawn->setSingleShot(true);
        drawn->setInterval(0);
        const Retiring *pending = m_retiring.get();
        auto finish = [this, pending] {
            if (m_retiring.get() == pending)
                finishSwap();
        };
        QObject::connect(drawn, &QTimer::timeout, drawn, finish);
        if (window->metaObject()->indexOfSignal("frameSwapped()") >= 0)
            QObject::connect(window, SIGNAL(frameSwapped()), drawn, SLOT(start()), Qt::QueuedConnection);
        QTimer::singleShot(1000, drawn, finish);
    } else {
        finishSwap();
    }
    return errors.isEmpty();
}

bool Host::findQml(const QString &path)
{
    m_qmlFile = resolveQml(path, m_projectDir);
    if (m_qmlFile.isEmpty() && m_packaged)
        qCritical("roc-qt: QML file '%s' is not in %s", qPrintable(path), PackageResources);
    else if (m_qmlFile.isEmpty())
        qCritical("roc-qt: QML file '%s' not found (looked in ROC_QT_PROJECT, the working directory and next to "
                  "the executable)",
                  qPrintable(path));
    return !m_qmlFile.isEmpty();
}

// The type information next to the executable (a built app), or in the
// project's build folder (dev). It is where the signals, the row types and the
// shape of a group without objects come from, so an object without it is an
// error: the returned text says which, and how to write it.
QString Host::addTypes(Described &described)
{
    QHash<QString, ObjectTypes> types;
    m_typesFound = false;
    for (const QDir &dir : {QDir(QCoreApplication::applicationDirPath()), QDir(m_projectDir.filePath("build"))}) {
        QFile file(dir.filePath(TypeInfoFile));
        if (!file.open(QIODevice::ReadOnly))
            continue;
        for (const QJsonValue &object : QJsonDocument::fromJson(file.readAll())["objects"].toArray())
            types.insert(object["object"].toString(), ObjectTypes::fromJson(object.toObject()));
        m_typesFound = true;
        break;
    }
    resolveRowNames(types);
    QStringList missing;
    for (ObjectInfo &info : described.objects) {
        if (!types.contains(info.name))
            missing.append(info.name);
        info.types = types.value(info.name);
        info.signalSpecs = info.types.signalSpecs;
        if (!info.types.shape.empty())
            info.example = qtvalue::toRoc(info.types.shape);
        for (const WriteSpec &spec : std::as_const(info.types.writeSpecs))
            if (std::none_of(info.writeSpecs.cbegin(), info.writeSpecs.cend(),
                             [&](const WriteSpec &known) { return known.prop == spec.prop; }))
                info.writeSpecs.append(spec);
    }
    // Mistakes in the props, which Roc's types can't show: the same prop from
    // two builders, `with_public_props` after one that adds props.
    QStringList problems;
    for (const ObjectInfo &info : std::as_const(described.objects)) {
        for (const QString &problem : info.problems)
            problems.append(info.name + ": " + problem);
        problems.append(propProblems(info.name, info.types, info.parts));
    }
    if (missing.isEmpty())
        return problems.join("\nroc-qt: ");
    const QString which = missing.join(", ");
    QString text;
    if (!m_typesFound)
        text = QString("there are no Roc types (%1), so the objects %2 have no signals, typed slots or row types. "
                       "roc-qt build, run, dev and package make them; plain roc build doesn't")
            .arg(TypeInfoFile, which);
    else
        text = QString("the Roc types have nothing for %1. They are read from main.roc, for objects written as "
                       "`todos = QtObject.address(Todos)` and `qt_todos = QtObject.create(todos, ...)` (or QtObject.kind and create_many) "
                       "at its top level")
                   .arg(which);
    problems.prepend(text);
    return problems.join("\nroc-qt: ");
}

bool Host::writeTypes(const RocAppApi &api)
{
    if (m_typesFile.isEmpty()) {
        qCritical("roc-qt: ROC_QT_TYPES isn't set");
        return false;
    }
    m_api = &api;
    // The first states `init_with!` makes. Their objects are only asked for: the
    // messages that make them never run, as there is no event loop here.
    m_app = m_api->start(m_api->init(), false);
    Described described = describe();
    const bool found = findQml(described.qml);
    const QString problem = found ? addTypes(described) : QString();
    if (!problem.isEmpty())
        qCritical("roc-qt: %s", qPrintable(problem));
    if (found)
        buildObjects(described);
    release(described);
    return found && problem.isEmpty() && writeTypes();
}

bool Host::start(const RocAppApi &api)
{
    m_api = &api;
    m_app = m_api->init();
    m_app = m_api->start(m_app, true); // `init_with!` and `init!`, before the props are read
    Described described = describe();

    if (!findQml(described.qml)) {
        release(described);
        return false;
    }
    if (const QString problem = addTypes(described); !problem.isEmpty()) {
        qCritical("roc-qt: %s", qPrintable(problem));
        release(described);
        return false;
    }
    buildObjects(described);
    listenAll(described);
    release(described);
    makeObjects(); // those `init_with!` and `init!` made, before the QML sees the props that name them
    return loadQml() || (m_dev && m_root);
}

QObject *Host::objectFor(const QString &name, int64_t id) const
{
    const auto found = m_indexByName.constFind(name);
    if (found == m_indexByName.constEnd() || found.value() >= m_objects.size())
        return nullptr;
    const Exposed &exposed = m_objects[found.value()];
    if (exposed.group)
        return id < 0 ? nullptr : exposed.group->object(static_cast<quint64>(id));
    return exposed.object.get();
}

// The objects `slots.create!` asked for, in order. Each `Create` is a call of
// its kind, which makes the QObject.
void Host::makeObjects()
{
    while (!m_creates.empty()) {
        const auto [object, waiting] = m_creates.front();
        m_creates.erase(m_creates.begin());
        const RocList message = take(waiting);
        const auto found = m_indexByName.constFind(object);
        if (found == m_indexByName.constEnd()) {
            qCritical("roc-qt: an object of the kind %s was made, but the platform doesn't know the kind: the "
                      "object whose handler makes it needs `.creates(qt_...)` with the kind's builder",
                      qPrintable(object));
            qtvalue::release(message);
            continue;
        }
        invoke(found.value(), message);
    }
}

Host::ReloadResult Host::reload(const RocAppApi &api, bool reloadQml)
{
    ReloadResult result;
    finishSwap();

    // 1. Every object's state, serialized by the old code, copied out of Roc
    //    memory so it outlives the old code.
    struct Saved
    {
        QByteArray object;
        std::vector<qtvalue::OwnedNode> state;
    };
    std::vector<Saved> saved;
    roc::incref(m_app);
    const RocList snapshots = m_api->snapshot(m_app);
    const auto *items = roc::listElements<SnapshotForHost>(snapshots);
    for (size_t i = 0; i < snapshots.length; ++i)
        saved.push_back({roc::strToBytes(items[i].object), qtvalue::copy(qtvalue::Nodes(items[i].state))});
    roc::listDecref<SnapshotForHost>(snapshots, [](const SnapshotForHost &s) {
        roc::strDecref(s.object);
        qtvalue::release(s.state);
    });

    // 2. The old code frees its app, and the messages that wait get texts of
    //    their own. Then the new code, fresh.
    for (const Waiting &waiting : m_waiting) {
        const RocList old = *waiting;
        *waiting = qtvalue::toRoc(qtvalue::copy(qtvalue::Nodes(old)));
        qtvalue::release(old);
    }
    m_api->drop(m_app);
    m_api = &api;
    m_app = m_api->init();

    // 3. All snapshots parse into the new state types, or none are used.
    const auto restore = [&] {
        RocList list = roc::listAllocate<SnapshotForHost>(saved.size(), true);
        for (size_t i = 0; i < saved.size(); ++i)
            static_cast<SnapshotForHost *>(list.elements)[i] = {roc::strFromBytes(saved[i].object),
                                                                qtvalue::toRoc(saved[i].state)};
        const RestoreForHost restored = m_api->restore(m_app, list);
        m_app = restored.qapp;
        return restored.restored;
    };
    result.stateKept = restore();
    if (!result.stateKept) {
        // Maybe a state only got new fields: take those from the fresh objects,
        // whose first states `init_with!` makes (not `init!`: no services). The
        // objects it makes into the other fields go with the fresh app.
        m_app = m_api->start(m_app, false);
        roc::incref(m_app);
        const RocList fresh = m_api->snapshot(m_app);
        const auto *freshItems = roc::listElements<SnapshotForHost>(fresh);
        for (size_t i = 0; i < saved.size(); ++i)
            for (size_t j = 0; j < fresh.length; ++j)
                if (roc::strToBytes(freshItems[j].object) == saved[i].object)
                    saved[i].state = withNewFields(saved[i].state, qtvalue::copy(qtvalue::Nodes(freshItems[j].state)),
                                                   i < m_objects.size() && m_objects[i].group);
        roc::listDecref<SnapshotForHost>(fresh, [](const SnapshotForHost &s) {
            roc::strDecref(s.object);
            qtvalue::release(s.state);
        });
        result.stateKept = result.newFields = restore();
    }
    if (!result.stateKept) {
        Services::instance().stateLost();
        m_app = m_api->start(m_app, true); // a fresh state: as at the first start (`init_with!` has run)
    }

    // 4. Keep the QObjects (and the QML bound to them) if their shape didn't
    //    change, else rebuild everything.
    Described described = describe();
    // The new code is loaded already: say so loudly, and go on with what is known.
    if (const QString problem = addTypes(described); !problem.isEmpty())
        qCritical("roc-qt: %s", qPrintable(problem));
    bool sameShape = !reloadQml && described.objects.size() == static_cast<qsizetype>(m_objects.size());
    for (qsizetype i = 0; sameShape && i < described.objects.size(); ++i) {
        const ObjectInfo &info = described.objects[i];
        const Exposed &exposed = m_objects[i];
        const qtvalue::Nodes props(info.props), example(info.example);
        if (info.many)
            sameShape = exposed.group && exposed.group->name() == info.name
                && exposed.group->sameShape(props, example, info.signalSpecs, info.writeSpecs, info.types);
        else
            sameShape = exposed.object && exposed.object->name() == info.name
                && exposed.object->sameShape(props, example, info.signalSpecs, info.writeSpecs, info.types);
    }
    if (sameShape) {
        for (qsizetype i = 0; i < described.objects.size(); ++i)
            if (m_objects[i].group)
                m_objects[i].group->update(qtvalue::Nodes(described.objects[i].props));
            else
                m_objects[i].object->resetProps(qtvalue::Nodes(described.objects[i].props));
    } else {
        // The objects QML made keep their ids while the old QML goes: the new
        // QML's objects with their keys take them (RocGroup).
        std::vector<std::shared_ptr<const roc::tokens::Pin>> kept;
        RocGroup::keepPins(&kept);
        buildObjects(described);
        loadQml();
        RocGroup::keepPins(nullptr);
        result.qmlReloaded = true;
    }
    // What every object listens to, from the restored states: nothing about it
    // is in a snapshot. Each listener gets the current `Changed` again.
    listenAll(described);
    release(described);
    makeObjects(); // those `init_with!` or a fresh `init!` made, unless they went with the fresh app
    return result;
}

void Host::reloadQml()
{
    finishSwap();
    // See reload.
    std::vector<std::shared_ptr<const roc::tokens::Pin>> kept;
    RocGroup::keepPins(&kept);
    if (!m_dev)
        destroyRoot();
    loadQml();
    RocGroup::keepPins(nullptr);
}

void Host::retranslate(const QString &language)
{
    qml().setUiLanguage(language);
    qml().retranslate();
}

// Takes ownership of `message`. Resolved by name when it runs, so a post
// queued before a hot reload reaches the reloaded object.
void Host::post(const QString &object, RocList message, std::function<bool()> wanted)
{
    // An object is made right after the call that asked for it, before that
    // call's props reach QML: so a prop or a row that names it finds it.
    if (const qtvalue::Nodes nodes(message);
        !wanted && nodes.count > 0 && qtvalue::kind(nodes[0]) == qtvalue::Tag && roc::strToBytes(qtvalue::text(nodes[0])) == "Create") {
        m_creates.push_back({object, keep(message)});
        if (!m_inRoc)
            QTimer::singleShot(0, QCoreApplication::instance(), [this] { makeObjects(); });
        return;
    }
    QTimer::singleShot(0, QCoreApplication::instance(), [this, object, waiting = keep(message), wanted = std::move(wanted)] {
        const RocList message = take(waiting);
        if (wanted && !wanted()) {
            qtvalue::release(message);
            return;
        }
        const auto found = m_indexByName.constFind(object);
        if (found == m_indexByName.constEnd()) {
            const qtvalue::Nodes nodes(message);
            if (nodes.count > 0 && qtvalue::kind(nodes[0]) == qtvalue::Tag && roc::strToBytes(qtvalue::text(nodes[0])) == "Create")
                qCritical("roc-qt: an object of the kind %s was made, but the platform doesn't know the kind: the "
                          "object whose handler makes it needs `.creates(qt_...)` with the kind's builder",
                          qPrintable(object));
            else
                qWarning("roc-qt: post to unknown object %s", qPrintable(object));
            qtvalue::release(message);
            return;
        }
        invoke(found.value(), message);
    });
}

// Takes ownership of `message` and passes it on to Roc.
Host::Waiting Host::keep(RocList message)
{
    return m_waiting.emplace_back(std::make_shared<RocList>(message));
}

RocList Host::take(const Waiting &message)
{
    std::erase(m_waiting, message);
    return *message;
}

void Host::invoke(quint64 index, RocList message)
{
    if (m_inRoc) {
        // Only if a hosted function re-entered QML; keep Roc single-entry.
        QTimer::singleShot(0, QCoreApplication::instance(), [this, index, waiting = keep(message)] { invoke(index, take(waiting)); });
        return;
    }
    // EXPERIMENT (owning-research): an object made with a handle whose last handle
    // went before the message that makes it came (its maker failed) is not made.
    if (index < m_objects.size() && m_objects[index].group && message.length >= 2) {
        const qtvalue::Nodes nodes(message);
        const uint64_t id = static_cast<uint64_t>(qtvalue::number(nodes[1]));
        if (qtvalue::kind(nodes[0]) == qtvalue::Tag && roc::strToBytes(qtvalue::text(nodes[0])) == "Create" && id >= roc::tokens::FirstObjectId
            && !roc::tokens::isLive(roc::tokens::kindOfGroup(m_objects[index].group->name().toUtf8()), id)) {
            qtvalue::release(message);
            return;
        }
    }
    // Which object the message is for: of a group, the id after `At`, `Create` or `Remove`.
    Address target;
    if (index < m_objects.size()) {
        const Exposed &exposed = m_objects[index];
        const qtvalue::Nodes nodes(message);
        target = exposed.group ? Address{exposed.group->name(), nodes.count >= 2 ? qtvalue::number(nodes[1]) : -1}
                               : Address{exposed.object->name(), -1};
    }
    const std::optional<Address> replyTo = std::exchange(m_replyTo, std::nullopt);
    const QList<Address> listeners = m_listeners.isEmpty() ? QList<Address>() : m_listeners.value(target);
    m_inRoc = true;
    const QString outerCaller = std::exchange(m_caller, target.second >= 0 ? target.first + u'#' + QString::number(target.second) : target.first);
    const InvokeForHost result = m_api->invoke(m_app, index, message, !listeners.isEmpty());
    m_inRoc = false;
    m_caller = outerCaller;
    m_app = result.qapp;
    makeObjects();

    if (index < m_objects.size()) {
        const qtvalue::Nodes changes(result.changes), signalNodes(result.signals);
        if (RocGroup *group = m_objects[index].group.get()) {
            if (changes.count > 0)
                group->apply(changes);
            group->emitSignals(signalNodes);
        } else {
            m_objects[index].object->applyChanges(changes);
            m_objects[index].object->emitRocSignals(signalNodes, 0);
        }

        // The listeners get `Changed` first, then the signals, in order.
        const qtvalue::Nodes changed(result.changed);
        if (changed.count > 0)
            ++m_changedCount[target.first];
        if (replyTo) {
            tell(target, qtvalue::copy(changed), {*replyTo});
        } else if (!listeners.isEmpty()) {
            tell(target, qtvalue::copy(changed), listeners);
            for (size_t pos = m_objects[index].group ? 1 : 0, next; pos < signalNodes.count; pos = next) {
                next = qtvalue::skip(signalNodes, pos);
                tell(target, qtvalue::copy(signalNodes.slice(pos, next)), listeners);
            }
        }

        // What the object listens to now: its id, and the objects in a list.
        const qtvalue::Nodes listens(result.listens);
        if (listens.count >= 2 && qtvalue::kind(listens[0]) == qtvalue::Int) {
            QList<Address> objects;
            for (size_t pos = 2; pos < listens.count && qtvalue::kind(listens[pos]) == qtvalue::Object; ++pos)
                objects.append({roc::strToQString(qtvalue::text(listens[pos])), qtvalue::number(listens[pos])});
            listen({target.first, qtvalue::number(listens[0])}, objects);
        }
        if (changes.count >= 2 && qtvalue::kind(changes[0]) == qtvalue::Tag && roc::strToBytes(qtvalue::text(changes[0])) == "Removed")
            forget({target.first, qtvalue::number(changes[1])});
    }
    qtvalue::release(result.changes);
    qtvalue::release(result.signals);
    qtvalue::release(result.changed);
    qtvalue::release(result.listens);
    // EXPERIMENT (owning-research): what this call freed the last handle of goes now,
    // before the next message that waits: see objectGone.
    roc::tokens::flush();
}

// A new subscription gets the current `Changed` at once; one that is gone ends.
void Host::listen(const Address &listener, QList<Address> objects)
{
    objects.removeIf([&, seen = QList<Address>()](const Address &object) mutable {
        if (seen.contains(object))
            return true;
        seen.append(object);
        return false;
    });
    const QList<Address> before = m_listening.value(listener);
    for (const Address &object : before) {
        if (objects.contains(object))
            continue;
        auto found = m_listeners.find(object);
        if (found != m_listeners.end() && (found->removeAll(listener), found->isEmpty()))
            m_listeners.erase(found);
    }
    if (objects.isEmpty())
        m_listening.remove(listener);
    else
        m_listening.insert(listener, objects);
    for (const Address &object : objects) {
        if (before.contains(object))
            continue;
        m_listeners[object].append(listener);
        askChanged(object, listener);
    }
}

// At the start and after a hot reload: everything again, from the states.
void Host::listenAll(const Described &described)
{
    m_listeners.clear();
    m_listening.clear();
    for (const ObjectInfo &info : described.objects) {
        // A list of an id and a list of objects for each object that listens.
        const std::vector<qtvalue::OwnedNode> &nodes = info.listens;
        for (size_t pos = 1; pos + 1 < nodes.size() && nodes[pos].kind == qtvalue::Int;) {
            const int64_t id = nodes[pos].value;
            QList<Address> objects;
            for (pos += 2; pos < nodes.size() && nodes[pos].kind == qtvalue::Object; ++pos)
                objects.append({QString::fromUtf8(nodes[pos].text), nodes[pos].value});
            ++pos; // End
            listen({info.name, id}, objects);
        }
    }
}

// An object that went neither listens nor is listened to. Those that listened
// to it hear `~gone` (`QtObject.on_gone`).
QString Host::ownerKey(const QString &object, const std::vector<qtvalue::OwnedNode> &path)
{
    return path.size() >= 2 && path[1].kind == qtvalue::Int ? object + u'#' + QString::number(path[1].value) : object;
}

void Host::forget(const Address &object)
{
    // Its background work stops: no answer of it can come any more.
    const QString key = object.second >= 0 ? object.first + u'#' + QString::number(object.second) : object.first;
    Services::instance().forget(key);
    sqlite::forget(key);
    listen(object, {});
    tell(object, {{qtvalue::Tag, 0, "~gone"}}, m_listeners.take(object));
}

void Host::askChanged(const Address &object, const Address &listener)
{
    QTimer::singleShot(0, QCoreApplication::instance(), [this, object, listener] {
        const auto found = m_indexByName.constFind(object.first);
        if (found == m_indexByName.constEnd() || !m_listening.value(listener).contains(object))
            return;
        std::vector<qtvalue::OwnedNode> nodes;
        if (object.second >= 0) {
            nodes.push_back({qtvalue::Tag, 2, "At"});
            nodes.push_back({qtvalue::Int, object.second, {}});
        }
        nodes.push_back({qtvalue::Tag, 0, "~changed"});
        m_replyTo = listener;
        invoke(found.value(), qtvalue::toRoc(nodes));
        m_replyTo.reset();
    });
}

// Each listener gets `~heard`, the object it came from and the value: a
// message like any other, queued.
void Host::tell(const Address &from, const std::vector<qtvalue::OwnedNode> &copied, const QList<Address> &listeners)
{
    if (copied.empty())
        return;
    for (const Address &listener : listeners) {
        std::vector<qtvalue::OwnedNode> nodes;
        if (listener.second >= 0) {
            nodes.push_back({qtvalue::Tag, 2, "At"});
            nodes.push_back({qtvalue::Int, listener.second, {}});
        }
        nodes.push_back({qtvalue::Tag, 2, "~heard"});
        nodes.push_back({qtvalue::Object, from.second, from.first.toUtf8()});
        nodes.insert(nodes.end(), copied.begin(), copied.end());
        post(listener.first, qtvalue::toRoc(nodes));
    }
}

// The object is removed at once, not by a message at the end of the queue: a
// message to it that waits finds no object and is dropped, so it neither gets
// anything nor reports anything after the call that let go of it. Its state is
// freed by the removal, and the handles in it go the same way.
void Host::objectGone(uint64_t kind, uint64_t id)
{
    for (size_t index = 0; index < m_objects.size(); ++index) {
        const RocGroup *group = m_objects[index].group.get();
        if (!group || roc::tokens::kindOfGroup(group->name().toUtf8()) != kind)
            continue;
        invoke(index, qtvalue::toRoc({{qtvalue::Tag, 1, "Remove"}, {qtvalue::Int, static_cast<int64_t>(id), {}}}));
        return;
    }
}
