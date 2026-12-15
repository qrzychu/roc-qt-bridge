import QtQuick

// The colours of cards and charts. The charts' are from a palette that stays
// distinct for colour-blind people, with a set for dark windows.
QtObject {
    required property bool dark

    readonly property color window: dark ? "#202020" : "#eff3f6"
    readonly property color card: dark ? "#2b2b2b" : "#ffffff"
    readonly property color line: dark ? "#3d3d3d" : "#e0e5e9"
    readonly property color text: dark ? "#efefef" : "#142e40"
    readonly property color quiet: dark ? "#b0b0b0" : "#52636f"
    readonly property color brand: dark ? "#3b9d9a" : "#006c68"
    readonly property color first: dark ? "#338ced" : "#257de0"
    readonly property color second: dark ? "#e76624" : "#f47230"
    // Only for "on target" and "not", always with words or a sign.
    readonly property color good: dark ? "#0aac23" : "#008a17"
    readonly property color bad: dark ? "#eb6263" : "#c42b1c"
}
