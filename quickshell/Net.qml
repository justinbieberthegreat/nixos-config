pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// Wi-Fi through NetworkManager's nmcli.
Singleton {
    id: root

    property bool wifiOn: false
    property string wifiDev: ""
    property string ssid: ""          // currently connected network ("" if none)
    property int strength: 0          // 0..100
    property bool ethernet: false
    property bool scanning: false
    property string busy: ""          // ssid being connected right now
    property string error: ""
    property string askFor: ""        // ssid waiting for a password
    property string cleanup: ""       // profile to delete if a password attempt fails
    property int watchers: 0

    // ListModel of { ssid, strength, secure, known, active }
    readonly property var networks: netModel

    ListModel { id: netModel }

    function acquire() { watchers = watchers + 1; refresh() }
    function release() { watchers = Math.max(0, watchers - 1) }

    function refresh() {
        if (!stat.running) stat.running = true
    }

    function scan() {
        if (!wifiOn || scanning) return
        scanning = true
        scanProc.running = true
    }

    function setWifi(on) {
        wifiOn = on
        run(["nmcli", "radio", "wifi", on ? "on" : "off"])
    }

    function join(name, known, secure) {
        error = ""
        if (known) {
            busy = name
            run(["nmcli", "connection", "up", "id", name])
        } else if (!secure) {
            busy = name
            run(["nmcli", "dev", "wifi", "connect", name])
        } else {
            askFor = name
        }
    }

    function joinWithPassword(name, pw) {
        error = ""
        askFor = ""
        busy = name
        cleanup = name
        run(["nmcli", "dev", "wifi", "connect", name, "password", pw])
    }

    function leave() {
        if (wifiDev) run(["nmcli", "dev", "disconnect", wifiDev])
    }

    function run(cmd) {
        if (act.running) return
        act.command = cmd
        act.running = true
    }

    // nmcli -t escapes ':' and '\' with a backslash
    function splitTerse(line) {
        const out = []
        let cur = ""
        for (let i = 0; i < line.length; i++) {
            const c = line[i]
            if (c === "\\" && i + 1 < line.length) cur += line[++i]
            else if (c === ":") { out.push(cur); cur = "" }
            else cur += c
        }
        out.push(cur)
        return out
    }

    function applyNetworks(list) {
        for (let i = netModel.count - 1; i >= 0; i--) {
            const s = netModel.get(i).ssid
            if (!list.some(n => n.ssid === s)) netModel.remove(i)
        }
        list.forEach((n, i) => {
            let at = -1
            for (let j = 0; j < netModel.count; j++) {
                if (netModel.get(j).ssid === n.ssid) { at = j; break }
            }
            if (at < 0) netModel.insert(i, n)
            else {
                if (at !== i) netModel.move(at, i, 1)
                netModel.set(i, n)
            }
        })
    }

    function parse(text) {
        const sec = { radio: [] }
        let cur = "radio"
        for (const line of text.split("\n")) {
            if (line.startsWith("##")) { cur = line.slice(2); sec[cur] = []; continue }
            if (line.length) sec[cur].push(line)
        }

        wifiOn = (sec.radio[0] || "").trim() === "enabled"

        let dev = ""
        let devState = ""
        let devConn = ""
        let eth = false
        for (const l of sec.dev || []) {
            const p = splitTerse(l)
            if (p[1] === "wifi" && !dev) { dev = p[0]; devState = p[2]; devConn = p[3] }
            if (p[1] === "ethernet" && p[2] === "connected") eth = true
        }
        wifiDev = dev
        ethernet = eth

        const known = new Set()
        for (const l of sec.known || []) {
            const p = splitTerse(l)
            if (p[1] === "802-11-wireless" || p[1] === "wifi") known.add(p[0])
        }

        const best = {}
        let act = null
        for (const l of sec.ap || []) {
            const p = splitTerse(l)
            const name = p[1]
            if (!name) continue
            const n = {
                ssid: name,
                strength: parseInt(p[2]) || 0,
                secure: !!p[3] && p[3] !== "--",
                known: known.has(name),
                active: p[0] === "*"
            }
            if (n.active) act = n
            const old = best[name]
            if (!old || n.active || (!old.active && n.strength > old.strength)) best[name] = n
        }

        ssid = act ? act.ssid : (devState === "connected" ? devConn : "")
        strength = act ? act.strength : (ssid ? 50 : 0)

        const list = Object.values(best)
        list.sort((a, b) => (b.active - a.active) || (b.known - a.known) || (b.strength - a.strength))
        applyNetworks(wifiOn ? list : [])
    }

    property string script: `
exec 2>/dev/null
nmcli -t radio wifi
echo '##dev'; nmcli -t -f DEVICE,TYPE,STATE,CONNECTION dev
echo '##ap'; nmcli -t -f IN-USE,SSID,SIGNAL,SECURITY dev wifi list --rescan no
echo '##known'; nmcli -t -f NAME,TYPE con show
`

    Process {
        id: stat
        command: ["sh", "-c", root.script]
        stdout: StdioCollector {
            onStreamFinished: root.parse(text)
        }
    }

    Process {
        id: scanProc
        command: ["nmcli", "dev", "wifi", "rescan"]
        onExited: afterScan.restart()
    }

    Timer {
        id: afterScan
        interval: 2500
        onTriggered: { root.scanning = false; root.refresh() }
    }

    Process {
        id: act
        stdout: StdioCollector { id: actOut }
        stderr: StdioCollector { id: actErr }
        onExited: (code, status) => {
            if (code !== 0) {
                const msg = (actErr.text || actOut.text).trim().split("\n")[0].replace(/^Error:\s*/, "")
                root.error = msg || "Couldn't connect"
                if (root.cleanup) Quickshell.execDetached(["nmcli", "connection", "delete", "id", root.cleanup])
            }
            root.cleanup = ""
            root.busy = ""
            afterAct.restart()
        }
    }

    Timer {
        id: afterAct
        interval: 700
        onTriggered: root.refresh()
    }

    Timer {
        running: true
        repeat: true
        triggeredOnStart: true
        interval: root.watchers > 0 ? 4000 : 12000
        onTriggered: root.refresh()
    }
}
