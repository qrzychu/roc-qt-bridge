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
        if (type.name == "List" && type.args.size() == 1)
            return {{"k", "list"}, {"of", toJson(type.args[0], declarations, {}, depth + 1)}};
        if (!type.args.isEmpty())
            return other;
        if (const auto kind = builtin.constFind(type.name); kind != builtin.constEnd())
            return {{"k", *kind}};
        const auto declared = declarations.constFind(type.name);
        if (declared == declarations.constEnd())
            return other;
        return toJson(*declared, declarations, type.name.section('.', -1), depth + 1);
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

// The tags of a slot or signal union.
QJsonArray tagsOf(const Type &type, const Declarations &declarations)
{
    const Type resolved = type.kind == Type::Apply ? declarations.value(type.name) : type;
    return resolved.kind == Type::Tags ? membersToJson(resolved, declarations, 0) : QJsonArray{};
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

QJsonArray readDocs(const QDir &docs, const QString &module, const QList<Builder> &builders)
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

    QHash<QString, QString> values;
    const QString html = readText(docs.filePath(module + "/index.html"));
    for (auto it = entry.globalMatch(html); it.hasNext();) {
        const QRegularExpressionMatch match = it.next();
        const QRegularExpressionMatch codeMatch = code.match(match.captured(3));
        if (!codeMatch.hasMatch())
            continue;
        const QString name = match.captured(2).mid(module.size() + 1);
        const QString text = plainText(codeMatch.captured(1));
        if (match.captured(1) == "type")
            declare(declarations, name, text);
        else
            values.insert(name, text.mid(text.indexOf(':') + 1).trimmed());
    }

    QJsonArray objects;
    for (const Builder &builder : builders) {
        const QString text = values.value(ProbeFilePrefix + builder.name);
        if (text.isEmpty())
            throw std::runtime_error("no type for " + builder.name.toStdString());
        const Type type = Parser(text).parse();
        if (type.kind != Type::Apply || type.name.section('.', -1) != "QtObject" || type.args.size() != 6)
            throw std::runtime_error("unexpected type for " + builder.name.toStdString());
        const Type &propsArg = type.args[1];
        const Type props = propsArg.kind == Type::Apply ? declarations.value(propsArg.name) : propsArg;
        QJsonArray propList;
        for (const Type::Member &prop : props.members)
            propList.append(QJsonObject{{"name", prop.name}, {"type", toJson(prop.types[0], declarations)}});
        objects.append(QJsonObject{{"object", builder.object},
                                   {"slots", tagsOf(type.args[2], declarations)},
                                   {"signals", tagsOf(type.args[4], declarations)},
                                   {"props", propList},
                                   {"sends", tagsOf(type.args[3], declarations)}});
    }
    return objects;
}

} // namespace

QStringList checkTargets(const QByteArray &json, const QStringList &registered)
{
    const auto isNumber = [](const QString &kind) { return kind == "int" || kind == "float"; };
    const QJsonArray objects = QJsonDocument::fromJson(json)["objects"].toArray();
    QHash<QString, QHash<QString, QJsonArray>> slotsOf;
    for (const QJsonValue &object : objects)
        for (const QJsonValue &slot : object["slots"].toArray())
            slotsOf[object["object"].toString()].insert(slot["name"].toString(), slot["payloads"].toArray());

    // All objects share one type for their targets, so one is enough.
    QStringList problems;
    const auto check = [&](const QString &target, const QJsonValue &message) {
        const QString name = message["name"].toString();
        const auto known = slotsOf[target].constFind(name);
        if (known == slotsOf[target].constEnd()) {
            problems.append(QString("%1 has no slot %2").arg(target, name));
            return;
        }
        const QJsonArray sent = message["payloads"].toArray();
        if (sent.size() != known->size()) {
            problems.append(QString("%1's slot %2 takes %3 value(s), not %4").arg(target, name).arg(known->size()).arg(sent.size()));
            return;
        }
        for (qsizetype i = 0; i < sent.size(); ++i) {
            const QJsonObject from = sent[i].toObject(), to = known->at(i).toObject();
            const QString a = from["k"].toString(), b = to["k"].toString();
            if (a == "other" || b == "other")
                continue;
            // A number literal nothing else fixes is a Dec; integral ones arrive.
            if (a != b && !(isNumber(a) && isNumber(b))) {
                problems.append(QString("%1's slot %2 takes a %3, not a %4").arg(target, name, b, a));
                continue;
            }
            // Missing fields may have a default; unknown ones are mistakes.
            QStringList fields;
            for (const QJsonValue &field : to["fields"].toArray())
                fields.append(field["name"].toString());
            for (const QJsonValue &field : from["fields"].toArray())
                if (!fields.contains(field["name"].toString()))
                    problems.append(QString("%1's slot %2 has no field %3").arg(target, name, field["name"].toString()));
        }
    };
    for (const QJsonValue &send : objects.isEmpty() ? QJsonArray{} : objects[0]["sends"].toArray()) {
        const QString target = send["name"].toString();
        const QJsonObject messages = send["payloads"][0].toObject();
        if (!registered.contains(target))
            problems.append(QString("there is no object %1 (registered: %2)").arg(target, registered.join(", ")));
        else if (slotsOf.contains(target) && messages["k"].toString() == "tags")
            for (const QJsonValue &message : messages["tags"].toArray())
                check(target, message);
    }
    return problems;
}

ProbedTypes probeTypes(const QString &mainRoc)
{
    const QFileInfo main(mainRoc);
    const QString source = readText(mainRoc);
    static const QRegularExpression create("^([a-z_][A-Za-z0-9_]*)\\s*=\\s*QtObject\\.create\\(\\s*([A-Z][A-Za-z0-9_]*)",
                                           QRegularExpression::MultilineOption);
    QList<Builder> builders;
    QString probeSource = source + '\n';
    for (auto it = create.globalMatch(source); it.hasNext();) {
        const QRegularExpressionMatch match = it.next();
        builders.append({match.captured(1), match.captured(2)});
        probeSource += QString("\n%1%2 = %2\n").arg(ProbeFilePrefix, match.captured(1));
    }
    if (builders.isEmpty())
        return {{}, "found no `name = QtObject.create(Tag, ...)` in " + main.fileName()};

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
        const QJsonArray objects = readDocs(QDir(out.path()), module, builders);
        return {QJsonDocument(QJsonObject{{"objects", objects}}).toJson(), {}};
    } catch (const std::exception &problem) {
        return {{}, QString("didn't understand what roc docs wrote (%1); this needs the Roc version in README.md")
                        .arg(problem.what())};
    }
}
