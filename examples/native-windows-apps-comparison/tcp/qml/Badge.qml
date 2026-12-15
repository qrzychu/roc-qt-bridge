import QtQuick
import QtQuick.Controls.FluentWinUI3

Label {
    id: badge

    property string tone
    property bool dark

    readonly property var tones: ({
        neutral: dark ? "#4a4a4a" : "#dddddd",
        accent: dark ? "#0f4a75" : "#cfe4fa",
        good: dark ? "#1c4d1f" : "#d3ecd4",
        warning: dark ? "#5c4400" : "#ffe9b0",
        bad: dark ? "#6b2a2a" : "#f9d0d0"
    })

    leftPadding: 10
    rightPadding: 10
    topPadding: 3
    bottomPadding: 3
    font.pixelSize: 12
    background: Rectangle { radius: height / 2; color: badge.tones[badge.tone] }
}
