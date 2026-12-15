// What `Drawing` is in QML: an item that paints a list of shapes made by Roc
// (platform/Drawing.roc) and tells Roc what the user does with them.
//
//   Drawing {
//       shapes: Graph.shapes                  // a List(Drawing.Shape) prop
//       view: Graph.view                      // a Drawing.View prop; optional
//       colors: ({ axis: "#888" })            // names the shapes can use
//       onInput: event => Graph.canvas(event) // a slot Canvas(Drawing.Event)
//   }
//
// The shapes are parsed once, and after that only the rows that change. They are
// painted with QPainter; the README of the graphics example has measurements.
//
// Positions go from the world (`world`, fitted into the item) through `view`
// to pixels. Radii, line widths, text and offsets are pixels and don't scale.
//
// Marks with a label get an invisible child item each, for screen readers and
// UI tests.
#pragma once

#include <QColor>
#include <QHash>
#include <QPointer>
#include <QPolygonF>
#include <QQuickPaintedItem>
#include <QVariant>

#include <memory>
#include <optional>
#include <vector>

class QQmlComponent;
class RocListModel;

class Drawing : public QQuickPaintedItem
{
    Q_OBJECT
    Q_PROPERTY(QVariant shapes READ shapes WRITE setShapes NOTIFY shapesChanged)
    Q_PROPERTY(QVariant view READ view WRITE setView NOTIFY viewChanged)
    // The part of the world to show at rest, from 0, 0. Empty: pixels.
    Q_PROPERTY(QSizeF world READ world WRITE setWorld NOTIFY worldChanged)
    Q_PROPERTY(QVariantMap colors READ colors WRITE setColors NOTIFY colorsChanged)

public:
    // Adds the type to the QML module `module`.
    static void registerType(const char *module);

    explicit Drawing(QQuickItem *parent = nullptr);
    ~Drawing() override;

    QVariant shapes() const { return m_source; }
    void setShapes(const QVariant &shapes);
    QVariant view() const { return m_view; }
    void setView(const QVariant &view);
    QSizeF world() const { return m_world; }
    void setWorld(const QSizeF &world);
    QVariantMap colors() const { return m_colors; }
    void setColors(const QVariantMap &colors);

    void paint(QPainter *painter) override;

    struct Mark
    {
        QString layer, label;
        qint64 id = 0;
    };
    // For UI tests: the marks of a layer, and where one is, in pixels.
    QList<Mark> marks(const QString &layer) const;
    std::optional<QPointF> placeOf(const QString &layer, qint64 id) const;

Q_SIGNALS:
    void shapesChanged();
    void viewChanged();
    void worldChanged();
    void colorsChanged();
    // A Drawing.Event.
    void input(const QVariant &event);

protected:
    void componentComplete() override;
    void geometryChange(const QRectF &now, const QRectF &before) override;
    void updatePolish() override;
    bool event(QEvent *event) override;
    void mousePressEvent(QMouseEvent *event) override;
    void mouseMoveEvent(QMouseEvent *event) override;
    void mouseReleaseEvent(QMouseEvent *event) override;
    void mouseUngrabEvent() override;
    void hoverMoveEvent(QHoverEvent *event) override;
    void hoverLeaveEvent(QHoverEvent *event) override;
    void wheelEvent(QWheelEvent *event) override;
    void touchEvent(QTouchEvent *event) override;
    void keyPressEvent(QKeyEvent *event) override;

private Q_SLOTS:
    void markPressed();

private:
    enum class Kind { Nothing, Rect, Circle, Polyline, Polygon, Text };
    enum class Anchor { Center, Left, Right, Top, Bottom };
    struct Shape
    {
        Kind kind = Kind::Nothing;
        QRectF rect;       // Rect
        QPointF at;        // Circle, Text
        double radius = 0; // of a circle, or of a rect's corners; pixels
        QPolygonF points;
        QString text;

        QString fill, stroke;
        QList<std::pair<double, QString>> gradient; // top to bottom
        double strokeWidth = 1;
        QList<qreal> dash;
        double opacity = 1;
        double textSize = 12;
        bool bold = false;
        Anchor anchor = Anchor::Center;
        QPointF offset;
        double rotation = 0;
        bool fixed = false; // in pixels: not through `world` and `view`
        std::optional<QRectF> clip;
        std::optional<Mark> mark;
    };
    static Shape parse(const QVariant &value);

    void reset();
    void changed();
    QColor color(const QString &name) const;
    QPointF place(const Shape &shape, QPointF point) const;
    QPolygonF place(const Shape &shape) const;
    QRectF placeRect(const Shape &shape) const;
    QRectF bounds(const Shape &shape) const;
    bool hits(const Shape &shape, QPointF pixel) const;
    const Shape *shapeAt(QPointF pixel) const;
    QPointF toWorld(QPointF pixel) const;
    QVariant point(QPointF pixel) const;
    QVariant markAt(QPointF pixel) const;
    void drag(const char *phase, QPointF to, Qt::KeyboardModifiers modifiers);
    void click(QPointF at);
    void send(const char *tag, const QVariantMap &fields);

    QVariant m_source, m_view;
    QPointer<RocListModel> m_model;
    std::vector<Shape> m_shapes;
    QVariantMap m_colors;
    mutable QHash<QString, QColor> m_known;
    QSizeF m_world;
    double m_scaleX = 1, m_scaleY = 1;
    QPointF m_pan;
    bool m_interactive = false;

    QPointF m_pressed, m_last;
    bool m_down = false, m_dragging = false;
    double m_pinch = 0; // distance of the two fingers, 0 without

    std::unique_ptr<QQmlComponent> m_markType;
    std::vector<QQuickItem *> m_markItems; // children, for the labelled marks
};
