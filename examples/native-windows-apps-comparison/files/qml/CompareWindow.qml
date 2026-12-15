import QtQuick
import QtQuick.Controls.FluentWinUI3
import QtQuick.Layouts

// Keeps showing one file while another one is selected in the main window.
ApplicationWindow {
    id: window

    width: 520
    height: 480
    minimumWidth: 320
    minimumHeight: 300
    visible: true
    // Not tied to the main window, which can be closed first.
    transientParent: null
    title: "Compare " + Inspector.other_name
    color: palette.windowText.hslLightness > 0.5 ? "#202020" : "#f3f3f3"
    onClosing: Inspector.closeOther()

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 16
        spacing: 8

        FileHeading { Layout.fillWidth: true; name: Inspector.other_name; size: Inspector.other_size }
        DetailsTabs { id: tabs }
        StackLayout {
            currentIndex: tabs.currentIndex
            Item {
                Contents { anchors.fill: parent; visible: Inspector.other_picture === ""; text: Inspector.other_text }
                Loader {
                    anchors.fill: parent
                    active: Inspector.other_picture !== ""
                    sourceComponent: Picture { source: Inspector.other_picture }
                }
            }
            ColumnLayout {
                Label {
                    Layout.fillWidth: true
                    text: Inspector.other_digest
                    wrapMode: Text.WrapAnywhere
                    font.family: "Consolas"
                }
                Item { Layout.fillHeight: true }
            }
        }
    }
}
