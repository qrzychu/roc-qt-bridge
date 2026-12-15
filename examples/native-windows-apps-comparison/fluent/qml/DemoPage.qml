import QtQuick
import QtQuick.Controls.FluentWinUI3
import QtQuick.Layouts

// A page of cards, in two columns if there is room.
Flickable {
    id: page

    default property alias cards: grid.data

    contentWidth: width
    contentHeight: grid.height + 2 * Look.gap
    boundsBehavior: Flickable.StopAtBounds
    clip: true
    ScrollBar.vertical: ScrollBar { }

    GridLayout {
        id: grid
        x: 20
        y: Look.gap
        width: page.width - 40
        columns: width >= 780 ? 2 : 1
        columnSpacing: Look.gap
        rowSpacing: Look.gap
    }
}
