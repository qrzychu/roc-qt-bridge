import QtQuick
import QtQuick.Controls.FluentWinUI3
import QtQuick.Layouts

ApplicationWindow {
    id: window

    // Windows' setting, as the style sees it.
    readonly property bool dark: palette.windowText.hslLightness > 0.5
    readonly property color card: dark ? "#2b2b2b" : "#fbfbfb"
    readonly property color line: dark ? "#3a3a3a" : "#e5e5e5"
    // The names the shapes use. A change of these repaints without asking Roc.
    readonly property var colors: dark ? ({
        viz1: "#e69f00", viz2: "#56b4e9", viz3: "#009e73", viz4: "#f0e442", viz5: "#2687bd", viz6: "#d55e00",
        seq1: "#1b3a57", seq2: "#24609a", seq3: "#3182bd", seq4: "#6baed6", seq5: "#c6dbef",
        on_light: "#f0f0f0", on_dark: "#101010",
        grid: "#14ffffff", axis: "#60ffffff", label: "#c5c5c5", title: "#ffffff", crosshair: "#80ffffff",
        card: card, accent: "#60cdff", brush: "#3860cdff", border: "#b3181a1f", halo: "#e6181a1f"
    }) : ({
        viz1: "#b57d00", viz2: "#438eb8", viz3: "#009a70", viz4: "#908827", viz5: "#0072b2", viz6: "#d55e00",
        seq1: "#deebf7", seq2: "#9ecae1", seq3: "#6baed6", seq4: "#3182bd", seq5: "#08519c",
        on_light: "#1a1a1a", on_dark: "#ffffff",
        grid: "#14000000", axis: "#50000000", label: "#5d5d5d", title: "#1a1a1a", crosshair: "#80000000",
        card: card, accent: "#005fb8", brush: "#2e005fb8", border: "#b3f8f9fb", halo: "#e6f8f9fb"
    })
    readonly property var about: [
        { text: "12,000 samples, two per pixel. Drag to pan, Shift+drag to zoom to a part, Ctrl+wheel to zoom, and point to read a value.",
          status: "Time series · 12,000 samples", zoom: Readings.zoom },
        { text: "Drag or turn the wheel to pan, Ctrl+wheel to zoom, and click a stage or use the arrow keys to select it.",
          status: "Node graph · 12 compiler stages", zoom: Stages.zoom },
        { text: "A map linked to a table. Drag to pan, wheel to zoom, Shift+drag a box or Alt+drag a lasso to select.",
          status: "Region map · " + RegionMap.badge + " regions in the rainfall range", zoom: RegionMap.zoom },
        { text: "Six charts made in Roc. Click a name in the legend to hide its line.",
          status: "Analytics · 6 charts", zoom: "" }
    ][tabs.currentIndex]

    width: 1000
    height: 760
    minimumWidth: 960
    minimumHeight: 660
    visible: true
    title: "Graphics"
    color: dark ? "#202020" : "#f3f3f3"

    footer: RowLayout {
        Label { Layout.margins: 8; Layout.leftMargin: 20; Layout.fillWidth: true; text: window.about.status }
        Label { Layout.margins: 8; Layout.rightMargin: 20; text: window.about.zoom }
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 20
        anchors.bottomMargin: 0
        spacing: 10

        Label { text: "Graphics"; font { pixelSize: 28; weight: Font.DemiBold } }
        Label {
            Layout.fillWidth: true
            text: window.about.text
            elide: Text.ElideRight
            opacity: 0.7
        }
        TabBar {
            id: tabs
            Accessible.name: "Views"
            TabButton { property string key: "series"; text: "Time series"; width: implicitWidth }
            TabButton { property string key: "graph"; text: "Node graph"; width: implicitWidth }
            TabButton { property string key: "regions"; text: "Region map"; width: implicitWidth }
            TabButton { property string key: "analytics"; text: "Analytics"; width: implicitWidth }
        }
        StackLayout {
            currentIndex: tabs.currentIndex
            Item { SeriesPage { width: parent.width; colors: window.colors; line: window.line } }
            Item { GraphPage { width: parent.width; colors: window.colors; line: window.line } }
            MapPage { colors: window.colors; line: window.line }
            AnalyticsPage { colors: window.colors; line: window.line }
        }
    }
}
