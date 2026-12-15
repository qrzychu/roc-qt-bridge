import QtQuick

// The colours of cards and charts. The charts' are from a palette that stays
// distinct for colour-blind people, with a set for dark windows.
QtObject {
    required property bool dark

    readonly property color window: dark ? "#202020" : "#f3f3f3"
    readonly property color card: dark ? "#2b2b2b" : "#fbfbfb"
    readonly property color line: dark ? "#3a3a3a" : "#e5e5e5"
    readonly property color text: dark ? "#efefef" : "#191919"
    readonly property color quiet: dark ? "#b0b0b0" : "#5c5c5c"
    readonly property color first: dark ? "#338ced" : "#257de0"
    readonly property color second: dark ? "#e76624" : "#f47230"
    readonly property color good: dark ? "#6ccb5f" : "#0f7b0f"
    readonly property color warning: dark ? "#fce100" : "#9d5d00"
}
