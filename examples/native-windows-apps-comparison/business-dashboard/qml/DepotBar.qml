import QtQuick
import QtQuick.Controls.FluentWinUI3

// Delivered of ordered pallets, with a mark where the depot is full.
Item {
    id: depot

    required property Look look
    required property var row
    required property bool picked
    signal clicked

    readonly property real pallet: Math.max(0, width - 320) / 520 // in pixels

    implicitHeight: 36
    Accessible.name: row.name + ": " + row.delivered + " of " + row.demand + ", " + row.capacity + " spaces"

    Rectangle { anchors.fill: parent; radius: 4; color: depot.look.text; opacity: depot.picked ? 0.08 : 0 }
    Label { x: 8; anchors.verticalCenter: parent.verticalCenter; text: depot.row.name; font.weight: depot.picked ? Font.DemiBold : Font.Normal }
    Item {
        x: 130
        anchors.verticalCenter: parent.verticalCenter
        height: 16
        Rectangle { height: 16; radius: 3; width: depot.row.demand * depot.pallet; color: Qt.alpha(depot.look.text, 0.2) }
        Rectangle { height: 16; radius: 3; width: depot.row.delivered * depot.pallet; color: depot.row.met ? depot.look.good : depot.look.second }
        Rectangle { x: depot.row.capacity * depot.pallet - 1; y: -4; width: 2.5; height: 24; color: depot.look.text }
    }
    Row {
        anchors { right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter }
        spacing: 8
        Label { text: depot.row.delivered + " / " + depot.row.demand; color: depot.look.quiet }
        Label { width: 60; horizontalAlignment: Text.AlignRight; text: depot.row.service; font.weight: Font.DemiBold }
        Label { width: 14; text: depot.row.met ? "✓" : "!"; color: depot.row.met ? depot.look.good : depot.look.bad; font.weight: Font.Bold }
    }
    TapHandler { onTapped: depot.clicked() }
}
