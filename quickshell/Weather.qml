pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// Weather from Open-Meteo (free, no API key).
// Location: Theme.weatherLocation = "" (guess from IP), a place name, or "lat,lon".
Singleton {
    id: root

    property bool ready: false
    property bool loading: false
    property bool failed: false
    property bool night: false
    property string place: ""
    property var updated: null
    property real lat: NaN
    property real lon: NaN

    property var cur: ({ temp: 0, feels: 0, desc: "", code: 0, humidity: 0, wind: 0, windDir: "", gust: 0,
                         pressure: 0, vis: 0, uv: 0, cloud: 0, precip: 0, dew: 0 })
    property var days: []
    property var hours: []

    readonly property var emptyDay: ({ date: "", max: 0, min: 0, uv: 0, rain: 0, sunrise: "", sunset: "",
                                       moonPhase: "", moonIllum: 0, code: 0, desc: "",
                                       precipSum: 0, windMax: 0, gustMax: 0 })
    readonly property var today: days.length ? days[0] : emptyDay

    readonly property string unitSpeed: Theme.fahrenheit ? "mph" : "km/h"
    readonly property string unitDist: Theme.fahrenheit ? "mi" : "km"
    readonly property string unitPrecip: Theme.fahrenheit ? "in" : "mm"

    readonly property var names: ({
        0: "Clear sky", 1: "Mostly clear", 2: "Partly cloudy", 3: "Overcast",
        45: "Fog", 48: "Freezing fog",
        51: "Light drizzle", 53: "Drizzle", 55: "Heavy drizzle", 56: "Freezing drizzle", 57: "Freezing drizzle",
        61: "Light rain", 63: "Rain", 65: "Heavy rain", 66: "Freezing rain", 67: "Freezing rain",
        71: "Light snow", 73: "Snow", 75: "Heavy snow", 77: "Snow grains",
        80: "Light showers", 81: "Showers", 82: "Heavy showers", 85: "Snow showers", 86: "Heavy snow showers",
        95: "Thunderstorm", 96: "Thunderstorm, hail", 99: "Thunderstorm, hail"
    })

    // ── helpers ──
    function describe(code) { return names[code] || "Unknown" }

    function compass(deg) {
        const p = ["N", "NNE", "NE", "ENE", "E", "ESE", "SE", "SSE", "S", "SSW", "SW", "WSW", "W", "WNW", "NW", "NNW"]
        return p[Math.round(deg / 22.5) % 16]
    }

    function mins(s) {
        if (!s) return -1
        const t = s.length > 5 ? s.slice(11, 16) : s
        const m = /^(\d{1,2}):(\d{2})/.exec(t)
        return m ? parseInt(m[1]) * 60 + parseInt(m[2]) : -1
    }

    function fmtTime(s) {
        const m = mins(s)
        if (m < 0) return "–"
        return String(Math.floor(m / 60)).padStart(2, "0") + ":" + String(m % 60).padStart(2, "0")
    }

    function daylight() {
        const d = mins(today.sunset) - mins(today.sunrise)
        return d > 0 ? Math.floor(d / 60) + "h " + (d % 60) + "m" : "–"
    }

    function calcNight() {
        const sr = mins(today.sunrise)
        const ss = mins(today.sunset)
        if (sr < 0 || ss < 0) return night
        const d = new Date()
        const m = d.getHours() * 60 + d.getMinutes()
        return m < sr || m >= ss
    }

    function uvLabel(u) {
        return u < 3 ? "Low" : u < 6 ? "Moderate" : u < 8 ? "High" : u < 11 ? "Very high" : "Extreme"
    }

    function dayLabel(i, str) {
        if (i === 0) return "Today"
        if (i === 1) return "Tomorrow"
        const p = String(str).split("-")
        return Qt.formatDate(new Date(parseInt(p[0]), parseInt(p[1]) - 1, parseInt(p[2])), "dddd")
    }

    function moon(dateStr) {
        const p = dateStr.split("-")
        const t = Date.UTC(parseInt(p[0]), parseInt(p[1]) - 1, parseInt(p[2]), 12)
        const jd = t / 86400000 + 2440587.5
        const syn = 29.530588853
        let age = (jd - 2451550.1) % syn
        if (age < 0) age += syn
        const f = age / syn
        const illum = Math.round((1 - Math.cos(2 * Math.PI * f)) / 2 * 100)
        const name = (f < 0.03 || f >= 0.97) ? "New moon"
            : f < 0.22 ? "Waxing crescent"
            : f < 0.28 ? "First quarter"
            : f < 0.47 ? "Waxing gibbous"
            : f < 0.53 ? "Full moon"
            : f < 0.72 ? "Waning gibbous"
            : f < 0.78 ? "Last quarter" : "Waning crescent"
        return { name: name, illum: illum }
    }

    // WMO weather codes -> Nerd Font "Weather Icons" block (U+E3xx)
    function glyph(code, night) {
        const c = parseInt(code)
        if (c === 0 || c === 1) return night ? "\ue32b" : "\ue30d"
        if (c === 2) return night ? "\ue312" : "\ue302"
        if (c === 3) return "\ue312"
        if (c === 45 || c === 48) return "\ue313"
        if (c >= 95) return "\ue31d"
        if ((c >= 71 && c <= 77) || c === 85 || c === 86) return "\ue31a"
        if ((c >= 51 && c <= 55) || c === 80) return "\ue319"
        return "\ue318"
    }

    function tint(code, night) {
        const c = parseInt(code)
        if (c === 0 || c === 1) return night ? "#a9b8ff" : Theme.amber
        if (c === 2) return night ? Theme.dim : Theme.amber
        if (c === 3 || c === 45 || c === 48) return "#b8c2bd"
        return "#7fb7ff"
    }

    // ── fetch chain: locate (once) -> forecast ──
    function refresh() {
        if (loc.running || fc.running) return
        loading = true
        if (isNaN(lat) || isNaN(lon)) locate()
        else fetchForecast()
    }

    function locate() {
        const q = Theme.weatherLocation.trim()
        const m = /^(-?\d+(?:\.\d+)?)\s*,\s*(-?\d+(?:\.\d+)?)$/.exec(q)
        if (m) {
            lat = parseFloat(m[1])
            lon = parseFloat(m[2])
            place = q
            fetchForecast()
            return
        }
        if (q !== "")
            loc.command = ["curl", "-fsS", "--max-time", "12",
                "https://geocoding-api.open-meteo.com/v1/search?name=" + encodeURIComponent(q) + "&count=1&language=en&format=json"]
        else
            loc.command = ["sh", "-c", "curl -fsS --max-time 10 https://ipwho.is/ || curl -fsS --max-time 10 https://ipapi.co/json/"]
        loc.running = true
    }

    function onLocation(text) {
        let j
        try { j = JSON.parse(text) } catch (e) { failed = true; loading = false; return }
        let la, lo, name, country
        if (j.results && j.results.length) {
            const r = j.results[0]
            la = r.latitude; lo = r.longitude; name = r.name; country = r.country
        } else if (j.latitude !== undefined) {
            la = j.latitude; lo = j.longitude; name = j.city; country = j.country || j.country_name
        }
        if (la === undefined || lo === undefined) { failed = true; loading = false; return }
        lat = la
        lon = lo
        place = (name || "") + (country ? (name ? ", " : "") + country : "")
        fetchForecast()
    }

    function fetchForecast() {
        const F = Theme.fahrenheit
        const url = "https://api.open-meteo.com/v1/forecast?latitude=" + lat + "&longitude=" + lon
            + "&current=temperature_2m,relative_humidity_2m,apparent_temperature,is_day,precipitation,weather_code,cloud_cover,pressure_msl,wind_speed_10m,wind_direction_10m,wind_gusts_10m"
            + "&hourly=temperature_2m,precipitation_probability,weather_code,is_day,visibility,dew_point_2m,uv_index"
            + "&daily=weather_code,temperature_2m_max,temperature_2m_min,sunrise,sunset,uv_index_max,precipitation_sum,precipitation_probability_max,wind_speed_10m_max,wind_gusts_10m_max"
            + "&timezone=auto&forecast_days=7"
            + (F ? "&temperature_unit=fahrenheit&wind_speed_unit=mph&precipitation_unit=inch" : "")
        fc.command = ["curl", "-fsS", "--max-time", "15", url]
        fc.running = true
    }

    function onForecast(text) {
        let j
        try { j = JSON.parse(text) } catch (e) { failed = true; return }
        if (!j || !j.current || !j.hourly || !j.daily) { failed = true; return }

        const F = Theme.fahrenheit
        const c = j.current
        const h = j.hourly
        const d = j.daily
        const r0 = v => Math.round(v || 0)
        const r1 = v => Math.round((v || 0) * 10) / 10

        const startStr = c.time.slice(0, 13) + ":00"
        let hi = h.time.findIndex(t => t >= startStr)
        if (hi < 0) hi = 0

        const hrs = []
        for (let k = 0; k < 12; k++) {
            const i = hi + k * 2
            if (i >= h.time.length) break
            hrs.push({
                hour: parseInt(h.time[i].slice(11, 13)),
                temp: r0(h.temperature_2m[i]),
                code: h.weather_code[i],
                rain: h.precipitation_probability[i] || 0,
                isDay: h.is_day[i] === 1,
                isNow: k === 0
            })
        }

        const ds = d.time.map((date, i) => {
            const mn = moon(date)
            return {
                date: date,
                max: r0(d.temperature_2m_max[i]),
                min: r0(d.temperature_2m_min[i]),
                uv: r1(d.uv_index_max[i]),
                rain: d.precipitation_probability_max[i] || 0,
                sunrise: d.sunrise[i],
                sunset: d.sunset[i],
                moonPhase: mn.name,
                moonIllum: mn.illum,
                code: d.weather_code[i],
                desc: describe(d.weather_code[i]),
                precipSum: r1(d.precipitation_sum[i]),
                windMax: r0(d.wind_speed_10m_max[i]),
                gustMax: r0(d.wind_gusts_10m_max[i])
            }
        })

        root.cur = {
            temp: r0(c.temperature_2m),
            feels: r0(c.apparent_temperature),
            desc: describe(c.weather_code),
            code: c.weather_code,
            humidity: r0(c.relative_humidity_2m),
            wind: r0(c.wind_speed_10m),
            windDir: compass(c.wind_direction_10m),
            gust: r0(c.wind_gusts_10m),
            pressure: r0(c.pressure_msl),
            vis: r1((h.visibility[hi] || 0) / (F ? 1609.34 : 1000)),
            uv: r1(h.uv_index[hi]),
            cloud: r0(c.cloud_cover),
            precip: r1(c.precipitation),
            dew: r0(h.dew_point_2m[hi])
        }
        root.days = ds
        root.hours = hrs
        root.updated = new Date()
        root.night = c.is_day === 0
        root.ready = true
        root.failed = false
    }

    Process {
        id: loc
        stdout: StdioCollector { onStreamFinished: root.onLocation(text) }
        onExited: (code, status) => { if (code !== 0) { root.failed = true; root.loading = false } }
    }

    Process {
        id: fc
        stdout: StdioCollector { onStreamFinished: root.onForecast(text) }
        onExited: (code, status) => {
            root.loading = false
            if (code !== 0) root.failed = true
        }
    }

    Timer {
        running: true
        repeat: true
        triggeredOnStart: true
        interval: root.ready ? Theme.weatherRefreshMin * 60000 : 60000
        onTriggered: root.refresh()
    }

    Timer {
        running: root.ready
        repeat: true
        interval: 300000
        onTriggered: root.night = root.calcNight()
    }
}
