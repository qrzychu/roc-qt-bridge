import QtQuick
import QtQuick.Controls.FluentWinUI3
import QtQuick.Dialogs
import QtQuick.Layouts

Card {
    id: page

    FileDialog {
        id: svgDialog
        fileMode: FileDialog.SaveFile
        defaultSuffix: "svg"
        nameFilters: ["SVG image (*.svg)"]
        onAccepted: Readings.exportSvg(selectedFile)
    }
    FileDialog {
        id: pngDialog
        fileMode: FileDialog.SaveFile
        defaultSuffix: "png"
        nameFilters: ["PNG image (*.png)"]
        // Twice the size, for print.
        onAccepted: chart.grabToImage(image => Readings.pngSaved(image.saveToFile(selectedFile)), Qt.size(2 * chart.width, 2 * chart.height))
    }

    Drawing {
        id: chart
        objectName: "series-chart"
        Layout.preferredWidth: 720
        Layout.preferredHeight: 260
        Layout.alignment: Qt.AlignHCenter
        Accessible.name: "Sensor readings"
        shapes: Readings.shapes
        view: Readings.view
        colors: page.colors
        fillColor: page.colors.card // also in the PNG
        onInput: event => Readings.canvas(event)

        // On top, so that the line isn't painted again when the pointer moves.
        Drawing {
            anchors.fill: parent
            shapes: Readings.over
            colors: page.colors
        }
        Tip { about: Readings.tip; colors: page.colors }
    }
    Drawing {
        Layout.preferredWidth: 720
        Layout.preferredHeight: 48
        Layout.alignment: Qt.AlignHCenter
        Accessible.name: "Whole series with the visible window"
        shapes: Readings.overview
        colors: page.colors
    }

    RowLayout {
        Layout.topMargin: 8
        ColumnLayout {
            Label { text: Readings.readout }
            Label { text: Readings.samples; opacity: 0.7 }
            Label { text: Readings.brush; opacity: 0.7 }
        }
        Item { Layout.fillWidth: true }
        Button { text: "Export PNG"; onClicked: pngDialog.open() }
        Button { text: "Export SVG"; onClicked: svgDialog.open() }
        Button { text: "Reset view"; enabled: Readings.moved; onClicked: Readings.reset() }
    }
    Label { text: Readings.status; opacity: 0.7; font.pixelSize: 12 }
}
