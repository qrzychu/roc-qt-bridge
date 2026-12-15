import QtQuick
import QtQuick.Controls.FluentWinUI3
import QtQuick.Layouts

ApplicationWindow {
    id: window

    // Windows' setting, as the style sees it.
    readonly property bool dark: palette.windowText.hslLightness > 0.5
    readonly property color card: dark ? "#2b2b2b" : "#fbfbfb"
    readonly property color line: dark ? "#3a3a3a" : "#e5e5e5"

    width: 1100
    height: 740
    minimumWidth: 760
    minimumHeight: 520
    visible: true
    title: "Terminal Workspace"
    color: dark ? "#202020" : "#f3f3f3"

    Component.onCompleted: {
        // The first shell gets the size of the window right away.
        screen.tellSize()
        Terminal.newTab()
        screen.forceActiveFocus()
    }

    // For the buttons: the keyboard goes back to the terminal.
    function run(action) {
        action()
        screen.forceActiveFocus()
    }

    footer: RowLayout {
        Label {
            Layout.margins: 8
            text: Terminal.status
        }
        Label { text: Terminal.size; opacity: 0.7 }
        Item { Layout.fillWidth: true }
        Label {
            Layout.margins: 8
            text: Terminal.back > 0 ? Terminal.back + " lines back" : Terminal.message
        }
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 16
        anchors.bottomMargin: 0
        spacing: 12

        RowLayout {
            spacing: 8
            Label {
                Layout.fillWidth: true
                text: "Terminal Workspace"
                font { pixelSize: 24; weight: Font.DemiBold }
            }
            Button { text: "Copy screen"; enabled: Terminal.has_tab; focusPolicy: Qt.NoFocus; onClicked: window.run(Terminal.copyScreen) }
            Button { text: "Paste"; enabled: Terminal.active; focusPolicy: Qt.NoFocus; onClicked: window.run(Terminal.paste) }
            Button { text: "Interrupt"; enabled: Terminal.active; focusPolicy: Qt.NoFocus; onClicked: window.run(Terminal.interrupt) }
        }

        RowLayout {
            spacing: 12

            Rectangle {
                Layout.preferredWidth: 220
                Layout.fillHeight: true
                radius: 8
                color: window.card
                border.color: window.line

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 12
                    spacing: 8

                    Label { text: "Shell"; font.weight: Font.DemiBold }
                    ComboBox {
                        Layout.fillWidth: true
                        Accessible.name: "Shell"
                        model: ["Command Prompt", "PowerShell", "WSL"]
                        currentIndex: model.indexOf(Terminal.profile)
                        onActivated: Terminal.setProfile(currentText)
                    }
                    Button {
                        Layout.fillWidth: true
                        text: "New tab"
                        highlighted: true
                        enabled: Terminal.can_open
                        focusPolicy: Qt.NoFocus
                        onClicked: window.run(Terminal.newTab)
                    }
                    Button {
                        Layout.fillWidth: true
                        text: "Close tab"
                        enabled: Terminal.has_tab
                        focusPolicy: Qt.NoFocus
                        onClicked: window.run(() => Terminal.closeTab(Terminal.current))
                    }
                    Button {
                        Layout.fillWidth: true
                        text: "End session"
                        enabled: Terminal.active
                        focusPolicy: Qt.NoFocus
                        onClicked: window.run(Terminal.endSession)
                    }

                    Label { Layout.topMargin: 12; text: "Shortcuts"; font.weight: Font.DemiBold }
                    GridLayout {
                        columns: 2
                        columnSpacing: 12
                        Label { text: "Ctrl+Shift+C"; font.pixelSize: 12 }
                        Label { text: "Copy screen"; font.pixelSize: 12; opacity: 0.7 }
                        Label { text: "Ctrl+Shift+V"; font.pixelSize: 12 }
                        Label { text: "Paste"; font.pixelSize: 12; opacity: 0.7 }
                        Label { text: "Ctrl+C"; font.pixelSize: 12 }
                        Label { text: "Interrupt"; font.pixelSize: 12; opacity: 0.7 }
                        Label { text: "Mouse wheel"; font.pixelSize: 12 }
                        Label { text: "Scroll back"; font.pixelSize: 12; opacity: 0.7 }
                    }
                    Item { Layout.fillHeight: true }
                    Label {
                        Layout.fillWidth: true
                        wrapMode: Text.Wrap
                        font.pixelSize: 12
                        opacity: 0.7
                        text: "The shells run real commands as you. A pasted line is run at once."
                    }
                }
            }

            ColumnLayout {
                spacing: 8

                Row {
                    spacing: 4
                    Repeater {
                        model: Terminal.tabs
                        delegate: Button {
                            id: tab
                            required property terminalTabsRow modelData
                            text: modelData.name + (modelData.running ? "" : " (ended)")
                            checked: modelData.id === Terminal.current
                            flat: !checked
                            focusPolicy: Qt.NoFocus
                            Accessible.name: "tab " + modelData.id + ": " + text
                            onClicked: window.run(() => Terminal.select(tab.modelData.id))
                        }
                    }
                    Label {
                        visible: !Terminal.has_tab
                        topPadding: 6
                        opacity: 0.7
                        text: "Choose a shell and open a tab."
                    }
                }

                TerminalView {
                    id: screen
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                }
            }
        }
    }
}
