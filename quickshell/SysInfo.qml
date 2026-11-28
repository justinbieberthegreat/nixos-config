pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// CPU / memory / temperatures / disk, read straight from /proc and /sys.
// Only polls while something is watching (the island is expanded).
Singleton {
    id: root

    property int watchers: 0

    property bool cpuReady: false
    property real cpu: 0              // 0..1
    property var cores: []            // [0..1, ...]
    property real freqMHz: 0
    property var load: [0, 0, 0]
    property real uptime: 0

    property real memTotal: 0         // all memory values in kB
    property real memUsed: 0
    property real memAvail: 0
    property real memCached: 0
    property real memBuffers: 0
    property real swapTotal: 0
    property real swapUsed: 0

    property real diskTotal: 0
    property real diskUsed: 0

    property var temps: []            // [{ name, value, rank }]
    property real cpuTemp: -1
    property var topMem: []           // [{ pct, name }]

    property var prev: []
    property real prevT: 0

    // ── formatting ──
    function fmtKB(kb) {
        const g = kb / 1048576
        if (g >= 100) return Math.round(g) + " GB"
        if (g >= 1) return g.toFixed(1) + " GB"
        return Math.round(kb / 1024) + " MB"
    }

    function fmtDur(s) {
        s = Math.floor(s)
        const d = Math.floor(s / 86400)
        const h = Math.floor(s % 86400 / 3600)
        const m = Math.floor(s % 3600 / 60)
        return d > 0 ? d + "d " + h + "h" : h > 0 ? h + "h " + m + "m" : m + "m"
    }

    function fmtTemp(c) {
        return Math.round(Theme.fahrenheit ? c * 9 / 5 + 32 : c) + "°"
    }

    // ── polling ──
    function acquire() {
        watchers = watchers + 1
        if (watchers === 1) {
            poll()
            kick.restart()
        }
    }

    function release() {
        watchers = Math.max(0, watchers - 1)
    }

    function poll() {
        if (!proc.running) proc.running = true
    }

    function chipName(chip, label) {
        const l = label || ""
        if (/^(coretemp|k10temp|zenpower|cpu_thermal|cpu-thermal)/.test(chip))
            return { name: l ? "CPU " + l.replace(/^Package id \d+$/i, "package") : "CPU", rank: 0 }
        if (/^(amdgpu|radeon|nouveau|nvidia|i915|xe)/.test(chip))
            return { name: l ? "GPU " + l : "GPU", rank: 2 }
        if (/^nvme/.test(chip))
            return { name: "NVMe" + (l && l !== "Composite" ? " " + l : ""), rank: 3 }
        if (/^(iwlwifi|ath|mt76|mt79|rtw)/.test(chip)) return { name: "Wi-Fi", rank: 4 }
        if (/^BAT/i.test(chip)) return { name: "Battery", rank: 4 }
        if (/^acpitz/.test(chip)) return { name: "ACPI", rank: 5 }
        return { name: l ? chip + " " + l : chip, rank: 6 }
    }

    function groupTemps(raw) {
        const out = []
        const cores = []
        for (const r of raw) {
            if (/^core\s*\d+/i.test(r.label || "")) { cores.push(r.value); continue }
            const n = chipName(r.chip, r.label)
            out.push({ name: n.name, value: r.value, rank: n.rank })
        }
        if (cores.length)
            out.push({ name: "CPU hottest core", value: Math.max.apply(null, cores), rank: 0.5 })
        out.sort((a, b) => a.rank - b.rank)
        return out
    }

    function parse(text) {
        const sec = {}
        let cur = ""
        for (const line of text.split("\n")) {
            if (line.startsWith("##")) { cur = line.slice(2); sec[cur] = []; continue }
            if (cur && line.length) sec[cur].push(line)
        }

        // CPU: usage between two consecutive samples
        const t = Date.now()
        const now = (sec.stat || []).map(l => {
            const p = l.trim().split(/\s+/)
            const v = p.slice(1, 9).map(Number)
            return { total: v.reduce((a, b) => a + b, 0), idle: v[3] + v[4] }
        })
        const use = (a, b) => {
            const dt = b.total - a.total
            return dt > 0 ? Math.max(0, Math.min(1, 1 - (b.idle - a.idle) / dt)) : 0
        }
        if (prev.length === now.length && now.length > 1 && t - prevT < 8000) {
            cpu = use(prev[0], now[0])
            cores = now.slice(1).map((c, i) => use(prev[i + 1], c))
            cpuReady = true
        }
        prev = now
        prevT = t

        // memory
        const mem = {}
        for (const l of sec.mem || []) {
            const m = /^(\w+):\s+(\d+)/.exec(l)
            if (m) mem[m[1]] = parseInt(m[2])
        }
        memTotal = mem.MemTotal || 0
        memAvail = mem.MemAvailable || 0
        memUsed = Math.max(0, memTotal - memAvail)
        memCached = mem.Cached || 0
        memBuffers = mem.Buffers || 0
        swapTotal = mem.SwapTotal || 0
        swapUsed = Math.max(0, swapTotal - (mem.SwapFree || 0))

        // load + uptime
        const misc = sec.misc || []
        if (misc.length > 0) {
            const p = misc[0].split(/\s+/)
            load = [parseFloat(p[0]), parseFloat(p[1]), parseFloat(p[2])]
        }
        if (misc.length > 1) uptime = parseFloat(misc[1].split(/\s+/)[0])

        // frequency (kHz -> MHz average)
        const fr = (sec.freq || []).map(Number).filter(v => v > 0)
        freqMHz = fr.length ? fr.reduce((a, b) => a + b, 0) / fr.length / 1000 : 0

        // temperatures
        const raw = []
        for (const l of sec.temp || []) {
            const p = l.split("|")
            const v = parseInt(p[2]) / 1000
            if (!(v > 0 && v < 150)) continue
            raw.push({ chip: p[0], label: p[1], value: v })
        }
        const tl = groupTemps(raw)
        temps = tl
        const pk = tl.find(x => /package|tctl|tdie/i.test(x.name))
        if (pk) cpuTemp = pk.value
        else {
            const c = tl.filter(x => x.rank < 1)
            cpuTemp = c.length ? Math.max.apply(null, c.map(x => x.value)) : -1
        }

        // disk
        const d = (sec.disk || [""])[0].trim().split(/\s+/)
        if (d.length >= 4) {
            diskTotal = parseFloat(d[1])
            diskUsed = parseFloat(d[2])
        }

        // top memory consumers
        topMem = (sec.top || []).map(l => {
            const m = /^\s*([\d.]+)\s+(.*)$/.exec(l)
            return m ? { pct: parseFloat(m[1]), name: m[2] } : null
        }).filter(x => x !== null)
    }

    property string script: `
exec 2>/dev/null
echo '##stat'; grep '^cpu' /proc/stat
echo '##mem'; grep -E '^(MemTotal|MemAvailable|Buffers|Cached|SwapTotal|SwapFree):' /proc/meminfo
echo '##misc'; cat /proc/loadavg /proc/uptime
echo '##freq'; cat /sys/devices/system/cpu/cpu[0-9]*/cpufreq/scaling_cur_freq
echo '##temp'
for h in /sys/class/hwmon/hwmon*; do
  n=$(cat "$h/name")
  for f in "$h"/temp*_input; do
    [ -r "$f" ] || continue
    l=$(cat "$(echo "$f" | sed 's/_input$/_label/')")
    echo "$n|$l|$(cat "$f")"
  done
done
` + (Theme.nvidiaSmi ? `
t=$(nvidia-smi --query-gpu=temperature.gpu --format=csv,noheader,nounits | head -n 1)
[ -n "$t" ] && echo "nvidia||$t"000
` : "") + `
echo '##disk'; df -Pk / | tail -n 1
echo '##top'; ps -eo pmem=,comm= --sort=-pmem | head -n 3
`

    Process {
        id: proc
        command: ["sh", "-c", root.script]
        stdout: StdioCollector {
            onStreamFinished: root.parse(text)
        }
    }

    Timer {
        interval: 2000
        repeat: true
        running: root.watchers > 0
        onTriggered: root.poll()
    }

    // second sample shortly after opening, so CPU % shows up quickly
    Timer {
        id: kick
        interval: 500
        onTriggered: root.poll()
    }
}
