import QtQuick
import QtQuick.Controls.FluentWinUI3

// A Popup the app opens and closes: bind `shown`. When the user closes it, with
// Escape or a click next to it, `dismissed` says so.
Popup {
    id: flyout

    property bool shown: false

    signal dismissed

    padding: 16
    focus: true
    onShownChanged: shown ? open() : close()
    Component.onCompleted: if (shown) open()
    onAboutToHide: if (shown) dismissed()
}
