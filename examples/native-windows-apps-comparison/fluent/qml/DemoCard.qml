import QtQuick
import QtQuick.Layouts
import "fluent"

// A card of a page: as high as the one next to it. `wide` ones take the row.
Card {
    property bool wide: false

    Layout.fillWidth: true
    Layout.fillHeight: true
    Layout.preferredWidth: 1
    Layout.columnSpan: wide ? (parent as GridLayout)?.columns ?? 1 : 1
    spacing: Look.gap
    padding: Look.gap + 4
}
