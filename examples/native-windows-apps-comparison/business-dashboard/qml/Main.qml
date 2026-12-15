import QtQuick
import QtQuick.Controls.FluentWinUI3
import QtQuick.Layouts

ApplicationWindow {
    id: window

    readonly property var sections: ["overview", "portfolio", "finance", "history"]

    width: 1340
    height: 960
    minimumWidth: 1000
    minimumHeight: 600
    visible: true
    title: "Harbourline  ·  Operations director"
    color: theLook.window

    Look {
        id: theLook
        // Windows' setting, as the style sees it.
        dark: window.palette.windowText.hslLightness > 0.5
    }

    Dialog {
        id: restart
        anchors.centerIn: parent
        width: 490
        modal: true
        title: "Start another quarter?"
        // The style's own didn't show up in screenshots of the tests.
        background: Rectangle { radius: 8; color: theLook.card; border.color: theLook.line }
        ColumnLayout {
            anchors.fill: parent
            spacing: 8
            Label { text: "This clears the current plan, results and unsaved reports."; Layout.fillWidth: true; wrapMode: Text.Wrap }
            Label {
                text: "Replay scenario " + Quarter.seed + " to try a different strategy against the same events. A new scenario changes demand and incidents."
                color: theLook.quiet
                Layout.fillWidth: true
                wrapMode: Text.Wrap
            }
            RowLayout {
                Layout.topMargin: 12
                Button { text: "Cancel"; onClicked: restart.close() }
                Item { Layout.fillWidth: true }
                Button { text: "Replay quarter"; onClicked: { restart.close(); Quarter.replay() } }
                Button { text: "New scenario"; highlighted: true; onClicked: { restart.close(); Quarter.newScenario() } }
            }
        }
    }

    ColumnLayout {
        anchors { fill: parent; margins: 18; topMargin: 12; bottomMargin: 8 }
        spacing: 10

        RowLayout {
            spacing: 22
            Rectangle {
                implicitWidth: 44; implicitHeight: 44; radius: 9
                color: "#006c68"
                Text { anchors.centerIn: parent; text: "H"; color: "white"; font { pixelSize: 26; bold: true } }
            }
            ColumnLayout {
                spacing: 0
                Layout.leftMargin: -10
                Label { text: "Harbourline"; font { pixelSize: 24; weight: Font.DemiBold } }
                Label { text: "Cold chain operations"; color: theLook.quiet; font.pixelSize: 12 }
            }
            ColumnLayout {
                spacing: 6
                RowLayout {
                    Label { text: Quarter.week_label; font.weight: Font.DemiBold; Layout.fillWidth: true }
                    Label { text: Quarter.to_date; color: theLook.quiet; font.pixelSize: 12 }
                }
                RowLayout {
                    spacing: 4
                    Repeater {
                        model: 13
                        Rectangle {
                            required property int index
                            Layout.fillWidth: true
                            implicitHeight: 5
                            radius: 2
                            color: index + 1 < Quarter.week || Quarter.finished ? theLook.brand
                                : index + 1 === Quarter.week ? Qt.alpha(theLook.brand, 0.55) : theLook.dark ? "#4a4a4a" : "#cbd9df"
                        }
                    }
                }
            }
            ColumnLayout {
                spacing: 0
                Label { text: "Capital available"; color: theLook.quiet; font.pixelSize: 12 }
                Label { text: Quarter.capital; font { pixelSize: 18; weight: Font.DemiBold } }
            }
            Button { text: "New quarter"; onClicked: restart.open() }
            Button { text: "Advance week"; highlighted: true; enabled: Quarter.can_advance; onClicked: Quarter.advance() }
        }

        TabBar {
            currentIndex: window.sections.indexOf(Quarter.section)
            Repeater {
                model: ["Weekly plan", "Investment", "Finance", "Quarter log"]
                TabButton {
                    required property string modelData
                    required property int index
                    text: modelData
                    width: implicitWidth
                    onClicked: Quarter.section = window.sections[index]
                }
            }
        }
        StackLayout {
            currentIndex: window.sections.indexOf(Quarter.section)
            PlanPage { look: theLook }
            InvestmentPage { look: theLook }
            FinancePage { look: theLook }
            LogPage { look: theLook }
        }
    }
}
