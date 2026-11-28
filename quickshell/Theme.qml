pragma Singleton
import QtQuick
import Quickshell

Singleton {
    // ── palette ──
    // Pure black so the island merges with the top edge of the screen.
    readonly property color bg: "#000000"
    readonly property color surface: "#121715"
    readonly property color surfaceHi: "#1b221f"
    readonly property color fg: "#ffffff"
    readonly property color time: "#efe6d4"
    readonly property color dim: "#8a948f"
    readonly property color faint: "#28302d"
    readonly property color accent: "#d0e1e5"
    readonly property color notificationAccent: "#d0e1e5"
    readonly property color accentDim: "#536d91"
    readonly property color amber: "#ffb340"
    readonly property color warn: "#ff5a4f"
    // Keep the original battery tint independent from the accent palette.
    readonly property color battery: "#3fd0a8"
    // extra colour for the home page pills
    readonly property color sky: "#7cc4ff"
    // workspace dots + equaliser
    readonly property color blue: "#d0e1e5"
    readonly property color blueDim: "#536987"

    // Uses Inter when installed; Qt falls back to the system sans-serif otherwise.
    readonly property string font: "Inter"
    // Any Nerd Font works; glyphs are FontAwesome plus the Weather Icons block.
    readonly property string iconFont: "Symbols Nerd Font"

    // ── size ──
    readonly property int idleH: 34

    // ── motion: fast start, long soft landing ──
    readonly property var curve: [0.22, 1.0, 0.36, 1.0, 1.0, 1.0]

    // ── weather (wttr.in) ──
    // Empty = guess from your IP. Or a place name ("Tbilisi") or "lat,lon".
    readonly property string weatherLocation: ""
    readonly property bool fahrenheit: false
    readonly property int weatherRefreshMin: 20

    // Poll nvidia-smi for GPU temperature. Off by default: on hybrid laptops it wakes the dGPU.
    readonly property bool nvidiaSmi: false
}
