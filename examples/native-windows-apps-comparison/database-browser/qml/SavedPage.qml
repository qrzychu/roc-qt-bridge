import QtQuick
import QtQuick.Controls.FluentWinUI3
import QtQuick.Layouts

ListView {
    id: page

    signal edited

    clip: true
    spacing: 4
    model: Database.saved

    Label {
        visible: page.count === 0
        text: "No saved queries yet."
        opacity: 0.7
    }
    delegate: RowLayout {
        id: row
        required property databaseSavedRow modelData
        width: ListView.view.width
        Label {
            Layout.fillWidth: true
            elide: Text.ElideRight
            font.family: "Consolas"
            textFormat: Text.PlainText
            text: row.modelData.sql + (row.modelData.parameter ? "   ?1 = " + row.modelData.parameter : "")
        }
        Button {
            text: "Edit query"
            onClicked: {
                Database.editSaved(row.modelData.saved_id)
                page.edited()
            }
        }
        Button { text: "Remove"; flat: true; onClicked: Database.removeSaved(row.modelData.saved_id) }
    }
}
