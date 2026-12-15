import QtQuick
import QtQuick.Controls.FluentWinUI3
import QtQuick.Layouts
import "fluent"

DemoPage {
    DemoCard {
        title: "Text Fields & Validation"
        caption: "A field, a password that is checked, and one that is off."
        InputField { label: "Display name"; placeholderText: "Enter gallery title..."; text: Pickers.name; onEdited: text => Pickers.name = text }
        InputField {
            label: "Passphrase"
            placeholderText: "At least 8 characters"
            echoMode: TextInput.Password
            text: Pickers.passphrase
            note: Pickers.passphrase_problem
            tone: "error"
            onEdited: text => Pickers.passphrase = text
        }
        InputField { label: "Workspace ID (disabled)"; enabled: false; text: "ws-fluent-2026" }
    }
    DemoCard {
        title: "Multiline Area & SearchBox"
        caption: "Wrapped text, and a search that runs with Enter."
        FieldFrame {
            label: "Release notes"
            note: Pickers.notes_note
            TextArea {
                Layout.fillWidth: true
                Layout.preferredWidth: 120
                Layout.preferredHeight: 96
                Accessible.name: "Release notes"
                wrapMode: Text.Wrap
                verticalAlignment: Text.AlignTop
                text: Pickers.notes
                onTextChanged: if (text !== Pickers.notes) Pickers.notes = text
            }
        }
        FieldFrame {
            label: "Quick command"
            note: Pickers.submitted
            SearchBox {
                Layout.fillWidth: true
                Accessible.name: "Quick command"
                placeholderText: "Type a command and press Enter..."
                text: Pickers.command
                onEdited: text => Pickers.command = text
                onAccepted: Pickers.submit()
            }
        }
    }
    DemoCard {
        title: "Date & Time Pickers"
        caption: "Typed or chosen; Roc checks that the day exists."
        RowLayout {
            spacing: Look.gap
            DateField {
                Layout.preferredWidth: 1
                Layout.alignment: Qt.AlignTop
                label: "Release date"
                text: Pickers.release
                note: Pickers.release_problem
                tone: "error"
                onEdited: text => Pickers.release = text
            }
            TimeField {
                Layout.preferredWidth: 1
                Layout.alignment: Qt.AlignTop
                label: "Deploy window"
                text: Pickers.deploy
                note: Pickers.deploy_problem
                tone: "error"
                onEdited: text => Pickers.deploy = text
            }
        }
        Label { text: Pickers.schedule; font.weight: Font.DemiBold }
    }
    DemoCard {
        title: "Clipboard Copy Button"
        caption: "Copies the look of the gallery as text."
        Label {
            Layout.fillWidth: true
            elide: Text.ElideRight
            text: "theme=" + Look.theme + " accent=" + Look.accent_hex + " mode=" + Look.mode
            font { family: "Consolas"; pixelSize: 13 }
        }
        Button {
            text: "Copy token string"
            onClicked: Pickers.copy("theme=" + Look.theme + " accent=" + Look.accent_hex + " mode=" + Look.mode + " backdrop=" + Look.backdrop)
        }
        Caption { visible: text !== ""; text: Pickers.copied }
    }
    DemoCard {
        title: "Forms Field & Masked Input"
        caption: "Roc keeps the digits; the field shows them in shape."
        InputField {
            label: "Owner email"
            text: Pickers.owner_email
            note: Pickers.owner_note
            tone: Pickers.owner_tone
            onEdited: text => Pickers.owner_email = text
        }
        RowLayout {
            spacing: Look.gap
            InputField { Layout.preferredWidth: 1; label: "Support phone"; text: Pickers.phone; placeholderText: "(555) 234-5678"; onEdited: text => Pickers.phone = text }
            InputField { Layout.preferredWidth: 1; label: "Release SKU"; text: Pickers.sku; placeholderText: "FL-2040"; onEdited: text => Pickers.sku = text }
        }
        Caption { text: Pickers.masked }
    }
    DemoCard {
        title: "Searchable Choice, Tags & Date Range"
        caption: "Suggestions as you type, tags to add and remove, and a sprint."
        InputField {
            label: "Control lookup"
            placeholderText: "Try: grid"
            text: Pickers.lookup
            note: Pickers.found
            onEdited: text => Pickers.lookup = text

            Popup {
                y: 62
                width: parent.width
                padding: 6
                focus: false
                closePolicy: Popup.NoAutoClose
                visible: Pickers.lookup_matches.count > 0
                contentItem: ListView {
                    id: suggestions
                    implicitHeight: contentHeight
                    interactive: false
                    model: Pickers.lookup_matches
                    Accessible.name: "Suggestions"
                    delegate: ItemDelegate {
                        id: suggestion
                        required property pickersLookupMatchesRow modelData
                        readonly property string key: modelData.key
                        width: suggestions.width
                        height: 36
                        text: modelData.label
                        onClicked: Pickers.chooseLookup(modelData.label)
                        contentItem: RowLayout {
                            Label { Layout.fillWidth: true; text: suggestion.text }
                            Caption { text: suggestion.modelData.detail }
                        }
                    }
                }
            }
        }
        Choice {
            label: "Studio region"
            options: [{ key: "us-west", label: "US West (Seattle)" }, { key: "us-east", label: "US East (Virginia)" }, { key: "eu-central", label: "EU Central (Frankfurt)" }, { key: "ap-southeast", label: "Asia Pacific (Sydney)" }]
            key: Pickers.region
            onChosen: key => Pickers.region = key
        }
        Label { text: "Capability tags" }
        Flow {
            Layout.fillWidth: true
            spacing: 6
            Repeater {
                model: Pickers.tags
                Chip { required property pickersTagsRow modelData; text: modelData.label; removable: true; onClicked: Pickers.removeTag(modelData.key) }
            }
            Button {
                text: "Add tag"
                flat: true
                height: 28
                visible: Pickers.more_tags.count > 0
                onClicked: tagMenu.open()
                // A list and not a Menu: that one misses tags that come back.
                Popup {
                    id: tagMenu
                    y: parent.height + 2
                    width: 200
                    padding: 6
                    contentItem: ListView {
                        id: moreTags
                        implicitHeight: contentHeight
                        interactive: false
                        model: Pickers.more_tags
                        delegate: ItemDelegate {
                            required property pickersMoreTagsRow modelData
                            width: moreTags.width
                            height: 34
                            text: modelData.label
                            onClicked: {
                                tagMenu.close()
                                Pickers.addTag(modelData.key)
                            }
                        }
                    }
                }
            }
        }
        RowLayout {
            spacing: Look.gap
            DateField { Layout.preferredWidth: 1; Layout.alignment: Qt.AlignTop; label: "First day"; text: Pickers.first_day; note: Pickers.first_day_problem; tone: "error"; onEdited: text => Pickers.first_day = text }
            DateField { Layout.preferredWidth: 1; Layout.alignment: Qt.AlignTop; label: "Last day"; text: Pickers.last_day; note: Pickers.last_day_problem; tone: "error"; onEdited: text => Pickers.last_day = text }
        }
        Caption { Layout.fillWidth: true; text: Pickers.sprint }
    }
}
