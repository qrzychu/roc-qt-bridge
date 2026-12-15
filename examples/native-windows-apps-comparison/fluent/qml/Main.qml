import QtQuick
import QtQuick.Controls.FluentWinUI3
import QtQuick.Layouts
import "fluent"

ApplicationWindow {
    id: window

    readonly property bool narrow: Look.shell === "Compact"

    width: 1120
    height: 740
    minimumWidth: Look.min_width
    minimumHeight: Look.min_height
    maximumWidth: Look.max_width
    maximumHeight: Look.max_height
    visible: true
    title: "Fluent 2 Gallery"

    // Everything takes its colors from here. `alternateBase` is for cards.
    palette {
        accent: Look.accent
        highlight: Look.accent
        window: Look.window
        alternateBase: Look.card
        windowText: Look.text
        text: Look.text
        buttonText: Look.text
    }

    // After the ones above, which are for every state.
    Binding { window.palette.disabled.buttonText: Qt.alpha(Look.text, 0.4) }
    Binding { window.palette.disabled.text: Qt.alpha(Look.text, 0.4) }
    Binding { window.palette.disabled.windowText: Qt.alpha(Look.text, 0.4) }

    onWidthChanged: Look.resized(width, height)
    onHeightChanged: Look.resized(width, height)
    Component.onCompleted: {
        window.applyMode()
        // When Windows has the window.
        Qt.callLater(Look.windowReady)
    }

    // The style has pictures for light and for dark, chosen by this.
    function applyMode() {
        Application.styleHints.colorScheme = Look.mode === "light" ? Qt.Light : Look.mode === "dark" ? Qt.Dark : Qt.Unknown
        tellSystemDark()
    }
    function tellSystemDark() {
        if (Look.mode === "system")
            Look.setSystemDark(Application.styleHints.colorScheme !== Qt.Light)
    }
    Connections {
        target: Look
        function onModeChanged() { window.applyMode() }
    }
    Connections {
        target: Application.styleHints
        function onColorSchemeChanged() { window.tellSystemDark() }
    }

    Shortcut { sequence: "Ctrl+K"; onActivated: Gallery.commands_open = true }
    Shortcut { sequence: "Ctrl+I"; onActivated: Gallery.inspector = !Gallery.inspector }
    Shortcut { sequence: "Alt+L"; onActivated: Look.mode = "light" }
    Shortcut { sequence: "Alt+D"; onActivated: Look.mode = "dark" }

    background: Backdrop { kind: Look.backdrop }

    component Pages: NavigationPane {
        title: "Fluent 2 Gallery"
        listName: "Categories"
        searchName: "Search gallery"
        rowHeight: Look.row + 6
        model: Gallery.pages
        key: Gallery.page
        query: Gallery.query
        onChosen: key => Gallery.page = key
        onSearched: text => Gallery.query = text
    }

    RowLayout {
        anchors.fill: parent
        spacing: 0

        Pages {
            Layout.fillHeight: true
            Layout.minimumWidth: paneWidth
            Layout.maximumWidth: paneWidth
            visible: !window.narrow
            narrow: Look.shell === "Medium"
        }

        ColumnLayout {
            Layout.preferredWidth: 1
            spacing: 0

            RowLayout {
                Layout.margins: 14
                Layout.leftMargin: 20
                Layout.bottomMargin: 6
                spacing: 8
                IconButton { visible: window.narrow; glyph: ""; name: "Gallery navigation"; onClicked: drawer.open() }
                ColumnLayout {
                    spacing: 0
                    Label { Layout.fillWidth: true; text: Gallery.page_label; elide: Text.ElideRight; font { pixelSize: 26; weight: Font.DemiBold } }
                    Caption { Layout.fillWidth: true; visible: !window.narrow; text: Gallery.page_summary; wrapMode: Text.NoWrap; elide: Text.ElideRight }
                }
                Button { visible: !window.narrow; text: "Apply Iris"; onClicked: Look.applyTheme("iris") }
                IconButton { visible: window.narrow; glyph: ""; name: "Theme settings"; onClicked: settings.open = !settings.open }
                IconButton { glyph: ""; glyphSize: 16; name: "Command Palette"; onClicked: Gallery.commands_open = true }
                IconButton { glyph: ""; glyphSize: 16; name: "Inspector"; onClicked: Gallery.inspector = !Gallery.inspector }
            }
            GridLayout {
                id: settings
                property bool open: false
                Layout.leftMargin: 20
                Layout.rightMargin: 20
                Layout.bottomMargin: 10
                visible: !window.narrow || open
                columns: window.narrow ? 2 : 4
                columnSpacing: 10
                rowSpacing: 6
                Choice {
                    Layout.preferredWidth: 110
                    label: "Mode"
                    options: [{ key: "light", label: "Light" }, { key: "dark", label: "Dark" }, { key: "system", label: "System" }]
                    key: Look.mode
                    onChosen: key => Look.mode = key
                }
                Choice {
                    Layout.preferredWidth: 180
                    label: "Theme"
                    options: Look.themes.values
                    key: Look.theme
                    onChosen: key => Look.theme = key
                }
                Choice {
                    Layout.preferredWidth: 140
                    label: "Backdrop"
                    options: [{ key: "mica", label: "Mica" }, { key: "mica-alt", label: "Mica Alt" }, { key: "acrylic", label: "Acrylic" }, { key: "solid", label: "Solid" }, { key: "glow", label: "Ambient Glow" }]
                    key: Look.backdrop
                    onChosen: key => Look.backdrop = key
                }
                Choice {
                    Layout.preferredWidth: 130
                    label: "Density"
                    options: [{ key: "compact", label: "Compact" }, { key: "standard", label: "Standard" }, { key: "comfortable", label: "Comfortable" }]
                    key: Look.density
                    onChosen: key => Look.density = key
                }
            }

            // The page lies on a layer of its own, as in Windows' apps.
            Rectangle {
                Layout.fillWidth: true
                Layout.fillHeight: true
                color: Qt.alpha(palette.alternateBase, 0.5)
                topLeftRadius: 8
                Rectangle { width: parent.width; height: 1; color: Qt.alpha(palette.windowText, 0.07) }

                Loader {
                    anchors.fill: parent
                    source: ({
                        "tokens": "TokensPage.qml", "appearance": "AppearancePage.qml", "basic-input": "BasicInputPage.qml",
                        "text-pickers": "TextPickersPage.qml", "collections": "CollectionsPage.qml", "layout": "LayoutPage.qml",
                        "status-overlays": "StatusPage.qml", "graphics": "GraphicsPage.qml"
                    })[Gallery.page]
                }
            }

            Flow {
                Layout.fillWidth: true
                Layout.leftMargin: 20
                Layout.rightMargin: 12
                Layout.topMargin: 6
                Layout.bottomMargin: 6
                spacing: 18
                Caption { text: "Category: " + Gallery.page_label }
                Caption { text: "Theme: " + Look.theme_label }
                Caption { text: "Mode: " + Look.mode_label }
                Caption { text: "Backdrop: " + Look.backdrop_label }
                Caption { text: "Shell: " + Look.shell + " · Density: " + Look.density_label }
            }
        }
    }

    Drawer {
        id: drawer
        width: 280
        height: window.height
        background: Rectangle { color: palette.alternateBase }
        Pages {
            anchors.fill: parent
            onChosen: drawer.close()
        }
    }

    Inspector {
        anchors { right: parent.right; top: parent.top; bottom: parent.bottom }
        width: 320
        visible: Gallery.inspector
    }

    CommandPalette { }

    ContentDialog {
        shown: Overlays.dialog
        title: "Apply Fluent 2 preset"
        primaryText: "Apply preset"
        onAccepted: Overlays.applyDialog()
        onDismissed: Overlays.cancelDialog()
        Label { Layout.fillWidth: true; wrapMode: Text.Wrap; text: "Confirm the surface, border and accent of " + Look.theme_label + "." }
        CheckBox { text: "Keep rounded 8 DIP card surfaces"; checked: Overlays.keep_rounded; onToggled: Overlays.keep_rounded = checked }
    }

    // Toasts, above everything but dialogs. Each counts its own time.
    ColumnLayout {
        anchors { right: parent.right; bottom: parent.bottom; margins: 20; bottomMargin: 44 }
        spacing: 8
        Repeater {
            model: Gallery.toasts
            Toast {
                required property var modelData
                title: modelData.title
                message: modelData.message
                severity: modelData.severity
                action: modelData.action
                Layout.preferredWidth: 360
                onActionPressed: Gallery.pressToastButton(modelData.toast_id)
                onClosed: Gallery.dismissToast(modelData.toast_id)
                onExpired: Gallery.dismissToast(modelData.toast_id)
            }
        }
    }
}
