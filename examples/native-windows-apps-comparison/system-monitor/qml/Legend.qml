import QtQuick
import QtQuick.Controls.FluentWinUI3
import QtQuick.Layouts

// Two measurements in one chart; click a name to hide its line.
RowLayout {
    id: legend

    required property Look look
    required property string first
    required property string second
    property alias firstVisible: firstButton.checked
    property alias secondVisible: secondButton.checked

    component Entry: ToolButton {
        id: entry
        property color mark
        checkable: true
        checked: true
        opacity: checked ? 1 : 0.5
        implicitHeight: 24
        padding: 4
        background: null
        contentItem: RowLayout {
            spacing: 6
            Rectangle { implicitWidth: 12; implicitHeight: 3; radius: 1; color: entry.mark }
            Label { text: entry.text; font.pixelSize: 12 }
        }
    }

    spacing: 8
    Entry { id: firstButton; text: legend.first; mark: legend.look.first }
    Entry { id: secondButton; text: legend.second; mark: legend.look.second }
}
