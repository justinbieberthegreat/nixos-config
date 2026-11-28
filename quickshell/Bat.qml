pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// Battery state straight from the kernel (/sys/class/power_supply).
// No UPower or other daemon needed.
Singleton {
    id: root

    property bool present: false
    property int pct: 0
    property string status: ""          // Charging / Discharging / Full / Not charging
    property real watts: 0
    property real etaSec: 0

    readonly property bool charging: status === "Charging"
    readonly property string stateText: status === "Charging" ? "Charging"
        : status === "Full" ? "Full"
        : status === "Discharging" ? "On battery"
        : status === "Not charging" ? "Plugged in" : ""

    function parse(text) {
        const kv = {}
        for (const line of text.split("\n")) {
            const i = line.indexOf("=")
            if (i > 0) kv[line.slice(0, i)] = line.slice(i + 1).trim()
        }
        if (kv.cap === undefined || kv.cap === "") { present = false; return }

        present = true
        pct = Math.max(0, Math.min(100, parseInt(kv.cap)))
        status = kv.status || ""

        const n = k => (kv[k] !== undefined && kv[k] !== "") ? parseFloat(kv[k]) : NaN
        const pnow = n("pnow"), enow = n("enow"), efull = n("efull")
        const inow = n("inow"), cnow = n("cnow"), cfull = n("cfull"), vnow = n("vnow")

        let w = 0
        let secs = 0
        if (!isNaN(pnow) && pnow > 0) {
            // energy based: µW, µWh
            w = pnow / 1e6
            if (!isNaN(enow) && !isNaN(efull)) {
                if (status === "Discharging") secs = enow / pnow * 3600
                else if (status === "Charging") secs = (efull - enow) / pnow * 3600
            }
        } else if (!isNaN(inow) && inow > 0) {
            // charge based: µA, µAh, µV
            if (!isNaN(vnow)) w = inow * vnow / 1e12
            if (!isNaN(cnow) && !isNaN(cfull)) {
                if (status === "Discharging") secs = cnow / inow * 3600
                else if (status === "Charging") secs = (cfull - cnow) / inow * 3600
            }
        }
        watts = w
        etaSec = isFinite(secs) && secs > 0 ? secs : 0
    }

    property string script: `
exec 2>/dev/null
for d in /sys/class/power_supply/*; do
  [ "$(cat "$d/type")" = "Battery" ] || continue
  [ "$(cat "$d/scope")" = "Device" ] && continue
  [ -r "$d/capacity" ] || continue
  echo "cap=$(cat "$d/capacity")"
  echo "status=$(cat "$d/status")"
  echo "pnow=$(cat "$d/power_now")"
  echo "enow=$(cat "$d/energy_now")"
  echo "efull=$(cat "$d/energy_full")"
  echo "inow=$(cat "$d/current_now")"
  echo "cnow=$(cat "$d/charge_now")"
  echo "cfull=$(cat "$d/charge_full")"
  echo "vnow=$(cat "$d/voltage_now")"
  break
done
`

    Process {
        id: proc
        command: ["sh", "-c", root.script]
        stdout: StdioCollector {
            onStreamFinished: root.parse(text)
        }
    }

    Timer {
        interval: 10000
        repeat: true
        running: true
        triggeredOnStart: true
        onTriggered: if (!proc.running) proc.running = true
    }
}
