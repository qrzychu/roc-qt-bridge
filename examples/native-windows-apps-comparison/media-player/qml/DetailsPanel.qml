import QtQuick
import QtQuick.Controls.FluentWinUI3
import QtQuick.Layouts

// About the current item. The first track's licence asks for what `note` says.
Panel {
    title: Aurora.film ? "Clip details" : "About this track"

    ColumnLayout {
        anchors.fill: parent
        spacing: 4
        Label { text: Aurora.title; textFormat: Text.PlainText; font.weight: Font.DemiBold; elide: Text.ElideRight; Layout.fillWidth: true }
        Label { text: "Resolution"; visible: Aurora.resolution !== ""; opacity: 0.7; font.pixelSize: 12; Layout.topMargin: 8 }
        Label { text: Aurora.resolution; visible: Aurora.resolution !== ""; font.pixelSize: 20 }
        Label { text: "Duration"; opacity: 0.7; font.pixelSize: 12; Layout.topMargin: 8 }
        Label { text: Aurora.total; Accessible.name: "Duration " + text; font.pixelSize: 20 }
        Label { text: Aurora.note; wrapMode: Text.Wrap; Layout.fillWidth: true; Layout.topMargin: 8 }
        Button { text: "Open the web page"; visible: Aurora.link !== ""; flat: true; onClicked: Qt.openUrlExternally(Aurora.link) }
    }
}
