#include "DocsProbe.h"

#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QHash>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QProcess>
#include <QRegularExpression>
#include <QSet>
#include <QStringList>
#include <QTemporaryDir>

#include <stdexcept>

namespace {

// A Roc type as `roc docs` prints it.
struct Type
{
    enum Kind { Apply, Record, Tags, Tuple, Function, Variable };
    struct Member
    {
        QString name;
        QList<Type> types; // a field's type, or a tag's payloads
    };
    Kind kind = Variable;
    QString name;          // Apply
    QList<Type> args;      // Apply, Tuple
    QList<Member> members; // Record, Tags
};

class Parser
{
public:
    explicit Parser(const QString &text) : m_text(text) {}

    // One type; a trailing `where` clause is ignored.
    Type parse()
    {
        const Type type = function({});
        space();
        if (m_pos < m_text.size() && !m_text.mid(m_pos).startsWith("where"))
            fail("the end");
        return type;
    }

private:
    [[noreturn]] void fail(const char *expected) const
    {
        throw std::runtime_error(
            QString("expected %1 at '%2'").arg(expected, m_text.mid(m_pos, 30)).toStdString());
    }
    void space()
    {
        while (m_pos < m_text.size() && m_text[m_pos].isSpace())
            ++m_pos;
    }
    bool eat(const char *token)
    {
        space();
        const QLatin1String text(token);
        if (!QStringView(m_text).mid(m_pos).startsWith(text))
            return false;
        m_pos += text.size();
        return true;
    }
    void expect(const char *token)
    {
        if (!eat(token))
            fail(token);
    }
    QString word()
    {
        space();
        const qsizetype start = m_pos;
        while (m_pos < m_text.size()
               && (m_text[m_pos].isLetterOrNumber() || m_text[m_pos] == '_' || m_text[m_pos] == '.' || m_text[m_pos] == '!'))
            ++m_pos;
        if (m_pos == start)
            fail("a name");
        return m_text.mid(start, m_pos - start);
    }
    // `..`, `..others`
    bool rest()
    {
        if (!eat(".."))
            return false;
        space();
        if (m_pos < m_text.size() && (m_text[m_pos].isLower() || m_text[m_pos] == '_'))
            word();
        return true;
    }
    // Comma-separated types up to `close`. `a, b -> c` is one function.
    QList<Type> list(const char *close)
    {
        QList<Type> types;
        while (!eat(close)) {
            types.append(atom());
            if (eat("->") || eat("=>")) {
                function({});
                types = {Type{Type::Function}};
            }
            if (!eat(",")) {
                expect(close);
                break;
            }
        }
        return types;
    }
    Type function(QList<Type> args)
    {
        args.append(atom());
        while (eat(","))
            args.append(atom());
        if (eat("->") || eat("=>")) {
            function({});
            return Type{Type::Function};
        }
        if (args.size() != 1)
            fail("->");
        return args.first();
    }
    Type atom()
    {
        if (++m_depth > 200)
            fail("a simpler type");
        const Type type = atomAt();
        --m_depth;
        return type;
    }
    Type atomAt()
    {
        if (eat("{")) {
            Type record{Type::Record};
            while (!eat("}")) {
                if (!rest()) {
                    const QString name = word();
                    if (!eat("?:"))
                        expect(":");
                    Type type = atom();
                    if (eat("->") || eat("=>")) {
                        function({});
                        type = Type{Type::Function};
                    } else if (eat("??")) {
                        fail("a field without a default"); // only in declarations
                    }
                    record.members.append({name, {type}});
                }
                if (!eat(",")) {
                    expect("}");
                    break;
                }
            }
            return record;
        }
        if (eat("[")) {
            Type tags{Type::Tags};
            while (!eat("]")) {
                if (!rest()) {
                    const QString name = word();
                    tags.members.append({name, eat("(") ? list(")") : QList<Type>{}});
                }
                if (!eat(",")) {
                    expect("]");
                    break;
                }
            }
            return tags;
        }
        if (eat("(")) {
            const QList<Type> items = list(")");
            return items.size() == 1 ? items.first() : Type{Type::Tuple, {}, items};
        }
        const QString name = word();
        if (name[0].isLower() || name[0] == '_')
            return Type{Type::Variable, name};
        return Type{Type::Apply, name, eat("(") ? list(")") : QList<Type>{}};
    }

    QString m_text;
    qsizetype m_pos = 0;
    int m_depth = 0;
};

// The app's type declarations without parameters: `Todo := {...}`.
using Declarations = QHash<QString, Type>;

QJsonObject toJson(const Type &type, const Declarations &declarations, const QString &name = {}, int depth = 0);

// The tag names of a slot union, sorted: which object takes the messages of a
// `Slots.Address(msg, signal)`.
QString tagSignature(const Type &type, const Declarations &declarations)
{
    const Type resolved = type.kind == Type::Apply ? declarations.value(type.name) : type;
    if (resolved.kind != Type::Tags)
        return {};
    QStringList names;
    for (const Type::Member &tag : resolved.members)
        names.append(tag.name);
    names.sort();
    return names.join(',');
}

// The objects by `tagSignature` of their slots; "" where two have the same.
QHash<QString, QString> &kindBySlots()
{
    static QHash<QString, QString> kinds;
    return kinds;
}

// The type declarations read from the app's other modules (see `readDocs`).
QSet<QString> &moduleTypes()
{
    static QSet<QString> names;
    return names;
}

QJsonArray membersToJson(const Type &tags, const Declarations &declarations, int depth)
{
    QJsonArray out;
    for (const Type::Member &tag : tags.members) {
        QJsonArray payloads;
        for (const Type &payload : tag.types)
            payloads.append(toJson(payload, declarations, {}, depth));
        out.append(QJsonObject{{"name", tag.name}, {"payloads", payloads}});
    }
    return out;
}

QJsonObject toJson(const Type &type, const Declarations &declarations, const QString &name, int depth)
{
    const QJsonObject other{{"k", "other"}};
    if (depth > 12) // a recursive type
        return other;
    switch (type.kind) {
    case Type::Apply: {
        static const QHash<QString, QString> builtin{
            {"U8", "int"},     {"I8", "int"},     {"U16", "int"}, {"I16", "int"},   {"U32", "int"},
            {"I32", "int"},    {"U64", "int"},    {"I64", "int"}, {"U128", "int"},  {"I128", "int"},
            {"F32", "float"},  {"F64", "float"},  {"Dec", "float"}, {"Bool", "bool"}, {"Str", "str"}};
        // A `QtList` is a list to QML.
        if ((type.name == "List" || type.name.section('.', -1) == "QtList") && type.args.size() == 1)
            return {{"k", "list"}, {"of", toJson(type.args[0], declarations, {}, depth + 1)}};
        // `QtObject.shown(list, f)`: a list of what `f` gives.
        if (type.name.section('.', -1) == "Shown" && type.args.size() == 2)
            return {{"k", "list"}, {"of", toJson(type.args[1], declarations, {}, depth + 1)}};
        if (type.name.section('.', -1) == "Address" && type.args.size() == 2)
            return {{"k", "object"}, {"kind", kindBySlots().value(tagSignature(type.args[0], declarations))}};
        if (!type.args.isEmpty())
            return other;
        if (const auto kind = builtin.constFind(type.name); kind != builtin.constEnd())
            return {{"k", *kind}};
        const auto declared = declarations.constFind(type.name);
        if (declared == declarations.constEnd())
            return other;
        // A record from another module keeps no name, as when it wasn't read:
        // QML's row types are then named after the prop, as before.
        const QString declaredName = moduleTypes().contains(type.name) ? QString() : type.name.section('.', -1);
        return toJson(*declared, declarations, declaredName, depth + 1);
    }
    case Type::Record: {
        QJsonArray fields;
        for (const Type::Member &field : type.members)
            fields.append(QJsonObject{{"name", field.name}, {"type", toJson(field.types[0], declarations, {}, depth + 1)}});
        return {{"k", "record"}, {"name", name}, {"fields", fields}};
    }
    case Type::Tags:
        return {{"k", "tags"}, {"name", name}, {"tags", membersToJson(type, declarations, depth + 1)}};
    default:
        return other;
    }
}

// Where a strong handle (`Slots.Owned`) is in a `List`, `Dict`, `Set` or `Box`,
// at any depth: dropping a row of a plain list leaves it in the list's block
// (a "seamless slice"), so its object lives on. `QtList` and `QtCache` free a
// row at once. `path` is the field of the state, `holder` the outermost of
// those types around it (empty while there is none).
void findHandles(const Type &type, const Declarations &declarations, const QString &path, const QString &holder,
                 bool direct, QStringList &out, int depth = 0)
{
    if (depth > 12) // a recursive type
        return;
    switch (type.kind) {
    case Type::Apply: {
        const QString name = type.name.section('.', -1);
        if (name == "Owned") {
            if (!holder.isEmpty())
                out.append(QString("%1 is a %2(%3Owned(...)%4): keep handles in a QtList or QtCache, where removing "
                                   "frees them at once")
                               .arg(path, holder, direct ? "" : "... ", direct ? "" : " ..."));
            return;
        }
        if (name == "List" || name == "Set" || name == "Box" || name == "Dict") {
            for (const Type &arg : type.args)
                findHandles(arg, declarations, path, holder.isEmpty() ? name : holder,
                            holder.isEmpty() && type.args.size() == 1, out, depth + 1);
            return;
        }
        for (const Type &arg : type.args)
            findHandles(arg, declarations, path, holder, false, out, depth + 1);
        if (type.args.isEmpty())
            if (const auto declared = declarations.constFind(type.name); declared != declarations.constEnd())
                findHandles(*declared, declarations, path, holder, direct, out, depth + 1);
        return;
    }
    case Type::Record:
        for (const Type::Member &field : type.members)
            for (const Type &each : field.types)
                findHandles(each, declarations, holder.isEmpty() ? path + '.' + field.name : path, holder, false, out,
                            depth + 1);
        return;
    case Type::Tags:
    case Type::Tuple:
        for (const Type::Member &tag : type.members)
            for (const Type &each : tag.types)
                findHandles(each, declarations, path, holder, false, out, depth + 1);
        for (const Type &each : type.args)
            findHandles(each, declarations, path, holder, false, out, depth + 1);
        return;
    default:
        return;
    }
}

// The tags of a slot or signal union.
QJsonArray tagsOf(const Type &type, const Declarations &declarations)
{
    const Type resolved = type.kind == Type::Apply ? declarations.value(type.name) : type;
    return resolved.kind == Type::Tags ? membersToJson(resolved, declarations, 0) : QJsonArray{};
}

// Whether a type is `name(arg)` from QtObject: `Whole(state)`, `Writable(fields)`.
bool isMarker(const Type &type, const char *name)
{
    return type.kind == Type::Apply && type.name.section('.', -1) == name && type.args.size() == 1;
}

// `with_computed` adds to the props as `(props, more)`, `with_setters_for` as
// `(props, Writable(fields))`: fields QML may assign. An object made with
// `create` has `Whole(state)`, the state's fields, but only until something
// adds props: in a tuple it has none. `part` counts the records, which Roc
// encodes one after the other, each in the order of its field names.
void addProps(const Type &type, const Declarations &declarations, QJsonArray &out, int &part, bool writable = false)
{
    if (type.kind == Type::Tuple) {
        for (const Type &each : type.args)
            if (!isMarker(each, "Whole"))
                addProps(each, declarations, out, part);
        return;
    }
    if (isMarker(type, "Whole") || isMarker(type, "Writable")) {
        addProps(type.args[0], declarations, out, part, isMarker(type, "Writable"));
        return;
    }
    const Type props = type.kind == Type::Apply ? declarations.value(type.name) : type;
    for (const Type::Member &prop : props.members) {
        QJsonObject json{{"name", prop.name}, {"part", part}, {"type", toJson(prop.types[0], declarations)}};
        if (writable)
            json.insert("writable", true);
        out.append(json);
    }
    ++part;
}

QString plainText(QString html)
{
    static const QRegularExpression tag("<[^>]+>");
    html.remove(tag);
    return html.replace("&gt;", ">").replace("&lt;", "<").replace("&#39;", "'").replace("&quot;", "\"").replace("&amp;", "&").trimmed();
}

QString readText(const QString &path)
{
    QFile file(path);
    return file.open(QIODevice::ReadOnly) ? QString::fromUtf8(file.readAll()) : QString();
}

// `Name := type`, `Name : type`, or just `:= type`. Declarations this can't
// parse (with parameters, defaults or functions) only lose their details.
void declare(Declarations &declarations, const QString &name, const QString &code)
{
    static const QRegularExpression head("^[A-Za-z0-9_.]*\\s*(:=|::|:)\\s*");
    const QRegularExpressionMatch match = head.match(code);
    if (!match.hasMatch())
        return;
    QString body = code.mid(match.capturedLength());
    static const QRegularExpression defaults("\\?\\?[^,}]*");
    body.remove(defaults);
    if (body.endsWith('.'))
        body.chop(1);
    try {
        declarations.insert(name, Parser(body).parse());
    } catch (const std::exception &) {
    }
}

struct Builder
{
    QString name;   // qt_todos
    QString object; // Todos
};

QJsonArray readDocs(const QDir &docs, const QString &module, const QStringList &appModules, const QList<Builder> &builders,
                    QStringList &problems)
{
    static const auto dotAll = QRegularExpression::DotMatchesEverythingOption;
    static const QRegularExpression entry(
        "<article class=\"entry entry-(value|type)\" id=\"([^\"]+)\">(.*?)</article>", dotAll);
    static const QRegularExpression code("<code class=\"entry-(?:signature|type-def)-code\">(.*?)</code>", dotAll);
    static const QRegularExpression typeModule(
        "<h1 class=\"module-name\">([^<]+)</h1>.{0,40}?<pre class=\"entry-type-def\"><code "
        "class=\"entry-type-def-code\">(.*?)</code>",
        dotAll);

    Declarations declarations;
    // A module that is a type (Todo.roc) has its declaration under the title.
    for (const QString &dir : docs.entryList(QDir::Dirs | QDir::NoDotAndDotDot)) {
        const QRegularExpressionMatch match = typeModule.match(readText(docs.filePath(dir + "/index.html")));
        if (dir != module && match.hasMatch())
            declare(declarations, match.captured(1).trimmed(), plainText(match.captured(2)));
    }
    // The types inside the app's own modules (`TodoItem.Msg`), which `roc docs`
    // prints without the module's name. Where two modules have the same name,
    // the first one, by file name, is taken; main.roc's own come after and win.
    moduleTypes().clear();
    for (const QString &other : appModules) {
        const QString html = readText(docs.filePath(other + "/index.html"));
        for (auto it = entry.globalMatch(html); it.hasNext();) {
            const QRegularExpressionMatch match = it.next();
            const QRegularExpressionMatch codeMatch = code.match(match.captured(3));
            const QString name = match.captured(2).mid(other.size() + 1);
            if (match.captured(1) == "type" && codeMatch.hasMatch() && !declarations.contains(name)) {
                declare(declarations, name, plainText(codeMatch.captured(1)));
                moduleTypes().insert(name);
            }
        }
    }

    QHash<QString, QString> values;
    const QString html = readText(docs.filePath(module + "/index.html"));
    for (auto it = entry.globalMatch(html); it.hasNext();) {
        const QRegularExpressionMatch match = it.next();
        const QRegularExpressionMatch codeMatch = code.match(match.captured(3));
        if (!codeMatch.hasMatch())
            continue;
        const QString name = match.captured(2).mid(module.size() + 1);
        const QString text = plainText(codeMatch.captured(1));
        if (match.captured(1) == "type") {
            declare(declarations, name, text);
            moduleTypes().remove(name);
        }
        else
            values.insert(name, text.mid(text.indexOf(':') + 1).trimmed());
    }

    QList<Type> types;
    kindBySlots().clear();
    for (const Builder &builder : builders) {
        const QString text = values.value(ProbeFilePrefix + builder.name);
        if (text.isEmpty())
            throw std::runtime_error("no type for " + builder.name.toStdString());
        const Type type = Parser(text).parse();
        if (type.kind != Type::Apply || type.name.section('.', -1) != "QtObject" || type.args.size() != 6)
            throw std::runtime_error("unexpected type for " + builder.name.toStdString());
        const QString signature = tagSignature(type.args[2], declarations);
        if (!signature.isEmpty())
            kindBySlots().insert(signature, kindBySlots().contains(signature) ? QString() : builder.object);
        types.append(type);
    }
    QJsonArray objects;
    for (qsizetype i = 0; i < builders.size(); ++i) {
        const Builder &builder = builders[i];
        const Type &type = types[i];
        findHandles(type.args[0], declarations, builder.object, {}, false, problems);
        QJsonArray propList;
        int part = 0;
        addProps(type.args[1], declarations, propList, part);
        objects.append(QJsonObject{{"object", builder.object},
                                   {"slots", tagsOf(type.args[2], declarations)},
                                   {"signals", tagsOf(type.args[3], declarations)},
                                   {"props", propList}});
    }
    return objects;
}

} // namespace

ProbedTypes probeTypes(const QString &mainRoc)
{
    const QFileInfo main(mainRoc);
    const QString source = readText(mainRoc);

    // main.roc, then the app's modules beside it (`Todos.roc`), which may have
    // builders too: `qt = QtObject.create_many(TodoItem, ...)` inside `TodoItem := [].{ ... }`.
    struct File
    {
        QString module; // "" for main.roc
        QString text;
    };
    QList<File> files{{{}, source}};
    QStringList appModules;
    static const QRegularExpression header("^\\s*(app|platform|package)\\s*\\[");
    for (const QFileInfo &file : main.absoluteDir().entryInfoList({"*.roc"}, QDir::Files, QDir::Name)) {
        if (file == main || file.fileName().startsWith(ProbeFilePrefix))
            continue;
        const QString text = readText(file.absoluteFilePath());
        if (!header.match(text).hasMatch()) {
            files.append({file.completeBaseName(), text});
            appModules.append(file.completeBaseName());
        }
    }

    static const auto multiline = QRegularExpression::MultilineOption;
    static const QRegularExpression address(
        "^\\s*([a-z_][A-Za-z0-9_]*)\\s*=\\s*QtObject\\.address\\(\\s*([A-Z][A-Za-z0-9_]*)", multiline);
    // The target: a tag (`TodoItem`), `QtObject.address(Todos)`, or a name
    // given an address (`todos`, `Types.todos`).
    static const QRegularExpression create("^\\s*([a-z_][A-Za-z0-9_]*)\\s*=\\s*QtObject\\.create(?:_many)?\\(\\s*"
                                           "(?:QtObject\\.address\\(\\s*)?([A-Za-z_][A-Za-z0-9_.]*)",
                                           multiline);
    QHash<QString, QString> tagOf; // todos -> Todos
    for (const File &file : files)
        for (auto it = address.globalMatch(file.text); it.hasNext();) {
            const QRegularExpressionMatch match = it.next();
            tagOf.insert(match.captured(1), match.captured(2));
        }
    QList<Builder> builders;
    QString probeSource = source + '\n';
    for (const File &file : files) {
        bool imported = false;
        for (auto it = create.globalMatch(file.text); it.hasNext();) {
            const QRegularExpressionMatch match = it.next();
            const QString target = match.captured(2);
            const QString object = target[0].isUpper() && !target.contains('.') ? target
                                                                                : tagOf.value(target.section('.', -1));
            if (object.isEmpty())
                continue;
            if (file.module.isEmpty()) {
                builders.append({match.captured(1), object});
                probeSource += QString("\n%1%2 = %2\n").arg(ProbeFilePrefix, match.captured(1));
                continue;
            }
            // `TodoItem.qt`, from a module that main.roc may not import.
            if (!imported)
                probeSource += "\nimport " + file.module + '\n';
            imported = true;
            const QString alias = "module_" + file.module.toLower() + '_' + match.captured(1);
            builders.append({alias, object});
            probeSource += QString("\n%1%2 = %3.%4\n").arg(ProbeFilePrefix, alias, file.module, match.captured(1));
        }
    }
    if (builders.isEmpty())
        return {{}, "found no objects made with QtObject.create or QtObject.create_many in " + main.fileName() +
                        " or the modules beside it"};

    const QString module = ProbeFilePrefix + main.completeBaseName();
    QFile probe(main.absoluteDir().filePath(module + ".roc"));
    QTemporaryDir out;
    if (!out.isValid() || !probe.open(QIODevice::WriteOnly))
        return {{}, "can't write " + probe.fileName()};
    probe.write(probeSource.toUtf8());
    probe.close();

    QProcess docs;
    docs.setProcessChannelMode(QProcess::MergedChannels);
    docs.start("roc", {"docs", probe.fileName(), "--output=" + out.path()});
    const bool finished = docs.waitForFinished(60000);
    probe.remove();
    if (!finished || docs.exitStatus() != QProcess::NormalExit || (docs.exitCode() != 0 && docs.exitCode() != 2))
        return {{}, "roc docs failed: " + (finished ? QString::fromUtf8(docs.readAll()) : docs.errorString())};
    try {
        QStringList problems;
        const QJsonArray objects = readDocs(QDir(out.path()), module, appModules, builders, problems);
        problems.removeDuplicates();
        return {QJsonDocument(QJsonObject{{"objects", objects}}).toJson(), {}, problems,
                source.contains("# roc-qt: handles in a List on purpose")};
    } catch (const std::exception &problem) {
        return {{}, QString("didn't understand what roc docs wrote (%1); this needs the Roc version in README.md")
                        .arg(problem.what())};
    }
}
