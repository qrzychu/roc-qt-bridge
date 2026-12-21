import QtQuick
import QtQuick.Controls.FluentWinUI3
import QtQuick.Layouts

// Every text comes from Tr (Tr.qml, made by roc-qt from i18n/*.txt): a text
// QML shows is `Tr.addOne`, one Roc chose is `Tr.of(Greeter.status)`. Both
// follow the language at once. Qt's own texts (Cancel) do too.
ApplicationWindow {
    width: 420
    height: 280
    visible: true
    title: Tr.windowTitle

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 16
        spacing: 8

        RowLayout {
            Label { text: Tr.language }
            ComboBox {
                Accessible.name: Tr.language
                textRole: "text"
                valueRole: "value"
                // Each language by its own name: "polski", "español".
                model: Greeter.languages.values.map(language => ({ value: language, text: Qt.locale(language).nativeLanguageName }))
                currentIndex: Greeter.languages.values.indexOf(Greeter.language)
                onActivated: Greeter.setLanguage(currentValue)
            }
        }
        TextField {
            Layout.fillWidth: true
            placeholderText: Tr.namePlaceholder
            Accessible.name: placeholderText
            text: Greeter.name
            onTextEdited: Greeter.name = text
        }
        Button {
            text: Tr.add
            onClicked: Greeter.add()
        }
        Label {
            text: Tr.of(Greeter.status)
            font.pixelSize: 18
            Accessible.name: text
        }
        Label {
            // A number in the language's own way: 1,234,567.5 or 1.234.567,5.
            text: Tr.bigNumber(Number(1234567.5).toLocaleString(Qt.locale(Qt.uiLanguage), "f", 1))
            Accessible.name: text
        }
        Item { Layout.fillHeight: true }
        DialogButtonBox {
            Layout.fillWidth: true
            standardButtons: DialogButtonBox.Cancel
        }
    }
}
