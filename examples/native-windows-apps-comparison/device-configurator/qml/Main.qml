import QtQuick
import QtQuick.Controls.FluentWinUI3
import QtQuick.Layouts

ApplicationWindow {
    id: window

    // Windows' setting, as the style sees it.
    readonly property bool dark: palette.windowText.hslLightness > 0.5
    readonly property color card: dark ? "#2b2b2b" : "#fbfbfb"
    readonly property color line: dark ? "#3a3a3a" : "#e5e5e5"

    width: 1170
    height: 780
    minimumWidth: 1000
    minimumHeight: 700
    visible: true
    title: "Device Configurator"
    color: dark ? "#202020" : "#f3f3f3"

    component Card: Rectangle {
        radius: 8
        color: window.card
        border.color: window.line
    }

    footer: Label {
        padding: 8
        text: Configurator.status
        Accessible.name: "status: " + text
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 16
        anchors.bottomMargin: 0
        spacing: 12

        RowLayout {
            Label {
                Layout.fillWidth: true
                text: "Device Configurator"
                font { pixelSize: 24; weight: Font.DemiBold }
            }
            Pill { text: Configurator.state; tone: text === "Offline" ? "#707070" : "#3a8a4d" }
        }

        Card {
            Layout.fillWidth: true
            implicitHeight: problem.implicitHeight + 12
            visible: Configurator.problem !== ""
            color: window.dark ? "#442726" : "#fde7e9"
            RowLayout {
                id: problem
                anchors { left: parent.left; right: parent.right; margins: 12; verticalCenter: parent.verticalCenter }
                Label { Layout.fillWidth: true; wrapMode: Text.Wrap; text: Configurator.problem }
                Button { text: "Dismiss"; flat: true; onClicked: Configurator.dismissProblem() }
            }
        }

        RowLayout {
            spacing: 12
            Card {
                Layout.preferredWidth: 370
                Layout.fillHeight: true
                DeviceList { anchors.fill: parent; anchors.margins: 12 }
            }
            ColumnLayout {
                spacing: 12
                Card {
                    Layout.fillWidth: true
                    implicitHeight: settings.implicitHeight + 24
                    Settings { id: settings; anchors.fill: parent; anchors.margins: 12 }
                }
                Card {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Console { anchors.fill: parent; anchors.margins: 12 }
                }
            }
        }
    }
}
