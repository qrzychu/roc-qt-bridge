import QtQuick
import QtQuick.Layouts
import QtGraphs

// Qt Graphs' view as it looks in every card: no background, quiet lines.
GraphsView {
    id: plot

    required property Look look

    Layout.fillWidth: true
    Layout.preferredHeight: 150
    marginTop: 6
    marginBottom: 0
    marginLeft: 0
    marginRight: 6
    theme: GraphsTheme {
        colorScheme: plot.look.dark ? GraphsTheme.ColorScheme.Dark : GraphsTheme.ColorScheme.Light
        backgroundVisible: false
        plotAreaBackgroundVisible: false
        grid.mainColor: plot.look.line; grid.mainWidth: 1
        axisX.mainColor: plot.look.line
        axisY.mainColor: plot.look.line
        labelTextColor: plot.look.quiet
        axisXLabelFont.pixelSize: 11
        axisYLabelFont.pixelSize: 11
    }
}
