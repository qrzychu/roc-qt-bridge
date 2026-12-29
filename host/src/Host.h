// The Qt side of a running Roc app: one RocObject per Roc object, exposed to
// QML as a singleton type of the module `Roc` under its name (`Counter`, `Snackbar`), and the
// app box Roc threads through every call.
//
// A call from QML (`Counter.send("Update", "Inc")`): the JS values are walked
// straight into QtValue nodes and passed to `invoke` with the object's index.
// Roc returns the new app box, only the props that changed (`Field(index)` +
// value) and the slot's signals as tags, emitted in order afterwards.
//
// Hosted functions run on the GUI thread, inside `invoke`. `Host.post!` is
// queued, so Roc is never re-entered.
//
// Hot reload (`reload`): snapshot every object's state with the old code,
// start the new code, and hand it the snapshots. Roc restores all of them or
// none (`restored`); objects whose props kept their shape stay the same
// QObjects, otherwise the objects are rebuilt and the QML reloaded.
#pragma once

#include <QDir>
#include <QHash>
#include <QPointer>
#include <QRect>
#include <QSqlDatabase>
#include <QString>
#include <QUrl>

#include <functional>
#include <memory>
#include <optional>
#include <vector>

#include "RocApp.h"
#include "RocGroup.h"
#include "QtValue.h"
#include "RocObject.h"

class QQmlApplicationEngine;

class Host
{
public:
    static Host *instance();
    // The object whose handler runs now, as `Item#1000005` or `Board`; empty
    // when no handler runs (the start of the app). What services key their work by.
    const QString &caller() const { return m_caller; }
    // An address as text, as Roc's `Slots.text_of` makes it: `name` for an object
    // of its own, `name#id` for one of a kind (a path `At(id)`).
    static QString ownerKey(const QString &object, const std::vector<qtvalue::OwnedNode> &path);

    explicit Host(QQmlApplicationEngine &engine);
    ~Host();

    // Start `api`'s app and load its QML.
    bool start(const RocAppApi &api);

    struct ReloadResult
    {
        bool stateKept = false;   // every object restored its snapshot
        bool newFields = false;   // ... with the initial values of fields the old state didn't have
        bool qmlReloaded = false; // objects changed shape (or reloadQml was asked)
    };
    // Replace the running app with `api`'s, keeping the state if it parses. Nothing
    // uses the old code afterwards: its DLL can be unloaded.
    ReloadResult reload(const RocAppApi &api, bool reloadQml = false);

    // Only describe `api`'s objects to the QML tools (see QmlTypes.h), without
    // loading the QML. Needs ROC_QT_TYPES.
    bool writeTypes(const RocAppApi &api);

    // Reload the QML only (QML files changed); Roc state is untouched.
    void reloadQml();

    // The translators changed (Translations.cpp): QML's texts are worked out
    // again, in `language`.
    void retranslate(const QString &language);

    // Dev host: a QML error shows an error window (the next reload recovers)
    // instead of ending the session.
    void setDevMode(bool dev) { m_dev = dev; }

    // Takes ownership of `message`. `wanted` is asked when the message's turn
    // comes; if it says no, the message is dropped.
    void post(const QString &object, RocList message, std::function<bool()> wanted = {});

    // Opened (and created) when an app first uses it.
    QSqlDatabase &db()
    {
        if (!m_db.isValid())
            openDatabase();
        return m_db;
    }
    // Where `roc-qt` leaves the app's type information (TypeInfo.h).
    static constexpr const char *TypeInfoFile = "roc.types.json";
    // A package's QML and qmldirs, next to the exe (`roc-qt package`).
    static constexpr const char *PackageResources = "qml.rcc";
    // A QML file as the host keeps it (`:/qml/Main.qml` in a package) as a URL.
    static QUrl qmlUrl(const QString &file);
    // A path as Roc gives it: relative to the project, absolute, or a file URL.
    QString filePath(const QString &path) const;
    QString qmlFile() const { return m_qmlFile; }
    QDir projectDir() const { return m_projectDir; }

    // Made by `roc-qt package`: qml.rcc and the app's files are next to the exe.
    bool packaged() const { return m_packaged; }
    // Where the app's own database is, or will be made.
    QString databaseFile() const;
    // Keep the database in `dir` instead (the package check uses a temporary folder).
    void setDataDir(const QString &dir) { m_dataDir = dir; }
    // Whether roc.types.json was found.
    bool typesFound() const { return m_typesFound; }
    // One line per Roc object, with the values of its props.
    QStringList objectSummaries() const;
    // How many times Roc gave an object's `Changed` (its name, or its kind's): only an
    // object with subscribers does. For the UI tests.
    int changedCount(const QString &object) const { return m_changedCount.value(object); }

private:
    struct ObjectInfo
    {
        QString name, uri;
        bool many = false; // a group of objects (RocGroup)
        bool creatable = false; // a group QML may make objects of too (`creatable_in_qml`)
        RocList props; // owned, released after the objects are built
        RocList example; // owned: the props of a group without objects, from the types
        QList<SignalSpec> signalSpecs;
        QList<WriteSpec> writeSpecs;
        QStringList parts;    // the builder of each part of the props, see TypeInfo propProblems
        QStringList problems; // mistakes in the order of the builders, from Roc
        ObjectTypes types;
        std::vector<qtvalue::OwnedNode> listens; // what its objects listen to, see Entity.listens
    };
    // What QML sees of one Roc registration: an object or a group.
    struct Exposed
    {
        std::unique_ptr<RocObject> object;
        std::unique_ptr<RocGroup> group;
    };
    struct Described
    {
        QString qml;
        QList<ObjectInfo> objects;
    };
    Described describe();
    static void release(Described &described);

    void buildObjects(const Described &described);
    void destroyRoot();
    bool loadQml();
    QQmlApplicationEngine &qml() { return m_ownedEngine ? *m_ownedEngine : m_engine; }

    // Dev: the window a QML reload replaces stays on screen (with its engine
    // and, if they were rebuilt, the objects it binds to) until the new window
    // has drawn its first frame underneath it, so the swap doesn't blink.
    struct Retiring
    {
        std::vector<Exposed> objects;
        std::unique_ptr<QQmlApplicationEngine> engine; // destroyed before `objects`
        QPointer<QObject> root;
        bool wasActive = false;
    };
    Retiring &retire();
    void finishSwap();
    QString copyQml();
    QString qmlCopiesRoot() const { return m_projectDir.filePath("build/dev/qml-reload"); }
    QString realQmlPaths(QString text) const;
    void invoke(quint64 index, RocList message);
    // The QObject Roc names `name` (an object's, or its kind's, with `id`), or null.
    QObject *objectFor(const QString &name, int64_t id) const;
    void makeObjects();

    // Subscriptions (`with_subscriptions`): an object is its name, or its kind's,
    // and its id (-1 for an object of its own). Roc says what each object listens
    // to; the host keeps who listens to whom, tells Roc which objects have
    // listeners, and passes their `Changed` and signals on as `~heard` messages.
    using Address = QPair<QString, int64_t>;
    void listen(const Address &listener, QList<Address> objects);
    void listenAll(const Described &described);
    void forget(const Address &object);
    // Ask `object` for its `Changed`, for `listener` only (a new subscription).
    void askChanged(const Address &object, const Address &listener);
    void tell(const Address &from, const std::vector<qtvalue::OwnedNode> &value, const QList<Address> &listeners);
    QHash<Address, QList<Address>> m_listeners; // an object -> who listens to it
    QHash<Address, QList<Address>> m_listening; // who listens -> to which objects
    std::optional<Address> m_replyTo; // set for the call that answers askChanged
    QHash<QString, int> m_changedCount;
    // EXPERIMENT (owning-research): the last handle of an object of a group is gone.
    void objectGone(uint64_t kind, uint64_t id);
    // A message for later. A reload copies those that wait, as their texts can be
    // part of the old code.
    using Waiting = std::shared_ptr<RocList>;
    Waiting keep(RocList message);
    RocList take(const Waiting &message);
    QString resolveQml(const QString &path, QDir &baseDir);
    void usePackage(const QDir &exe);
    bool findQml(const QString &path);
    QString addTypes(Described &described);
    bool writeTypes() const;
    void openDatabase();

    QQmlApplicationEngine &m_engine;
    std::unique_ptr<QQmlApplicationEngine> m_ownedEngine; // dev: a fresh engine per QML reload
    std::unique_ptr<Retiring> m_retiring;
    const RocAppApi *m_api = nullptr;
    AppBox m_app = nullptr;
    std::vector<Exposed> m_objects;
    QHash<QString, quint64> m_indexByName;
    std::vector<Waiting> m_waiting;
    // `Create` messages, for `makeObjects`: the kind and the message.
    std::vector<std::pair<QString, Waiting>> m_creates;
    bool m_inRoc = false;
    QString m_caller; // the object whose handler runs now, as `ownerKey` gives it; empty outside a call
    QString m_qmlFile;
    QDir m_projectDir;
    QSqlDatabase m_db;
    QPointer<QObject> m_root;
    QRect m_geometry; // of the last root window, kept across QML reloads
    bool m_dev = false;
    bool m_packaged = false;
    bool m_typesFound = false;
    QString m_dataDir;
    // Set by `roc-qt run/dev/types` (ROC_QT_TYPES): the type file to keep up to
    // date for the QML tools. Empty for a shipped app.
    const QString m_typesFile = qEnvironmentVariable("ROC_QT_TYPES");
    // Dev: Qt shares compiled QML between engines by URL, and the old window
    // keeps its types alive during a swap, so each reload loads a fresh copy
    // of the QML directory (`<project>/build/dev/qml-reload/<n>`).
    int m_qmlLoads = 0;
    QString m_qmlCopy;
};
