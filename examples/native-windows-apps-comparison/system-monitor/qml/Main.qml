import QtQuick
import QtQuick.Controls.FluentWinUI3
import QtQuick.Layouts

ApplicationWindow {
    id: window

    width: 1120
    height: 860
    minimumWidth: 760
    minimumHeight: 480
    visible: true
    title: "System Monitor"
    color: theLook.window

    Look {
        id: theLook
        // Windows' setting, as the style sees it.
        dark: window.palette.windowText.hslLightness > 0.5
    }

    Component.onCompleted: Computer.start()

    ColumnLayout {
        anchors { fill: parent; margins: 16 }
        spacing: 10

        RowLayout {
            spacing: 12
            Label { text: "System Monitor"; font { pixelSize: 24; weight: Font.DemiBold } }
            Label {
                text: Computer.live ? "● Live" : "❚❚ Paused"
                Accessible.name: Computer.live ? "Live" : "Paused"
                color: Computer.live ? theLook.good : theLook.warning
                Layout.fillWidth: true
            }
            ComboBox {
                id: interval
                Accessible.name: "Sampling interval"
                implicitWidth: 110
                enabled: Computer.live
                textRole: "text"
                valueRole: "value"
                model: [{ text: "250 ms", value: 250 }, { text: "1 s", value: 1000 }, { text: "2 s", value: 2000 }]
                onActivated: Computer.every_ms = currentValue
                Component.onCompleted: currentIndex = indexOfValue(Computer.every_ms)
            }
            Button { text: "Sample once"; enabled: !Computer.live; onClicked: Computer.sampleOnce() }
            Button { text: Computer.live ? "Pause" : "Resume"; highlighted: true; onClicked: Computer.togglePause() }
        }
        Label { text: Computer.status; color: theLook.quiet }

        TabBar {
            currentIndex: Computer.page === "Processes" ? 1 : 0
            TabButton { text: "Performance"; width: implicitWidth; onClicked: Computer.show("Performance") }
            TabButton { text: "Processes"; width: implicitWidth; onClicked: Computer.show("Processes") }
        }
        StackLayout {
            currentIndex: Computer.page === "Processes" ? 1 : 0
            PerformancePage { look: theLook }
            ProcessesPage { look: theLook }
        }
    }
}
