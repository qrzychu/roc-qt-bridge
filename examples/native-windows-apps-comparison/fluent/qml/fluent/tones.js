.pragma library

// WinUI's colors for a meaning: "success", "warning", "critical" (or "error"),
// and for anything else the accent. `dark`: for a dark window.

function ink(tone, dark, accent) {
    switch (tone) {
    case "success": return dark ? "#6ccb5f" : "#0f7b0f"
    case "warning": return dark ? "#fce100" : "#9d5d00"
    case "critical":
    case "error": return dark ? "#ff99a4" : "#c42b1c"
    default: return accent
    }
}

function ground(tone, dark, neutral) {
    switch (tone) {
    case "success": return dark ? "#393d1b" : "#dff6dd"
    case "warning": return dark ? "#433519" : "#fff4ce"
    case "critical":
    case "error": return dark ? "#442726" : "#fde7e9"
    default: return neutral
    }
}
