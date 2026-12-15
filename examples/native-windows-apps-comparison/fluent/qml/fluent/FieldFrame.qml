import QtQuick
import QtQuick.Controls.FluentWinUI3
import QtQuick.Layouts
import "tones.js" as Tones

// A control with a label above it and a note under it. `tone` colors the note:
// "error", "warning", "success", or "" for a plain one.
ColumnLayout {
    id: frame

    property string label
    property string note
    property string tone
    default property alias content: row.data

    spacing: 4

    Label { Layout.fillWidth: true; visible: text !== ""; text: frame.label; elide: Text.ElideRight }
    RowLayout { id: row; spacing: 4 }
    Caption {
        Layout.fillWidth: true
        visible: text !== ""
        text: frame.note
        color: frame.tone ? Tones.ink(frame.tone, palette.windowText.hslLightness > 0.5, palette.accent) : Qt.alpha(palette.windowText, 0.72)
    }
}
