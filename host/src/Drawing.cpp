#include "Drawing.h"

#include <QGuiApplication>
#include <QHoverEvent>
#include <QJSValue>
#include <QKeySequence>
#include <QLinearGradient>
#include <QMouseEvent>
#include <QPainter>
#include <QPainterPath>
#include <QQmlComponent>
#include <QQmlContext>
#include <QQmlEngine>
#include <QStyleHints>
#include <QTouchEvent>
#include <QWheelEvent>

#include <algorithm>
#include <cmath>

#include "RocListModel.h"

namespace {

constexpr double WheelNotch = 48; // pixels, as in roc-native-windows

// A tag as it arrives: `{ Name: payload }`, or `"Name"`.
std::pair<QString, QVariant> tagOf(const QVariant &value)
{
    const QVariantMap map = value.toMap();
    return map.isEmpty() ? std::pair(value.toString(), QVariant()) : std::pair(map.firstKey(), map.first());
}

QRectF rectOf(const QVariant &value)
{
    const QVariantMap map = value.toMap();
    return QRectF(map["x"].toDouble(), map["y"].toDouble(), map["w"].toDouble(), map["h"].toDouble());
}

QPointF pointOf(const QVariantMap &map) { return {map["x"].toDouble(), map["y"].toDouble()}; }

// `{ xs, ys }`: a list of points would take three times the memory.
QPolygonF pointsOf(const QVariantMap &map)
{
    const QVariantList xs = map["xs"].toList(), ys = map["ys"].toList();
    const qsizetype count = qMin(xs.size(), ys.size());
    QPolygonF points;
    points.reserve(count);
    for (qsizetype i = 0; i < count; ++i)
        points.append({xs[i].toDouble(), ys[i].toDouble()});
    return points;
}

double distanceToSegment(QPointF p, QPointF a, QPointF b)
{
    const QPointF ab = b - a, ap = p - a;
    const double length = QPointF::dotProduct(ab, ab);
    const double t = length > 0 ? std::clamp(QPointF::dotProduct(ap, ab) / length, 0.0, 1.0) : 0;
    const QPointF d = ap - t * ab;
    return std::hypot(d.x(), d.y());
}

QVariantMap keysOf(Qt::KeyboardModifiers modifiers)
{
    return {{"ctrl", modifiers.testFlag(Qt::ControlModifier)},
            {"shift", modifiers.testFlag(Qt::ShiftModifier)},
            {"alt", modifiers.testFlag(Qt::AltModifier)}};
}

} // namespace

void Drawing::registerType(const char *module) { qmlRegisterType<Drawing>(module, 1, 0, "Drawing"); }

Drawing::Drawing(QQuickItem *parent) : QQuickPaintedItem(parent) { setAntialiasing(true); }

Drawing::~Drawing() = default;

// ---- The shapes ----------------------------------------------------------------

Drawing::Shape Drawing::parse(const QVariant &value)
{
    Shape shape;
    const auto [kind, payload] = tagOf(value);
    // The geometry, then the list of styles.
    const QVariantList parts = payload.toList();
    const QVariantMap geometry = parts.value(0).toMap();
    if (kind == "Rect") {
        shape.kind = Kind::Rect;
        shape.rect = rectOf(geometry);
    } else if (kind == "Circle") {
        shape.kind = Kind::Circle;
        shape.at = pointOf(geometry);
        shape.radius = geometry["r"].toDouble();
    } else if (kind == "Polyline" || kind == "Polygon") {
        shape.kind = kind == "Polygon" ? Kind::Polygon : Kind::Polyline;
        shape.points = pointsOf(geometry);
    } else if (kind == "Text") {
        shape.kind = Kind::Text;
        shape.at = pointOf(geometry);
        shape.text = geometry["text"].toString();
    } else {
        qWarning("roc-qt: Drawing doesn't know the shape %s", qPrintable(kind));
    }
    for (const QVariant &style : parts.value(1).toList()) {
        const auto [name, what] = tagOf(style);
        const QVariantList both = what.toList(); // of a style with two values
        if (name == "Fill") {
            shape.fill = what.toString();
        } else if (name == "Gradient") {
            for (const QVariant &stop : both)
                shape.gradient.append({stop.toList().value(0).toDouble(), stop.toList().value(1).toString()});
        } else if (name == "Stroke") {
            shape.stroke = both.value(0).toString();
            shape.strokeWidth = both.value(1).toDouble();
        } else if (name == "Dash") {
            for (const QVariant &length : both)
                shape.dash.append(length.toDouble());
        } else if (name == "Opacity") {
            shape.opacity = what.toDouble();
        } else if (name == "Corner") {
            shape.radius = what.toDouble();
        } else if (name == "Size") {
            shape.textSize = what.toDouble();
        } else if (name == "Bold") {
            shape.bold = true;
        } else if (name == "Anchor") {
            const QString side = what.toString();
            shape.anchor = side == "Left" ? Anchor::Left
                : side == "Right"         ? Anchor::Right
                : side == "Top"           ? Anchor::Top
                : side == "Bottom"        ? Anchor::Bottom
                                          : Anchor::Center;
        } else if (name == "Offset") {
            shape.offset = {both.value(0).toDouble(), both.value(1).toDouble()};
        } else if (name == "Rotate") {
            shape.rotation = what.toDouble();
        } else if (name == "Fixed") {
            shape.fixed = true;
        } else if (name == "Clip") {
            shape.clip = rectOf(what);
        } else if (name == "Mark") {
            const QVariantMap mark = what.toMap();
            shape.mark = Mark{mark["layer"].toString(), mark["label"].toString(), mark["id"].toLongLong()};
        } else {
            qWarning("roc-qt: Drawing doesn't know the style %s", qPrintable(name));
        }
    }
    return shape;
}

void Drawing::setShapes(const QVariant &shapes)
{
    if (shapes == m_source)
        return;
    if (m_model)
        m_model->disconnect(this);
    m_source = shapes;
    m_model = qobject_cast<RocListModel *>(shapes.value<QObject *>());
    if (m_model) {
        // Only the rows Roc changed.
        connect(m_model, &QAbstractItemModel::dataChanged, this, [this](const QModelIndex &from, const QModelIndex &to) {
            for (int i = from.row(); i <= to.row(); ++i)
                m_shapes[i] = parse(m_model->get(i));
            changed();
        });
        connect(m_model, &QAbstractItemModel::rowsInserted, this, [this](const QModelIndex &, int from, int to) {
            std::vector<Shape> added;
            for (int i = from; i <= to; ++i)
                added.push_back(parse(m_model->get(i)));
            m_shapes.insert(m_shapes.begin() + from, added.begin(), added.end());
            changed();
        });
        connect(m_model, &QAbstractItemModel::rowsRemoved, this, [this](const QModelIndex &, int from, int to) {
            m_shapes.erase(m_shapes.begin() + from, m_shapes.begin() + to + 1);
            changed();
        });
        connect(m_model, &QAbstractItemModel::modelReset, this, &Drawing::reset);
    }
    reset();
    Q_EMIT shapesChanged();
}

void Drawing::reset()
{
    m_shapes.clear();
    const QVariant source =
        m_source.metaType() == QMetaType::fromType<QJSValue>() ? m_source.value<QJSValue>().toVariant() : m_source;
    for (const QVariant &shape : m_model ? m_model->toList() : source.toList())
        m_shapes.push_back(parse(shape));
    changed();
}

void Drawing::changed()
{
    update();
    polish();
}

void Drawing::setView(const QVariant &view)
{
    if (view == m_view)
        return;
    m_view = view;
    const QVariantMap map = view.toMap();
    m_pan = {map.value("x", 0).toDouble(), map.value("y", 0).toDouble()};
    m_scaleX = map.value("scale_x", 1).toDouble();
    m_scaleY = map.value("scale_y", 1).toDouble();
    changed();
    Q_EMIT viewChanged();
}

void Drawing::setWorld(const QSizeF &world)
{
    if (world == m_world)
        return;
    m_world = world;
    changed();
    Q_EMIT worldChanged();
}

void Drawing::setColors(const QVariantMap &colors)
{
    if (colors == m_colors)
        return;
    m_colors = colors;
    m_known.clear();
    update();
    Q_EMIT colorsChanged();
}

// "axis", "#0072b2" or "steelblue"; "axis*0.5" is half as opaque.
QColor Drawing::color(const QString &name) const
{
    const auto known = m_known.constFind(name);
    if (known != m_known.constEnd())
        return *known;
    const QString base = name.section('*', 0, 0);
    const auto own = m_colors.constFind(base);
    QColor result = own != m_colors.constEnd() ? own->value<QColor>() : QColor::fromString(base);
    if (!result.isValid())
        qWarning("roc-qt: Drawing doesn't know the colour \"%s\"", qPrintable(name));
    else if (name.contains('*'))
        result.setAlphaF(result.alphaF() * name.section('*', 1).toFloat());
    m_known.insert(name, result);
    return result;
}

// ---- Places --------------------------------------------------------------------

QPointF Drawing::place(const Shape &shape, QPointF p) const
{
    if (shape.fixed)
        return p;
    if (!m_world.isEmpty()) {
        const double fit = qMin(width() / m_world.width(), height() / m_world.height());
        p = {(width() - m_world.width() * fit) / 2 + p.x() * fit, (height() - m_world.height() * fit) / 2 + p.y() * fit};
    }
    return {p.x() * m_scaleX + m_pan.x(), p.y() * m_scaleY + m_pan.y()};
}

QPointF Drawing::toWorld(QPointF pixel) const
{
    QPointF p((pixel.x() - m_pan.x()) / m_scaleX, (pixel.y() - m_pan.y()) / m_scaleY);
    if (!m_world.isEmpty()) {
        const double fit = qMin(width() / m_world.width(), height() / m_world.height());
        p = {(p.x() - (width() - m_world.width() * fit) / 2) / fit, (p.y() - (height() - m_world.height() * fit) / 2) / fit};
    }
    return p;
}

QPolygonF Drawing::place(const Shape &shape) const
{
    QPolygonF placed;
    placed.reserve(shape.points.size());
    for (const QPointF &p : shape.points)
        placed.append(place(shape, p) + shape.offset);
    return placed;
}

QRectF Drawing::placeRect(const Shape &shape) const
{
    return QRectF(place(shape, shape.rect.topLeft()), place(shape, shape.rect.bottomRight()))
        .normalized()
        .translated(shape.offset);
}

QRectF Drawing::bounds(const Shape &shape) const
{
    switch (shape.kind) {
    case Kind::Rect:
        return placeRect(shape);
    case Kind::Polyline:
    case Kind::Polygon:
        return place(shape).boundingRect();
    default: {
        const QPointF center = place(shape, shape.at) + shape.offset;
        return {center.x() - shape.radius, center.y() - shape.radius, 2 * shape.radius, 2 * shape.radius};
    }
    }
}

bool Drawing::hits(const Shape &shape, QPointF pixel) const
{
    if (shape.clip && !shape.clip->contains(pixel))
        return false;
    switch (shape.kind) {
    case Kind::Rect:
        return placeRect(shape).contains(pixel);
    case Kind::Circle: {
        const QPointF d = pixel - place(shape, shape.at) - shape.offset;
        return std::hypot(d.x(), d.y()) <= shape.radius;
    }
    case Kind::Polygon:
        return place(shape).containsPoint(pixel, Qt::OddEvenFill);
    case Kind::Polyline: {
        const QPolygonF line = place(shape);
        for (qsizetype i = 1; i < line.size(); ++i)
            if (distanceToSegment(pixel, line[i - 1], line[i]) <= qMax(4.0, shape.strokeWidth / 2))
                return true;
        return false;
    }
    default:
        return false;
    }
}

const Drawing::Shape *Drawing::shapeAt(QPointF pixel) const
{
    const auto found = std::find_if(m_shapes.rbegin(), m_shapes.rend(),
                                    [&](const Shape &shape) { return shape.mark && hits(shape, pixel); });
    return found == m_shapes.rend() ? nullptr : &*found;
}

// ---- Painting --------------------------------------------------------------------

void Drawing::paint(QPainter *painter)
{
    const QRectF everything(0, 0, width(), height());
    for (const Shape &shape : m_shapes) {
        painter->save();
        if (shape.clip)
            painter->setClipRect(*shape.clip);
        painter->setOpacity(shape.opacity);
        QPen pen(Qt::NoPen);
        if (!shape.stroke.isEmpty()) {
            pen = QPen(color(shape.stroke), shape.strokeWidth, Qt::SolidLine, Qt::RoundCap, Qt::RoundJoin);
            if (!shape.dash.isEmpty()) {
                QList<qreal> pattern = shape.dash; // Qt counts in line widths
                for (qreal &length : pattern)
                    length /= qMax(shape.strokeWidth, 0.1);
                pen.setCapStyle(Qt::FlatCap);
                pen.setDashPattern(pattern);
            }
        }
        painter->setPen(pen);
        if (!shape.gradient.isEmpty()) {
            const QRectF box = bounds(shape);
            QLinearGradient gradient(box.topLeft(), box.bottomLeft());
            for (const auto &[at, name] : shape.gradient)
                gradient.setColorAt(at, color(name));
            painter->setBrush(gradient);
        } else {
            painter->setBrush(shape.fill.isEmpty() ? QBrush() : QBrush(color(shape.fill)));
        }

        switch (shape.kind) {
        case Kind::Rect:
            painter->drawRoundedRect(placeRect(shape), shape.radius, shape.radius);
            break;
        case Kind::Circle:
            painter->drawEllipse(place(shape, shape.at) + shape.offset, shape.radius, shape.radius);
            break;
        case Kind::Polyline: {
            // Only the parts that can be seen.
            const QPolygonF line = place(shape);
            const double margin = shape.strokeWidth + 1;
            const QRectF visible = everything.adjusted(-margin, -margin, margin, margin);
            qsizetype from = -1;
            for (qsizetype i = 1; i <= line.size(); ++i) {
                const bool seen = i < line.size()
                    && qMax(line[i - 1].x(), line[i].x()) >= visible.left()
                    && qMin(line[i - 1].x(), line[i].x()) <= visible.right()
                    && qMax(line[i - 1].y(), line[i].y()) >= visible.top()
                    && qMin(line[i - 1].y(), line[i].y()) <= visible.bottom();
                if (seen && from < 0) {
                    from = i - 1;
                } else if (!seen && from >= 0) {
                    // In pieces, which is faster: QPainter looks for crossings in all of it.
                    const qsizetype piece = shape.dash.isEmpty() ? 16 : line.size();
                    for (qsizetype start = from; start + 1 < i; start += piece)
                        painter->drawPolyline(line.constData() + start, static_cast<int>(qMin(piece + 1, i - start)));
                    from = -1;
                }
            }
            break;
        }
        case Kind::Polygon:
            painter->drawPolygon(place(shape));
            break;
        case Kind::Text: {
            QFont font = QGuiApplication::font();
            font.setPixelSize(qMax(1, qRound(shape.textSize)));
            font.setWeight(shape.bold ? QFont::DemiBold : QFont::Normal);
            const QFontMetricsF metrics(font);
            const double w = metrics.horizontalAdvance(shape.text), h = metrics.height();
            // From the point to the top left corner of the text.
            QPointF corner(-w / 2, -h / 2);
            if (shape.anchor == Anchor::Left)
                corner.setX(0);
            else if (shape.anchor == Anchor::Right)
                corner.setX(-w);
            else if (shape.anchor == Anchor::Top)
                corner.setY(0);
            else if (shape.anchor == Anchor::Bottom)
                corner.setY(-h);
            const QPointF baseline = corner + QPointF(0, metrics.ascent());
            painter->translate(place(shape, shape.at) + shape.offset);
            painter->rotate(shape.rotation);
            if (pen.style() != Qt::NoPen) {
                // A halo: the outline goes behind the letters.
                QPainterPath letters;
                letters.addText(baseline, font, shape.text);
                painter->strokePath(letters, pen);
            }
            painter->setFont(font);
            painter->setPen(color(shape.fill.isEmpty() ? QStringLiteral("black") : shape.fill));
            painter->drawText(baseline, shape.text);
            break;
        }
        case Kind::Nothing:
            break;
        }
        painter->restore();
    }
}

void Drawing::geometryChange(const QRectF &now, const QRectF &before)
{
    QQuickPaintedItem::geometryChange(now, before);
    if (now.size() == before.size())
        return;
    changed();
    if (!now.isEmpty())
        send("Resize", {{"w", now.width()}, {"h", now.height()}});
}

// ---- The marks, for screen readers and UI tests ------------------------------------

void Drawing::updatePolish()
{
    size_t used = 0;
    for (const Shape &shape : m_shapes) {
        if (!shape.mark || shape.mark->label.isEmpty())
            continue;
        if (used == m_markItems.size()) {
            if (!m_markType) {
                m_markType = std::make_unique<QQmlComponent>(qmlEngine(this));
                m_markType->setData("import QtQuick\n"
                                    "Item {\n"
                                    "    property string label\n"
                                    "    signal pressed\n"
                                    "    Accessible.role: Accessible.Graphic\n"
                                    "    Accessible.name: label\n"
                                    "    Accessible.onPressAction: pressed()\n"
                                    "}\n", {});
            }
            auto *item = qobject_cast<QQuickItem *>(m_markType->create(qmlContext(this)));
            if (!item) {
                qWarning("roc-qt: %s", qPrintable(m_markType->errorString()));
                return;
            }
            item->setParent(this);
            item->setParentItem(this);
            connect(item, SIGNAL(pressed()), this, SLOT(markPressed()));
            m_markItems.push_back(item);
        }
        QQuickItem *item = m_markItems[used++];
        const QRectF box = bounds(shape);
        item->setPosition(box.topLeft());
        item->setSize(box.size());
        item->setProperty("label", shape.mark->label);
        item->setVisible(true);
    }
    for (size_t i = used; i < m_markItems.size(); ++i)
        m_markItems[i]->setVisible(false);
}

void Drawing::markPressed()
{
    if (const auto *item = qobject_cast<QQuickItem *>(sender()))
        click(item->position() + QPointF(item->width() / 2, item->height() / 2));
}

QList<Drawing::Mark> Drawing::marks(const QString &layer) const
{
    QList<Mark> found;
    for (const Shape &shape : m_shapes)
        if (shape.mark && shape.mark->layer == layer)
            found.append(*shape.mark);
    return found;
}

std::optional<QPointF> Drawing::placeOf(const QString &layer, qint64 id) const
{
    for (const Shape &shape : m_shapes)
        if (shape.mark && shape.mark->layer == layer && shape.mark->id == id)
            return bounds(shape).center();
    return std::nullopt;
}

// ---- What the user does ----------------------------------------------------------

void Drawing::componentComplete()
{
    QQuickPaintedItem::componentComplete();
    // One without `onInput` leaves the mouse to what is around it.
    m_interactive = isSignalConnected(QMetaMethod::fromSignal(&Drawing::input));
    if (!m_interactive)
        return;
    setAcceptedMouseButtons(Qt::LeftButton);
    setAcceptHoverEvents(true);
    setAcceptTouchEvents(true);
    setActiveFocusOnTab(true);
    if (!size().isEmpty())
        send("Resize", {{"w", width()}, {"h", height()}});
}

void Drawing::send(const char *tag, const QVariantMap &fields)
{
    if (m_interactive)
        Q_EMIT input(QVariantMap{{QString::fromLatin1(tag), fields}});
}

QVariant Drawing::point(QPointF pixel) const
{
    const QPointF world = toWorld(pixel);
    return QVariantMap{{"x", pixel.x()}, {"y", pixel.y()}, {"world_x", world.x()}, {"world_y", world.y()}};
}

QVariant Drawing::markAt(QPointF pixel) const
{
    const Shape *shape = shapeAt(pixel);
    if (!shape)
        return QStringLiteral("NoMark");
    return QVariantMap{{"Mark", QVariantMap{{"layer", shape->mark->layer}, {"id", shape->mark->id}}}};
}

void Drawing::click(QPointF at) { send("Click", {{"at", point(at)}, {"mark", markAt(at)}}); }

void Drawing::drag(const char *phase, QPointF to, Qt::KeyboardModifiers modifiers)
{
    const QPointF moved = to - m_last;
    m_last = to;
    send("Drag", {{"phase", QString::fromLatin1(phase)}, {"from", point(m_pressed)}, {"at", point(to)},
                  {"dx", moved.x()}, {"dy", moved.y()}, {"keys", keysOf(modifiers)}});
}

void Drawing::mousePressEvent(QMouseEvent *event)
{
    forceActiveFocus(Qt::MouseFocusReason);
    m_pressed = m_last = event->position();
    m_down = true;
    m_dragging = false;
    setKeepMouseGrab(true); // a Flickable around it doesn't get the drag
}

void Drawing::mouseMoveEvent(QMouseEvent *event)
{
    if (!m_down)
        return;
    const QPointF moved = event->position() - m_pressed;
    const bool starts = !m_dragging && moved.manhattanLength() >= QGuiApplication::styleHints()->startDragDistance();
    m_dragging = m_dragging || starts;
    if (m_dragging)
        drag(starts ? "Begin" : "Update", event->position(), event->modifiers());
}

void Drawing::mouseReleaseEvent(QMouseEvent *event)
{
    if (!m_down)
        return;
    const bool dragged = m_dragging;
    m_down = m_dragging = false;
    setKeepMouseGrab(false);
    if (dragged)
        drag("End", event->position(), event->modifiers());
    else
        click(event->position());
}

// Something else took the mouse in the middle of a drag.
void Drawing::mouseUngrabEvent()
{
    const bool dragged = m_down && m_dragging;
    m_down = m_dragging = false;
    if (dragged)
        drag("Cancel", m_last, {});
}

void Drawing::hoverMoveEvent(QHoverEvent *event)
{
    send("Hover", {{"at", point(event->position())}, {"mark", markAt(event->position())}});
}

void Drawing::hoverLeaveEvent(QHoverEvent *)
{
    if (m_interactive)
        Q_EMIT input(QStringLiteral("Leave"));
}

void Drawing::wheelEvent(QWheelEvent *event)
{
    if (!m_interactive) {
        event->ignore();
        return;
    }
    const QPointF scrolled = QPointF(event->angleDelta()) / -120.0 * WheelNotch;
    send("Wheel", {{"at", point(event->position())}, {"dx", scrolled.x()}, {"dy", scrolled.y()},
                   {"keys", keysOf(event->modifiers())}});
    event->accept();
}

// Two fingers on a touchpad that reports gestures.
bool Drawing::event(QEvent *event)
{
    if (event->type() == QEvent::NativeGesture && m_interactive) {
        const auto *gesture = static_cast<QNativeGestureEvent *>(event);
        if (gesture->gestureType() == Qt::ZoomNativeGesture) {
            send("Pinch", {{"at", point(gesture->position())}, {"scale", 1 + gesture->value()}});
            return true;
        }
    }
    return QQuickPaintedItem::event(event);
}

// Two fingers on a screen. One finger arrives as the mouse.
void Drawing::touchEvent(QTouchEvent *event)
{
    if (event->points().size() != 2 || event->type() == QEvent::TouchEnd || event->type() == QEvent::TouchCancel) {
        m_pinch = 0;
        if (event->points().size() < 2)
            event->ignore();
        return;
    }
    const QPointF a = event->point(0).position(), b = event->point(1).position();
    const double distance = std::hypot(a.x() - b.x(), a.y() - b.y());
    if (m_pinch > 0 && distance > 0 && distance != m_pinch)
        send("Pinch", {{"at", point((a + b) / 2)}, {"scale", distance / m_pinch}});
    m_pinch = distance;
    event->accept();
}

void Drawing::keyPressEvent(QKeyEvent *event)
{
    // Tab moves on to the next control.
    if (!m_interactive || event->key() == Qt::Key_Tab || event->key() == Qt::Key_Backtab) {
        event->ignore();
        return;
    }
    static const QHash<int, QString> names{
        {Qt::Key_Left, "ArrowLeft"}, {Qt::Key_Right, "ArrowRight"}, {Qt::Key_Up, "ArrowUp"},
        {Qt::Key_Down, "ArrowDown"}, {Qt::Key_Return, "Enter"},     {Qt::Key_Enter, "Enter"},
        {Qt::Key_Escape, "Escape"},  {Qt::Key_Space, "Space"},      {Qt::Key_PageUp, "PageUp"},
        {Qt::Key_PageDown, "PageDown"}};
    const QString name = names.value(event->key(), QKeySequence(event->key()).toString());
    send("Key", {{"name", name}, {"keys", keysOf(event->modifiers())}, {"center", point({width() / 2, height() / 2})}});
    event->accept();
}
