#Requires AutoHotkey v2.0
#SingleInstance Off
; UI copy rule: English-only for all user-facing strings.
#NoTrayIcon
#Warn VarUnset, StdOut
#Warn Unreachable, StdOut
#Include src\settings-ui.ahk
#Include src\quota-deck.ahk
#Include src\quota-extras.ahk
#Include src\previews.ahk
#Include src\bench.ahk
#Include src\selftests.ahk

DirCreate(A_ScriptDir "\data")

MAG_SPREAD_PX := 52.0
; A measured magnified dock paint costs ~8.6 ms, so an 8 ms slot overran on every frame and the
; accumulated deadline turned motion into back-to-back paints. 60 Hz leaves headroom instead.
FRAME_TARGET_MS := 16.667
DeckTubePlainDraw := true
DeckTubePlainDraws := 0
; A one-shot timer with sub-millisecond resolution for the wait between frames. Sleep only
; resolves to about a millisecond even with timeBeginPeriod, which leaves the frame starts
; scattered by more than a millisecond.
CREATE_WAITABLE_TIMER_HIGH_RESOLUTION := 0x2
TIMER_ALL_ACCESS := 0x1F0003
FrameWaitTimer := 0
QuotaDeckPadPx() => 22
ROUTE_TRACK_PAD_PX := 2
ROUTE_TRACK_GAP_PX := 6
GlassTintPct := 100
frameProfile := Map()
OnError(HandleDockError)
EnablePerMonitorDpi()

if A_Args.Length >= 1 && A_Args[1] == "--selftest" {
    try {
        if A_Args.Length >= 2 && A_Args[2] == "--bench"
            BenchTemp()
        failures := RunSelfTest()
        ExitApp(failures + RunGlassRenderingChecks())
    } catch as err {
        FileAppend("FAIL " err.Message " (line " err.Line " file " err.File ")`n", "*")
        ExitApp(1)
    }
}

if A_Args.Length >= 2 && A_Args[1] == "--preview-deck" {
    try {
        RenderDeckPreviews(A_Args[2])
        ExitApp(0)
    } catch as err {
        FileAppend("FAIL " err.Message " (line " err.Line " file " err.File ")`n", "*")
        ExitApp(1)
    }
}

if A_Args.Length >= 2 && A_Args[1] == "--preview-settings" {
    try {
        RenderSettingsPreviews(A_Args[2])
        ExitApp(0)
    } catch as err {
        FileAppend("FAIL " err.Message " (line " err.Line " file " err.File ")`n", "*")
        ExitApp(1)
    }
}

if A_Args.Length >= 2 && A_Args[1] == "--preview-memory" {
    try {
        RenderMemoryPreviews(A_Args[2])
        ExitApp(0)
    } catch as err {
        FileAppend("FAIL " err.Message " (line " err.Line " file " err.File ")`n", "*")
        ExitApp(1)
    }
}

if A_Args.Length >= 2 && A_Args[1] == "--preview-dock" {
    try {
        RenderDockPreviews(A_Args[2])
        ExitApp(0)
    } catch as err {
        FileAppend("FAIL " err.Message " | what=" err.What " | extra=" (err.HasProp("Extra") ? err.Extra : "")
            . " (line " err.Line " file " err.File ")`n", "*")
        ExitApp(1)
    }
}

if A_Args.Length >= 2 && A_Args[1] == "--bench-interaction" {
    try {
        BenchInteraction(A_Args[2])
        ExitApp(0)
    } catch as err {
        FileAppend("FAIL " err.Message " (line " err.Line " file " err.File ")`n", "*")
        ExitApp(1)
    }
}

if A_Args.Length >= 2 && A_Args[1] == "--bench-backdrop" {
    try {
        BenchBackdropEquivalence(A_Args[2])
        ExitApp(0)
    } catch as err {
        FileAppend("FAIL " err.Message " (line " err.Line " file " err.File ")`n" err.Stack "`n", A_Args[2])
        ExitApp(1)
    }
}

if A_Args.Length >= 2 && A_Args[1] == "--bench-unfold" {
    try {
        BenchUnfoldShots(A_Args[2])
        ExitApp(0)
    } catch as err {
        FileAppend("FAIL " err.Message " (line " err.Line " file " err.File ")`n", "*")
        ExitApp(1)
    }
}

if A_Args.Length >= 2 && A_Args[1] == "--bench-dock" {
    try {
        BenchDockFrames(A_Args[2])
        ExitApp(0)
    } catch as err {
        FileAppend("FAIL " err.Message " (line " err.Line " file " err.File ")`n", "*")
        ExitApp(1)
    }
}

; Keep headless tests outside the desktop instance guard.
dockMutex := AcquireDesktopMutex()
if !dockMutex
    ExitApp()

try {
    ; Only the live dock captures the screen behind its panels. Every headless entry point above
    ; leaves the capture off and draws the neutral placeholder instead.
    BackdropLive(true)
    dock := AIDock(LoadApps(A_ScriptDir "\data\apps.ini"))
} catch as err {
    LogDockError(err, "Startup")
    ExitApp(1)
}

EnablePerMonitorDpi() {
    prev := 0
    try prev := DllCall("user32\SetThreadDpiAwarenessContext", "Ptr", -4, "Ptr")
    if !prev
        try prev := DllCall("user32\SetThreadDpiAwarenessContext", "Ptr", -3, "Ptr")
    return prev
}

AcquireDesktopMutex() {
    handle := DllCall("CreateMutexW", "Ptr", 0, "Int", 0, "Str", "Local\AI-Dock", "Ptr")
    if !handle
        throw OSError()
    if A_LastError = 183 {
        DllCall("CloseHandle", "Ptr", handle)
        return 0
    }
    return handle
}

LogDockError(err, mode := "", logPath := "") {
    try {
        path := logPath != "" ? logPath : A_ScriptDir "\data\ai-dock-error.log"
        if FileExist(path) && FileGetSize(path) > 65536
            FileDelete(path)

        msg := IsObject(err) && err.HasOwnProp("Message") ? err.Message : (IsObject(err) ? Type(err) : String(err))
        what := IsObject(err) && err.HasOwnProp("What") ? err.What : ""
        file := IsObject(err) && err.HasOwnProp("File") ? err.File : ""
        line := IsObject(err) && err.HasOwnProp("Line") ? err.Line : ""
        stamp := FormatTime(, "yyyy-MM-dd HH:mm:ss")
        entry := stamp " [" mode "] " msg " | " what " | " file ":" line
        FileAppend(RegExReplace(entry, "\R", " ") "`n", path, "UTF-8")
    }
}

HandleDockError(err, mode, logPath := "") {
    if logPath != "" {
        LogDockError(err, mode, logPath)
        return 1
    }
    if A_Args.Length >= 1 && A_Args[1] == "--selftest" {
        try FileAppend("FAIL Uncaught [" mode "] " (IsObject(err) && err.HasOwnProp("Message") ? err.Message : String(err)) (IsObject(err) && err.HasOwnProp("Line") ? " (line " err.Line ")" : "") "`n", "*")
        return 1
    }
    LogDockError(err, mode)
    return 1
}

ReloadDesktop(*) {
    global dockMutex
    Critical()
    DllCall("CloseHandle", "Ptr", dockMutex)
    try {
        RunHiddenNoWindow('"' A_AhkPath '" "' A_ScriptFullPath '"', A_ScriptDir)
        ExitApp()
    } catch {
        dockMutex := AcquireDesktopMutex()
        if !dockMutex
            ExitApp()
        TrayTip("Could not restart AI Dock.", "AI Dock")
    }
}

RunHiddenNoWindow(cmdLine, workDir := "", showWindow := false) {
    siSize := A_PtrSize = 8 ? 104 : 68
    si := Buffer(siSize, 0)
    NumPut("UInt", siSize, si, 0)
    NumPut("UInt", showWindow ? 0 : 0x1, si, A_PtrSize = 8 ? 60 : 44)
    NumPut("UShort", 0, si, A_PtrSize = 8 ? 64 : 48)
    pi := Buffer(A_PtrSize = 8 ? 24 : 16, 0)
    cmdBuf := Buffer(StrPut(cmdLine, "UTF-16"))
    StrPut(cmdLine, cmdBuf, "UTF-16")
    ok := DllCall("CreateProcessW", "Ptr", 0, "Ptr", cmdBuf, "Ptr", 0, "Ptr", 0,
        "Int", 0, "UInt", 0x08000000, "Ptr", 0,
        workDir != "" ? "WStr" : "Ptr", workDir != "" ? workDir : 0,
        "Ptr", si, "Ptr", pi, "Int")
    if !ok
        throw OSError()
    hProcess := NumGet(pi, 0, "Ptr")
    hThread := NumGet(pi, A_PtrSize, "Ptr")
    pid := NumGet(pi, A_PtrSize * 2, "UInt")
    if hThread
        DllCall("CloseHandle", "Ptr", hThread)
    if hProcess
        DllCall("CloseHandle", "Ptr", hProcess)
    return pid
}

ParseIniUtf8(path) {
    ; Windows IniRead uses the system code page for UTF-8 INI files.
    sections := Map()
    sections.CaseSense := "Off"
    section := ""
    for line in StrSplit(FileRead(path, "UTF-8"), "`n", "`r") {
        line := Trim(line)
        if line = "" || RegExMatch(line, "^[;#]")
            continue
        if RegExMatch(line, "^\[([^\]]*)\]$", &match) {
            section := Trim(match[1])
            if section != "" && !sections.Has(section) {
                entries := Map()
                entries.CaseSense := "Off"
                sections[section] := entries
            }
        } else if section != "" && RegExMatch(line, "^([^=]+)=(.*)$", &match) {
            key := Trim(match[1])
            if key != ""
                sections[section][key] := Trim(match[2])
        }
    }
    return sections
}

LoadApps(path) {
    apps := []
    sections := ParseIniUtf8(path)
    for name in StrSplit(sections["Apps"]["order"], ",", " `t") {
        entries := sections.Get(name, Map())
        exes := entries.Get("match_exes", "")
        launch := entries.Get("launch", "")
        if name = "" || exes = "" || launch = ""
            throw Error("Missing app name, match_exes, or launch in " path)
        ; Quote bare absolute executable paths, including paths with spaces.
        if RegExMatch(launch, "i)^[A-Z]:\\[^" Chr(34) "]+\.exe$")
            launch := Chr(34) launch Chr(34)
        accent := StrUpper(RegExReplace(entries.Get("accent", "60A5FA"), "^#+"))
        badge := entries.Get("badge", SubStr(name, 1, 2))
        icon := entries.Get("icon", "")
        if icon != "" && !RegExMatch(icon, "^([A-Za-z]:\\|\\\\)")
            icon := A_ScriptDir "\" icon
        apps.Push({
            name: name,
            icon: icon,
            match_exes: StrSplit(exes, ",", " `t"),
            appid_contains: entries.Get("appid_contains", ""),
            title_contains: entries.Get("title_contains", ""),
            title_exclude_suffix: entries.Get("title_exclude_suffix", ""),
            accent: accent,
            badge: badge = "" ? SubStr(name, 1, 2) : badge,
            launch: launch
        })
    }
    return apps
}

LoadQuotaCache(path) {
    quotas := Map()
    quotas.CaseSense := "Off"
    if !FileExist(path)
        return quotas
    sections := ParseIniUtf8(path)
    for name, entry in sections {
        if name = "Meta" || entry.Get("line_count", "") = ""
            continue
        lines := []
        count := entry.Get("line_count", "0")
        Loop (IsInteger(count) ? Max(0, Min(1000, Integer(count))) : 0) {
            fields := StrSplit(entry.Get("line" A_Index, ""), "|")
            if fields.Length >= 4 && IsNumber(fields[2]) {
                timePct := fields.Length >= 5 && IsNumber(fields[5]) ? Number(fields[5]) : -1
                lines.Push({label: fields[1], pct: Number(fields[2]), value: fields[3], reset: fields[4],
                    timePct: timePct, source: fields.Length >= 6 ? fields[6] : "",
                    group: fields.Length >= 7 ? fields[7] : "", window: fields.Length >= 8 ? fields[8] : ""})
            }
        }
        pct := entry.Get("pct", "")
        quotas[name] := {ok: entry.Get("ok", "0") = "1" && IsNumber(pct),
            stale: entry.Get("stale", "0") = "1", pct: IsNumber(pct) ? Number(pct) : 0,
            short: entry.Get("short", ""), reset: entry.Get("reset", ""), header: entry.Get("header", ""),
            updatedAt: entry.Get("updated_at", ""), lines: lines}
    }
    return quotas
}

LoadTangmaoCache(path) {
    empty := {ok: false, stale: false, balance: "", unit: "USD", updatedAt: ""}
    if !FileExist(path)
        return empty
    try sections := ParseIniUtf8(path)
    catch
        return empty
    if !sections.Has("Tangmao")
        return empty
    entry := sections["Tangmao"]
    balance := entry.Get("balance", "")
    return {ok: entry.Get("ok", "0") = "1" && IsNumber(balance), stale: entry.Get("stale", "0") = "1",
        balance: IsNumber(balance) ? Number(balance) : "", unit: entry.Get("unit", "USD"),
        updatedAt: entry.Get("updated_at", "")}
}

TangmaoSignature(t) {
    if !IsObject(t)
        return "none"
    return (t.ok ? "1" : "0") (t.stale ? "s" : "") "|" (IsNumber(t.balance) ? Round(t.balance, 4) : "") "|" t.unit
}

LoadContextCache(path) {
    contexts := Map()
    contexts.CaseSense := "Off"
    if !FileExist(path)
        return contexts
    sections := ParseIniUtf8(path)
    Numeric(entry, key) => IsNumber(value := entry.Get(key, "")) ? Number(value) : 0
    for name in ["Codex", "Antigravity", "Qoder CN"] {
        if !sections.Has(name)
            continue
        entry := sections[name]
        contexts[name] := {ok: entry.Get("ok", "0") = "1", hasTokens: entry.Get("has_tokens", "0") = "1",
            tokens: Numeric(entry, "tokens"), window: Numeric(entry, "window"), pct: Numeric(entry, "pct"),
            tier: Integer(Numeric(entry, "tier")), short: entry.Get("short", ""), windowShort: entry.Get("window_short", ""),
            model: entry.Get("model", ""), detail: entry.Get("detail", ""), updatedAt: entry.Get("updated_at", "")}
    }
    return contexts
}

EmptyCoachCache() {
    return {ok: false, status: "offline", version: "", stage: 0, stageTotal: 4, chars: 0, maxChars: 4500,
        staging: 0, exemplars: 0, sessionsStudied: 0, newSessions: 0, synced: 0, totalAgents: 0,
        l0Rate: 100, l0Runs: 0, agentsLine: "", note: ""}
}

EmptyMemoryCache() {
    return {ok: false, updatedAt: "", pending: 0, running: 0, failed: 0, handoffs: 0, projects: 0,
        latestTitle: "", latestAuthor: "", latestStatus: "", latestNext: "",
        latestJobTitle: "", latestJobTarget: "", latestJobStatus: "", coach: EmptyCoachCache()}
}

MemoryCacheText(value, fallback := "", maxChars := 46) {
    value := Trim(RegExReplace(value, "[\p{Cc}\p{Z}]+", " "))
    if value = ""
        value := fallback
    ; PCRE counts Unicode code points, including supplementary characters.
    return RegExMatch(value, "^(.{" Max(0, maxChars) "})(?=.)", &part) ? part[1] "..." : value
}

LoadMemoryCache(path) {
    mem := EmptyMemoryCache()
    try meta := ParseIniUtf8(path)["Meta"]
    catch
        return mem
    mem.ok := meta.Get("ok", "") = "1"
    for key in ["pending", "running", "failed", "handoffs", "projects"] {
        value := meta.Get(key, "")
        if RegExMatch(value, "^[0-9]{1,18}$")
            mem.%key% := Integer(value)
    }
    for prop, key in {updatedAt: "updated_at", latestTitle: "latest_title", latestAuthor: "latest_author",
        latestStatus: "latest_status", latestNext: "latest_next", latestJobTitle: "latest_job_title",
        latestJobTarget: "latest_job_target", latestJobStatus: "latest_job_status"}.OwnProps()
        mem.%prop% := MemoryCacheText(meta.Get(key, ""), "", 120)
    sections := ParseIniUtf8(path)
    if sections.Has("Coach") {
        c := sections["Coach"]
        mem.coach.ok := c.Get("ok", "") = "1"
        for prop, key in {stage: "stage", stageTotal: "stage_total", chars: "chars", maxChars: "max_chars",
            staging: "staging", exemplars: "exemplars", sessionsStudied: "sessions_studied",
            newSessions: "new_sessions", synced: "synced", totalAgents: "total_agents",
            l0Rate: "l0_rate", l0Runs: "l0_runs"}.OwnProps() {
            value := c.Get(key, "")
            if RegExMatch(value, "^[0-9]{1,18}$")
                mem.coach.%prop% := Integer(value)
        }
        if mem.coach.maxChars <= 0
            mem.coach.maxChars := 4500
        if mem.coach.stageTotal <= 0
            mem.coach.stageTotal := 4
        for prop, key in {status: "status", version: "version", agentsLine: "agents_line", note: "note"}.OwnProps()
            mem.coach.%prop% := MemoryCacheText(c.Get(key, ""), "", 120)
        mem.coach.status := StrLower(mem.coach.status)
    }
    return mem
}

CoachStatusState(coach) {
    switch coach.status {
        case "studying":
            return {key: "studying", label: "Studying", color: 0xFF38BDF8}
        case "attention":
            return {key: "attention", label: "Attention", color: 0xFFFBBF24}
        case "ok":
            return {key: "ok", label: "In sync", color: 0xFF34D399}
        default:
            return {key: "offline", label: "Offline", color: 0xFF94A3B8}
    }
}

MemoryStatusState(mem) {
    if mem.running > 0
        key := "running", label := mem.running " jobs running", color := 0xFF34D399
    else if mem.failed > 0
        key := "failed", label := mem.failed " jobs failed", color := 0xFFF87171
    else if mem.pending > 0
        key := "pending", label := mem.pending " handoffs waiting", color := 0xFFFBBF24
    else if !mem.ok
        key := "offline", label := "Offline", color := 0xFF94A3B8
    else
        key := "idle", label := "Online", color := 0xFF38BDF8
    return {key: key, label: label, color: color, badgeText: mem.HasOwnProp(key) ? String(mem.%key%) : "",
        pillFill: (color & 0xFFFFFF) | 0x58000000, pillEdge: (color & 0xFFFFFF) | 0xAB000000}
}

MemoryHasDispatch(mem) => mem.latestJobTitle != "" && (mem.running || mem.failed || mem.latestJobStatus != "")

IsTelemetryApp(name) => name = "Codex" || name = "Antigravity" || name = "Qoder CN"

HasTelemetryForApp(appName, quotas, contexts) {
    return IsTelemetryApp(appName) && ((ctx := contexts.Get(appName, 0)) && ctx.ok
        || (q := quotas.Get(appName, 0)) && q.ok)
}

TelemetryUiText(value, fallback := "") {
    value := Trim(RegExReplace(value, "[^\x20-\x7E\x{00B7}]+", " "))
    return value != "" ? value : fallback
}


ContextColor(tier) => tier = 0 ? 0xEB34D399 : tier = 1 ? 0xF2FBBF24 : 0xF2F87171
ContextTierLabel(tier) => tier = 0 ? "Healthy" : tier = 1 ? "High" : "Compact"

EmptyContext() => {ok: false, hasTokens: false, pct: 0, tier: 0, short: "", windowShort: "",
    model: "", detail: "", updatedAt: ""}

QuotaTimePct(q) => q && q.ok && q.lines.Length ? q.lines[1].timePct : -1


RingColor(ringIndex, pct) {
    if pct < 15
        return 0xF2F87171
    return ringIndex = 1 ? 0xE838BDF8 : 0xCCBFDBFE
}

PaceInfo(pct, timePct) {
    if timePct < 0
        return 0
    diff := pct - timePct
    if diff >= 5
        return {text: "Ahead", color: 0xFF34D399}
    if diff >= -5
        return {text: "On pace", color: 0xFFE2E8F0}
    return {text: "Fast", color: 0xFFFBBF24}
}

ComputePopoverRect(edge, dockRect, cardRect, wa, scale, lineCount, popW := 316, popH := 0, avoid := 0) {
    S(px) => Round(px * scale)
    if popH = 0
        popH := 2 * QuotaDeckPadPx()
    w := S(popW), h := S(popH)
    gap := margin := S(10)
    x := dockRect.x + cardRect.x + (cardRect.w - w) // 2
    y := dockRect.y + cardRect.y + (cardRect.h - h) // 2
    switch edge {
        case "left": x := dockRect.x + dockRect.w + gap
        case "right": x := dockRect.x - gap - w
        case "top": y := dockRect.y + dockRect.h + gap
        case "bottom": y := dockRect.y - gap - h
    }
    x := Max(wa.l + margin, Min(x, wa.r - margin - w))
    y := Max(wa.t + margin, Min(y, wa.b - margin - h))
    ; A window the user is working in wins the space, so the popover moves to the nearest free side.
    if avoid && avoid.w > 0 && avoid.h > 0
        && x < avoid.x + avoid.w && x + w > avoid.x && y < avoid.y + avoid.h && y + h > avoid.y {
        best := 0, bestCost := 1.0e18
        for candidate in [[avoid.x + avoid.w + gap, y], [avoid.x - gap - w, y],
            [x, avoid.y + avoid.h + gap], [x, avoid.y - gap - h]] {
            cx := candidate[1], cy := candidate[2]
            if cx < wa.l + margin || cx + w > wa.r - margin || cy < wa.t + margin || cy + h > wa.b - margin
                continue
            cost := Abs(cx - x) + Abs(cy - y)
            if cost < bestCost
                best := {x: cx, y: cy}, bestCost := cost
        }
        if best
            return {x: best.x, y: best.y, w: w, h: h}
        ; No side is completely free, so keep the one that covers the least of the window the user
        ; is working in; the settings panel no longer glides away to make room.
        for candidate in [[avoid.x + avoid.w + gap, y], [avoid.x - gap - w, y],
            [x, avoid.y + avoid.h + gap], [x, avoid.y - gap - h]] {
            cx := Max(wa.l + margin, Min(candidate[1], wa.r - margin - w))
            cy := Max(wa.t + margin, Min(candidate[2], wa.b - margin - h))
            cost := Max(0, Min(cx + w, avoid.x + avoid.w) - Max(cx, avoid.x))
                * Max(0, Min(cy + h, avoid.y + avoid.h) - Max(cy, avoid.y))
            if cost < bestCost
                best := {x: cx, y: cy}, bestCost := cost
        }
        if best
            return {x: best.x, y: best.y, w: w, h: h}
    }
    return {x: x, y: y, w: w, h: h}
}

ComputePopoverAnimatedRect(edge, fullRect, scale, t) {
    horizontal := edge = "top" || edge = "bottom"
    sW := horizontal ? 0.28 + 0.72 * t : 0.40 + 0.60 * t
    sH := horizontal ? 0.60 + 0.40 * t : 0.34 + 0.66 * t
    w := Max(2, Round(fullRect.w * sW)), h := Max(2, Round(fullRect.h * sH))
    offset := Round(14 * scale * (1 - t))
    x := fullRect.x + (fullRect.w - w) // 2
    y := fullRect.y + (fullRect.h - h) // 2
    switch edge {
        case "left": x := fullRect.x - offset
        case "right": x := fullRect.x + (fullRect.w - w) + offset
        case "top": y := fullRect.y - offset
        case "bottom": y := fullRect.y + (fullRect.h - h) + offset
    }
    return {x: x, y: y, w: w, h: h}
}

StepPopoverMotion(motion, now, openMs := 220, closeMs := 140, bounce := 40, closeBounce := 0) {
    dur := motion.to ? openMs : closeMs
    progress := (now - motion.start) / dur
    eased := motion.to ? EvalAppleSpring(progress, bounce) : EvalDismissEase(progress, closeBounce)
    if progress >= 1
        return {t: motion.to, done: true}
    return {t: motion.from + (motion.to - motion.from) * eased, done: false}
}

QuotaMeter(g, x, y, w, h, pct, track, fill, depth := 0) {
    sc := SurfaceDepthMode(depth)
    PaintRecessedGroove(g, x, y, w, h, h / 2, track, Max(1.0, h / 4.0), sc)
    fillW := Round(w * Min(1, Max(0, pct / 100)))
    if fillW > 0 {
        r := Min(h, fillW) / 2
        GlassShape(g, x, y, fillW, h, r, fill)
        if h >= 2.5 && fillW >= 3 {
            sheenA := sc ? 0x58 : 0x38
            GlassShape(g, x + 0.5, y + 0.35, Max(1.0, fillW - 1.0), Max(1.0, h * 0.44),
                Min(r, Max(1.0, h * 0.44) / 2), (sheenA << 24) | 0xFFFFFF)
        }
    }
}

SurfaceGlowPalette(kind, arg := 0) {
    switch kind {
        case "dock":
            return arg = "low" ? {primary: 0xFB7185, secondary: 0xF87171, tint: 0.42}
                : {primary: 0x38BDF8, secondary: 0x818CF8, tint: 0.34}
        case "memory":
            switch arg {
                case "running": return {primary: 0x34D399, secondary: 0x2DD4BF, tint: 0.45}
                case "failed": return {primary: 0xF87171, secondary: 0xFB7185, tint: 0.45}
                case "pending": return {primary: 0xFBBF24, secondary: 0xFB923C, tint: 0.44}
                default: return {primary: 0x818CF8, secondary: 0x38BDF8, tint: 0.42}
            }
        case "context":
            if arg = 2
                return {primary: 0xF87171, secondary: 0xFB7185, tint: 0.45}
            return arg = 1 ? {primary: 0xFBBF24, secondary: 0xFB923C, tint: 0.45}
                : {primary: 0x34D399, secondary: 0x2DD4BF, tint: 0.45}
        case "quota":
            if arg = "low"
                return {primary: 0xF87171, secondary: 0xFB7185, tint: 0.44}
            return arg = "active" ? {primary: 0x34D399, secondary: 0x2DD4BF, tint: 0.42}
                : {primary: 0x38BDF8, secondary: 0x60A5FA, tint: 0.42}
        case "panel":
            return {primary: 0x818CF8, secondary: 0xC084FC, tint: 0.38}
    }
}

LowGlowQuota(q) => q && q.ok && q.lines.Length && q.lines[1].pct < 15

; The rectangle a popover keeps for its whole motion. It covers the full card, the frame at the
; start of the motion and the spring overshoot at its end, so the window never changes size
; while the card unfolds or folds.
PopoverWindowRect(edge, fullRect, scale) {
    left := fullRect.x, top := fullRect.y
    right := fullRect.x + fullRect.w, bottom := fullRect.y + fullRect.h
    for t in [0, 1.2] {
        r := ComputePopoverAnimatedRect(edge, fullRect, scale, t)
        left := Min(left, r.x), top := Min(top, r.y)
        right := Max(right, r.x + r.w), bottom := Max(bottom, r.y + r.h)
    }
    return {x: left, y: top, w: right - left, h: bottom - top}
}

; The shell padding the card content is drawn inside while the popover unfolds.
PopoverContentInset() => 1.5
; Room a card keeps between its outline and its content, from the snapshot it was sized with.
PopoverInset(disp) => IsObject(disp) && disp.HasOwnProp("inset") ? disp.inset : 0
; The edge fade a card was sized with, so its glass fades over the room it actually has.
PopoverFade(disp) => IsObject(disp) && disp.HasOwnProp("edgeFade") ? disp.edgeFade : 100

; The size of a card around its content: the card it had before the room plus the room its glass
; needs to fade out in on every side.
SizePopoverCard(popW, popH, scale, fade) {
    inset := GlassContentInset(popW * scale, popH * scale, scale, fade)
    return {inset: inset, w: popW + 2 * inset / scale, h: popH + 2 * inset / scale}
}

PopoverPalette(frame) {
    if frame.HasOwnProp("memoryDetail") && frame.memoryDetail
        return SurfaceGlowPalette("memory", MemoryStatusState(frame.memoryDetail).key)
    if frame.HasOwnProp("contextDetail") && frame.contextDetail
        return SurfaceGlowPalette("context", frame.contextDetail.tier)
    if frame.HasOwnProp("quota") && LowGlowQuota(frame.quota)
        return SurfaceGlowPalette("quota", "low")
    return SurfaceGlowPalette("quota", frame.HasOwnProp("activeStatus") ? frame.activeStatus : "normal")
}

PaintQuotaPopover(frame, g) {
    PaintQuotaPopoverStatic(frame, g)
    PaintGlassPopoverOverlay(frame, g)
}

PaintQuotaPopoverStatic(frame, g) {
    S(px) => Round(px * frame.scale)
    full := frame.HasOwnProp("full") ? frame.full : frame.rect
    r := frame.rect, q := frame.HasOwnProp("quota") ? frame.quota : 0
    contextDetail := frame.HasOwnProp("contextDetail") && frame.contextDetail
    memoryDetail := frame.HasOwnProp("memoryDetail") && frame.memoryDetail
    depth := SurfaceDepthMode(frame)
    radius := S(q || contextDetail || memoryDetail ? 14 : 12)
    if r.w != full.w || r.h != full.h
        Gp("ScaleWorldTransform", "Ptr", g, "Float", r.w / full.w, "Float", r.h / full.h, "Int", 0)
    if full.w > 3 && full.h > 3 {
        ; The backdrop is part of the static layer, so it scales with the frame while the popover
        ; unfolds instead of being captured again on every frame of the motion.
        shellPath := CreateRoundedRectPath(1, 1, full.w - 2, full.h - 2, radius)
        try {
            fade := frame.HasOwnProp("edgeFade") ? frame.edgeFade : 100
            if !PaintGradientGlass(g, frame, shellPath, 1, 1, full.w - 2, full.h - 2,
                {tint: GlassCoreTint(GlassTintPct), top: depth ? 0x272E3C : 0x1B202B, bot: depth ? 0x090C12 : 0x111520,
                band: GlassBandPx(full.w, full.h, frame.scale, fade), origin: {x: 0, y: 0}}) {
                PaintPanelBackdrop(g, frame, shellPath, 1, 1, full.w - 2, full.h - 2, 1.0, {x: 0, y: 0})
                PaintGlassPath(g, shellPath, 1, 1, full.w - 2, full.h - 2,
                    BackdropTint(depth ? 0xFA272E3C : 0xFA1B202B, 0.66 * GlassTintGain()), 0, 1,
                    BackdropTint(depth ? 0xFC0A0E15 : 0xFC0C1019, 0.78 * GlassTintGain()))
            }
        } finally Gp("DeletePath", "Ptr", shellPath)
    }

    ; The detail cards and the plain label place their text from the corner of the card, so the
    ; room the glass fades out in is added by moving their origin; the deck layout keeps it itself.
    inset := frame.HasOwnProp("inset") ? frame.inset : 0
    if (memoryDetail || contextDetail || !q) && inset > 0 {
        content := frame.Clone()
        content.full := {x: 0, y: 0, w: full.w - 2 * inset, h: full.h - 2 * inset}
        content.rect := content.full, content.inset := 0
        Gp("TranslateWorldTransform", "Ptr", g, "Float", inset, "Float", inset, "Int", 0)
        frame := content, full := content.full
    }

    if memoryDetail {
        PaintMemoryPopover(frame, g)
        return
    }
    if contextDetail {
        PaintContextPopover(frame, g)
        return
    }
    if !q {
        dot := S(5.5)
        status := frame.activeStatus
        label := status = "active" ? "Active" : status = "running" ? "Running" : "Closed"
        color := status = "active" ? 0xFF34D399 : status = "running" ? 0xE0FFFFFF : 0x64FFFFFF
        GlassText(g, frame.name, S(14), 0, S(78), full.h, S(12.5), 1, 0xFFFFFFFF)
        PaintSculptedDot(g, S(96) + dot / 2, full.h / 2, dot / 2, color, frame.scale, depth)
        GlassText(g, label, S(106), 0, S(46), full.h, S(11.5), 0, 0xE8E2E8F0, 2)
        return
    }
    if frame.HasOwnProp("deck") && frame.deck && frame.deck.layers.Length
        PaintQuotaDeckStage(frame, g)
}

BlendHex(hexA, hexB, ratio) {
    blended := ""
    Loop 3 {
        start := 2 * A_Index - 1
        channelA := Integer("0x" SubStr(hexA, start, 2))
        channelB := Integer("0x" SubStr(hexB, start, 2))
        blended .= Format("{:02X}", Round(ratio * channelA + (1 - ratio) * channelB))
    }
    return blended
}

NewDockState() {
    return {expanded: false, stickyOpen: false, peekUntil: 0, leftAt: 0, blockHover: false}
}

DockToggleSticky(dockState) {
    dockState.stickyOpen := !dockState.stickyOpen
    dockState.peekUntil := 0
    dockState.leftAt := 0
    dockState.expanded := dockState.stickyOpen
    dockState.blockHover := !dockState.stickyOpen
}

DockTriggerPeek(dockState, now, durationMs := 1500) {
    if !dockState.stickyOpen {
        dockState.peekUntil := now + durationMs
        dockState.expanded := true
        dockState.leftAt := 0
        dockState.blockHover := false
    }
}

DockUpdateHover(dockState, inside, now, hideDelayMs := 400) {
    if dockState.stickyOpen {
        dockState.expanded := true
        dockState.leftAt := 0
        return false
    }
    if inside {
        dockState.leftAt := 0
        if !dockState.expanded && !dockState.blockHover {
            dockState.expanded := true
            return true
        }
        return false
    }

    dockState.blockHover := false
    if !dockState.expanded
        return false
    if dockState.peekUntil > 0 {
        dockState.leftAt := 0
        if now < dockState.peekUntil
            return false
        dockState.peekUntil := 0
    } else {
        if !dockState.leftAt
            dockState.leftAt := now
        if now - dockState.leftAt < hideDelayMs
            return false
    }
    dockState.expanded := false
    dockState.leftAt := 0
    return true
}

GetNextIndex(current, count) {
    return current >= count ? 1 : current + 1
}

GetPrevIndex(current, count) {
    return current <= 1 ? count : current - 1
}

RecordActiveApp(state, idx) {
    if idx > 0 && idx != state.current {
        state.previous := state.current
        state.current := idx
    }
}

GetPingPongTarget(state) {
    return state.previous
}

GetNextRunningIndex(current, direction, windows) {
    count := windows.Length
    if count = 0
        return 0
    idx := current
    loop count {
        idx := direction > 0 ? GetNextIndex(idx, count) : GetPrevIndex(idx, count)
        if windows[idx]
            return idx
    }
    return 0
}

GetRunningPingPongTarget(state, windows) {
    prev := GetPingPongTarget(state)
    if prev > 0 && prev <= windows.Length && windows[prev]
        return prev
    alt := GetNextRunningIndex(state.current, 1, windows)
    if alt > 0 && alt != state.current
        return alt
    return 0
}

GuidBuffer(guid) {
    guidBytes := Buffer(16)
    if DllCall("ole32\CLSIDFromString", "WStr", guid, "Ptr", guidBytes, "Int") < 0
        throw Error("Invalid GUID " guid)
    return guidBytes
}

OpenWindowPropertyStore(hwnd, &storePtr) {
    static iid := GuidBuffer("{886D8EEB-8CF2-4446-8D02-CDBA1DBDCF99}")
    return DllCall("shell32\SHGetPropertyStoreForWindow", "Ptr", hwnd, "Ptr", iid,
        "Ptr*", &storePtr, "Int")
}

AppUserModelKey(pid) {
    static fmtid := GuidBuffer("{9F4C2855-9F79-4B39-A8D0-E1D42DE1D5F3}")
    key := Buffer(20)
    NumPut("Int64", NumGet(fmtid, 0, "Int64"), "Int64", NumGet(fmtid, 8, "Int64"),
        "UInt", pid, key)
    return key
}

ReadWindowStringProperty(storePtr, key) {
    propVar := Buffer(24, 0)
    try {
        if ComCall(5, storePtr, "Ptr", key, "Ptr", propVar, "Int") >= 0
            && NumGet(propVar, 0, "UShort") = 31 {
            ptr := NumGet(propVar, 8, "Ptr")
            if ptr
                return StrGet(ptr, "UTF-16")
        }
        return ""
    } finally {
        DllCall("ole32\PropVariantClear", "Ptr", propVar, "Int")
    }
}

GetWindowIdentity(hwnd) {
    static appIdKey := AppUserModelKey(5), relaunchKey := AppUserModelKey(2)
    identity := {appId: "", relaunch: ""}
    storePtr := 0
    try {
        if OpenWindowPropertyStore(hwnd, &storePtr) >= 0 && storePtr {
            identity.appId := ReadWindowStringProperty(storePtr, appIdKey)
            identity.relaunch := ReadWindowStringProperty(storePtr, relaunchKey)
        }
    } finally {
        if storePtr
            ObjRelease(storePtr)
    }
    return identity
}

IsGenericBrowserAppId(appId) {
    return appId = "" || RegExMatch(appId, "i)^Chrome(\.Profile\d+|\.Default)?$")
}

HasExcludedSuffix(appCfg, title) {
    suffix := appCfg.title_exclude_suffix
    return suffix != "" && StrLen(title) >= StrLen(suffix)
        && SubStr(title, 1 - StrLen(suffix) + StrLen(title)) = suffix
}

MatchesAppExe(appCfg, processName) {
    for exe in appCfg.match_exes {
        if processName = exe
            return true
    }
    return false
}

WindowMatches(appCfg, candidate, trackedHwnd := 0, trackedAppId := "") {
    if !candidate.visible || Trim(candidate.title) = ""
        return false
    if candidate.minmax != -1 && (candidate.w <= 100 || candidate.h <= 100)
        return false
    if !MatchesAppExe(appCfg, candidate.exe)
        return false
    excluded := HasExcludedSuffix(appCfg, candidate.title)
    if !excluded {
        if trackedHwnd && candidate.hwnd = trackedHwnd
            return true
        if trackedAppId != "" && candidate.appId != "" && candidate.appId = trackedAppId
            return true
        if appCfg.appid_contains != "" && (InStr(candidate.appId, appCfg.appid_contains)
            || InStr(candidate.relaunch, appCfg.appid_contains))
            return true
    }
    return appCfg.title_contains = "" || InStr(candidate.title, appCfg.title_contains)
}

PickBestWindowCandidate(appCfg, candidates, trackedHwnd := 0, trackedAppId := "") {
    best := 0
    bestScore := -1
    for candidate in candidates {
        if !WindowMatches(appCfg, candidate, trackedHwnd, trackedAppId)
            continue
        score := (candidate.cloaked ? 0 : 4) + (HasExcludedSuffix(appCfg, candidate.title) ? 0 : 2)
            + ((trackedHwnd && candidate.hwnd = trackedHwnd) ? 1 : 0)
        if score > bestScore {
            best := candidate
            bestScore := score
        }
    }
    return best
}

GetWindowCandidates(wantedExes) {
    if wantedExes is Array {
        names := wantedExes, wantedExes := Map()
        wantedExes.CaseSense := "Off"
        for name in names
            wantedExes[name] := true
    }

    candidates := []
    for hwnd in WinGetList() {
        try {
            if !(WinGetStyle(hwnd) & 0x10000000)
                continue
            exe := WinGetProcessName(hwnd)
            if !wantedExes.Has(exe)
                continue
            title := WinGetTitle(hwnd)
            if Trim(title) = ""
                continue
            minmax := WinGetMinMax(hwnd)
            WinGetPos(,, &w, &h, hwnd)
            if minmax != -1 && (w <= 100 || h <= 100)
                continue
            cloaked := 0
            try DllCall("dwmapi\DwmGetWindowAttribute", "Ptr", hwnd, "UInt", 14,
                "UInt*", &cloaked, "UInt", 4)
            identity := {appId: "", relaunch: ""}
            if wantedExes[exe]
                try identity := GetWindowIdentity(hwnd)
            candidates.Push({hwnd: hwnd, exe: exe, title: title, visible: true,
                minmax: minmax, w: w, h: h, cloaked: cloaked,
                appId: identity.appId, relaunch: identity.relaunch})
        }
    }
    return candidates
}

EvalAppleSpring(t, bounce := 40) {
    if t <= 0
        return 0.0
    if t >= 1
        return 1.0
    b := Min(1.0, Max(0.0, bounce / 100.0))
    if b <= 0.001
        return 1 - (1 - t) ** 3
    zeta := 0.86 - 0.35 * (b ** 0.72)
    omega := 10.5 + 3.5 * b
    sq := Sqrt(1 - zeta * zeta)
    wd := omega * sq
    raw := 1 - Exp(-zeta * omega * t) * (Cos(wd * t) + (zeta / sq) * Sin(wd * t))
    endVal := 1 - Exp(-zeta * omega) * (Cos(wd) + (zeta / sq) * Sin(wd))
    return raw + (1.0 - endVal) * (t ** 3)
}

EvalDismissEase(t, bounce := 0) {
    if t <= 0
        return 0.0
    if t >= 1
        return 1.0
    cubic := 1 - (1 - t) ** 3
    b := Min(1.0, Max(0.0, bounce / 100.0))
    if b <= 0.001
        return cubic
    return cubic - 0.075 * b * Sin(3.141592653589793 * t) * ((1 - t) ** 2.2)
}

DockDismiss(dockState) {
    dockState.stickyOpen := false
    dockState.peekUntil := 0
    dockState.leftAt := 0
    dockState.expanded := false
    dockState.blockHover := false
}

PickSnapEdge(cx, cy, wa) {
    w := Max(1, wa.r - wa.l), h := Max(1, wa.b - wa.t)
    dLeft := (cx - wa.l) / w, dRight := (wa.r - cx) / w
    dTop := (cy - wa.t) / h, dBottom := (wa.b - cy) / h
    nearest := Min(dLeft, dRight, dTop, dBottom)
    return nearest = dLeft ? "left" : nearest = dRight ? "right" : nearest = dTop ? "top" : "bottom"
}

NowMs() {
    static freq := 0
    if !freq {
        DllCall("QueryPerformanceFrequency", "Int64*", &f := 0)
        freq := f / 1000.0
    }
    DllCall("QueryPerformanceCounter", "Int64*", &counter := 0)
    return counter / freq
}

ApplyDragDamping(curPos, targetPos, snapTarget, edgeDist, threshold, dtMs := 16.0) {
    dt := Min(50.0, Max(1.0, dtMs)) / 16.0
    follow := 1 - (1 - 0.34) ** dt
    next := curPos + (targetPos - curPos) * follow
    if edgeDist < threshold && threshold > 0 {
        basePull := ((1 - edgeDist / threshold) ** 2) * 0.28
        pull := 1 - (1 - basePull) ** dt
        next := next + (snapTarget - next) * pull
    }
    return next
}

ComputeDockedRect(edge, expanded, wa, scale, appCount, focusedTelemetry := false) {
    S(px) => Round(px * scale)
    margin := S(10)
    inset := expanded ? margin : 0
    vertical := edge = "left" || edge = "right"
    if vertical {
        w := S(expanded ? 92 : focusedTelemetry ? 13 : 8)
        h := S(expanded ? 24 + appCount * 68 + (appCount - 1) * 6 + 10 : focusedTelemetry ? 140 : 124)
        y := wa.t + (wa.b - wa.t - h) // 2
        x := edge = "left" ? wa.l + inset : wa.r - w - inset
    } else {
        w := S(expanded ? 22 + appCount * 68 + (appCount - 1) * 6 + 10 : focusedTelemetry ? 140 : 124)
        h := S(expanded ? 92 : focusedTelemetry ? 13 : 8)
        x := wa.l + (wa.r - wa.l - w) // 2
        y := edge = "top" ? wa.t + inset : wa.b - h - inset
    }
    return {x: x, y: y, w: w, h: h, vertical: vertical}
}

InterpolateDockRect(from, to, t) {
    return {x: Round(from.x + (to.x - from.x) * t), y: Round(from.y + (to.y - from.y) * t),
        w: Max(1, Round(from.w + (to.w - from.w) * t)),
        h: Max(1, Round(from.h + (to.h - from.h) * t)), vertical: to.vertical}
}

ComputeEdgeDistance(edge, wa, pillRect, mx, my) {
    dx := Max(0, pillRect.x - mx, mx - (pillRect.x + pillRect.w))
    dy := Max(0, pillRect.y - my, my - (pillRect.y + pillRect.h))
    return Sqrt(dx * dx + dy * dy)
}

EvalDoubleNudge(elapsedMs) => EvalDoubleSweep(elapsedMs).alpha

EvalDoubleSweep(elapsedMs) {
    ; Two rapid ghost sweeps from docking edge (pos=0) to main pill (pos=1), stopping & fading at pos=1.
    static glideMs := 175.0, settleMs := 85.0, beatMs := 260.0, beat2Start := 300.0
    if elapsedMs <= 0 || elapsedMs >= beat2Start + beatMs
        return {pos: 0.0, alpha: 0.0, active: false}
    if elapsedMs < beatMs {
        t := elapsedMs, weight := 1.0
    } else if elapsedMs <= beat2Start {
        return {pos: 0.0, alpha: 0.0, active: false}
    } else {
        t := elapsedMs - beat2Start, weight := 0.82
    }
    if t <= glideMs {
        u := t / glideMs
        pos := 1.0 - (1.0 - u) ** 2.6
        fadeIn := Min(1.0, u / 0.22)
        vis := Sin(1.5707963267948966 * fadeIn)
        return {pos: pos, alpha: weight * vis, active: true}
    }
    v := (t - glideMs) / settleMs
    return {pos: 1.0, alpha: weight * ((1.0 - v) ** 1.8), active: true}
}

NewBreathState() => {prevX: -1, prevY: -1, energy: 0.0, phase: 0.0, switchUntil: 0.0,
    nudgeStart: -10000.0, nearZone: false, nudgeActive: false}

EvalIconBreath(nowMs, idx, running, active := false, magFactor := 0.0, strength := 1.0) {
    if !running || nowMs < 0 || strength <= 0.001
        return {wave: 0.0, floatPx: 0, shadowGain: 0, scaleMul: 1.0, glowAlpha: 0.0, rimAlpha: 0.0, dotGlowAlpha: 0.0, underGlowAlpha: 0.0}
    s := Min(1.0, Max(0.0, strength)), mf := Min(1.0, Max(0.0, magFactor))
    period := active ? 2600.0 : 5200.0
    angle := (nowMs / period) * 6.283185307179586 + (idx - 1) * 1.15
    raw := 0.5 - 0.5 * Cos(angle)
    wave := raw * raw * (3.0 - 2.0 * raw) * s
    calm := 1.0 - 0.65 * mf
    scaleAmp := active ? 0.045 : 0.034
    scaleMul := 1.0 + wave * scaleAmp * calm
    glowAlpha := active ? (12.0 * s + wave * (30.0 + 16.0 * calm)) : (wave * (22.0 + 12.0 * calm))
    rimAlpha := active ? (14.0 * s + wave * 64.0) : (wave * 42.0)
    dotGlowAlpha := active ? (24.0 * s + wave * 44.0) : (10.0 * s + wave * 30.0)
    underGlowAlpha := active ? (12.0 * s + wave * 64.0) : (wave * 38.0)
    return {wave: wave, floatPx: wave * calm * (active ? 1.6 : 1.15),
        shadowGain: wave * calm * (active ? 0.16 : 0.12), scaleMul: scaleMul, glowAlpha: glowAlpha, rimAlpha: rimAlpha,
        dotGlowAlpha: dotGlowAlpha, underGlowAlpha: underGlowAlpha}
}

StepBreathState(breath, mx, my, now, dtMs, distPx, scale, hasTelemetry, alertTier := 0, breathLevel := 1) {
    if breathLevel <= 0 {
        breath.energy := 0.0
        breath.nudgeActive := false
        breath.nudgeStart := -10000.0
        breath.nearZone := false
        return {alpha: hasTelemetry ? 0.78 : 0.76, energy: 0.0, wave: 0.5, floatPx: 0.0,
            baseFloatPx: 0.0, nudgeElapsed: -1.0, nudgeAmp: 0.0, nudgeActive: false}
    }
    distMoved := breath.prevX >= 0 ? Sqrt((mx - breath.prevX)**2 + (my - breath.prevY)**2) : 0
    breath.prevX := mx, breath.prevY := my
    proximity := Max(0.0, Min(1.0, 1.0 - distPx / (320.0 * scale)))
    dt := Min(100.0, Max(1.0, dtMs))
    speed := distMoved / dt
    motionBoost := proximity > 0 ? Max(0.0, Min(1.0, speed * 1.4)) * (0.35 + 0.65 * proximity) : 0.0
    alertBoost := alertTier >= 2 ? 0.55 : alertTier = 1 ? 0.28 : 0.0
    switchBoost := now < breath.switchUntil ? 0.65 * ((breath.switchUntil - now) / 900.0) : 0.0
    targetEnergy := Min(1.0, Max(0.0, proximity * (breathLevel >= 2 ? 0.72 : 0.55) + motionBoost * 0.65 + alertBoost + switchBoost))
    rate := targetEnergy >= breath.energy ? 1 - Exp(-dt / 140.0) : 1 - Exp(-dt / 450.0)
    breath.energy += (targetEnergy - breath.energy) * rate
    period := (breathLevel >= 2 ? 2800 : 3200) - 1100.0 * breath.energy
    cycle := 6.283185307179586
    breath.phase := Mod(breath.phase + cycle * (dt / period), cycle)
    wave := 0.5 + 0.5 * Sin(breath.phase)
    alphaMin := hasTelemetry ? 0.74 + 0.14 * breath.energy : 0.68 + 0.16 * breath.energy
    alphaMax := hasTelemetry ? 0.90 + 0.10 * breath.energy : 0.86 + 0.14 * breath.energy
    if breathLevel >= 2 {
        alphaMin := hasTelemetry ? 0.64 + 0.14 * breath.energy : 0.58 + 0.16 * breath.energy
        alphaMax := 0.94 + 0.06 * breath.energy
    }
    alpha := Min(1.0, Max(0.0, alphaMin + (alphaMax - alphaMin) * wave))
    baseFloat := breathLevel >= 2 ? 3.2 * wave : 2.2 * wave
    liftFloat := (breathLevel >= 2 ? 5.5 : 4.0) * breath.energy * (0.45 + 0.55 * wave)
    if distPx <= 195.0 * scale
        breath.nearZone := true
    else if distPx >= 235.0 * scale
        breath.nearZone := false
    cycleMs := (breathLevel >= 2 ? 1150.0 : 1380.0) - 220.0 * proximity
    if breath.nearZone {
        if breath.nudgeStart < -5000.0 || now - breath.nudgeStart >= cycleMs
            breath.nudgeStart := now
    } else if now - breath.nudgeStart >= 820.0
        breath.nudgeStart := -10000.0
    nudgeElapsed := now - breath.nudgeStart
    nudgeAmp := breathLevel >= 2 ? 14.0 : 9.5
    breath.nudgeActive := nudgeElapsed >= 0 && nudgeElapsed < 820.0
    sweep := breath.nudgeActive ? EvalDoubleSweep(nudgeElapsed) : {pos: 0.0, alpha: 0.0, active: false}
    baseFloatPx := baseFloat + liftFloat
    floatPx := baseFloatPx
    arriveGlow := sweep.active && sweep.pos >= 0.85 ? sweep.alpha * Min(1.0, (sweep.pos - 0.85) / 0.15) : 0.0
    alpha := Min(1.0, Max(0.0, alpha + arriveGlow * 0.12))
    return {alpha: alpha, energy: breath.energy, wave: wave, floatPx: floatPx, baseFloatPx: baseFloatPx,
        nudgeElapsed: nudgeElapsed, nudgeAmp: nudgeAmp, nudgeActive: breath.nudgeActive}
}

EvalBreathLengthScale(floatPx, breathScale := 0) {
    factor := Min(100.0, Max(0.0, breathScale)) / 100.0
    if floatPx <= 0 || factor <= 0
        return 1.0
    return 1.0 + 0.80 * factor * (1.0 - Exp(-floatPx / 12.0))
}

ApplyBreathFloat(rect, edge, floatPx, scale, breathScale := 0) {
    delta := Round(floatPx * scale)
    lenScale := EvalBreathLengthScale(floatPx, breathScale)
    if rect.vertical {
        w := rect.w, h := Max(rect.h, Round(rect.h * lenScale))
        grow := h - rect.h
        x := rect.x + (edge = "left" ? delta : edge = "right" ? -delta : 0)
        y := rect.y - (grow // 2)
    } else {
        w := Max(rect.w, Round(rect.w * lenScale)), h := rect.h
        grow := w - rect.w
        x := rect.x - (grow // 2)
        y := rect.y + (edge = "top" ? delta : edge = "bottom" ? -delta : 0)
    }
    return {x: x, y: y, w: w, h: h, vertical: rect.vertical}
}

ComputePillTrailCanvas(edge, basePillRect, scale, maxAmp := 14.0, breathScale := 0) {
    S(px) => Round(px * scale)
    baseLong := basePillRect.vertical ? basePillRect.h : basePillRect.w
    maxHalfGrow := Ceil(baseLong * (EvalBreathLengthScale(maxAmp + 10.0, breathScale) - 1.0) / 2.0)
    padIn := S(Ceil(maxAmp + 20)), padOut := S(3), padEnds := S(12) + maxHalfGrow
    padL := edge = "left" ? padOut : edge = "right" ? padIn : padEnds
    padR := edge = "right" ? padOut : edge = "left" ? padIn : padEnds
    padT := edge = "top" ? padOut : edge = "bottom" ? padIn : padEnds
    padB := edge = "bottom" ? padOut : edge = "top" ? padIn : padEnds
    return {x: basePillRect.x - padL, y: basePillRect.y - padT,
        w: basePillRect.w + padL + padR, h: basePillRect.h + padT + padB,
        baseX: padL, baseY: padT, vertical: basePillRect.vertical}
}

ComputeIslandRect(edge, dockFullRect, wa, scale) {
    S(px) => Round(px * scale)
    gap := S(10), margin := S(10)
    vertical := dockFullRect.vertical
    w := vertical ? dockFullRect.w : S(140)
    h := vertical ? S(128) : dockFullRect.h
    x := vertical ? dockFullRect.x : dockFullRect.x + dockFullRect.w + gap
    y := vertical ? dockFullRect.y + dockFullRect.h + gap : dockFullRect.y
    flipped := vertical ? y + h > wa.b - margin : x + w > wa.r - margin
    if flipped {
        if vertical
            y := dockFullRect.y - gap - h
        else
            x := dockFullRect.x - gap - w
    }
    w := Min(w, Max(2, wa.r - wa.l - 2 * margin))
    h := Min(h, Max(2, wa.b - wa.t - 2 * margin))
    x := Max(wa.l + margin, Min(x, wa.r - margin - w))
    y := Max(wa.t + margin, Min(y, wa.b - margin - h))
    return {x: x, y: y, w: w, h: h, vertical: vertical, flipped: flipped}
}

ComputeMemoryIslandRect(edge, dockFullRect, wa, scale, contextRect := 0) {
    S(px) => Round(px * scale)
    d := dockFullRect, gap := margin := S(10)
    vertical := edge = "left" || edge = "right"
    w := vertical ? d.w : S(96), h := vertical ? S(84) : d.h
    x := d.x, y := d.y, flipped := true
    if vertical {
        y -= gap + h
        if y < wa.t + margin {
            y := Max(d.y + d.h, contextRect ? contextRect.y + contextRect.h : d.y + d.h) + gap
            flipped := false
        }
    } else {
        x -= gap + w
        if x < wa.l + margin {
            x := Max(d.x + d.w, contextRect ? contextRect.x + contextRect.w : d.x + d.w) + gap
            flipped := false
        }
    }
    ; Stack beyond a flipped context island, or use the shorter free end on compact displays.
    if contextRect && flipped && (vertical ? contextRect.y < d.y : contextRect.x < d.x) {
        if vertical {
            y := contextRect.y - gap - h
            if y < wa.t + margin {
                y := d.y + d.h + gap
                flipped := false
            }
        } else {
            x := contextRect.x - gap - w
            if x < wa.l + margin {
                x := d.x + d.w + gap
                flipped := false
            }
        }
    }
    w := Min(w, Max(2, wa.r - wa.l - 2 * margin))
    h := Min(h, Max(2, wa.b - wa.t - 2 * margin))
    x := Max(wa.l + margin, Min(x, wa.r - margin - w))
    y := Max(wa.t + margin, Min(y, wa.b - margin - h))
    return {x: x, y: y, w: w, h: h, vertical: vertical, flipped: flipped}
}

ComputeIslandAnimatedRect(dockFullRect, islandFullRect, t) {
    r := islandFullRect
    s := 0.84 + 0.16 * t
    w := Max(2, Round(r.w * s)), h := Max(2, Round(r.h * s))
    x := r.x + (r.w - w) // 2, y := r.y + (r.h - h) // 2
    offset := (r.flipped ? 1 : -1) * Round(((r.vertical ? r.h : r.w) * 0.45 + 10) * (1 - t))
    if r.vertical
        y += offset
    else
        x += offset
    return {x: x, y: y, w: w, h: h}
}

; The rectangle an island keeps while it moves: the island at rest, at the start of its motion
; and at the overshoot of its spring, so the window never changes size while the island moves.
IslandWindowRect(full) {
    left := full.x, top := full.y, right := full.x + full.w, bottom := full.y + full.h
    for t in [0, 1.2] {
        r := ComputeIslandAnimatedRect(0, full, t)
        left := Min(left, r.x), top := Min(top, r.y)
        right := Max(right, r.x + r.w), bottom := Max(bottom, r.y + r.h)
    }
    return {x: left, y: top, w: right - left, h: bottom - top}
}


ComputeDockBridgeRect(dockRect, islandRect) {
    a := dockRect, b := islandRect
    if a.vertical {
        x := Max(a.x, b.x), w := Max(0, Min(a.x + a.w, b.x + b.w) - x)
        y := Min(a.y + a.h, b.y + b.h), h := Max(0, Max(a.y, b.y) - y)
    } else {
        y := Max(a.y, b.y), h := Max(0, Min(a.y + a.h, b.y + b.h) - y)
        x := Min(a.x + a.w, b.x + b.w), w := Max(0, Max(a.x, b.x) - x)
    }
    return {x: x, y: y, w: w, h: h}
}


DockMonitorArea(monitor) {
    MonitorGetWorkArea(monitor, &l, &t, &r, &b)
    MonitorGet(monitor, &sl, &st, &sr, &sb)
    return {l: l, t: t, r: r, b: b, sl: sl, st: st, sr: sr, sb: sb}
}

ClampDockScale(scale) => Max(0.75, Min(4.0, Round(scale, 4)))

DisplayAreasEqual(a, b) {
    if !IsObject(a) || !IsObject(b)
        return false
    for key in ["l", "t", "r", "b", "sl", "st", "sr", "sb"] {
        if !a.HasOwnProp(key) || !b.HasOwnProp(key) || Integer(a.%key%) != Integer(b.%key%)
            return false
    }
    return true
}

DockMonitorAreaFromHandle(hMon) {
    mi := Buffer(40, 0)
    NumPut("UInt", 40, mi)
    if !DllCall("user32\GetMonitorInfoW", "Ptr", hMon, "Ptr", mi, "Int")
        return 0
    return {l: NumGet(mi, 20, "Int"), t: NumGet(mi, 24, "Int"), r: NumGet(mi, 28, "Int"), b: NumGet(mi, 32, "Int"),
        sl: NumGet(mi, 4, "Int"), st: NumGet(mi, 8, "Int"), sr: NumGet(mi, 12, "Int"), sb: NumGet(mi, 16, "Int")}
}

QueryMonitorScale(hMon, hwnd := 0) {
    if hMon {
        try {
            dpiX := dpiY := 0
            hr := DllCall("shcore\GetDpiForMonitor", "Ptr", hMon, "Int", 0, "UInt*", &dpiX, "UInt*", &dpiY, "Int")
            if hr = 0 && dpiX >= 48 && dpiX <= 960
                return ClampDockScale(dpiX / 96.0)
        }
    }
    if hwnd {
        try {
            dpi := DllCall("user32\GetDpiForWindow", "Ptr", hwnd, "UInt")
            if dpi >= 48 && dpi <= 960
                return ClampDockScale(dpi / 96.0)
        }
    }
    return ClampDockScale(A_ScreenDPI / 96.0)
}

QueryDisplayMetrics(hwnd := 0, refWa := 0) {
    if IsObject(refWa) && refWa.HasOwnProp("sl") && refWa.HasOwnProp("st")
        && refWa.HasOwnProp("sr") && refWa.HasOwnProp("sb") {
        rc := Buffer(16)
        NumPut("Int", refWa.sl, "Int", refWa.st, "Int", refWa.sr, "Int", refWa.sb, rc)
        hMon := DllCall("user32\MonitorFromRect", "Ptr", rc, "UInt", 2, "Ptr")
    } else if hwnd
        hMon := DllCall("user32\MonitorFromWindow", "Ptr", hwnd, "UInt", 2, "Ptr")
    else
        hMon := DllCall("user32\MonitorFromPoint", "Int64", 0, "UInt", 1, "Ptr")
    wa := hMon ? DockMonitorAreaFromHandle(hMon) : 0
    if !wa
        wa := DockMonitorArea(MonitorGetPrimary())
    return {wa: wa, scale: QueryMonitorScale(hMon, hwnd), hMon: hMon}
}

ComputeFitScale(rawScale, wa, edge, appCount) {
    s := ClampDockScale(rawScale)
    if !IsObject(wa)
        return s
    n := Max(1, appCount)
    vertical := edge = "left" || edge = "right"
    logicalSpan := (vertical ? 24 : 22) + n * 68 + Max(0, n - 1) * 6 + 10 + 20
    logicalCross := 92 + 20
    availW := Max(120, wa.r - wa.l), availH := Max(120, wa.b - wa.t)
    fit := vertical ? Min(availH / logicalSpan, availW / logicalCross)
        : Min(availW / logicalSpan, availH / logicalCross)
    return Max(0.5, Round(Min(s, fit), 4))
}

DockAreaAt(x, y, fallback) {
    Loop MonitorGetCount() {
        MonitorGet(A_Index, &l, &t, &r, &b)
        if x >= l && x < r && y >= t && y < b
            return DockMonitorArea(A_Index)
    }
    return fallback
}

DockContains(rect, x, y) {
    return x >= rect.x && x < rect.x + rect.w && y >= rect.y && y < rect.y + rect.h
}

DockEdgeStrip(edge, wa, pill, width) {
    switch edge {
        case "left": return {x: wa.sl, y: pill.y, w: width, h: pill.h}
        case "right": return {x: wa.sr - width, y: pill.y, w: width, h: pill.h}
        case "top": return {x: pill.x, y: wa.st, w: pill.w, h: width}
        case "bottom": return {x: pill.x, y: wa.sb - width, w: pill.w, h: width}
    }
}

DockCardRect(vertical, pos, scale) {
    S(px) => Round(px * scale)
    return vertical ? {x: S(8), y: S(24 + (pos - 1) * 74), w: S(76), h: S(68)}
        : {x: S(22 + (pos - 1) * 74), y: S(8), w: S(68), h: S(76)}
}

DockCardCenter(vertical, pos, scale, edge := "") {
    card := DockCardRect(vertical, pos, scale)
    if edge != "" {
        cross := Round((edge = "top" || edge = "left" ? 32.5 : 43.5) * scale)
        along := Round(34 * scale)
        return {x: card.x + (vertical ? cross : along), y: card.y + (vertical ? along : cross)}
    }
    return {x: card.x + Round((vertical ? 41 : 34) * scale),
        y: card.y + Round((vertical ? 34 : 33) * scale)}
}

NewMagState(appCount) {
    mag := {scales: [], vels: [], active: false}
    Loop appCount
        mag.scales.Push(1.0), mag.vels.Push(0.0)
    return mag
}

ResetMagState(mag) {
    Loop mag.scales.Length
        mag.scales[A_Index] := 1.0, mag.vels[A_Index] := 0.0
    mag.active := false
}

ComputeMagTargetScale(cursorAxis, baseCenterAxis, radiusPx, maxScale := 1.44) {
    d := Abs(cursorAxis - baseCenterAxis)
    if d >= radiusPx
        return 1.0
    w := 0.5 * (1.0 + Cos(3.141592653589793 * d / radiusPx))
    return 1.0 + (maxScale - 1.0) * w
}

StepMagState(mag, targets, dtMs, bounce := 40) {
    dt := Min(0.025, Max(0.001, dtMs / 1000.0))
    steps := dt > 0.012 ? 2 : 1
    stepDt := dt / steps
    b := Min(1.0, Max(0.0, bounce / 100.0))
    stiffness := 320.0 + 70.0 * b
    zeta := 1.00 - 0.52 * (b ** 0.8)
    damping := 2.0 * Sqrt(stiffness) * zeta
    lo := 1.0 - 0.03 * b
    mag.active := false
    for i, target in targets {
        hi := Max(1.52, target + 0.06 * b)
        s := mag.scales[i], v := mag.vels[i]
        Loop steps {
            acc := stiffness * (target - s) - damping * v
            v += acc * stepDt
            s := Min(hi, Max(lo, s + v * stepDt))
        }
        if Abs(s - target) < 0.0012 && Abs(v) < 0.012
            s := target, v := 0.0
        mag.scales[i] := s, mag.vels[i] := v
        if Abs(s - 1.0) >= 0.0012 || Abs(v) >= 0.012 || target > 1.0
            mag.active := true
    }
    return mag.active
}

NewIndicatorState(appCount) {
    ind := {vis: [], visVel: [], focus: [], focusVel: [], active: false, initialized: false}
    Loop appCount
        ind.vis.Push(0.0), ind.visVel.Push(0.0), ind.focus.Push(0.0), ind.focusVel.Push(0.0)
    return ind
}

SyncIndicatorState(ind, activeIdx, windows) {
    Loop ind.vis.Length {
        isActive := (A_Index = activeIdx)
        isOpen := isActive || (IsObject(windows) && windows.Length >= A_Index && !!windows[A_Index])
        ind.vis[A_Index] := isOpen ? 1.0 : 0.0
        ind.focus[A_Index] := isActive ? 1.0 : 0.0
        ind.visVel[A_Index] := 0.0
        ind.focusVel[A_Index] := 0.0
    }
    ind.active := false
    ind.initialized := true
}

StepIndicatorState(ind, activeIdx, windows, dtMs, bounce := 40) {
    if !ind.initialized {
        SyncIndicatorState(ind, activeIdx, windows)
        return false
    }
    dt := Min(0.025, Max(0.001, dtMs / 1000.0))
    steps := dt > 0.012 ? 2 : 1
    stepDt := dt / steps
    b := Min(1.0, Max(0.0, bounce / 100.0))
    stiffness := 380.0 + 90.0 * b
    zeta := 0.56 - 0.24 * (b ** 0.85)
    damping := 2.0 * Sqrt(stiffness) * zeta
    ind.active := false
    hasWin := IsObject(windows)
    Loop ind.vis.Length {
        i := A_Index
        isActive := (i = activeIdx)
        isOpen := isActive || (hasWin && windows.Length >= i && !!windows[i])
        tVis := isOpen ? 1.0 : 0.0
        tFocus := isActive ? 1.0 : 0.0
        v := ind.vis[i], vv := ind.visVel[i]
        f := ind.focus[i], fv := ind.focusVel[i]
        Loop steps {
            vv += (stiffness * (tVis - v) - damping * vv) * stepDt
            v := Min(1.35, Max(0.0, v + vv * stepDt))
            fv += (stiffness * (tFocus - f) - damping * fv) * stepDt
            f := Min(1.45, Max(-0.45, f + fv * stepDt))
        }
        if Abs(v - tVis) < 0.002 && Abs(vv) < 0.015
            v := tVis, vv := 0.0
        else
            ind.active := true
        if Abs(f - tFocus) < 0.002 && Abs(fv) < 0.015
            f := tFocus, fv := 0.0
        else
            ind.active := true
        ind.vis[i] := v, ind.visVel[i] := vv
        ind.focus[i] := f, ind.focusVel[i] := fv
    }
    return ind.active
}

ComputeDockCanvasMetrics(edge, capsuleRect, scale, maxScale := 1.44, liftPx := 13.0) {
    S(px) => Round(px * scale)
    padEnds := S(40), padIn := S(54)
    ; Low lift leaves the largest breathing halo and shadow near the outer edge.
    peakZoom := maxScale + 0.08
    outerExtent := S(27) * peakZoom * 1.032 + Max(S(5.5) * peakZoom * 1.032, S(7) + S(3.5))
    padOut := Max(S(6), Ceil(outerExtent - (39 + liftPx) * scale) + 2)
    if maxScale > 1.44 || liftPx > 13 {
        extraZoom := Max(0.0, maxScale - 1.44)
        padIn := S(Max(54, Ceil(54 + (liftPx - 13.0) + extraZoom * 40)))
        padEnds := S(Max(40, Ceil(40 + extraZoom * 110)))
    }
    padL := edge = "left" ? padOut : edge = "right" ? padIn : padEnds
    padR := edge = "right" ? padOut : edge = "left" ? padIn : padEnds
    padT := edge = "top" ? padOut : edge = "bottom" ? padIn : padEnds
    padB := edge = "bottom" ? padOut : edge = "top" ? padIn : padEnds
    return {x: capsuleRect.x - padL, y: capsuleRect.y - padT,
        w: capsuleRect.w + padL + padR, h: capsuleRect.h + padT + padB,
        capX: padL, capY: padT, padL: padL, padR: padR, padT: padT, padB: padB, vertical: capsuleRect.vertical}
}

ComputeMagLayout(edge, fullRect, appCount, scale, magScales := 0, maxScale := 1.44, liftPx := 13.0) {
    vertical := edge = "left" || edge = "right"
    layout := {edge: edge, items: [], order: [], capsule: {}, grip: {}}
    Loop appCount {
        layout.items.Push({base: DockCardCenter(vertical, A_Index, scale, edge), cardRect: {}})
        layout.order.Push(A_Index)
    }
    return UpdateMagLayout(layout, fullRect, scale, magScales, maxScale, liftPx)
}

; Reuse centers, hit boxes and draw order while the spring moves.
UpdateMagLayout(layout, fullRect, scale, magScales, maxScale := 1.44, liftPx := 13.0) {
    S(px) => Round(px * scale)
    edge := layout.edge, vertical := edge = "left" || edge = "right"
    totalExtra := maxBulge := cumBefore := 0.0
    items := layout.items, order := layout.order
    for i, item in items {
        item.scale := magScales ? magScales[i] : 1.0
        item.extra := Max(0.0, item.scale - 1.0) * MAG_SPREAD_PX * scale
        totalExtra += item.extra
    }
    startOffset := -totalExtra / 2.0
    span := vertical ? fullRect.w : fullRect.h
    near := edge = "left" || edge = "top"
    for i, item in items {
        zoom := item.scale
        shift := cumBefore + item.extra / 2.0 + startOffset
        cumBefore += item.extra
        item.factor := Min(1.0, Max(0.0, (zoom - 1.0) / (maxScale - 1.0)))
        lift := item.factor * liftPx * scale
        cx := item.cx := item.base.x + (vertical ? (edge = "left" ? lift : -lift) : shift)
        cy := item.cy := item.base.y + (vertical ? shift : (edge = "top" ? lift : -lift))
        rOuter := item.rOuter := S(27) * zoom
        hitHalf := Max(S(34) * zoom, S(34))
        card := item.cardRect
        card.x := Round(cx - hitHalf), card.y := Round(cy - hitHalf)
        card.w := card.h := Round(hitHalf * 2)
        extent := rOuter + S(4) * (1.0 + 0.35 * (zoom - 1.0)) / 2
        ; Measure the indicator from the screen-facing edge, including stroke clearance.
        axis := vertical ? cx : cy
        depth := near ? axis : span - axis
        item.bulge := Max(0.0, depth + extent - span)
        maxBulge := Max(maxBulge, item.bulge)
        ; The end slots keep most of the wave and carry it through the corner.
        t := Min(1.0, Min(i - 1, items.Length - i) / 3.0)
        item.rimEndBlend := 1 - t * t * (3 - 2 * t)
        item.rimPeak := (1 - 0.34 * item.rimEndBlend) * Min(15 * scale, item.bulge * 0.46 + item.factor * 4.2 * scale)
        ; Stable insertion sort, largest icon last.
        j := i
        while j > 1 && items[order[j - 1]].scale > zoom {
            order[j] := order[j - 1]
            j -= 1
        }
        order[j] := i
    }
    cap := layout.capsule, grip := layout.grip
    grip.x := cap.x := vertical ? 0 : Round(startOffset)
    grip.y := cap.y := vertical ? Round(startOffset) : 0
    cap.w := fullRect.w + (vertical ? 0 : Round(totalExtra))
    cap.h := fullRect.h + (vertical ? Round(totalExtra) : 0)
    grip.w := vertical ? fullRect.w : S(22)
    grip.h := vertical ? S(24) : fullRect.h
    ; Sample the outer path only after all neighboring centers have moved.
    longStart := (vertical ? cap.y : cap.x) + 0.75
    items.rimBounds := LiquidRimBounds(longStart, longStart + (vertical ? cap.h : cap.w) - 1.5, S(26))
    inset := 5.8 * scale
    for item in items {
        u := vertical ? item.cy : item.cx
        rimBulge := item.rimBulge := totalExtra ? EvalLiquidBulgeAt(u, items, vertical, scale, 15.0 * scale) : 0.0
        innerRim := near ? span + rimBulge : -rimBulge
        barAxis := item.barAxis := near ? innerRim - inset : innerRim + inset
        item.dotX := vertical ? barAxis : item.cx
        item.dotY := vertical ? item.cy : barAxis
    }
    layout.totalExtra := totalExtra, layout.maxBulge := maxBulge
    return layout
}

HitTestMagLayout(layout, lx, ly) {
    if DockContains(layout.grip, lx, ly)
        return -1
    bestIdx := 0
    for i, item in layout.items {
        dist := (lx - item.cx)**2 + (ly - item.cy)**2
        if (DockContains(item.cardRect, lx, ly) || dist <= (item.rOuter + 6 * item.scale)**2)
            && (!bestIdx || dist < bestDist)
            bestIdx := i, bestDist := dist
    }
    return bestIdx
}

DockVisualContains(layout, fullRect, mx, my) {
    lx := mx - fullRect.x, ly := my - fullRect.y
    return DockContains(layout.capsule, lx, ly) || HitTestMagLayout(layout, lx, ly) > 0
}

Argb(alpha, rgbHex) => ((alpha & 0xFF) << 24) | Integer("0x" rgbHex)

StartDockGdi() {
    module := DllCall("LoadLibraryW", "Str", "gdiplus.dll", "Ptr")
    if !module
        throw OSError()
    token := 0
    input := Buffer(A_PtrSize = 8 ? 24 : 16, 0)
    NumPut("UInt", 1, input)
    ; Keep AlphaBlend loaded across animation frames.
    blendModule := DllCall("LoadLibraryW", "Str", "msimg32.dll", "Ptr")
    try {
        if !blendModule
            throw OSError()
        Gp("Startup", "Ptr*", &token, "Ptr", input, "Ptr", 0)
    } catch as err {
        if blendModule
            DllCall("FreeLibrary", "Ptr", blendModule)
        DllCall("FreeLibrary", "Ptr", module)
        throw err
    }
    OnExit(StopDockGdi.Bind(token, module, blendModule))
}

StopDockGdi(token, module, blendModule, *) {
    try ReleaseGlassStatics()
    try DllCall("gdiplus\GdiplusShutdown", "Ptr", token)
    finally {
        DllCall("FreeLibrary", "Ptr", blendModule)
        DllCall("FreeLibrary", "Ptr", module)
    }
}

Gp(name, args*) {
    ; Startup is exported without the Gdip prefix. A frame makes ~700 of these calls, and
    ; resolving the export once and calling it by address is about ten times cheaper than a
    ; named DllCall.
    static addresses := Map(), module := 0
    if !module
        module := DllCall("kernel32\LoadLibraryW", "WStr", "gdiplus.dll", "Ptr")
    if !addresses.Has(name)
        addresses[name] := DllCall("kernel32\GetProcAddress", "Ptr", module, "AStr",
            name = "Startup" ? "GdiplusStartup" : "Gdip" name, "Ptr")
    t0 := FrameLogOn() ? QpcMs() : 0
    status := addresses[name] ? DllCall(addresses[name], args*)
        : DllCall("gdiplus\" (name = "Startup" ? "GdiplusStartup" : "Gdip" name), args*)
    if t0
        FrameProfileAdd(name, QpcMs() - t0)
    if status
        throw Error("GDI+ " name " failed",, status)
}

FrameLogOn() {
    static on := -1
    if on = -1
        on := EnvGet("AIDOCK_FRAME_LOG") != "" ? 1 : 0
    return on
}

ProfEnd(mark, t0) {
    if t0
        FrameProfileAdd(mark, QpcMs() - t0)
}

FrameProfileAdd(name, ms) {
    global frameProfile
    if !IsObject(frameProfile)
        frameProfile := Map()
    entry := frameProfile.Get(name, 0)
    frameProfile[name] := entry ? [entry[1] + ms, entry[2] + 1] : [ms, 1]
}

; Sums the current frame and returns the most expensive drawing operations as
; name=milliseconds/calls, so the frame log attributes a slow frame to its operations.
FrameProfileText() {
    global frameProfile
    if !IsObject(frameProfile)
        return ""
    rows := []
    for name, entry in frameProfile
        rows.Push([entry[1], name, entry[2]])
    frameProfile := Map()
    Loop rows.Length - 1 {
        i := A_Index
        v := rows[i], j := i - 1
        while j >= 1 && rows[j][1] < v[1] {
            rows[j + 1] := rows[j]
            j -= 1
        }
        rows[j + 1] := v
    }
    text := ""
    for row in rows {
        if A_Index > 10 || row[1] < 0.05
            break
        text .= (text ? ";" : "") row[2] "=" Round(row[1], 1) "/" row[3]
    }
    return text
}

DrawDockDib(rect, painter, hwnd := 0, windowAlpha := 1.0) {
    dc := dib := oldBitmap := image := graphics := pixels := 0
    info := Buffer(40, 0)
    NumPut("UInt", 40, "Int", rect.w, "Int", -rect.h, "UShort", 1, "UShort", 32, info)
    try {
        dc := DllCall("gdi32\CreateCompatibleDC", "Ptr", 0, "Ptr")
        if !dc
            throw OSError()
        dib := DllCall("gdi32\CreateDIBSection", "Ptr", dc, "Ptr", info, "UInt", 0,
            "Ptr*", &pixels, "Ptr", 0, "UInt", 0, "Ptr")
        if !dib
            throw OSError()
        oldBitmap := DllCall("gdi32\SelectObject", "Ptr", dc, "Ptr", dib, "Ptr")
        if !oldBitmap
            throw OSError()
        ; Draw directly into the top-down DIB as premultiplied BGRA.
        Gp("CreateBitmapFromScan0", "Int", rect.w, "Int", rect.h, "Int", rect.w * 4,
            "Int", 0x000E200B, "Ptr", pixels, "Ptr*", &image)
        Gp("GetImageGraphicsContext", "Ptr", image, "Ptr*", &graphics)
        Gp("SetSmoothingMode", "Ptr", graphics, "Int", 4)
        Gp("SetTextRenderingHint", "Ptr", graphics, "Int", 3)
        Gp("GraphicsClear", "Ptr", graphics, "UInt", 0)
        painter.Call(graphics)
        Gp("Flush", "Ptr", graphics, "Int", 1)
        if hwnd {
            point := Buffer(8, 0), size := Buffer(8, 0), source := Buffer(8, 0)
            NumPut("Int", rect.x, "Int", rect.y, point)
            NumPut("Int", rect.w, "Int", rect.h, size)
            blend := Buffer(4)
            alphaByte := Round(255 * Min(1, Max(0, windowAlpha)))
            NumPut("UInt", 0x01000000 | (alphaByte << 16), blend)
            if !DllCall("user32\UpdateLayeredWindow", "Ptr", hwnd, "Ptr", 0, "Ptr", point,
                "Ptr", size, "Ptr", dc, "Ptr", source, "UInt", 0, "Ptr", blend, "UInt", 2)
                throw OSError()
            return
        }
        opaque := clear := false
        Loop rect.w * rect.h {
            alpha := NumGet(pixels, (A_Index - 1) * 4 + 3, "UChar")
            opaque := opaque || alpha > 0
            clear := clear || alpha = 0
            if opaque && clear
                break
        }
        return opaque && clear
    } finally {
        try {
            try {
                if graphics
                    Gp("DeleteGraphics", "Ptr", graphics)
            } finally {
                if image
                    Gp("DisposeImage", "Ptr", image)
            }
        } finally {
            if oldBitmap
                DllCall("gdi32\SelectObject", "Ptr", dc, "Ptr", oldBitmap, "Ptr")
            deletedBitmap := !dib || DllCall("gdi32\DeleteObject", "Ptr", dib)
            deletedDC := !dc || DllCall("gdi32\DeleteDC", "Ptr", dc)
            if !deletedBitmap || !deletedDC
                throw OSError()
        }
    }
}

RenderToCachedBitmap(w, h, painter) {
    bmp := graphics := 0
    try {
        Gp("CreateBitmapFromScan0", "Int", w, "Int", h, "Int", 0,
            "Int", 0x000E200B, "Ptr", 0, "Ptr*", &bmp)
        try {
            Gp("GetImageGraphicsContext", "Ptr", bmp, "Ptr*", &graphics)
            Gp("SetSmoothingMode", "Ptr", graphics, "Int", 4)
            Gp("SetTextRenderingHint", "Ptr", graphics, "Int", 3)
            Gp("GraphicsClear", "Ptr", graphics, "UInt", 0)
            painter.Call(graphics)
            Gp("Flush", "Ptr", graphics, "Int", 1)
        } finally {
            if graphics
                Gp("DeleteGraphics", "Ptr", graphics)
        }
    } catch as err {
        DisposeCachedBitmap(&bmp)
        throw err
    }
    return bmp
}

DisposeCachedBitmap(&bmp) {
    if bmp {
        Gp("DisposeImage", "Ptr", bmp)
        bmp := 0
    }
}

class LayeredSurface {
    painting := false
    dc := 0
    dib := 0
    bits := 0
    oldBitmap := 0
    image := 0
    graphics := 0
    w := 0
    h := 0
    lastW := 0
    lastH := 0
    lastBmp := 0
    point := Buffer(8, 0)
    size := Buffer(8, 0)
    source := Buffer(8, 0)
    blend := Buffer(4)

    Preallocate(maxW, maxH) {
        this.Ensure(Ceil(maxW * 1.12), Ceil(maxH * 1.12))
    }

    Ensure(reqW, reqH) {
        if reqW <= this.w && reqH <= this.h && this.dc
            return
        w := Max(reqW, this.w), h := Max(reqH, this.h)
        this.Dispose()
        info := Buffer(40, 0)
        NumPut("UInt", 40, "Int", w, "Int", -h, "UShort", 1, "UShort", 32, info)
        pixels := image := graphics := 0
        try {
            this.dc := DllCall("gdi32\CreateCompatibleDC", "Ptr", 0, "Ptr")
            if !this.dc
                throw OSError()
            this.dib := DllCall("gdi32\CreateDIBSection", "Ptr", this.dc, "Ptr", info, "UInt", 0,
                "Ptr*", &pixels, "Ptr", 0, "UInt", 0, "Ptr")
            if !this.dib
                throw OSError()
            oldBitmap := DllCall("gdi32\SelectObject", "Ptr", this.dc, "Ptr", this.dib, "Ptr")
            if !oldBitmap || oldBitmap = -1
                throw OSError()
            this.oldBitmap := oldBitmap
            this.bits := pixels
            Gp("CreateBitmapFromScan0", "Int", w, "Int", h, "Int", w * 4,
                "Int", 0x000E200B, "Ptr", pixels, "Ptr*", &image)
            this.image := image
            Gp("GetImageGraphicsContext", "Ptr", image, "Ptr*", &graphics)
            this.graphics := graphics
            Gp("SetSmoothingMode", "Ptr", graphics, "Int", 4)
            Gp("SetPixelOffsetMode", "Ptr", graphics, "Int", 4)
            this.w := w, this.h := h
        } catch as err {
            this.Dispose()
            throw err
        }
    }

    ClearRect(w, h) {
        g := this.graphics
        Gp("SetClipRectI", "Ptr", g, "Int", 0, "Int", 0, "Int", w, "Int", h, "Int", 0)
        try Gp("GraphicsClear", "Ptr", g, "UInt", 0)
        finally Gp("ResetClip", "Ptr", g)
    }

    RenderToSelf(w, h, painter) {
        if this.painting
            return this.image
        this.painting := true
        try {
            this.Ensure(w, h)
            g := this.graphics
            Gp("ResetWorldTransform", "Ptr", g)
            Gp("ResetClip", "Ptr", g)
            this.lastBmp := 0
            this.ClearRect(w, h)
            Gp("SetSmoothingMode", "Ptr", g, "Int", 4)
            Gp("SetTextRenderingHint", "Ptr", g, "Int", 3)
            Gp("SetPixelOffsetMode", "Ptr", g, "Int", 4)
            painter.Call(g)
            Gp("Flush", "Ptr", g, "Int", 1)
            this.lastW := w, this.lastH := h
            this.lastBmp := this.image
            return this.image
        } finally {
            if this.graphics {
                try Gp("ResetClip", "Ptr", this.graphics)
                try Gp("ResetWorldTransform", "Ptr", this.graphics)
            }
            this.painting := false
        }
    }

    PaintOverlay(painter, x, y, w, h, radius, dx := 0, dy := 0, cs := 1.0) {
        g := this.graphics, state := 0
        Gp("SaveGraphics", "Ptr", g, "UInt*", &state)
        try {
            path := CreateRoundedRectPath(x, y, w, h, radius)
            try Gp("SetClipPath", "Ptr", g, "Ptr", path, "Int", 1)
            finally Gp("DeletePath", "Ptr", path)
            Gp("SetTextRenderingHint", "Ptr", g, "Int", 3)
            ; GDI+ prepends onto the right of the current matrix, so the offset has to go on first
            ; and the scale second: that is what leaves the overlay on the same rect the content was
            ; drawn into (scaled about the origin, then moved by the offset).
            if dx || dy
                Gp("TranslateWorldTransform", "Ptr", g, "Float", dx, "Float", dy, "Int", 0)
            if cs != 1.0
                Gp("ScaleWorldTransform", "Ptr", g, "Float", cs, "Float", cs, "Int", 0)
            DeckSurfaceDc(g, this)
            painter.Call(g)
        } finally Gp("RestoreGraphics", "Ptr", g, "UInt", state)
    }

    ; Copies the premultiplied pixels of another surface with GDI. Resampling the same
    ; pixels through GDI+ costs several times more for the same result.
    AlphaBlit(srcSurface, dx, dy, dw, dh, sw, sh, alpha := 1.0, g := 0, clipPath := 0) {
        ; GDI+ queues its own writes to these pixels, so they have to land before GDI reads them.
        if g
            Gp("Flush", "Ptr", g, "Int", 1)
        ; The saved state carries the clip and the stretch mode, so nothing GDI changes here
        ; leaks into the next drawing operation.
        saved := DllCall("gdi32\SaveDC", "Ptr", this.dc)
        try {
            if clipPath {
                region := 0, hrgn := 0
                Gp("CreateRegionPath", "Ptr", clipPath, "Ptr*", &region)
                try Gp("GetRegionHRgn", "Ptr", region, "Ptr", g, "Ptr*", &hrgn)
                finally Gp("DeleteRegion", "Ptr", region)
                DllCall("gdi32\SelectClipRgn", "Ptr", this.dc, "Ptr", hrgn)
                if hrgn
                    DllCall("gdi32\DeleteObject", "Ptr", hrgn)
            }
            AlphaBlitPixels(this.dc, srcSurface.dc, dx, dy, dw, dh, 0, 0, sw, sh, alpha)
        } finally DllCall("gdi32\RestoreDC", "Ptr", this.dc, "Int", saved)
    }

    ; `bounds` is the rectangle of the window on the screen. With it, `rect` is the place of the
    ; content inside that window; without it the window is `rect` itself and the content starts at
    ; its top-left corner. A window keeps one rectangle while its content moves or grows, because a
    ; window that changes size on every frame can be composed with rows of two sizes at once.
    PresentCachedGlow(srcSurface, rect, scale, radius, inset, hwnd,
        windowAlpha := 1.0, overlayPainter := 0, bounds := 0) {
        if !srcSurface || !srcSurface.dc || !srcSurface.image
            return false
        if this.painting || srcSurface.painting
            return false
        framed := !!bounds
        if !bounds
            bounds := {x: rect.x, y: rect.y, w: rect.w, h: rect.h}
        ox := framed ? rect.x : 0, oy := framed ? rect.y : 0
        this.painting := true
        try {
            this.Ensure(bounds.w, bounds.h)
            this.lastBmp := 0
            g := this.graphics
            Gp("ResetWorldTransform", "Ptr", g)
            Gp("ResetClip", "Ptr", g)
            if bounds.w != rect.w || bounds.h != rect.h
                this.ClearRect(bounds.w, bounds.h)
            if rect.w = srcSurface.lastW && rect.h = srcSurface.lastH {
                if !DllCall("gdi32\BitBlt", "Ptr", this.dc, "Int", ox, "Int", oy, "Int", rect.w, "Int", rect.h,
                    "Ptr", srcSurface.dc, "Int", 0, "Int", 0, "UInt", 0x00CC0020)
                    throw OSError()
                DllCall("gdi32\GdiFlush")
            } else {
                if bounds.w = rect.w && bounds.h = rect.h
                    this.ClearRect(bounds.w, bounds.h)
                this.AlphaBlit(srcSurface, ox, oy, rect.w, rect.h, srcSurface.lastW, srcSurface.lastH, 1.0, g)
            }
            if overlayPainter {
                p := inset * scale
                this.PaintOverlay(overlayPainter, ox + p, oy + p, rect.w - 2 * p, rect.h - 2 * p, radius * scale, ox, oy)
            }
            Gp("Flush", "Ptr", g, "Int", 1)
            this.lastW := bounds.w, this.lastH := bounds.h
            return this.SetAlpha(bounds, hwnd, windowAlpha)
        } finally {
            if this.graphics {
                try Gp("ResetClip", "Ptr", this.graphics)
                try Gp("ResetWorldTransform", "Ptr", this.graphics)
            }
            this.painting := false
        }
    }

    ; The window rectangle is `bounds` (screen coordinates); `curRect` and `fullRect` are given
    ; in the coordinates of that window, so the content lands where it belongs inside it.
    PresentUnfolding(srcSurface, curRect, fullRect, scale, t, radius, inset, hwnd,
        windowAlpha := 1.0, overlayPainter := 0, bounds := 0) {
        if !srcSurface || !srcSurface.dc || !srcSurface.image
            return false
        framed := !!bounds
        if t >= 0.995 && curRect.w = fullRect.w && curRect.h = fullRect.h
            return this.PresentCachedGlow(srcSurface, curRect, scale, radius,
                inset, hwnd, windowAlpha, overlayPainter, bounds)
        if !bounds
            bounds := {x: curRect.x, y: curRect.y, w: curRect.w, h: curRect.h}
        ox := framed ? curRect.x : 0, oy := framed ? curRect.y : 0
        if this.painting || srcSurface.painting
            return false
        this.painting := true
        try {
            this.Ensure(bounds.w, bounds.h)
            this.lastBmp := 0
            g := this.graphics
            Gp("ResetWorldTransform", "Ptr", g)
            Gp("ResetClip", "Ptr", g)
            this.ClearRect(bounds.w, bounds.h)
            Gp("SetCompositingQuality", "Ptr", g, "Int", 1)
            Gp("SetSmoothingMode", "Ptr", g, "Int", 4)
            Gp("SetPixelOffsetMode", "Ptr", g, "Int", 4)
            p := inset * scale
            ; The glass is part of the static layer, so the scaled copy already fades out at its
            ; outline; a plate drawn under it would put a hard edge back.
            contentA := UnfoldContentAlpha(t)
            xf := UnfoldContentTransform(curRect, fullRect, p)
            w := Max(1, xf.w), h := Max(1, xf.h)
            r := Max(1, Min(radius * scale * xf.cs, w / 2, h / 2))
            sx := ox + xf.dx, sy := oy + xf.dy
            shellPath := CreateRoundedRectPath(sx, sy, w, h, r)
            try {
                ; The content follows the frame that is on screen and fades in from the first frame, so
                ; the card is never blank and the shell never crops it. One transform drives both the
                ; static layer and the overlay painter, so the two cannot drift apart.
                if contentA > 0.01 {
                    Gp("SetClipPath", "Ptr", g, "Ptr", shellPath, "Int", 0)
                    try {
                        this.AlphaBlit(srcSurface, sx, sy, xf.w, xf.h, fullRect.w, fullRect.h, contentA, g, shellPath)
                        if overlayPainter {
                            p0 := FrameLogOn() ? QpcMs() : 0
                            this.PaintOverlay(overlayPainter, sx, sy, w, h, Max(1, r - 1), sx, sy, xf.cs)
                            ProfEnd("overlayPaint", p0)
                        }
                    } finally Gp("ResetClip", "Ptr", g)
                }
                Gp("Flush", "Ptr", g, "Int", 1)
            } finally Gp("DeletePath", "Ptr", shellPath)
            this.lastW := bounds.w, this.lastH := bounds.h
            return this.SetAlpha(bounds, hwnd, windowAlpha)
        } finally {
            if this.graphics {
                try Gp("ResetClip", "Ptr", this.graphics)
                try Gp("ResetWorldTransform", "Ptr", this.graphics)
            }
            this.painting := false
        }
    }

    PresentPainted(rect, painter, hwnd, windowAlpha := 1.0, fastMode := false) {
        if this.painting
            return false
        this.painting := true
        try {
            this.Ensure(rect.w, rect.h)
            g := this.graphics
            Gp("ResetWorldTransform", "Ptr", g)
            Gp("ResetClip", "Ptr", g)
            Gp("SetCompositingQuality", "Ptr", g, "Int", fastMode ? 1 : 0)
            Gp("SetInterpolationMode", "Ptr", g, "Int", fastMode ? 3 : 7)
            this.lastBmp := 0
            this.ClearRect(rect.w, rect.h)
            Gp("SetSmoothingMode", "Ptr", g, "Int", 4)
            Gp("SetTextRenderingHint", "Ptr", g, "Int", 3)
            Gp("SetPixelOffsetMode", "Ptr", g, "Int", 4)
            painter.Call(g)
            Gp("Flush", "Ptr", g, "Int", 1)
            this.lastW := rect.w, this.lastH := rect.h
            return this.SetAlpha(rect, hwnd, windowAlpha)
        } finally {
            if this.graphics {
                try Gp("ResetClip", "Ptr", this.graphics)
                try Gp("ResetWorldTransform", "Ptr", this.graphics)
            }
            this.painting := false
        }
    }

    ; Draws `bmp` scaled into `rect`, which sits inside the window rectangle `bounds`
    ; (screen coordinates). Without `bounds` the window is `rect` itself.
    PresentBitmap(bmp, rect, hwnd, windowAlpha := 1.0, fastMode := false, bounds := 0) {
        if this.painting
            return false
        framed := !!bounds
        if !bounds
            bounds := {x: rect.x, y: rect.y, w: rect.w, h: rect.h}
        this.painting := true
        try {
            this.Ensure(bounds.w, bounds.h)
            g := this.graphics
            Gp("ResetWorldTransform", "Ptr", g)
            Gp("ResetClip", "Ptr", g)
            Gp("SetCompositingQuality", "Ptr", g, "Int", fastMode ? 1 : 0)
            Gp("SetInterpolationMode", "Ptr", g, "Int", fastMode ? 3 : 7)
            this.ClearRect(bounds.w, bounds.h)
            Gp("DrawImageRectI", "Ptr", g, "Ptr", bmp, "Int", framed ? rect.x : 0, "Int", framed ? rect.y : 0,
                "Int", rect.w, "Int", rect.h)
            Gp("Flush", "Ptr", g, "Int", 1)
            this.lastW := bounds.w, this.lastH := bounds.h, this.lastBmp := bmp
            this.SetAlpha(bounds, hwnd, windowAlpha)
        } finally {
            if this.graphics {
                try Gp("ResetClip", "Ptr", this.graphics)
                try Gp("ResetWorldTransform", "Ptr", this.graphics)
            }
            this.painting := false
        }
    }

    SetAlpha(rect, hwnd, windowAlpha) {
        if !this.dc || rect.w != this.lastW || rect.h != this.lastH
            return false
        NumPut("Int", rect.x, "Int", rect.y, this.point)
        NumPut("Int", rect.w, "Int", rect.h, this.size)
        NumPut("UInt", 0x01000000 | (Round(255 * Min(1, Max(0, windowAlpha))) << 16), this.blend)
        t0 := FrameLogOn() ? QpcMs() : 0
        if !DllCall("user32\UpdateLayeredWindow", "Ptr", hwnd, "Ptr", 0, "Ptr", this.point,
            "Ptr", this.size, "Ptr", this.dc, "Ptr", this.source, "UInt", 0, "Ptr", this.blend, "UInt", 2)
            throw OSError()
        if t0
            FrameProfileAdd("Present", QpcMs() - t0)
        return true
    }

    Dispose(*) {
        ; Every handle is taken off the surface before it is released, so the second pass from
        ; __Delete never releases a handle twice. A release that fails leaves its handle on the
        ; surface for a later pass, and the releases after it still run.
        graphics := this.graphics, this.graphics := 0
        image := this.image, this.image := 0
        oldBitmap := this.oldBitmap, this.oldBitmap := 0
        dib := this.dib, this.dib := 0
        dc := this.dc, this.dc := 0
        this.bits := this.w := this.h := 0
        this.lastW := this.lastH := this.lastBmp := 0
        failure := 0
        Fail(err) {
            if !IsObject(failure)
                failure := err
        }
        if graphics {
            try {
                DeckSurfaceDc(graphics, 0)
                Gp("DeleteGraphics", "Ptr", graphics)
            } catch as err {
                Fail(err)
            }
        }
        if image {
            try Gp("DisposeImage", "Ptr", image)
            catch as err {
                ; The image may still read the DIB's pixels, so the DIB and its DC stay with it.
                this.image := image, this.dib := dib, this.dc := dc, this.oldBitmap := oldBitmap
                dib := 0, dc := 0, oldBitmap := 0
                Fail(err)
            }
        }
        if oldBitmap {
            try {
                if DllCall("gdi32\SelectObject", "Ptr", dc, "Ptr", oldBitmap, "Ptr") = -1
                    Fail(OSError())
            } catch as err {
                Fail(err)
            }
        }
        if dib {
            try {
                if !DllCall("gdi32\DeleteObject", "Ptr", dib) {
                    this.dib := dib, this.dc := dc, dc := 0
                    Fail(OSError())
                }
            } catch as err {
                this.dib := dib, this.dc := dc, dc := 0
                Fail(err)
            }
        }
        if dc {
            try {
                if !DllCall("gdi32\DeleteDC", "Ptr", dc) {
                    this.dc := dc
                    Fail(OSError())
                }
            } catch as err {
                this.dc := dc
                Fail(err)
            }
        }
        if IsObject(failure)
            throw failure
    }

    __Delete() {
        try this.Dispose()
    }
}

GlassEdgeTab(graphics, x, y, w, h, edge, innerRadius, outerRadius, fill, rim := 0, width := 1.0, bottom := unset) {
    iR := Min(innerRadius, w / 2, h / 2), outerR := Min(outerRadius, w / 2, h / 2)
    switch edge {
        case "top": radii := [outerR, outerR, iR, iR]
        case "bottom": radii := [iR, iR, outerR, outerR]
        case "left": radii := [outerR, iR, iR, outerR]
        case "right": radii := [iR, outerR, outerR, iR]
        default: radii := [iR, iR, iR, iR]
    }
    GlassShape(graphics, x, y, w, h, radii, fill, rim, width, bottom?)
}

LiquidRimBounds(longStart, longEnd, r) =>
    {lo: longStart + r, hi: longEnd - r, taper: Max(1.0, r * 0.95)}

EvalLiquidBulgeAt(u, items, vertical, scale, maxBulgeCap, bounds := 0, &slope := 0.0) {
    slope := sum := 0.0
    if !items
        return sum
    if !bounds && items.HasOwnProp("rimBounds")
        bounds := items.rimBounds
    taper := 1.0, taperSlope := 0.0
    if bounds {
        d := Min(u - bounds.lo, bounds.hi - u) / bounds.taper
        d := Max(0.0, Min(1.0, d))
        taper := d * d * (3 - 2 * d)
        taperSlope := (u - bounds.lo < bounds.hi - u ? 1 : -1) * 6 * d * (1 - d) / bounds.taper
    }
    sigma := 58.0 * scale
    for item in items {
        if item.factor <= 0.001
            continue
        center := vertical ? item.cy : item.cx
        d := (u - center) / sigma
        raw := Min(maxBulgeCap, item.rimPeak) * Exp(-d * d)
        weight := taper + (1 - taper) * item.rimEndBlend
        sum += raw * weight
        slope += raw * ((1 - item.rimEndBlend) * taperSlope - 2 * d * weight / sigma)
    }
    return sum
}

CreateLiquidCapsulePath(x, y, w, h, radius, edge, items := 0, scale := 1.0) {
    vertical := edge = "left" || edge = "right"
    longStart := vertical ? y : x, longEnd := longStart + (vertical ? h : w)
    crossStart := vertical ? x : y, crossEnd := crossStart + (vertical ? w : h)
    r := Min(radius, w / 2, h / 2)
    if items && r > 0 {
        activeItems := []
        for item in items {
            if item.factor > 0.001
                activeItems.Push(item)
        }
        bounds := LiquidRimBounds(longStart, longEnd, r)
        if activeItems.Length && bounds.hi > bounds.lo
            return CreateWarpedCapsulePath(longStart, longEnd, crossStart, crossEnd, r, edge, activeItems, scale, bounds)
    }
    return CreateRoundedRectPath(x, y, w, h, radius)
}

CreateWarpedCapsulePath(lo, hi, top, bottom, r, edge, items, scale, bounds) {
    ; The point buffer and the part list never change, and the samples are written straight into the
    ; buffer: a frame of this path used to allocate a buffer and about forty short-lived objects.
    static parts := [5, 32, 5]
    static points := Buffer((1 + 3 * (5 + 32 + 5)) * 8)
    vertical := edge = "left" || edge = "right"
    near := edge = "left" || edge = "top"
    offset := 0
    PutPoint(u, v) {
        cross := near ? v : top + bottom - v
        NumPut("Float", vertical ? cross : u, "Float", vertical ? u : cross, points, offset)
        offset += 8
    }
    Sample(part, t, &u, &v, &du, &dv) {
        if part = 2 {
            u := bounds.hi + (bounds.lo - bounds.hi) * t, v := bottom
            du := bounds.lo - bounds.hi, dv := 0.0
        } else {
            turn := 1.570796326794897
            angle := turn * (part = 1 ? t : 1 + t)
            u := (part = 1 ? bounds.hi : bounds.lo) + r * Cos(angle)
            v := bottom - r + r * Sin(angle)
            du := -r * turn * Sin(angle), dv := r * turn * Cos(angle)
        }
        ; The warp is zero with zero slope at each side tangent.
        h := (v - bottom + r) / r
        blend := h * h * (3 - 2 * h)
        b := EvalLiquidBulgeAt(u, items, vertical, scale, 15.0 * scale, bounds, &slope)
        dv := dv + slope * du * blend + b * 6 * h * (1 - h) * dv / r
        v := v + b * blend
    }
    for part, steps in parts {
        Sample(part, 0, &lu, &lv, &ldu, &ldv)
        if part = 1
            PutPoint(lu, lv)
        dt := 1.0 / (3 * steps)
        Loop steps {
            Sample(part, A_Index / steps, &pu, &pv, &pdu, &pdv)
            PutPoint(lu + dt * ldu, lv + dt * ldv)
            PutPoint(pu - dt * pdu, pv - dt * pdv)
            PutPoint(pu, pv)
            lu := pu, lv := pv, ldu := pdu, ldv := pdv
        }
    }
    path := matrix := 0
    Gp("CreatePath", "Int", 0, "Ptr*", &path)
    try {
        Gp("AddPathArc", "Ptr", path, "Float", lo, "Float", top, "Float", 2*r, "Float", 2*r, "Float", 180, "Float", 90)
        Gp("AddPathArc", "Ptr", path, "Float", hi - 2*r, "Float", top, "Float", 2*r, "Float", 2*r, "Float", 270, "Float", 90)
        if vertical
            Gp("CreateMatrix2", "Float", 0, "Float", 1, "Float", near ? 1 : -1, "Float", 0,
                "Float", near ? 0 : top + bottom, "Float", 0, "Ptr*", &matrix)
        else if !near
            Gp("CreateMatrix2", "Float", 1, "Float", 0, "Float", 0, "Float", -1,
                "Float", 0, "Float", top + bottom, "Ptr*", &matrix)
        if matrix
            Gp("TransformPath", "Ptr", path, "Ptr", matrix)
        Gp("AddPathBeziers", "Ptr", path, "Ptr", points, "Int", points.Size // 8)

        Gp("ClosePathFigure", "Ptr", path)
        return path
    } catch {
        Gp("DeletePath", "Ptr", path)
        throw
    } finally {
        if matrix
            Gp("DeleteMatrix", "Ptr", matrix)
    }
}


CreateRoundedRectPath(x, y, w, h, radius) {
    path := 0
    diameter := radius is Array ? 0 : Min(2 * radius, w, h)
    try {
        Gp("CreatePath", "Int", 0, "Ptr*", &path)
        if radius is Array {
            for i, r in radius {
                right := i = 2 || i = 3, lower := i >= 3
                vx := right ? x + w : x, vy := lower ? y + h : y
                if r > 0.25 {
                    diameter := 2 * r
                    Gp("AddPathArc", "Ptr", path, "Float", right ? vx - diameter : vx,
                        "Float", lower ? vy - diameter : vy, "Float", diameter, "Float", diameter,
                        "Float", Mod(i + 1, 4) * 90, "Float", 90)
                } else
                    Gp("AddPathLine", "Ptr", path, "Float", vx, "Float", vy, "Float", vx, "Float", vy)
            }
            Gp("ClosePathFigure", "Ptr", path)
        } else if diameter <= 0 {
            Gp("AddPathRectangle", "Ptr", path, "Float", x, "Float", y, "Float", w, "Float", h)
        } else {
            ; Clockwise arcs connect with straight tangents.
            Loop 4 {
                i := A_Index
                ax := i = 2 || i = 3 ? x + w - diameter : x
                ay := i >= 3 ? y + h - diameter : y
                Gp("AddPathArc", "Ptr", path, "Float", ax, "Float", ay,
                    "Float", diameter, "Float", diameter, "Float", Mod(i + 1, 4) * 90, "Float", 90)
            }
            Gp("ClosePathFigure", "Ptr", path)
        }
        return path
    } catch {
        if path
            Gp("DeletePath", "Ptr", path)
        throw
    }
}

GlassShape(graphics, x, y, w, h, radius, fill, rim := 0, width := 1.0, bottom := unset) {
    if w <= 0 || h <= 0
        return
    path := CreateRoundedRectPath(x, y, w, h, radius)
    try PaintGlassPath(graphics, path, x, y, w, h, fill, rim, width, bottom?)
    finally Gp("DeletePath", "Ptr", path)
}

PaintGlassPath(graphics, path, x, y, w, h, fill, rim, width, bottom := unset, cleared := false) {
    brush := pen := 0
    try {
        if IsSet(bottom) {
            box := Buffer(16)
            NumPut("Float", x, "Float", y, "Float", w, "Float", h, box)
            Gp("CreateLineBrushFromRect", "Ptr", box, "UInt", fill, "UInt", bottom,
                "Int", 1, "Int", 0, "Ptr*", &brush)
        } else if fill {
            Gp("CreateSolidFill", "UInt", fill, "Ptr*", &brush)
        }
        if brush && cleared {
            ; SourceCopy is equivalent on transparent pixels. Restore SourceOver for the rim.
            Gp("SetCompositingMode", "Ptr", graphics, "Int", 1)
            try Gp("FillPath", "Ptr", graphics, "Ptr", brush, "Ptr", path)
            finally Gp("SetCompositingMode", "Ptr", graphics, "Int", 0)
        } else if brush
            Gp("FillPath", "Ptr", graphics, "Ptr", brush, "Ptr", path)
        if rim {
            Gp("CreatePen1", "UInt", rim, "Float", width, "Int", 2, "Ptr*", &pen)
            Gp("DrawPath", "Ptr", graphics, "Ptr", pen, "Ptr", path)
        }
    } finally {
        releaseStatus := 0
        if pen
            releaseStatus |= DllCall("gdiplus\GdipDeletePen", "Ptr", pen)
        if brush
            releaseStatus |= DllCall("gdiplus\GdipDeleteBrush", "Ptr", brush)
        if releaseStatus
            throw Error("GDI+ shape cleanup failed",, releaseStatus)
    }
}

StrokeGlassPath(g, path, width, color) {
    pen := 0
    Gp("CreatePen1", "UInt", color, "Float", width, "Int", 2, "Ptr*", &pen)
    try Gp("DrawPath", "Ptr", g, "Ptr", pen, "Ptr", path)
    finally Gp("DeletePen", "Ptr", pen)
}



; The fade starts with the motion, so the card is never blank for the first frames of an unfold.
UnfoldContentAlpha(t) => Min(1.0, Max(0.0, t / 0.55))

; The shell path clips whatever sticks out of the frame, so the content is scaled to the smaller of
; the two rect ratios and stays inside the shell padding. Both the static layer and the overlay
; painter are driven from this one transform, which is what keeps them from drifting apart.
UnfoldContentTransform(curRect, fullRect, pad := 0) {
    availW := Max(1.0, curRect.w - 2 * pad), availH := Max(1.0, curRect.h - 2 * pad)
    if fullRect.w <= 0 || fullRect.h <= 0
        return {cs: 1.0, dx: pad, dy: pad, w: availW, h: availH}
    cs := Min(1.0, Min(availW / fullRect.w, availH / fullRect.h))
    w := fullRect.w * cs, h := fullRect.h * cs
    return {cs: cs, dx: pad + (availW - w) / 2, dy: pad + (availH - h) / 2, w: w, h: h}
}


GlassTextFamily(release := false) {
    static family := 0
    if release {
        if family {
            DllCall("gdiplus\GdipDeleteFontFamily", "Ptr", family)
            family := 0
        }
        return 0
    }
    if !family {
        if DllCall("gdiplus\GdipCreateFontFamilyFromName", "WStr", "Segoe UI Variable Text",
            "Ptr", 0, "Ptr*", &family)
            Gp("CreateFontFamilyFromName", "WStr", "Segoe UI", "Ptr", 0, "Ptr*", &family)
    }
    return family
}

GlassTextFont(px, style, release := false) {
    static fonts := Map(), order := []
    if release {
        for key, font in fonts
            DllCall("gdiplus\GdipDeleteFont", "Ptr", font)
        fonts.Clear(), order.Length := 0
        return 0
    }
    ; A font object is immutable, so every call at the same size and style can share one.
    size := Round(px * 8) / 8
    key := size "|" style
    if !fonts.Has(key) {
        font := 0
        Gp("CreateFont", "Ptr", GlassTextFamily(), "Float", size, "Int", style, "Int", 2, "Ptr*", &font)
        fonts[key] := font, order.Push(key)
        ; Animated text sizes are quantised, but an unbounded cache would still creep.
        if order.Length > 160 {
            for i in [1, 2, 3, 4, 5, 6, 7, 8] {
                stale := order[1], order.RemoveAt(1)
                if fonts.Has(stale) {
                    DllCall("gdiplus\GdipDeleteFont", "Ptr", fonts[stale])
                    fonts.Delete(stale)
                }
            }
        }
    }
    return fonts[key]
}

GlassTextFormat(align := 0, release := false) {
    static formats := Map()
    if release {
        for key, format in formats
            DllCall("gdiplus\GdipDeleteStringFormat", "Ptr", format)
        formats.Clear()
        return 0
    }
    if !formats.Has(align) {
        format := 0
        Gp("CreateStringFormat", "Int", 0x1000, "UShort", 0, "Ptr*", &format)
        Gp("SetStringFormatAlign", "Ptr", format, "Int", align)
        Gp("SetStringFormatLineAlign", "Ptr", format, "Int", 1)
        Gp("SetStringFormatTrimming", "Ptr", format, "Int", 3)
        formats[align] := format
    }
    return formats[align]
}

GlassText(graphics, label, x, y, w, h, px, style, color, align := 0) {
    static box := Buffer(16)
    brush := 0
    try {
        Gp("CreateSolidFill", "UInt", color, "Ptr*", &brush)
        NumPut("Float", x, "Float", y, "Float", w, "Float", h, box)
        Gp("DrawString", "Ptr", graphics, "WStr", label, "Int", -1,
            "Ptr", GlassTextFont(px, style), "Ptr", box, "Ptr", GlassTextFormat(align), "Ptr", brush)
    } finally {
        if brush && DllCall("gdiplus\GdipDeleteBrush", "Ptr", brush)
            throw Error("GDI+ text cleanup failed",, A_LastError)
    }
}

GlassTextWidth(graphics, label, px, style, release := false) {
    static box := Buffer(16), measured := Buffer(16), scratch := 0, scratchBmp := 0
    if release {
        if scratch
            Gp("DeleteGraphics", "Ptr", scratch)
        if scratchBmp
            Gp("DisposeImage", "Ptr", scratchBmp)
        scratch := 0, scratchBmp := 0
        return 0
    }
    ; A caller that only needs a layout (a hit test) has no surface to measure on, so a
    ; throwaway graphics stands in; the result depends on the font alone, not on the surface.
    if !graphics {
        if !scratch {
            bitmap := 0
            Gp("CreateBitmapFromScan0", "Int", 1, "Int", 1, "Int", 4, "Int", 0x000E200B, "Ptr", 0, "Ptr*", &bitmap)
            Gp("GetImageGraphicsContext", "Ptr", bitmap, "Ptr*", &scratch)
            scratchBmp := bitmap
        }
        graphics := scratch
    }
    NumPut("Float", 0, "Float", 0, "Float", 100000, "Float", 100000, box)
    Gp("MeasureString", "Ptr", graphics, "WStr", label, "Int", -1,
        "Ptr", GlassTextFont(px, style), "Ptr", box, "Ptr", GlassTextFormat(0), "Ptr", measured, "Int*", 0, "Int*", 0)
    return NumGet(measured, 8, "Float")
}

; The label shortened to a measured width, with an ellipsis where it was cut.
GlassTextFit(g, text, px, style, maxWidth) {
    if GlassTextWidth(g, text, px, style) <= maxWidth
        return text
    tail := "…"
    if GlassTextWidth(g, tail, px, style) > maxWidth
        return ""
    low := 0, high := StrLen(text)
    while low < high {
        mid := Ceil((low + high) / 2)
        if GlassTextWidth(g, SubStr(text, 1, mid) tail, px, style) <= maxWidth
            low := mid
        else
            high := mid - 1
    }
    ; A cut between the two halves of a surrogate pair would draw half a character.
    if low && Ord(SubStr(text, low, 1)) >= 0xD800 && Ord(SubStr(text, low, 1)) <= 0xDBFF
        low -= 1
    return SubStr(text, 1, low) tail
}

PaintIconSource(src, pad, size, g) {
    Gp("SetInterpolationMode", "Ptr", g, "Int", 7)
    Gp("SetPixelOffsetMode", "Ptr", g, "Int", 4)
    Gp("DrawImageRect", "Ptr", g, "Ptr", src, "Float", pad, "Float", pad, "Float", size, "Float", size)
}

HighlightDockIcon(bitmap, pad, size) {
    rect := Buffer(16), data := Buffer(16 + 2 * A_PtrSize, 0)
    NumPut("Int", pad, "Int", pad, "Int", size, "Int", size, rect)
    ; White source-atop in PARGB keeps the original alpha, including antialiased edges.
    Gp("BitmapLockBits", "Ptr", bitmap, "Ptr", rect, "UInt", 3, "Int", 0x000E200B, "Ptr", data)
    try {
        stride := NumGet(data, 8, "Int"), scan := NumGet(data, 16, "Ptr")
        Loop size {
            y := A_Index - 1, t := y / Max(1, size - 1)
            light := (t < 0.5 ? 56 - 80 * t : 32 * (1 - t)) / 255
            pixel := scan + y * stride
            Loop size {
                a := NumGet(pixel, 3, "UChar")
                if a {
                    Loop 3 {
                        pos := A_Index - 1, c := NumGet(pixel, pos, "UChar")
                        NumPut("UChar", Round(c + (a - c) * light), pixel, pos)
                    }
                }
                pixel += 4
            }
        }
    } finally Gp("BitmapUnlockBits", "Ptr", bitmap, "Ptr", data)
}

PaintIconShadow(mask, side, pad, g) {
    ; Eight black samples on two concentric crosses. Combined opaque alpha is ~96/255.
    attr := 0, matrix := Buffer(100, 0)
    NumPut("Float", 1, matrix, 96)
    Gp("CreateImageAttributes", "Ptr*", &attr)
    try {
        Gp("SetInterpolationMode", "Ptr", g, "Int", 3)
        Gp("SetPixelOffsetMode", "Ptr", g, "Int", 4)
        for weight in [0.075, 0.039] {
            NumPut("Float", weight, matrix, 72)
            Gp("SetImageAttributesColorMatrix", "Ptr", attr, "Int", 0, "Int", 1, "Ptr", matrix, "Ptr", 0, "Int", 0)
            d := pad * (A_Index = 1 ? 0.24 : 0.48)
            offsets := A_Index = 1 ? [[d,0],[-d,0],[0,d],[0,-d]] : [[d,d],[d,-d],[-d,d],[-d,-d]]
            for delta in offsets
                Gp("DrawImageRectRect", "Ptr", g, "Ptr", mask, "Float", delta[1], "Float", delta[2],
                    "Float", side, "Float", side, "Float", 0, "Float", 0, "Float", side, "Float", side,
                    "Int", 2, "Ptr", attr, "Ptr", 0, "Ptr", 0)
        }
    } finally Gp("DisposeImageAttributes", "Ptr", attr)
}

BakeDockIcon(src, side) {
    ; Keep the requested outer dimensions and expose Ptr for legacy GDI+ consumers.
    pad := Round(side / 11), size := side - 2 * pad
    icon := shadow := iconDib := shadowDib := 0
    try {
        icon := RenderToCachedBitmap(side, side, PaintIconSource.Bind(src, pad, size))
        HighlightDockIcon(icon, pad, size)
        shadow := RenderToCachedBitmap(side, side, PaintIconShadow.Bind(icon, side, pad))
        iconDib := BitmapToDeviceBitmap(icon), shadowDib := BitmapToDeviceBitmap(shadow)
        return {icon: icon, shadow: shadow, iconDib: iconDib, shadowDib: shadowDib,
            pad: pad, size: size, Ptr: icon}
    } catch as err {
        DisposeDeviceBitmap(shadowDib), DisposeDeviceBitmap(iconDib)
        DisposeCachedBitmap(&shadow)
        DisposeCachedBitmap(&icon)
        throw err
    }
}

; A device-dependent copy of a bitmap in premultiplied BGRA, so GDI can draw it without
; going through GDI+ resampling.
BitmapToDeviceBitmap(bmp) {
    w := h := 0
    Gp("GetImageWidth", "Ptr", bmp, "UInt*", &w)
    Gp("GetImageHeight", "Ptr", bmp, "UInt*", &h)
    dc := DllCall("gdi32\CreateCompatibleDC", "Ptr", 0, "Ptr")
    if !dc
        throw OSError()
    dib := 0
    try {
        info := Buffer(40, 0)
        NumPut("UInt", 40, "Int", w, "Int", -h, "UShort", 1, "UShort", 32, info)
        bits := 0
        dib := DllCall("gdi32\CreateDIBSection", "Ptr", dc, "Ptr", info, "UInt", 0, "Ptr*", &bits, "Ptr", 0, "UInt", 0, "Ptr")
        if !dib || !bits
            throw OSError()
        old := DllCall("gdi32\SelectObject", "Ptr", dc, "Ptr", dib, "Ptr")
        if !old || old = -1
            throw OSError()
        rect := Buffer(16, 0), data := Buffer(32 + A_PtrSize, 0)
        NumPut("Int", 0, "Int", 0, "Int", w, "Int", h, rect)
        Gp("BitmapLockBits", "Ptr", bmp, "Ptr", rect, "UInt", 1, "Int", 0x000E200B, "Ptr", data)
        try {
            Loop h
                DllCall("kernel32\RtlMoveMemory", "Ptr", bits + (A_Index - 1) * w * 4,
                    "Ptr", NumGet(data, 16, "Ptr") + (A_Index - 1) * NumGet(data, 8, "Int"), "UPtr", w * 4)
        } finally Gp("BitmapUnlockBits", "Ptr", bmp, "Ptr", data)
        return {dc: dc, dib: dib, old: old, w: w, h: h}
    } catch as err {
        ; A bitmap that is still selected into a DC cannot be deleted, so the DC goes first.
        DllCall("gdi32\DeleteDC", "Ptr", dc)
        if dib
            DllCall("gdi32\DeleteObject", "Ptr", dib)
        throw err
    }
}

DisposeDeviceBitmap(dib) {
    if !IsObject(dib)
        return
    ; A bitmap that is still selected into a DC cannot be deleted, so the DC goes first.
    if dib.dc
        DllCall("gdi32\DeleteDC", "Ptr", dib.dc)
    if dib.dib
        DllCall("gdi32\DeleteObject", "Ptr", dib.dib)
}

; Copies premultiplied pixels with GDI. Resampling the same pixels through GDI+ costs
; several times more for the same result.
AlphaBlitPixels(dstDC, srcDC, dx, dy, dw, dh, sx, sy, sw, sh, alpha := 1.0) {
    static blend := 0
    if !blend {
        blend := Buffer(4, 0)
        NumPut("UChar", 0, "UChar", 0, "UChar", 255, "UChar", 1, blend)
    }
    NumPut("UChar", Round(255 * Min(1, Max(0, alpha))), blend, 2)
    mode := DllCall("gdi32\GetStretchBltMode", "Ptr", dstDC, "Int")
    DllCall("gdi32\SetStretchBltMode", "Ptr", dstDC, "Int", 4)
    ok := DllCall("msimg32\AlphaBlend", "Ptr", dstDC, "Int", Round(dx), "Int", Round(dy), "Int", Round(dw), "Int", Round(dh),
        "Ptr", srcDC, "Int", Round(sx), "Int", Round(sy), "Int", Round(sw), "Int", Round(sh), "UInt", NumGet(blend, "UInt"), "Int")
    DllCall("gdi32\SetStretchBltMode", "Ptr", dstDC, "Int", mode)
    if !ok
        throw OSError()
}

LoadDockIcons(apps, targetPx := 0) {
    icons := []
    try {
        for app in apps {
            img := 0
            if app.icon != "" && FileExist(app.icon)
                DllCall("gdiplus\GdipLoadImageFromFile", "WStr", app.icon, "Ptr*", &img)
            if targetPx > 0 && img {
                try icons.Push(BakeDockIcon(img, targetPx))
                finally DisposeCachedBitmap(&img)
            } else {
                icons.Push(img)
            }
        }
    } catch as err {
        DisposeDockIcons(icons)
        throw err
    }
    return icons
}

DisposeDockIcons(icons, *) {
    for idx, img in icons {
        if img {
            try {
                if IsObject(img) {
                    try Gp("DisposeImage", "Ptr", img.shadow)
                    Gp("DisposeImage", "Ptr", img.icon)
                    try DisposeDeviceBitmap(img.iconDib), DisposeDeviceBitmap(img.shadowDib)
                    img.shadow := img.icon := img.Ptr := 0
                } else
                    Gp("DisposeImage", "Ptr", img)
                icons[idx] := 0
            }
        }
    }
    QuotaIconDepth(0, true)
}

; The attributes object is immutable between calls apart from its colour matrix, so one object serves
; every fade instead of being created and disposed for each image. It lives on a holder because the
; shutdown path has to be able to reach it and free it.
class GlassFadeAttributes {
    static attr := 0
    static matrix := Buffer(100, 0)
}

; A tube bitmap only wraps a pixel buffer, so one per size is enough: copying the cached pixels into
; it is far cheaper than building and disposing a GDI+ bitmap for every tube of every frame.
; The pixels live in a DIB section, so GDI+ draws the tube while the deck is scaled and GDI blends
; it in place the rest of the time, from the same memory.
class DeckTubeBitmaps {
    static bitmaps := Map(), order := []

    static Get(n) {
        if this.bitmaps.Has(n)
            return this.bitmaps[n]
        dc := dib := bmp := bits := 0
        info := Buffer(40, 0)
        NumPut("UInt", 40, "Int", n, "Int", -n, "UShort", 1, "UShort", 32, info)
        try {
            dc := DllCall("gdi32\CreateCompatibleDC", "Ptr", 0, "Ptr")
            if !dc
                throw OSError()
            dib := DllCall("gdi32\CreateDIBSection", "Ptr", dc, "Ptr", info, "UInt", 0, "Ptr*", &bits, "Ptr", 0, "UInt", 0, "Ptr")
            if !dib
                throw OSError()
            old := DllCall("gdi32\SelectObject", "Ptr", dc, "Ptr", dib, "Ptr")
            if !old || old = -1
                throw OSError()
            Gp("CreateBitmapFromScan0", "Int", n, "Int", n, "Int", n*4, "Int", 0xE200B, "Ptr", bits, "Ptr*", &bmp)
            if !bmp
                throw OSError()
        } catch as err {
            if bmp
                Gp("DisposeImage", "Ptr", bmp)
            ; A bitmap that is still selected into a DC cannot be deleted, so the DC goes first.
            if dc
                DllCall("gdi32\DeleteDC", "Ptr", dc)
            if dib
                DllCall("gdi32\DeleteObject", "Ptr", dib)
            throw err
        }
        rec := {bmp: bmp, dib: dib, dc: dc, old: old, bits: bits}
        this.bitmaps[n] := rec, this.order.Push(n)
        if this.order.Length > 24 {
            Loop 8 {
                if !this.order.Length
                    break
                stale := this.order[1]
                this.order.RemoveAt(1)
                if this.bitmaps.Has(stale)
                    this.Release(stale)
            }
        }
        return rec
    }

    static Release(n) {
        rec := this.bitmaps.Delete(n)
        try Gp("DisposeImage", "Ptr", rec.bmp)
        finally {
            DllCall("gdi32\SelectObject", "Ptr", rec.dc, "Ptr", rec.old, "Ptr")
            DllCall("gdi32\DeleteObject", "Ptr", rec.dib)
            DllCall("gdi32\DeleteDC", "Ptr", rec.dc)
        }
    }

    static ReleaseAll() {
        failure := 0
        for n in this.bitmaps.Clone() {
            ; One entry that cannot be released must not keep the others in the cache.
            try this.Release(n)
            catch as err {
                failure := failure ? failure : err
            }
        }
        ; A stale order entry that matches a size created later would have that new entry evicted.
        this.order.Length := 0
        DllCall("gdi32\GdiFlush")
        if failure
            throw failure
    }
}

GlassImage(g, bitmap, x, y, w, h, alpha := 1.0, fastMode := false, cropW := 0, cropH := 0) {
    if IsObject(bitmap) {
        dx := w * bitmap.pad / bitmap.size, dy := h * bitmap.pad / bitmap.size
        x -= dx, y -= dy, w += 2 * dx, h += 2 * dy
        bitmap := bitmap.icon
    }
    imgW := imgH := 0
    Gp("GetImageWidth", "Ptr", bitmap, "UInt*", &imgW)
    Gp("GetImageHeight", "Ptr", bitmap, "UInt*", &imgH)
    ; A surface bitmap carries unused capacity, so a caller that only painted part of it passes the
    ; painted size and only that part of the image is drawn.
    srcW := cropW && cropW < imgW ? cropW : imgW, srcH := cropH && cropH < imgH ? cropH : imgH
    exact := Abs(w - srcW) < 0.01 && Abs(h - srcH) < 0.01
    Gp("SetInterpolationMode", "Ptr", g, "Int", exact || fastMode ? 3 : 7)
    Gp("SetPixelOffsetMode", "Ptr", g, "Int", 4)
    ; The colour matrix only exists to fade the source, so an opaque draw does not need one at all.
    ; The uncropped case drops the source rectangle too; a cropped one has to keep it, which is why
    ; the comparison has to look at the crop rather than at the surface capacity.
    if alpha >= 0.99 {
        if srcW = imgW && srcH = imgH {
            Gp("DrawImageRect", "Ptr", g, "Ptr", bitmap, "Float", x, "Float", y, "Float", w, "Float", h)
            return
        }
        Gp("DrawImageRectRect", "Ptr", g, "Ptr", bitmap,
            "Float", x, "Float", y, "Float", w, "Float", h,
            "Float", 0.0, "Float", 0.0, "Float", srcW, "Float", srcH, "Int", 2,
            "Ptr", 0, "Ptr", 0, "Ptr", 0)
        return
    }
    attr := GlassFadeAttributes.attr, matrix := GlassFadeAttributes.matrix
    if !attr {
        Gp("CreateImageAttributes", "Ptr*", &attr)
        GlassFadeAttributes.attr := attr
    }
    NumPut("Float", 1, matrix, 0)
    NumPut("Float", 1, matrix, 24)
    NumPut("Float", 1, matrix, 48)
    NumPut("Float", alpha, matrix, 72)
    NumPut("Float", 1, matrix, 96)
    Gp("SetImageAttributesColorMatrix", "Ptr", attr, "Int", 0, "Int", 1,
        "Ptr", matrix, "Ptr", 0, "Int", 0)
    Gp("DrawImageRectRect", "Ptr", g, "Ptr", bitmap,
        "Float", x, "Float", y, "Float", w, "Float", h,
        "Float", 0.0, "Float", 0.0, "Float", srcW, "Float", srcH, "Int", 2,
        "Ptr", attr, "Ptr", 0, "Ptr", 0)
}

; Everything the renderer keeps for the whole process is freed here, before GDI+ is shut down.
ReleaseGlassStatics() {
    DeckTubeBitmaps.ReleaseAll()
    GlassTextFont(0, 0, true)
    GlassTextFormat(0, true)
    GlassTextFamily(true)
    if GlassFadeAttributes.attr {
        DllCall("gdiplus\GdipDisposeImageAttributes", "Ptr", GlassFadeAttributes.attr)
        GlassFadeAttributes.attr := 0
    }
    GlassTextWidth(0, "", 1, 0, true)
}


GlassEllipse(g, cx, cy, rx, ry, color) {
    if (color & 0xFFFFFF) = 0x0F131C && DeckGlassContext().Get(g, 0) = "readout"
        return
    brush := 0
    Gp("CreateSolidFill", "UInt", color, "Ptr*", &brush)
    try Gp("FillEllipse", "Ptr", g, "Ptr", brush, "Float", cx - rx, "Float", cy - ry,
        "Float", 2 * rx, "Float", 2 * ry)
    finally Gp("DeleteBrush", "Ptr", brush)
}

PaintDeckBevel(g, r, scale, opacity) {
    path := 0
    try {
        Gp("CreatePath", "Int", 0, "Ptr*", &path)
        Gp("AddPathEllipse", "Ptr", path, "Float", -r, "Float", -r, "Float", 2 * r, "Float", 2 * r)
        edge := ScaleArgbAlpha(0x54E6F1FF, opacity)
        PaintPresetGradientStroke(g, path, {x: -r, y: -r, w: 2*r, h: 2*r}, Max(0.8, 0.85 * scale),
            [edge, ScaleArgbAlpha(0x246F839C, opacity), edge], [0.0, 0.5, 1.0])
        for band in [[2.6, 4.6, 0x0DE1EEFF], [1.45, 2.1, 0x18E1EEFF]] {
            rr := r - band[1] * scale
            GlassEllipseArc(g, 0, 0, rr, rr, band[2] * scale, 0, 360, ScaleArgbAlpha(band[3], opacity), 0)
        }
    } finally {
        if path
            Gp("DeletePath", "Ptr", path)
    }
}

DeckGlassContext() {
    static context := Map()
    return context
}

PaintGlassPopoverOverlay(frame, g) {
    layout := frame.HasOwnProp("deck") && frame.deck && frame.deck.layers.Length ? ComputeQuotaDeckLayout(frame) : 0
    PaintGlassQuotaDeck(frame, g, layout)
    PaintRouteButtons(frame, g, layout)
}

OrderDeckLayers(items) {
    ; Every layer keeps its resting stack order whatever its extraction state, so a moving one never
    ; cuts through the layers it slides past in either direction.
    ordered := []
    Loop items.Length
        ordered.InsertAt(1, items[A_Index])
    return ordered
}

; The panel the dedicated-quota battery fills, or 0 when the app has no such row. Painting and
; callout placement read this one geometry, so the callout cannot take the battery's place.
QuotaDeckExtrasRect(frame, layout) {
    if !frame.HasOwnProp("quota") || !frame.quota || !layout.HasOwnProp("extrasSlot") || !layout.extrasSlot
        return 0
    S(px) => Round(px * frame.scale)
    index := 0
    for row in frame.quota.lines {
        index += 1
        if InStr(QuotaRowGroup(frame.HasOwnProp("name") ? frame.name : "", row, index), "dedicated.") = 1 {
            w := S(72), h := S(28)
            return {x: Max(layout.area.x + S(2), layout.extrasSlot.right - w), y: layout.extrasSlot.cy - h / 2,
                w: w, h: h + S(13), level: Min(1.0, Max(0.0, row.pct / 100.0)), label: TelemetryUiText(row.label)}
        }
    }
    return 0
}

PaintQuotaSideExtras(frame, g, layout) {
    if !frame.HasOwnProp("quota") || !frame.quota
        return
    slot := layout.HasOwnProp("extrasSlot") ? layout.extrasSlot : 0
    S(px) => Round(px * frame.scale)
    if frame.quota.HasOwnProp("stale") && frame.quota.stale && layout.items.Length {
        ring := layout.items[1]
        offset := (ring.r + S(5)) * 0.7071
        PaintSculptedDot(g, ring.cx + offset, ring.cy - offset, S(2.6), 0xFFFBBF24, frame.scale, SurfaceDepthMode(frame))
    }
    ; A stacked deck leaves no room beside the first ring, so the extras would only cover it.
    if !slot
        return
    extras := QuotaDeckExtrasRect(frame, layout)
    if IsObject(extras) {
        h := S(28)
        PaintQuotaBattery(g, extras.x, extras.y, extras.w, h, extras.level)
        ; A bare cell says nothing about what it drains, so the pack name sits under it.
        GlassText(g, extras.label, extras.x, extras.y + h + S(1), extras.w, S(13), S(10), 0,
            ScaleArgbAlpha(0xFFCBD5E1, 1.0), 1)
        return
    }
    if frame.HasOwnProp("tangmao") && IsObject(frame.tangmao)
        && NormalizeCodexRoute(frame.HasOwnProp("route") ? frame.route : "openai") = "tangmao" {
        icon := QuotaDeckIconGeometry(frame, layout.items[1])
        if icon {
            balance := QuotaExtrasField(frame.tangmao, "balance")
            text := IsNumber(balance) ? QuotaExtrasMoney(Number(balance), QuotaExtrasCurrencySymbol(QuotaExtrasText(QuotaExtrasField(frame.tangmao, "unit")))) : "--"
            GlassText(g, text, icon.cx - S(32), icon.cy + icon.size / 2 + S(1), S(64), S(14), S(9.5), 1,
                ScaleArgbAlpha(0xFFE2E8F0, icon.opacity), 1)
        }
    }
}

; The box a petal callout needs: three lines, and for the Codex ring the route switch and the
; sample time underneath. Everything is placed from the geometry the ring ends at, so the slot
; cannot move while the ring is still travelling.
QuotaCalloutBox(g, frame, layout, item, petal) {
    if !item || petal < 1 || petal > item.layer.rows.Length
        return 0
    row := item.layer.rows[petal]
    S(px) => Round(px * frame.scale)
    area := layout.area, scale := frame.scale
    tubeWidth := DeckTubeWidth(DeckStroke(1.0, scale), scale)
    settledCoreR := item.HasOwnProp("extractCoreR") ? item.extractCoreR : item.coreR
    arcOuter := settledCoreR - Round(8.5 * scale) + 12 * scale + tubeWidth * 1.35 / 2
    ; The slot is anchored where the ring ends up, not where it happens to be this frame, so a ring
    ; that is still gliding cannot drag the text along with it.
    anchorX := item.restCx
    anchorY := item.restCy
    labelText := QuotaRowTag(row), valueText := TelemetryUiText(row.value)
    resetText := TelemetryUiText(row.reset)
    routeUi := frame.HasOwnProp("routeUi") && frame.routeUi
    labelH := S(16), valueH := S(22), resetH := S(15)
    toggleH := routeUi ? S(20) + S(5) : 0
    updatedH := routeUi ? S(14) : 0
    boxH := labelH + valueH + resetH + toggleH + updatedH
    gap := S(4)
    labelSize := S(11), valueSize := S(15), resetSize := S(10)
    pad := S(4)
    boxW := routeUi ? S(112) : S(48)
    boxW := Max(boxW, Ceil(GlassTextWidth(g, labelText, labelSize, 1)) + pad)
    boxW := Max(boxW, Ceil(GlassTextWidth(g, valueText, valueSize, 1)) + pad)
    boxW := Max(boxW, Ceil(GlassTextWidth(g, resetText, resetSize, 0)) + pad)
    ; A long usage fraction shrinks a little rather than pushing the whole callout off the panel.
    rightAvail := area.x + area.w - S(1) - (anchorX + arcOuter + gap)
    if rightAvail >= S(56) && boxW > rightAvail {
        ; Text width does not scale linearly with the font size, so the size is walked down until the
        ; value really fits the column instead of being scaled once and missing by a hair. The widest
        ; line drives the box, so a long reset date has to shrink too or the whole callout is rejected.
        target := rightAvail - pad
        Loop 10 {
            wl := Ceil(GlassTextWidth(g, labelText, labelSize, 1))
            wv := Ceil(GlassTextWidth(g, valueText, valueSize, 1))
            wr := Ceil(GlassTextWidth(g, resetText, resetSize, 0))
            widest := Max(wl, wv, wr)
            if widest <= target
                break
            factor := target / widest * 0.97
            if wl = widest && labelSize > S(8)
                labelSize := Max(S(8), labelSize * factor)
            else if wv = widest && valueSize > S(10)
                valueSize := Max(S(10), valueSize * factor)
            else if wr = widest && resetSize > S(7)
                resetSize := Max(S(7), resetSize * factor)
            else
                break
        }
        boxW := Max(S(48), Ceil(GlassTextWidth(g, labelText, labelSize, 1)) + pad)
        boxW := Max(boxW, Ceil(GlassTextWidth(g, valueText, valueSize, 1)) + pad)
        boxW := Max(boxW, Ceil(GlassTextWidth(g, resetText, resetSize, 0)) + pad)
        ; The route switch keeps its width: the text shrinks, the toggle does not.
        boxW := Max(boxW, routeUi ? S(112) : S(48))
    }
    extras := QuotaDeckExtrasRect(frame, layout)
    pillTop := area.y + area.h - S(23)
    Fits(x, y, w, h) {
        if x < area.x + S(1) || x + w > area.x + area.w - S(1)
            return false
        if y < area.y + S(4) || y + h > pillTop
            return false
        if extras && x < extras.x + extras.w + S(4) && x + w + S(4) > extras.x
            && y < extras.y + extras.h + S(4) && y + h + S(4) > extras.y
            return false
        for other in layout.items {
            otherOuter := arcOuter
            margin := S(2)
            otherX := anchorX, otherY := anchorY
            if other.index != item.index {
                ; The other rings are measured at the size and place they settle at, so a ring that is
                ; still retracting cannot make the slot jump from one side to the other.
                otherCore := other.e >= 0.5
                    ? (other.HasOwnProp("extractCoreR") ? other.extractCoreR : other.coreR)
                    : (other.HasOwnProp("restCoreR") ? other.restCoreR : other.coreR)
                otherOuter := otherCore - Round(8.5 * scale)
                    + DeckTubeWidth(DeckStroke(other.e >= 0.5 ? 1.0 : 0.0, scale), scale) / 2
                margin := S(4)
                otherX := other.restCx, otherY := other.restCy
            }
            nx := Max(x, Min(otherX, x + w)), ny := Max(y, Min(otherY, y + h))
            ; The side slots already stand off by the gap, so the margin has to stay below it or the
            ; box is rejected for touching the very ring it was placed clear of.
            if (nx - otherX) ** 2 + (ny - otherY) ** 2 < (otherOuter + margin) ** 2
                return false
        }
        return true
    }
    midY := anchorY - boxH / 2
    ; The corners only clear the ring when the offset reaches the ring radius along the diagonal.
    corner := (arcOuter + S(6)) * 0.7071
    ; Side slots first, then the corners the round ring leaves empty.
    for candidate in [[anchorX + arcOuter + gap, midY], [anchorX - arcOuter - gap - boxW, midY],
        [anchorX - boxW / 2, anchorY + arcOuter + gap], [anchorX - boxW / 2, anchorY - arcOuter - gap - boxH],
        [anchorX + corner, anchorY - corner - boxH],
        [anchorX - corner - boxW, anchorY - corner - boxH],
        [anchorX + corner, anchorY + corner],
        [anchorX - corner - boxW, anchorY + corner]] {
        if Fits(candidate[1], candidate[2], boxW, boxH) {
            return {x: candidate[1], y: candidate[2], w: boxW, h: boxH, labelText: labelText, valueText: valueText,
                resetText: resetText, labelH: labelH, valueH: valueH, resetH: resetH, toggleH: toggleH,
                labelSize: labelSize, valueSize: valueSize, resetSize: resetSize, compact: false}
        }
    }
    ; A fully extracted ring fills the stage, so the three lines fall back to one compact line under
    ; or above it rather than disappearing.
    compactText := labelText "  " valueText
    compactW := Max(Ceil(GlassTextWidth(g, compactText, S(11), 1)) + S(8), routeUi ? S(112) : 0)
    compactH := S(18) + toggleH + updatedH
    for candidate in [[anchorX + arcOuter + gap, midY - compactH / 2],
        [anchorX - arcOuter - gap - compactW, midY - compactH / 2],
        [anchorX - compactW / 2, anchorY + arcOuter + gap],
        [anchorX - compactW / 2, anchorY - arcOuter - gap - compactH]] {
        if Fits(candidate[1], candidate[2], compactW, compactH) {
            return {x: candidate[1], y: candidate[2], w: compactW, h: compactH, compactText: compactText,
                toggleH: toggleH, compact: true}
        }
    }
    return 0
}

PaintQuotaPetalCallout(frame, g, layout, item, petal, alpha) {
    if !item || petal < 1 || petal > item.layer.rows.Length || alpha <= 0.01
        return
    S(px) => Round(px * frame.scale)
    deck := frame.deck
    alpha := QuotaCalloutAlpha(frame, layout, item, alpha)
    if alpha <= 0.01
        return
    box := QuotaCalloutBox(g, frame, layout, item, petal)
    if !IsObject(box)
        return
    ; The switch is painted and hit-tested from the same lift, so what is on screen can be clicked.
    if deck.HasOwnProp("calloutKey") && deck.lifts.Has(deck.calloutKey) && RouteSwitchReady(deck.lifts[deck.calloutKey])
        layout.calloutBox := box
    x := box.x, y := box.y
    if box.compact {
        GlassText(g, box.compactText, x, y, box.w, S(18), S(11), 1, ScaleArgbAlpha(0xFFE2E8F0, alpha), 1)
    } else {
        GlassText(g, box.labelText, x, y, box.w, box.labelH, box.labelSize, 1, ScaleArgbAlpha(0xFFE2E8F0, alpha))
        GlassText(g, box.valueText, x, y + box.labelH, box.w, box.valueH, box.valueSize, 1, ScaleArgbAlpha(0xFFFFFFFF, alpha))
        GlassText(g, box.resetText, x, y + box.labelH + box.valueH, box.w, box.resetH, box.resetSize, 0,
            ScaleArgbAlpha(0xFFB6C2D4, alpha))
    }
    if frame.HasOwnProp("routeUi") && frame.routeUi {
        q := frame.HasOwnProp("quota") ? frame.quota : 0
        updated := "Updated " TelemetryUiText(q ? q.updatedAt : "", "--")
        GlassText(g, updated, x, y + box.h - S(14), box.w, S(14), S(9), 0, ScaleArgbAlpha(0xFF8A97A8, alpha))
    }
}

PaintGlassQuotaDeck(frame, g, layout := 0) {
    if !frame.HasOwnProp("deck") || !frame.deck || !frame.deck.layers.Length
        return
    pL := FrameLogOn() ? QpcMs() : 0
    if !IsObject(layout)
        layout := ComputeQuotaDeckLayout(frame)
    area := layout.area, state := 0
    ordered := OrderDeckLayers(layout.items)

    icon := QuotaDeckIconGeometry(frame, layout.items[1])
    for i, item in ordered {
        item.behind := item.overlap := 0.0
        for j, other in ordered {
            if i = j || other.appear <= 0.005
                continue
            d := Sqrt((item.cx - other.cx) ** 2 + (item.cy - other.cy) ** 2)
            contact := Max(0.0, 1.0 - (d / (0.94 * (item.r + other.r))) ** 2) * other.appear
            if j > i
                item.behind := Max(item.behind, contact)
            else
                item.overlap := Max(item.overlap, contact)
        }
    }
    ProfEnd("deckLayout", pL)
    Gp("SaveGraphics", "Ptr", g, "UInt*", &state)
    try {
        clipH := area.h - (layout.items.Length = 1 ? 0 : Round(24 * frame.scale))
        Gp("SetClipRect", "Ptr", g, "Float", area.x, "Float", area.y, "Float", area.w, "Float", clipH, "Int", 1)
        ; Rings first, then the soft centre veil, then the readout on top so it stays crisp.
        pA := FrameLogOn() ? QpcMs() : 0
        for i, item in ordered
            PaintVisibleQuotaLayer(frame, g, item, layout, ordered, i, "arc")
        ProfEnd("deckArcs", pA)
        pW := FrameLogOn() ? QpcMs() : 0
        for item in layout.items
            PaintDeckFrostedWell(g, frame, item)
        ProfEnd("deckWells", pW)
        pR := FrameLogOn() ? QpcMs() : 0
        for i, item in ordered
            PaintVisibleQuotaLayer(frame, g, item, layout, ordered, i, "readout")
        ProfEnd("deckReadout", pR)
        if icon {
            pI := FrameLogOn() ? QpcMs() : 0
            PaintFloatingQuotaIcon(frame, g, icon)
            ProfEnd("deckIcon", pI)
        }
    } finally Gp("RestoreGraphics", "Ptr", g, "UInt", state)
    pE := FrameLogOn() ? QpcMs() : 0
    PaintQuotaSideExtras(frame, g, layout)
    ProfEnd("deckExtras", pE)
    ; The callout sits outside the stage clip, so it has to be painted after the clip is released.
    deck := frame.deck
    calloutKey := deck.HasOwnProp("calloutKey") ? deck.calloutKey : ""
    if calloutKey != "" && deck.HasOwnProp("lifts") && deck.lifts.Has(calloutKey) {
        parts := StrSplit(calloutKey, "|")
        PaintQuotaPetalCallout(frame, g, layout, layout.items[Integer(parts[1])],
            Integer(parts[2]), deck.lifts[calloutKey])
    }
    pP := FrameLogOn() ? QpcMs() : 0
    for item in layout.items
        PaintQuotaDeckPill(frame, g, item, layout.activeIdx)
    ProfEnd("deckPills", pP)
}

PaintVisibleQuotaLayer(frame, g, item, layout, ordered, index, mode := "full") {
    ; Reserve only what the front layers actually paint: their liquid and their centre island.
    state := 0
    Gp("SaveGraphics", "Ptr", g, "UInt*", &state)
    try {
        pX := FrameLogOn() ? QpcMs() : 0
        for j, face in ordered {
            if j <= index || face.appear <= 0.005
                continue
            ExcludeDeckOccluders(g, frame, face)
        }
        ProfEnd("deckExclude", pX)
        PaintGlassQuotaLayer(frame, g, item, layout, mode)
    } finally Gp("RestoreGraphics", "Ptr", g, "UInt", state)
}

ExcludeDeckOccluders(g, frame, face) {
    scale := frame.scale, stroke := DeckStroke(face.e, scale), tubeWidth := DeckTubeWidth(stroke, scale)
    arcR := face.coreR - Round(8.5 * scale)
    appear := Min(1, face.appear * 1.25)
    reveal := QuotaDeckArcReveal(frame.deck, face.index) * appear
    layer := face.layer
    deck := frame.deck
    lifts := deck.HasOwnProp("lifts") ? deck.lifts : 0
    for rowIndex, row in layer.rows {
        progress := Min(1.0, Max(0.0, row.pct / 100.0)) * reveal
        if progress <= 0.001
            continue
        key := face.index "|" rowIndex
        lift := (lifts && lifts.Has(key)) ? lifts[key] : 0.0
        ; A lifted band sits further out and thicker, so the cut-out has to follow it or the rear
        ; layers show through the gap it opens.
        bandR := arcR + lift * 12 * scale
        bandHalf := tubeWidth * (1.0 + lift * 0.35) / 2
        if layer.kind != "pair" {
            ExcludeDeckBand(g, face, bandR, bandHalf, -90.0, -360.0 * progress)
            continue
        }
        gap := DeckBandGapDeg(arcR, tubeWidth, scale)
        if rowIndex != 1
            ExcludeDeckBand(g, face, bandR, bandHalf, -90.0 - gap, -(300.0 - 2.0 * gap) * progress)
        else
            ExcludeDeckBand(g, face, bandR, bandHalf, 270.0, 60.0 * progress)
    }
}

; The centre island used to be cut out of the rear layers outright, which left a hard black hole
; behind the icon. It now stays visible under a frosted veil, so the rear rings read through it.
PaintDeckFrostedWell(g, frame, face) {
    scale := frame.scale, stroke := DeckStroke(face.e, scale)
    arcR := face.coreR - Round(8.5 * scale), tubeWidth := DeckTubeWidth(stroke, scale)
    radius := (arcR - tubeWidth / 2) * Min(1, face.appear * 1.25)
    if radius <= 1
        return
    xf := face.xf, path := matrix := brush := 0
    try {
        Gp("CreatePath", "Int", 0, "Ptr*", &path)
        Gp("AddPathEllipse", "Ptr", path, "Float", -radius, "Float", -radius, "Float", 2 * radius, "Float", 2 * radius)
        Gp("CreateMatrix2", "Float", xf.m11, "Float", xf.m12, "Float", xf.m21, "Float", xf.m22,
            "Float", face.cx, "Float", face.cy, "Ptr*", &matrix)
        Gp("TransformPath", "Ptr", path, "Ptr", matrix)
        Gp("CreatePathGradientFromPath", "Ptr", path, "Ptr*", &brush)
        edge := Buffer(4, 0), count := 1
        Gp("SetPathGradientCenterColor", "Ptr", brush, "UInt", ScaleArgbAlpha(0x8C0B0F18, face.appear))
        Gp("SetPathGradientSurroundColorsWithCount", "Ptr", brush, "Ptr", edge, "Int*", &count)
        Gp("FillPath", "Ptr", g, "Ptr", brush, "Ptr", path)
    } finally {
        if brush
            Gp("DeleteBrush", "Ptr", brush)
        if matrix
            Gp("DeleteMatrix", "Ptr", matrix)
        if path
            Gp("DeletePath", "Ptr", path)
    }
}

ExcludeDeckBand(g, face, r, half, start, sweep) {
    outer := r + half, inner := Max(0.0, r - half), xf := face.xf
    path := matrix := 0
    try {
        Gp("CreatePath", "Int", 0, "Ptr*", &path)
        if Abs(sweep) >= 359.9 {
            Gp("AddPathEllipse", "Ptr", path, "Float", -outer, "Float", -outer, "Float", 2*outer, "Float", 2*outer)
            Gp("AddPathEllipse", "Ptr", path, "Float", -inner, "Float", -inner, "Float", 2*inner, "Float", 2*inner)
        } else {
            ; Round caps reach past both ends of the liquid, so widen the sector by one cap radius.
            pad := half / r * 57.29577951308232 * (sweep >= 0 ? 1 : -1)
            Gp("AddPathArc", "Ptr", path, "Float", -outer, "Float", -outer, "Float", 2*outer, "Float", 2*outer,
                "Float", start - pad, "Float", sweep + 2 * pad)
            Gp("AddPathArc", "Ptr", path, "Float", -inner, "Float", -inner, "Float", 2*inner, "Float", 2*inner,
                "Float", start + sweep + pad, "Float", -sweep - 2 * pad)
            Gp("ClosePathFigure", "Ptr", path)
        }
        Gp("CreateMatrix2", "Float", xf.m11, "Float", xf.m12, "Float", xf.m21, "Float", xf.m22,
            "Float", face.cx, "Float", face.cy, "Ptr*", &matrix)
        Gp("TransformPath", "Ptr", path, "Ptr", matrix)
        Gp("SetClipPath", "Ptr", g, "Ptr", path, "Int", 4)
    } finally {
        if matrix
            Gp("DeleteMatrix", "Ptr", matrix)
        if path
            Gp("DeletePath", "Ptr", path)
    }
}

FeatherQuotaIconClearance(bmp, area, height, icon, scale) {
    ; Attenuate premultiplied pixels from the rear layers only.
    cx := icon.cx - area.x, cy := icon.cy - area.y
    half := icon.size / 2 + 1.0 * scale, corner := 2.0 * scale
    feather := 9.0 * scale, outer := half + feather
    left := Max(0, Floor(cx - outer)), top := Max(0, Floor(cy - outer))
    w := Min(area.w, Ceil(cx + outer)) - left, h := Min(height, Ceil(cy + outer)) - top
    if w <= 0 || h <= 0
        return
    rect := Buffer(16), data := Buffer(16 + 2 * A_PtrSize, 0)
    NumPut("Int", left, "Int", top, "Int", w, "Int", h, rect)
    Gp("BitmapLockBits", "Ptr", bmp, "Ptr", rect, "UInt", 3, "Int", 0x000E200B, "Ptr", data)
    try {
        stride := NumGet(data, 8, "Int"), scan := NumGet(data, 16, "Ptr")
        Loop h {
            dy := Max(0.0, Abs(top + A_Index - 0.5 - cy) - half + corner)
            pixel := scan + (A_Index - 1) * stride
            Loop w {
                dx := Max(0.0, Abs(left + A_Index - 0.5 - cx) - half + corner)
                d2 := dx * dx + dy * dy
                if d2 < (corner + feather) ** 2 && NumGet(pixel, 3, "UChar") {
                    t := Max(0.0, (Sqrt(d2) - corner) / feather)
                    keep := 1.0 - icon.opacity * (1.0 - t * t * (3.0 - 2.0 * t))
                    Loop 4 {
                        offset := A_Index - 1
                        NumPut("UChar", Round(keep * NumGet(pixel, offset, "UChar")), pixel, offset)
                    }
                }
                pixel += 4
            }
        }
    } finally Gp("BitmapUnlockBits", "Ptr", bmp, "Ptr", data)
}

PaintGlassQuotaLayer(frame, g, item, layout, mode := "full") {
    ; Hovering or selecting a source no longer dims the others; only the depth cue of a rear layer
    ; that is actually covered stays.
    opacity := item.appear * (1.0 - 0.29 * item.behind)
    if frame.HasOwnProp("quota") && frame.quota && frame.quota.HasOwnProp("stale") && frame.quota.stale
        opacity *= 0.7
    if opacity <= 0.005
        return
    contexts := DeckGlassContext()
    if mode != "readout" {
        xf := item.xf, scale := frame.scale, r := item.r, state := matrix := 0
        pS := FrameLogOn() ? QpcMs() : 0
        if layout.items.Length > 1
            PaintQuotaTubeShadow(g, item.cx + 2 * scale, item.cy + r * 0.56 + 5 * scale,
                r * 1.16, 42 * scale, 0.43 * opacity)
        projectedY := r * Sqrt(xf.m12 * xf.m12 + xf.m22 * xf.m22)
        PaintQuotaTubeShadow(g, item.cx + 2 * scale, item.cy + projectedY + 5 * scale,
            r * 0.98, Min(14 * scale, layout.area.y + layout.area.h - item.cy - projectedY - 6 * scale), opacity)
        ProfEnd("deckShadow", pS)
        Gp("SaveGraphics", "Ptr", g, "UInt*", &state)
        try {
            Gp("CreateMatrix2", "Float", xf.m11, "Float", xf.m12, "Float", xf.m21, "Float", xf.m22,
                "Float", item.cx, "Float", item.cy, "Ptr*", &matrix)
            Gp("MultiplyWorldTransform", "Ptr", g, "Ptr", matrix, "Int", 0)
            contexts[g] := {scale: scale, opacity: opacity, overlap: item.overlap, behind: item.behind, xf: xf,
                index: item.index, nowMs: frame.HasOwnProp("nowMs") ? frame.nowMs : 1800}
            pQ := FrameLogOn() ? QpcMs() : 0
            PaintQuotaDeckArcs(frame, g, item, opacity)
            ProfEnd("deckRing", pQ)
        } finally {
            if contexts.Has(g)
                contexts.Delete(g)
            if matrix
                Gp("DeleteMatrix", "Ptr", matrix)
            Gp("RestoreGraphics", "Ptr", g, "UInt", state)
        }
    }
    if mode != "arc" {
        frontAlpha := QuotaLayerReadoutMix(item) * opacity
        if frontAlpha > 0 {
            contexts[g] := "readout"
            try PaintQuotaDeckReadout(g, item, frontAlpha)
            finally contexts.Delete(g)
        }
    }
}

DeckEase(t) {
    t := Min(1.0, Max(0.0, t))
    return t*t*(3 - 2*t)
}
QuotaLayerReadoutMix(item) => DeckEase((item.e - 0.92) / 0.08)

QuotaDeckIconGeometry(frame, item) {
    opacity := item.appear * (1.0 - DeckEase((item.e - 0.16) / 0.33))
    hasIcon := frame.HasOwnProp("icon") && frame.icon
    if opacity <= 0.001 || (!hasIcon && (!frame.HasOwnProp("badge") || frame.badge = ""))
        return 0
    scale := frame.scale, xf := item.xf
    ; Size the icon from its original idle envelope, independently of the moving tube.
    reference := frame.deck.layers.Length = 1 ? 76 : (frame.deck.layers.Length <= 3 ? 60 : item.rRest / scale)
    arcR := Round(reference * scale) * (0.84 + 0.16 * item.appear) - Round(8.5 * scale)
    stroke := DeckStroke(0, scale)
    inner := arcR - DeckTubeWidth(stroke, scale) / 2 - 0.45 * scale
    ; Fit an upright square inside the shortest projected inner radius.
    projection := 0.5 * (Sqrt((xf.m11 + xf.m22) ** 2 + (xf.m12 - xf.m21) ** 2)
        - Sqrt((xf.m11 - xf.m22) ** 2 + (xf.m12 + xf.m21) ** 2))
    size := 0.59 * Max(0.0, inner * projection) * Sqrt(2.0)
    return size > 0 ? {cx: item.cx, cy: item.cy, size: size, opacity: opacity, hasIcon: hasIcon} : 0
}

PaintIconCrop(src, srcPad, inner, g) {
    Gp("SetInterpolationMode", "Ptr", g, "Int", 7)
    Gp("SetPixelOffsetMode", "Ptr", g, "Int", 4)
    Gp("DrawImageRectRect", "Ptr", g, "Ptr", src, "Float", 0, "Float", 0, "Float", inner, "Float", inner,
        "Float", srcPad, "Float", srcPad, "Float", inner, "Float", inner, "Int", 2, "Ptr", 0, "Ptr", 0, "Ptr", 0)
}

BakeQuotaIconDepth(src, srcPad, inner, crop := true) {
    painter := crop ? PaintIconCrop.Bind(src, srcPad, inner) : PaintIconSource.Bind(src, 0, inner)
    bmp := RenderToCachedBitmap(inner, inner, painter)
    rect := Buffer(16), data := Buffer(16 + 2 * A_PtrSize, 0)
    NumPut("Int", 0, "Int", 0, "Int", inner, "Int", inner, rect)
    ; One light source at the top left: bevel the lit edge up and close the shaded edge down.
    Gp("BitmapLockBits", "Ptr", bmp, "Ptr", rect, "UInt", 3, "Int", 0x000E200B, "Ptr", data)
    try {
        stride := NumGet(data, 8, "Int"), scan := NumGet(data, 16, "Ptr")
        d := Max(1, Round(inner * 0.05))
        Loop inner {
            y := A_Index - 1
            row := scan + y * stride
            rowUp := y >= d ? scan + (y - d) * stride : 0
            rowDown := y + d < inner ? scan + (y + d) * stride : 0
            light := 0.26 * Max(0.0, 1.0 - y / (inner * 0.5))
            Loop inner {
                x := A_Index - 1
                pixel := row + x * 4
                a := NumGet(pixel, 3, "UChar")
                if !a
                    continue
                aDown := (rowDown && x + d < inner) ? NumGet(rowDown + (x + d) * 4, 3, "UChar") : 0
                aUp := (rowUp && x >= d) ? NumGet(rowUp + (x - d) * 4, 3, "UChar") : 0
                gain := light + Max(0, a - aDown) / 255.0 * 0.75
                dim := 1.0 - Max(0, a - aUp) / 255.0 * 0.5
                Loop 3 {
                    pos := A_Index - 1
                    c := NumGet(pixel, pos, "UChar")
                    NumPut("UChar", Round(Min(255.0, Max(0.0, (c + (255 - c) * gain) * dim))), pixel, pos)
                }
            }
        }
    } finally Gp("BitmapUnlockBits", "Ptr", bmp, "Ptr", data)
    return bmp
}

QuotaIconDepth(icon, reset := false) {
    static cache := Map(), order := []
    ; A disposed icon's address can be handed to the next bitmap, so the bake cache is dropped
    ; whenever the icon set is freed instead of waiting for the cap to evict it.
    if reset {
        for _, baked in cache
            if baked
                DisposeCachedBitmap(&baked)
        cache.Clear(), order.Length := 0
        return 0
    }
    key := IsObject(icon) ? icon.Ptr : icon
    if !cache.Has(key) {
        baked := 0
        try {
            if IsObject(icon)
                baked := BakeQuotaIconDepth(icon.icon, icon.pad, icon.size)
            else {
                w := h := 0
                Gp("GetImageWidth", "Ptr", icon, "UInt*", &w)
                Gp("GetImageHeight", "Ptr", icon, "UInt*", &h)
                ; A raw source can be far larger than the ring icon ever shows, so scale it down
                ; before the per-pixel pass rather than baking a 512px bitmap.
                baked := BakeQuotaIconDepth(icon, 0, Min(128, Max(w, h)), false)
            }
        }
        cache[key] := baked
        order.Push(key)
        ; Icons are reloaded on scale and theme changes, and a disposed bitmap's pointer can be
        ; handed out again, so the bake cache is capped and the oldest bitmaps are really freed.
        while order.Length > 24 {
            stale := order.RemoveAt(1)
            if !cache.Has(stale)
                continue
            old := cache[stale]
            cache.Delete(stale)
            if old
                DisposeCachedBitmap(&old)
        }
    }
    return cache[key] ? cache[key] : icon
}

; The depth bake of one icon costs about 20 ms. Doing it when the icons are loaded keeps that
; cost off the first frame of the first popover that shows the icon.
PrewarmQuotaIconDepths(icons) {
    for _, icon in icons
        if IsObject(icon)
            QuotaIconDepth(icon)
}

PaintFloatingQuotaIcon(frame, g, icon) {
    cx := icon.cx, cy := icon.cy, size := icon.size, opacity := icon.opacity
    if frame.HasOwnProp("quota") && frame.quota && frame.quota.HasOwnProp("stale") && frame.quota.stale
        opacity *= 0.7
    if icon.hasIcon {
        PaintQuotaTubeShadow(g, cx + 0.5 * frame.scale, cy + size * 0.31, size * 0.42, size * 0.17, 0.40 * opacity)
        GlassImage(g, QuotaIconDepth(frame.icon), cx - size / 2, cy - size / 2, size, size, opacity)
    } else
        GlassText(g, TelemetryUiText(frame.badge, "AI"), cx - size / 2, cy - size / 2, size, size,
            size * 0.64, 1, ScaleArgbAlpha(0xFFFFFFFF, opacity), 1)
}

PaintQuotaTubeShadow(g, cx, cy, rx, ry, opacity) {
    path := brush := 0
    Gp("CreatePath", "Int", 0, "Ptr*", &path)
    try {
        Gp("AddPathEllipse", "Ptr", path, "Float", cx - rx, "Float", cy - ry, "Float", 2*rx, "Float", 2*ry)
        Gp("CreatePathGradientFromPath", "Ptr", path, "Ptr*", &brush)
        edge := Buffer(4, 0), count := 1
        Gp("SetPathGradientCenterColor", "Ptr", brush, "UInt", ScaleArgbAlpha(0x66000000, opacity))
        Gp("SetPathGradientSurroundColorsWithCount", "Ptr", brush, "Ptr", edge, "Int*", &count)
        Gp("FillPath", "Ptr", g, "Ptr", brush, "Ptr", path)
    } finally {
        if brush
            Gp("DeleteBrush", "Ptr", brush)
        Gp("DeletePath", "Ptr", path)
    }
}

DeckStroke(e, scale) => Round(3.8 * scale) + 5.4 * scale * e
DeckTubeWidth(stroke, scale) => 11.4 * scale + 1.02 * stroke

CreateDeckTubePath(radius, width, start, sweep) {
    half := width / 2, outer := radius + half, inner := radius - half
    path := 0, radians := 0.0174532925199433
    if sweep < 0
        start += sweep, sweep := -sweep
    finish := start + sweep
    ; Near closure the caps can overlap. Fill their union with the channel.
    joinedCaps := sweep < 360 && (360 - sweep) * radians * radius < width
    Gp("CreatePath", "Int", joinedCaps ? 1 : 0, "Ptr*", &path)
    try {
        if Abs(sweep) >= 360 {
            for r in [outer, inner]
                Gp("AddPathEllipse", "Ptr", path, "Float", -r, "Float", -r, "Float", 2*r, "Float", 2*r)
        } else {
            Gp("AddPathArc", "Ptr", path, "Float", -outer, "Float", -outer, "Float", 2*outer, "Float", 2*outer,
                "Float", start, "Float", sweep)
            if !joinedCaps
                AddDeckTubeCap(path, radius, half, finish)
            Gp("AddPathArc", "Ptr", path, "Float", -inner, "Float", -inner, "Float", 2*inner, "Float", 2*inner,
                "Float", finish, "Float", -sweep)
            if !joinedCaps
                AddDeckTubeCap(path, radius, half, start, 180)
            Gp("ClosePathFigure", "Ptr", path)
            if joinedCaps {
                for deg in [start, finish] {
                    x := radius * Cos(deg * radians), y := radius * Sin(deg * radians)
                    Gp("AddPathEllipse", "Ptr", path, "Float", x - half, "Float", y - half, "Float", width, "Float", width)
                }
            }
        }
        return path
    } catch {
        Gp("DeletePath", "Ptr", path)
        throw
    }
}

AddDeckTubeCap(path, radius, half, deg, offset := 0) {
    rad := deg * 0.0174532925199433
    x := radius * Cos(rad), y := radius * Sin(rad)
    Gp("AddPathArc", "Ptr", path, "Float", x - half, "Float", y - half, "Float", 2*half, "Float", 2*half,
        "Float", deg + offset, "Float", 180)
}

CreateDeckTubeBrush(r, angle, colors, positions) {
    box := Buffer(16), brush := 0
    NumPut("Float", -r, "Float", -r, "Float", 2*r, "Float", 2*r, box)
    Gp("CreateLineBrushFromRectWithAngle", "Ptr", box, "UInt", colors[1], "UInt", colors[-1],
        "Float", angle, "Int", 0, "Int", 3, "Ptr*", &brush)
    try SetDeckTubeBlend(brush, colors, positions)
    catch {
        Gp("DeleteBrush", "Ptr", brush)
        throw
    }
    return brush
}

SetDeckTubeBlend(brush, colors, positions) {
    stops := Buffer(colors.Length * 4), offsets := Buffer(colors.Length * 4)
    for i, color in colors {
        NumPut("UInt", color, stops, (i - 1) * 4)
        NumPut("Float", positions[i], offsets, (i - 1) * 4)
    }
    Gp("SetLinePresetBlend", "Ptr", brush, "Ptr", stops, "Ptr", offsets, "Int", colors.Length)
}

DeckGlassModulePath() {
    ; Headless runs can point at a module that is not the one the live dock has loaded.
    override := EnvGet("AIDOCK_GLASS_DLL")
    return override != "" ? override : A_ScriptDir "\native\quota-glass.dll"
}

DeckTubePixels(render, n, r, width, scale, start, sweep, progress, color, opacity,
    lx, ly, ms, behind, gap, wall, slotId := 0) {
    static cache := Map(), order := [], slots := Map(), spare := Map(), spareOrder := [], spareCount := 0
    ; Shading one tube costs about 2 ms and the deck asks for six of them per frame, so the animated
    ; inputs are quantised: a settled deck, and roughly every second frame of an entrance, a hover or
    ; a petal spring, reuse pixels that were already shaded. The buffer is drawn centred from its own
    ; size, so a cached tube stays valid for every frame that lands on the same key.
    key := Round(r / 2) * 2 "|" Round(width) "|" Round(scale * 64) / 64
        . "|" Round(start * 2) / 2 "|" Round(sweep * 2) / 2 "|" Round(progress * 32) / 32
        . "|" DeckTubeColorKey(color) "|" Round(opacity * 32) / 32 "|" Round(lx * 32) / 32 "|" Round(ly * 32) / 32
        . "|" Round(ms / 33) "|" Round(behind * 16) / 16 "|" Round(gap * 2) / 2
        . "|" Round(wall * 4) / 4
    if cache.Has(key)
        return cache[key]
    ; While the deck animates, the same band is asked for again on every frame. Shading it on
    ; alternate frames halves that cost; the caller only ever sees one frame of the previous
    ; pixels. A live frame is told apart from an offline render by its clock: an offline preview
    ; keeps one timestamp, so it always shades exactly what it asks for.
    slot := slotId "|" Round(start * 2) / 2 "|" Round(sweep * 2) / 2 "|" Round(scale * 64) / 64
        . "|" Round(gap * 2) / 2 "|" Round(behind * 16) / 16 "|" Round(wall * 4) / 4
    rec := slots.Get(slot, 0)
    ; The reused pixels have to come from the same geometry and from an equivalent animated state.
    ; A petal that is being selected or lifted changes its radius and width, and handing back the
    ; previous pixels there makes it jump, so any geometry change disables the skip outright. The
    ; radius and the width are compared against the quantisation the key above already uses
    ; (2 px on the radius, 1 px on the width), so a band that only drifted inside one key step
    ; still reuses its pixels instead of being shaded again on every single frame.
    ; The skip is only for consecutive animation frames. A settled popover already paints on a 100 ms
    ; bucket, so a wider window would hand back the previous pixels there too and halve the glint to
    ; 5 fps; 40 ms keeps the alternation at 60 Hz and shades every throttled paint.
    if rec && !rec.skipped && rec.ms != ms && Abs(ms - rec.ms) < 40
        && Abs(r - rec.r) <= 0.75 && Abs(width - rec.width) <= 0.5
        && rec.start = start && rec.sweep = sweep && rec.scale = scale
        && rec.gap = gap && rec.behind = behind && rec.wall = wall
        && Abs(progress - rec.progress) <= 0.04 && Abs(opacity - rec.opacity) <= 0.03
        && Abs(lx - rec.lx) <= 0.5 && Abs(ly - rec.ly) <= 0.5
        && DeckTubeColorDelta(color, rec.color) <= 120 {
        rec.skipped := true
        return rec.pixels
    }
    ; The shader writes straight into the buffer the caller gets back, and a buffer that has fallen
    ; out of the cache is recycled instead of allocating a new one on every miss. The pool is keyed
    ; by byte size so a recycled buffer is always exactly the size the caller derives its own n from.
    bytes := n * n * 4
    pool := spare.Get(bytes, 0)
    if pool && pool.Length {
        spareCount -= 1
        pixels := pool.Pop()
        if !pool.Length {
            spare.Delete(bytes)
            for i, sz in spareOrder
                if sz = bytes {
                    spareOrder.RemoveAt(i)
                    break
                }
        }
    } else
        pixels := Buffer(bytes)
    DllCall("kernel32\RtlZeroMemory", "Ptr", pixels, "Ptr", bytes)
    DllCall(render, "Ptr", pixels, "Int", n, "Double", r, "Double", width, "Double", scale,
        "Double", start, "Double", sweep, "Double", progress, "UInt", color, "Double", opacity,
        "Double", lx, "Double", ly, "Double", ms, "Double", behind, "Double", gap,
        "Double", 0, "Double", 0, "Double", wall)
    if slots.Count > 64
        slots.Clear()
    slots[slot] := {pixels: pixels, ms: ms, skipped: false, progress: progress, r: r, width: width, color: color,
        start: start, sweep: sweep, scale: scale, gap: gap, behind: behind, wall: wall,
        opacity: opacity, lx: lx, ly: ly}
    cache[key] := pixels, order.Push(key)
    if order.Length > 32 {
        Loop 8 {
            if !order.Length
                break
            stale := order[1]
            order.RemoveAt(1)
            if !cache.Has(stale)
                continue
            freed := cache[stale]
            cache.Delete(stale)
            ; A buffer a slot record still hands back on a skip must not be overwritten underneath it.
            held := false
            for _, live in slots {
                if live.pixels == freed {
                    held := true
                    break
                }
            }
            if !held {
                if !spare.Has(freed.Size) {
                    spare[freed.Size] := []
                    spareOrder.Push(freed.Size)
                }
                if spare[freed.Size].Length < 8
                    spare[freed.Size].Push(freed), spareCount += 1
                ; Springs visit a new pixel size on nearly every frame, so an unbounded pool of
                ; per-size spares retains hundreds of buffers. Cap the total and drop the size that
                ; has been idle longest: Map walks integer keys in ascending order, so iterating it
                ; would evict the smallest buffers and keep the largest ones resident.
                while spareCount > 16 && spareOrder.Length {
                    sz := spareOrder.RemoveAt(1)
                    spareCount -= spare[sz].Length
                    spare.Delete(sz)
                }
            }
        }
    }
    return pixels
}

; The layered surface a GDI+ graphics belongs to, recorded by PaintOverlay before the overlay
; painters run. The surface is kept and checked, not just its DC: a new graphics can be created
; at the address of one that was released.
DeckSurfaceDc(g, surface := unset) {
    static surfaces := Map()
    if IsSet(surface) {
        if surface
            surfaces[g] := surface
        else if surfaces.Has(g)
            surfaces.Delete(g)
        return 0
    }
    surface := surfaces.Get(g, 0)
    return surface && surface.graphics = g && surface.dc ? surface.dc : 0
}

; GDI+ blends a tube-sized bitmap at about 1.5 ms a draw, and the deck asks for up to four of them
; per frame. GDI AlphaBlend gives the same pixels for a fraction of that, but it only knows the
; clip GDI+ is drawing under once that clip is handed over as a region. The bitmap lands on the
; nearest whole pixel, where GDI+ would blend neighbouring pixels for a centre on a half pixel.
; Where the ring is scaled, or there is no surface DC to blend into, the draw stays with GDI+.
DrawTubeBitmap(g, rec, n) {
    global DeckTubePlainDraws
    dc := hrgn := m := 0
    Gp("CreateMatrix", "Ptr*", &m)
    try {
        Gp("GetWorldTransform", "Ptr", g, "Ptr", m)
        e := Buffer(24, 0)
        Gp("GetMatrixElements", "Ptr", m, "Ptr", e)
        dx := NumGet(e, 16, "Float"), dy := NumGet(e, 20, "Float")
        plain := Abs(NumGet(e, 0, "Float") - 1) < 0.00001 && Abs(NumGet(e, 12, "Float") - 1) < 0.00001
            && !NumGet(e, 4, "Float") && !NumGet(e, 8, "Float")
        dc := plain && DeckTubePlainDraw ? DeckSurfaceDc(g) : 0
        if dc {
            ; GDI+ queues its own writes to these pixels, so they have to land before GDI reads them.
            Gp("Flush", "Ptr", g, "Int", 1)
            region := 0
            pR := FrameLogOn() ? QpcMs() : 0
            Gp("CreateRegion", "Ptr*", &region)
            try {
                Gp("GetClip", "Ptr", g, "Ptr", region)
                Gp("GetRegionHRgn", "Ptr", region, "Ptr", g, "Ptr*", &hrgn)
            } finally Gp("DeleteRegion", "Ptr", region)
            ProfEnd("tubeClip", pR)
            saved := DllCall("gdi32\SaveDC", "Ptr", dc)
            ; Without the clip the blend would draw where GDI+ would have cut the tube off, so a
            ; clip that cannot be set sends the draw back to GDI+.
            clipped := saved && (!hrgn || DllCall("gdi32\SelectClipRgn", "Ptr", dc, "Ptr", hrgn, "Int") > 0)
            try {
                if clipped {
                    pB := FrameLogOn() ? QpcMs() : 0
                    AlphaBlitPixels(dc, rec.dc, Round(dx) - n//2, Round(dy) - n//2, n, n, 0, 0, n, n, 1.0)
                    ProfEnd("tubeBlit", pB)
                    DeckTubePlainDraws += 1
                }
            } finally {
                ; The saved state carries the clip, and the region handle belongs to this call alone.
                if saved
                    DllCall("gdi32\RestoreDC", "Ptr", dc, "Int", saved)
                if hrgn
                    DllCall("gdi32\DeleteObject", "Ptr", hrgn)
                if clipped
                    DllCall("gdi32\GdiFlush")
            }
            if clipped
                return
        }
    } finally Gp("DeleteMatrix", "Ptr", m)
    Gp("DrawImageRectRectI", "Ptr", g, "Ptr", rec.bmp, "Int", -n//2, "Int", -n//2, "Int", n, "Int", n,
        "Int", 0, "Int", 0, "Int", n, "Int", n, "Int", 2, "Ptr", 0, "Ptr", 0, "Ptr", 0)
}

DeckTubeColorKey(color) {
    a := (color >> 24) & 255, r := (color >> 16) & 255, g := (color >> 8) & 255, b := color & 255
    return (a & 0xF0) "|" (r & 0xF0) "|" (g & 0xF0) "|" (b & 0xF0)
}

DeckTubeColorDelta(a, b) {
    return Abs((a & 255) - (b & 255)) + Abs(((a >> 8) & 255) - ((b >> 8) & 255))
        + Abs(((a >> 16) & 255) - ((b >> 16) & 255)) + Abs((a >> 24) - (b >> 24))
}

PaintDeckGlassTube(g, r, start, sweep, stroke, color, progress, context) {
    static module := DllCall("LoadLibraryW", "Str", DeckGlassModulePath(), "Ptr")
    static render := module ? DllCall("GetProcAddress", "Ptr", module, "AStr", "RenderTube", "Ptr") : 0
    if render {
        scale := context.scale, xf := context.xf
        width := context.HasOwnProp("tubeWidth") && context.tubeWidth > 0 ? context.tubeWidth : DeckTubeWidth(stroke, scale)
        lx := xf.m11*.7986 + xf.m12*.6018, ly := xf.m21*.7986 + xf.m22*.6018
        behind := context.HasOwnProp("behind") ? context.behind : 0
        gap := context.HasOwnProp("gapDeg") ? context.gapDeg : 0
        wall := context.HasOwnProp("tubeWall") ? context.tubeWall : 0
        ; The buffer is drawn centred from its own size, so a cached tube stays valid for any frame
        ; that lands on the same quantised key.
        n := 2 * Ceil(r + width/2 + 4*scale + 2)
        pT := FrameLogOn() ? QpcMs() : 0
        pixels := DeckTubePixels(render, n, r, width, scale, start, sweep, progress, color, context.opacity,
            lx, ly, context.nowMs, behind, gap, wall,
            context.HasOwnProp("index") ? context.index : 0)
        ProfEnd("tubeShade", pT)
        n := Round(Sqrt(pixels.Size / 4))
        ; The pixels are copied into a bitmap that is kept per size, so a frame whose tubes all come
        ; from the cache no longer pays for a GDI+ bitmap per tube.
        rec := DeckTubeBitmaps.Get(n)
        if rec {
            pC := FrameLogOn() ? QpcMs() : 0
            DllCall("kernel32\RtlMoveMemory", "Ptr", rec.bits, "Ptr", pixels, "Ptr", n * n * 4)
            DrawTubeBitmap(g, rec, n)
            ProfEnd("tubeDraw", pC)
            return
        }
    }
    ; Portable GDI+ fallback when the optional native shader is unavailable.

    scale := context.scale, opacity := context.opacity, xf := context.xf
    width := context.HasOwnProp("tubeWidth") && context.tubeWidth > 0 ? context.tubeWidth : DeckTubeWidth(stroke, scale)
    wall := 0.89 * scale
    shell := context.HasOwnProp("tubeWall") && context.tubeWall > 0 ? context.tubeWall : 2.075 * scale
    ; Project the screen-space upper-left light axis onto the tilted face.
    lx := xf.m11 * 0.7986 + xf.m12 * 0.6018, ly := xf.m21 * 0.7986 + xf.m22 * 0.6018
    angle := ATan(ly / (Abs(lx) < 0.0001 ? 0.0001 : lx)) * 57.29577951308232 + (lx < 0 ? 180 : 0)
    Tint(argb) => ScaleArgbAlpha(argb, opacity)
    lead := Abs(sweep) >= 359 ? 0 : (sweep > 0 ? 1 : -1) * Min(Abs(sweep)/4, 1.35*scale/r*57.29578)
    if (context.HasOwnProp("behind") ? context.behind : 0.0) > 0.01 {
        ; Only the front tube is glass. Rear layers stay a plain band so the stack does not
        ; turn to mud where they overlap.
        path := pen := brush := 0
        try {
            path := CreateDeckTubePath(r, width, start, sweep)
            brush := CreateDeckTubeBrush(r + width, angle,
                [Tint(0x2EFFFFFF), Tint(0x1AFFFFFF), Tint(0x1AFFFFFF), Tint(0x24FFFFFF)], [0.0, 0.35, 0.68, 1.0])
            Gp("FillPath", "Ptr", g, "Ptr", brush, "Ptr", path)
            Gp("DeleteBrush", "Ptr", brush)
            brush := 0
            if progress > 0.001 {
                fill := CreateDeckTubePath(r, width - 2 * shell, start + lead, (sweep - 2*lead) * progress)
                try {
                    rgb := color & 0xFFFFFF
                    brush := CreateDeckTubeBrush(r + width/2, angle,
                        [Tint(0xDA000000 | rgb), Tint(0xF0000000 | LerpArgb(rgb, 0xDDF7FF, 0.26)),
                        Tint(0xA7000000 | rgb), Tint(0xE5000000 | rgb)], [0.0, 0.32, 0.68, 1.0])
                    Gp("FillPath", "Ptr", g, "Ptr", brush, "Ptr", fill)
                } finally {
                    if brush
                        Gp("DeleteBrush", "Ptr", brush)
                    brush := 0
                    Gp("DeletePath", "Ptr", fill)
                }
            }
            Gp("CreatePen1", "UInt", Tint(0x30FFFFFF), "Float", wall, "Int", 2, "Ptr*", &pen)
            Gp("DrawPath", "Ptr", g, "Ptr", pen, "Ptr", path)
        } finally {
            if pen
                Gp("DeletePen", "Ptr", pen)
            if brush
                Gp("DeleteBrush", "Ptr", brush)
            if path
                Gp("DeletePath", "Ptr", path)
        }
        return
    }
    tube := brush := pen := 0
    try {
        tube := CreateDeckTubePath(r, width, start, sweep)
        brush := CreateDeckTubeBrush(r + width, angle,
            [Tint(0x69D7ECFF), Tint(0x3DAABDD1), Tint(0x28394E66), Tint(0x60ACC4DE)], [0.0, 0.35, 0.68, 1.0])
        Gp("FillPath", "Ptr", g, "Ptr", brush, "Ptr", tube)
        Gp("DeleteBrush", "Ptr", brush)
        brush := 0

        ; Soft opposing reflections on the two lips. Keep them inside the rounded ends.
        for side in [1, -1] {
            inset := Abs(sweep) >= 359 ? 0 : (sweep > 0 ? 1 : -1) * Min(Abs(sweep)/4, 57.29578*scale/r)
            lip := CreateDeckTubePath(r + side*(width/2 - 1.03*scale), 1.22*scale, start + inset, sweep - 2*inset)
            try {
                colors := side > 0 ? [Tint(0xADFFFFFF), Tint(0x08FFFFFF), Tint(0x380D2038)]
                    : [Tint(0x550F243A), Tint(0x05FFFFFF), Tint(0x88DDF7FF)]
                brush := CreateDeckTubeBrush(r + width/2, angle, colors, [0.0, 0.51, 1.0])
                Gp("FillPath", "Ptr", g, "Ptr", brush, "Ptr", lip)
            } finally {
                Gp("DeletePath", "Ptr", lip)
                if brush
                    Gp("DeleteBrush", "Ptr", brush)
                brush := 0
            }
        }
        channel := width - 2 * shell
        if progress > 0.001
            PaintDeckLiquid(g, r, channel, start + lead, (sweep - 2*lead) * progress, color, angle, context)

        brush := CreateDeckTubeBrush(r + width, angle,
            [Tint(0xD2FFFFFF), Tint(0x77F5FDFF), Tint(0x3CB8D4EB), Tint(0x94EFFAFF)], [0.0, 0.32, 0.68, 1.0])
        Gp("CreatePen2", "Ptr", brush, "Float", wall, "Int", 2, "Ptr*", &pen)
        Gp("SetPenLineJoin", "Ptr", pen, "Int", 2)
        Gp("DrawPath", "Ptr", g, "Ptr", pen, "Ptr", tube)
    } finally {
        if pen
            Gp("DeletePen", "Ptr", pen)
        if brush
            Gp("DeleteBrush", "Ptr", brush)
        if tube
            Gp("DeletePath", "Ptr", tube)
    }
}


PaintDeckLiquid(g, r, channel, start, sweep, color, lightAngle, context) {
    static profile := [[1.00, 0.52], [0.77, 0.77], [0.45, 0.875]]
    opacity := context.opacity, scale := context.scale, previous := 0.0
    rgb := color & 0xFFFFFF
    lit := LerpArgb(rgb, 0xEAF8FF, 0.19), shade := LerpArgb(rgb, 0x101D32, 0.17)
    for band in profile {
        ; Convert cumulative opacity to per-pass alpha for source-over blending.
        colors := []
        for stop in [[1.0, lit], [0.96, rgb], [0.85, shade]] {
            light := opacity * stop[1]
            alpha := light * (band[2] - previous) / (1.0 - light * previous)
            colors.Push((Round(255 * alpha) << 24) | stop[2])
        }
        path := CreateDeckTubePath(r, channel * band[1], start, sweep)
        brush := 0
        try {
            brush := CreateDeckTubeBrush(r + channel / 2, lightAngle,
                [colors[1], colors[1], colors[2], colors[3], colors[3]], [0.0, 0.13, 0.5, 0.87, 1.0])
            Gp("FillPath", "Ptr", g, "Ptr", brush, "Ptr", path)
        } finally {
            if brush
                Gp("DeleteBrush", "Ptr", brush)
            Gp("DeletePath", "Ptr", path)
        }
        previous := band[2]
    }

    path := CreateDeckTubePath(r + 0.22 * channel, channel / 5.5, start, sweep)
    brush := 0
    try {
        brush := CreateDeckTubeBrush(r + channel / 2, lightAngle,
            [ScaleArgbAlpha(0xA6FFFFFF, opacity), ScaleArgbAlpha(0x84FFFFFF, opacity), 0x00FFFFFF, ScaleArgbAlpha(0x47FFFFFF, opacity)],
            [0.0, 0.15, 0.5, 1.0])
        Gp("FillPath", "Ptr", g, "Ptr", brush, "Ptr", path)
    } finally {
        if brush
            Gp("DeleteBrush", "Ptr", brush)
        Gp("DeletePath", "Ptr", path)
    }

    PaintDeckLiquidGlint(g, r, channel, start, sweep, context)
    if Abs(sweep) < 360 {
        finish := start + sweep, rad := finish * 0.0174532925199433
        half := 0.33 * channel, x := r * Cos(rad), y := r * Sin(rad), pen := 0
        try {
            Gp("CreatePen1", "UInt", ScaleArgbAlpha(0xF0F0FFFF, opacity), "Float", 1.25 * scale, "Int", 2, "Ptr*", &pen)
            Gp("SetPenStartCap", "Ptr", pen, "Int", 2)
            Gp("SetPenEndCap", "Ptr", pen, "Int", 2)
            Gp("DrawArc", "Ptr", g, "Ptr", pen, "Float", x - half, "Float", y - half,
                "Float", 2*half, "Float", 2*half, "Float", finish + (sweep > 0 ? 22 : -158), "Float", 136)
        } finally {
            if pen
                Gp("DeletePen", "Ptr", pen)
        }
    }
}

PaintDeckLiquidGlint(g, r, channel, start, sweep, context) {
    if Abs(sweep) < 22
        return
    ; Reuse the popover's paint clock. The glint never invalidates a settled frame.
    phase := 0.5 - 0.5 * Cos(Mod(context.nowMs, 6200) * 6.283185307179586 / 6200)
    center := start + sweep * (0.21 + 0.58 * phase)
    span := Abs(sweep) / 3, radians := 0.0174532925199433
    chordHalf := r * Sin(span / 2 * radians) + channel / 2
    x := r * Cos(center * radians), y := r * Sin(center * radians)
    dx := -Sin(center * radians) * chordHalf, dy := Cos(center * radians) * chordHalf
    a := Buffer(8), b := Buffer(8), brush := 0
    NumPut("Float", x - dx, "Float", y - dy, a)
    NumPut("Float", x + dx, "Float", y + dy, b)
    path := CreateDeckTubePath(r, channel * 0.32, center - span / 2, span)
    try {
        Gp("CreateLineBrush", "Ptr", a, "Ptr", b, "UInt", 0x00FFFFFF, "UInt", 0x00FFFFFF, "Int", 3, "Ptr*", &brush)
        SetDeckTubeBlend(brush, [0x00FFFFFF, 0x00FFFFFF, ScaleArgbAlpha(0x59FFFFFF, context.opacity),
            0x00FFFFFF, 0x00FFFFFF], [0.0, 0.08, 0.5, 0.92, 1.0])
        Gp("FillPath", "Ptr", g, "Ptr", brush, "Ptr", path)
    } finally {
        if brush
            Gp("DeleteBrush", "Ptr", brush)
        Gp("DeletePath", "Ptr", path)
    }
}

GlassEllipseArc(g, cx, cy, rx, ry, stroke, start, sweep, trackColor, arcColor, reveal := 1.0, fromEmpty := false) {
    if rx = ry {
        context := DeckGlassContext().Get(g, 0)
        if IsObject(context) && !cx && !cy {
            ; The source painter emits two tracks, a halo and finally the fill.
            ; Its fill call carries the row color and the original reveal amount.
            if !trackColor && arcColor && (arcColor >> 24) = Round(255 * context.opacity)
                PaintDeckGlassTube(g, rx, start, sweep, stroke, arcColor, reveal, context)
            return
        }
        if !IsObject(context) && context = "readout" && !arcColor && sweep = 360
            return
    }
    ; quota-deck draws its face in local coordinates. Replace only decorative
    ; rim passes. Progress tracks and ticks keep their original strokes.
    if !cx && !cy && rx = ry && !arcColor && trackColor {
        if start = -162 && sweep = 108 {
            PaintDeckBevel(g, rx, stroke / 1.55, (trackColor >> 24) / 196.0)
            return
        }
        if (start = -155 && sweep = 95) || (start = 22 && sweep = 95)
            return
        if start = 0 && sweep = 360 && (trackColor & 0xFFFFFF) = 0xFFFFFF {
            trackColor := ScaleArgbAlpha(trackColor, 0.20)
            stroke *= 0.65
        }
    }
    track := arc := 0
    x := cx - rx, y := cy - ry, w := rx * 2, h := ry * 2
    full := Abs(sweep) >= 359.9
    amount := Min(1.0, Max(0.0, reveal))
    arcStart := fromEmpty ? start + sweep * (1.0 - amount) : start
    try {
        if trackColor {
            Gp("CreatePen1", "UInt", trackColor, "Float", stroke, "Int", 2, "Ptr*", &track)
            if full
                Gp("DrawEllipse", "Ptr", g, "Ptr", track, "Float", x, "Float", y, "Float", w, "Float", h)
            else
                Gp("DrawArc", "Ptr", g, "Ptr", track, "Float", x, "Float", y, "Float", w, "Float", h,
                    "Float", start, "Float", sweep)
        }
        if arcColor && amount > 0.001 {
            Gp("CreatePen1", "UInt", arcColor, "Float", stroke, "Int", 2, "Ptr*", &arc)
            Gp("SetPenStartCap", "Ptr", arc, "Int", 2)
            Gp("SetPenEndCap", "Ptr", arc, "Int", 2)
            if full && amount >= 1.0
                Gp("DrawEllipse", "Ptr", g, "Ptr", arc, "Float", x, "Float", y, "Float", w, "Float", h)
            else
                Gp("DrawArc", "Ptr", g, "Ptr", arc, "Float", x, "Float", y, "Float", w, "Float", h,
                    "Float", arcStart, "Float", sweep * amount)
        }
    } finally {
        try {
            if arc
                Gp("DeletePen", "Ptr", arc)
        } finally {
            if track
                Gp("DeletePen", "Ptr", track)
        }
    }
}


LerpArgb(c1, c2, t) {
    t := Min(1.0, Max(0.0, t)), color := 0
    Loop 4 {
        shift := (A_Index - 1) * 8
        a := (c1 >> shift) & 255, b := (c2 >> shift) & 255
        color |= Round(a + (b - a) * t) << shift
    }
    return color
}

ComputeBackdropTheme(luma) {
    L := Min(1.0, Max(0.0, luma))
    tLight := Min(1.0, Max(0.0, (L - 0.36) / 0.24))
    return {tLight: tLight, isLight: tLight >= 0.5,
        fillTop: LerpArgb(0xDCE8F0FA, 0xE61C2029, tLight), fillBot: LerpArgb(0xCCBCCAD9, 0xF0101319, tLight),
        outerRim: LerpArgb(0x7807090D, 0x82FFFFFF, tLight), innerRim: LerpArgb(0xB8FFFFFF, 0x42FFFFFF, tLight),
        coreAccent: LerpArgb(0xCCFFFFFF, 0x52CBD5E1, tLight),
        telTop: LerpArgb(0xEC1B202C, 0xF013161E, tLight), telBot: LerpArgb(0xF212151E, 0xF60C0E14, tLight),
        telOuterRim: LerpArgb(0x6C000000, 0x72FFFFFF, tLight), telInnerRim: LerpArgb(0x78E2E8F0, 0x3CFFFFFF, tLight),
        trailHex: tLight >= 0.55 ? "0284C7" : "7DD3FC", trailRimHex: tLight >= 0.55 ? "38BDF8" : "BAE6FD"}
}

SampleBackdropLuma(rect, edge, wa, scale, sourceDC := 0) {
    screen := dc := dib := old := pixels := 0
    try {
        gap := Max(5, Round(5 * scale))
        vertical := edge = "left" || edge = "right"
        if vertical {
            sx := edge = "left" ? rect.x + rect.w + gap : rect.x - gap - 2
            sy := rect.y, sw := 2, sh := Max(4, rect.h)
        } else {
            sx := rect.x, sy := edge = "top" ? rect.y + rect.h + gap : rect.y - gap - 2
            sw := Max(4, rect.w), sh := 2
        }
        sw := Min(wa.r, sx + sw) - Max(wa.l, sx), sh := Min(wa.b, sy + sh) - Max(wa.t, sy)
        sx := Max(wa.l, sx), sy := Max(wa.t, sy)
        if sw <= 0 || sh <= 0
            return 0.2
        screen := sourceDC ? sourceDC : DllCall("GetDC", "Ptr", 0, "Ptr")
        if !screen
            return -1
        dc := DllCall("gdi32\CreateCompatibleDC", "Ptr", screen, "Ptr")
        if !dc
            return -1
        info := Buffer(40, 0)
        NumPut("UInt", 40, "Int", sw, "Int", -sh, "UShort", 1, "UShort", 32, info)
        dib := DllCall("gdi32\CreateDIBSection", "Ptr", dc, "Ptr", info, "UInt", 0,
            "Ptr*", &pixels, "Ptr", 0, "UInt", 0, "Ptr")
        if !dib || !pixels
            return -1
        old := DllCall("gdi32\SelectObject", "Ptr", dc, "Ptr", dib, "Ptr")
        if !old || old = -1
            return -1
        if !DllCall("gdi32\BitBlt", "Ptr", dc, "Int", 0, "Int", 0, "Int", sw, "Int", sh,
            "Ptr", screen, "Int", sx, "Int", sy, "UInt", 0x00CC0020)
            return -1
        if !DllCall("gdi32\GdiFlush")
            return -1
        length := vertical ? sh : sw, count := Min(16, length), total := 0.0
        Loop count {
            pos := Round((A_Index - 1) * (length - 1) / Max(1, count - 1))
            row := Mod(A_Index - 1, vertical ? sw : sh)
            offset := 4 * (vertical ? pos * sw + row : row * sw + pos)
            b := NumGet(pixels, offset, "UChar"), g := NumGet(pixels, offset + 1, "UChar")
            r := NumGet(pixels, offset + 2, "UChar")
            total += (0.2126 * r + 0.7152 * g + 0.0722 * b) / 255.0
        }
        return total / count
    } catch {
        return -1
    } finally {
        if old && old != -1
            DllCall("gdi32\SelectObject", "Ptr", dc, "Ptr", old, "Ptr")
        if dib
            DllCall("gdi32\DeleteObject", "Ptr", dib)
        if dc
            DllCall("gdi32\DeleteDC", "Ptr", dc)
        if screen && !sourceDC
            DllCall("ReleaseDC", "Ptr", 0, "Ptr", screen)
    }
}

PaintCollapsedPillTrail(frame, g) {
    static lags := [96.0, 66.0, 38.0, 14.0]
    static fillAlphas := [0.08, 0.14, 0.22, 0.30]
    static rimAlphas := [0.12, 0.20, 0.30, 0.40]
    S(px) => Max(1, Round(px * frame.scale))
    canvas := frame.canvas, base := frame.baseRect, edge := frame.edge
    breathScale := frame.HasOwnProp("breathScale") ? frame.breathScale : 0
    signX := edge = "left" ? 1 : edge = "right" ? -1 : 0
    signY := edge = "top" ? 1 : edge = "bottom" ? -1 : 0
    luma := frame.HasOwnProp("backdropLuma") ? frame.backdropLuma : 0.2
    theme := ComputeBackdropTheme(luma)
    rimHex := frame.alertTier >= 1 ? "FDE68A" : theme.trailRimHex
    tintHex := frame.alertTier >= 2 ? "F87171" : frame.alertTier = 1 ? "FBBF24" : theme.trailHex
    mainFloatPx := Max(0.0, frame.floatPx)
    if mainFloatPx > 0.05 {
        Loop 4 {
            sw := EvalDoubleSweep(frame.nudgeElapsed - lags[A_Index])
            if !sw.active || sw.alpha <= 0.015
                continue
            echoFloatPx := sw.pos * mainFloatPx
            delta := echoFloatPx * frame.scale
            echoLenScale := EvalBreathLengthScale(echoFloatPx, breathScale)
            ew := base.vertical ? base.w : base.w * echoLenScale
            eh := base.vertical ? base.h * echoLenScale : base.h
            radius := Min(ew, eh) / 2
            ex := canvas.baseX + signX * delta - (ew - base.w) / 2
            ey := canvas.baseY + signY * delta - (eh - base.h) / 2
            fillA := Min(255, Max(0, Round(255 * fillAlphas[A_Index] * sw.alpha)))
            rimA := Min(255, Max(0, Round(255 * rimAlphas[A_Index] * sw.alpha)))
            GlassEdgeTab(g, ex, ey, ew, eh, edge, radius, radius * Min(1.0, sw.pos * 1.6),
                Argb(fillA, tintHex), Argb(rimA, rimHex), Max(0.75, frame.scale * 0.65))
        }
    }
    curLenScale := EvalBreathLengthScale(mainFloatPx, breathScale)
    curW := base.vertical ? base.w : Max(base.w, Round(base.w * curLenScale))
    curH := base.vertical ? Max(base.h, Round(base.h * curLenScale)) : base.h
    curDelta := Round(mainFloatPx * frame.scale)
    curX := canvas.baseX + signX * curDelta - ((curW - base.w) // 2)
    curY := canvas.baseY + signY * curDelta - ((curH - base.h) // 2)
    lead := EvalDoubleSweep(frame.nudgeElapsed)
    if lead.active && lead.pos >= 0.85 && lead.alpha > 0.02 {
        arrive := lead.alpha * Min(1.0, (lead.pos - 0.85) / 0.15)
        haloPad := S(2)
        hw := curW + haloPad * 2, hh := curH + haloPad * 2
        hx := curX - haloPad, hy := curY - haloPad
        GlassShape(g, hx, hy, hw, hh, Min(hw, hh) / 2, Argb(Min(255, Max(0, Round(arrive * frame.alpha * 0x1E))), tintHex))
    }
    if frame.HasOwnProp("pillFrame") && frame.pillFrame {
        Gp("TranslateWorldTransform", "Ptr", g, "Float", curX, "Float", curY, "Int", 0)
        try {
            pf := frame.pillFrame.Clone()
            pf.rect := {x: 0, y: 0, w: curW, h: curH, vertical: base.vertical}
            store := frame.HasOwnProp("storeRect") && IsObject(frame.storeRect) ? frame.storeRect : canvas
            pf.glassOrigin := {x: store.x - canvas.x - curX, y: store.y - canvas.y - curY}
            pf.glassAlpha := frame.alpha
            PaintCollapsedPill(pf, g)
        }
        finally Gp("ResetWorldTransform", "Ptr", g)
    } else {
        Gp("TranslateWorldTransform", "Ptr", g, "Float", curX, "Float", curY, "Int", 0)
        try {
            pf := frame.pillFrame.Clone()
            pf.rect := {x: 0, y: 0, w: curW, h: curH, vertical: base.vertical}
            pf.backdropLuma := luma, pf.edge := edge
            PaintCollapsedPill(pf, g)
        }
        finally Gp("ResetWorldTransform", "Ptr", g)
    }
}

; Sample once before presentation. Never read pixels from a visible Dock panel.
BackdropRop() => 0x00CC0020
BackdropStretchMode() => 4
; The tint sits on top of the blur: dark enough for the text, translucent enough that the backdrop
; still reads as glass.
BackdropTint(argb, strength) => (Min(255, Round(((argb >> 24) & 255) * strength)) << 24) | (argb & 0xFFFFFF)
; One setting scales every glass panel's tint strength; 100 leaves the tuned baseline untouched.
GlassTintGain() {
    global GlassTintPct
    return GlassTintPct / 100.0
}

; How much of the core is tint over the blurred backdrop. The lowest tint setting keeps a light
; frost, the highest one a heavy one. The floor is high enough that text behind the glass never
; stays readable.
GlassCoreTint(pct) => 0.5 + 0.43 * Min(1.0, Max(0.0, (pct - 60) / 80.0))
; Previews and headless runs have no desktop behind the panel, so a neutral placeholder stands in
; for the blurred backdrop and the panel still renders.
BackdropPlaceholderTop() => 0xFF4A5568
BackdropPlaceholderBot() => 0xFF1E2634

; The capture only runs for the live dock. Every headless entry point leaves it off.
BackdropLive(enabled := unset) {
    static live := false
    if IsSet(enabled)
        live := !!enabled
    return live
}

NewBackdrop() {
    return {small: 0, big: 0, sharp: 0, grad: 0, gradImage: 0, mask: 0, image: 0, w: 0, h: 0, key: "", at: 0,
        cost: 0.0, downMs: 0.0, upMs: 0.0, captured: false, serial: 0, shiftX: 0, shiftY: 0, undisposed: []}
}

NewBackdropDib(w, h, bpp := 24) {
    hdc := DllCall("gdi32\CreateCompatibleDC", "Ptr", 0, "Ptr")
    if !hdc
        throw OSError()
    info := Buffer(40, 0)
    ; 24 bits per pixel on purpose: a screen capture leaves the alpha byte of a 32bpp DIB at zero,
    ; which would make the backdrop transparent, and a 24bpp DIB has no alpha to get wrong.
    NumPut("UInt", 40, "Int", w, "Int", -h, "UShort", 1, "UShort", bpp, info)
    bits := 0
    try dib := DllCall("gdi32\CreateDIBSection", "Ptr", hdc, "Ptr", info, "UInt", 0, "Ptr*", &bits,
        "Ptr", 0, "UInt", 0, "Ptr")
    catch as err {
        DllCall("gdi32\DeleteDC", "Ptr", hdc, "Ptr")
        throw err
    }
    if !dib || !bits {
        DllCall("gdi32\DeleteDC", "Ptr", hdc, "Ptr")
        throw OSError()
    }
    failure := 0
    try oldBitmap := DllCall("gdi32\SelectObject", "Ptr", hdc, "Ptr", dib, "Ptr")
    catch as err {
        failure := err, oldBitmap := 0
    }
    if oldBitmap = -1 || !oldBitmap {
        if !IsObject(failure)
            failure := OSError()
        try FreeBackdropDib({dc: hdc, dib: dib, bits: bits, w: w, h: h, oldBitmap: oldBitmap, stride: 0})
        throw failure
    }
    return {dc: hdc, dib: dib, bits: bits, w: w, h: h, oldBitmap: oldBitmap,
        stride: (w * (bpp // 8) + 3) & ~3}
}

FreeBackdropDib(dib) {
    if !IsObject(dib)
        return
    ; A handle is taken off the record before its call, so a second pass never deletes one that is
    ; already gone, and it is put back when the call fails, so the next pass tries it again.
    failure := 0
    Fail(err) {
        if !IsObject(failure)
            failure := err
    }
    ; A call that throws counts as a failure and does not stop the releases after it.
    Call(name, args*) {
        try return DllCall(name, args*)
        catch as err {
            Fail(err)
            return 0
        }
    }
    held := 0
    if dib.oldBitmap && dib.dc {
        previous := dib.oldBitmap, dib.oldBitmap := 0
        selected := Call("gdi32\SelectObject", "Ptr", dib.dc, "Ptr", previous, "Ptr")
        if selected = -1 || !selected {
            ; The bitmap is still selected, so it can only go once the DC is gone. It stays on the
            ; record, so a pass that also fails to delete the DC tries the reselect again.
            dib.oldBitmap := previous, Fail(OSError()), held := dib.dib, dib.dib := 0
        }
    }
    if dib.dib {
        handle := dib.dib, dib.dib := 0
        if !Call("gdi32\DeleteObject", "Ptr", handle)
            dib.dib := handle, Fail(OSError())
    }
    if dib.dc {
        handle := dib.dc, dib.dc := 0
        if !Call("gdi32\DeleteDC", "Ptr", handle) {
            dib.dc := handle, Fail(OSError())
            if held
                dib.dib := held, held := 0
        }
    }
    if held && !Call("gdi32\DeleteObject", "Ptr", held)
        dib.dib := held, Fail(OSError())
    if IsObject(failure)
        throw failure
}

FreeBackdrop(store) {
    if !IsObject(store)
        return
    ; Every handle is released even if one release fails, and each field is cleared before its
    ; handle is released so a second call never touches a handle that is already gone.
    store.captured := false, store.w := store.h := 0, store.key := "", store.at := 0
    store.shiftX := store.shiftY := 0
    failure := 0
    Release(name, action) {
        handle := store.%name%, store.%name% := 0
        if !handle
            return
        try action.Call(handle)
        catch as err {
            store.%name% := handle
            if !IsObject(failure)
                failure := err
        }
    }
    Release("image", (handle) => Gp("DisposeImage", "Ptr", handle))
    Release("gradImage", (handle) => Gp("DisposeImage", "Ptr", handle))
    pending := store.HasOwnProp("undisposed") ? store.undisposed : []
    store.undisposed := []
    for image in pending {
        try Gp("DisposeImage", "Ptr", image)
        catch as err {
            store.undisposed.Push(image)
            if !IsObject(failure)
                failure := err
        }
    }
    mask := store.mask, store.mask := 0
    if IsObject(mask) {
        try mask.Dispose()
        catch as err {
            if !IsObject(failure)
                failure := err
        }
    }
    for name in ["small", "big", "sharp", "grad"] {
        ; The gradient image reads the pixels of the gradient surface, so that surface stays
        ; alive until the image has been released.
        if name = "grad" && store.gradImage
            continue
        Release(name, (handle) => FreeBackdropDib(handle))
    }
    if IsObject(failure)
        throw failure
}

; Drops the capture but keeps the surfaces, so the next show captures a fresh backdrop.
BackdropInvalidate(store) {
    if IsObject(store)
        store.captured := false, store.at := 0
}

; One plain copy per pass, and never CAPTUREBLT.
BackdropStretch(dst, srcDc, sx, sy, sw, sh) {
    DllCall("gdi32\SetStretchBltMode", "Ptr", dst.dc, "Int", BackdropStretchMode())
    DllCall("gdi32\SetBrushOrgEx", "Ptr", dst.dc, "Int", 0, "Int", 0, "Ptr", 0)
    return DllCall("gdi32\StretchBlt", "Ptr", dst.dc, "Int", 0, "Int", 0, "Int", dst.w, "Int", dst.h,
        "Ptr", srcDc, "Int", sx, "Int", sy, "Int", sw, "Int", sh, "UInt", BackdropRop())
}

; A GDI+ bitmap whose release failed stays on the store, and every later pass tries it again.
BackdropRetryImages(store) {
    pending := store.HasOwnProp("undisposed") ? store.undisposed : []
    store.undisposed := []
    for image in pending {
        try Gp("DisposeImage", "Ptr", image)
        catch {
            store.undisposed.Push(image)
        }
    }
}

BackdropCapture(store, rect, sourceDC := 0) {
    ; The old sample is not trusted from here on, whatever happens next.
    store.captured := false
    BackdropRetryImages(store)
    w := Round(rect.w), h := Round(rect.h)
    if w < 8 || h < 8 {
        store.captured := false
        return false
    }
    if !IsObject(store.big) || store.w != w || store.h != h {
        FreeBackdrop(store)
        store.small := NewBackdropDib(Max(2, Round(w / 4)), Max(2, Round(h / 4)))
        store.big := NewBackdropDib(w, h)
        ; The edge band of the glass shows the backdrop unblurred, so one plain copy of it is
        ; kept next to the blur.
        store.sharp := NewBackdropDib(w, h)
        store.grad := NewBackdropDib(w, h, 32)
        store.w := w, store.h := h
    }
    screen := sourceDC ? sourceDC : DllCall("user32\GetDC", "Ptr", 0, "Ptr")
    if !screen {
        store.captured := false
        return false
    }
    t0 := t1 := t2 := 0, released := true, failure := 0
    try {
        t0 := QpcMs(), t1 := t0, t2 := t0
        if !DllCall("gdi32\BitBlt", "Ptr", store.sharp.dc, "Int", 0, "Int", 0, "Int", w, "Int", h,
            "Ptr", screen, "Int", Round(rect.x), "Int", Round(rect.y), "UInt", BackdropRop()) {
            store.captured := false
            return false
        }
        if !DllCall("gdi32\GdiFlush") {
            store.captured := false
            return false
        }
        if !BackdropStretch(store.small, store.sharp.dc, 0, 0, w, h) {
            store.captured := false
            return false
        }
        if !DllCall("gdi32\GdiFlush") {
            store.captured := false
            return false
        }
        t1 := QpcMs()
        BlurGlassSample(store.small, store.big)
        t2 := QpcMs()
        ; The GDI+ bitmap is a copy of the DIB, so it is rebuilt on every capture and the DIB stays
        ; allocated for the next one. The new one is stored before the old one is released, so a
        ; failed release cannot take the new one with it.
        image := 0
        Gp("CreateBitmapFromHBITMAP", "Ptr", store.big.dib, "Ptr", 0, "Ptr*", &image)
        previous := store.image, store.image := image
        try {
            if previous
                Gp("DisposeImage", "Ptr", previous)
        } catch as err {
            ; The old bitmap stays on the store and the next capture tries it again.
            store.undisposed.Push(previous)
            throw err
        }
    } catch as err {
        ; A blur or bitmap step that throws leaves the surfaces half written.
        store.captured := false
        failure := err
    } finally {
        if !sourceDC {
            try released := DllCall("user32\ReleaseDC", "Ptr", 0, "Ptr", screen)
            catch {
                released := false
            }
        }
    }
    if IsObject(failure)
        throw failure
    if !released {
        store.captured := false
        return false
    }
    store.downMs := t1 - t0, store.upMs := t2 - t1, store.cost := t2 - t0
    store.serial += 1
    store.captured := true
    return true
}

; Native two-axis diffusion. Retain a wider GDI+ fallback for portable installs.
BlurGlassSample(src, dst) {
    static module := DllCall("LoadLibraryW", "Str", DeckGlassModulePath(), "Ptr")
    static filter := module ? DllCall("GetProcAddress", "Ptr", module, "AStr", "DiffuseGlass", "Ptr") : 0
    if filter && DllCall(filter, "Ptr", src.bits, "Int", src.w, "Int", src.h,
        "Ptr", dst.bits, "Int", dst.w, "Int", dst.h, "Int")
        return
    static guid := Buffer(16, 0)
    if !NumGet(guid, 0, "UInt")
        DllCall("ole32\CLSIDFromString", "WStr", "{633C80A4-1843-482B-9EF2-BE2834C5FDD4}", "Ptr", guid)
    img := fx := g := attr := target := 0, failure := 0
    try {
        Gp("CreateBitmapFromHBITMAP", "Ptr", src.dib, "Ptr", 0, "Ptr*", &img)
        Gp("CreateEffect", "Ptr", guid, "Ptr*", &fx)
        params := Buffer(8, 0)
        NumPut("Float", Min(48.0, Max(9.0, Min(src.w, src.h) * 0.42)), params)
        Gp("SetEffectParameters", "Ptr", fx, "Ptr", params, "UInt", 8)
        Gp("BitmapApplyEffect", "Ptr", img, "Ptr", fx, "Ptr", 0, "Int", 0, "Ptr", 0, "Ptr", 0)
        Gp("CreateBitmapFromScan0", "Int", dst.w, "Int", dst.h, "Int", dst.stride, "Int", 0x21808, "Ptr", dst.bits, "Ptr*", &target)
        Gp("GetImageGraphicsContext", "Ptr", target, "Ptr*", &g)
        Gp("SetInterpolationMode", "Ptr", g, "Int", 3)
        Gp("SetPixelOffsetMode", "Ptr", g, "Int", 4)
        Gp("CreateImageAttributes", "Ptr*", &attr)
        Gp("SetImageAttributesWrapMode", "Ptr", attr, "Int", 3, "UInt", 0, "Int", 0)
        Gp("DrawImageRectRectI", "Ptr", g, "Ptr", img, "Int", 0, "Int", 0, "Int", dst.w, "Int", dst.h,
            "Int", 0, "Int", 0, "Int", src.w, "Int", src.h, "Int", 2, "Ptr", attr, "Ptr", 0, "Ptr", 0)
    } catch as err {
        failure := err
    }
    ; Every handle is released even when an earlier release fails, and the first failure is
    ; the one reported.
    for release in [[attr, "DisposeImageAttributes"], [g, "DeleteGraphics"], [target, "DisposeImage"],
        [fx, "DeleteEffect"], [img, "DisposeImage"]] {
        if !release[1]
            continue
        try Gp(release[2], "Ptr", release[1])
        catch as err {
            if !IsObject(failure)
                failure := err
        }
    }
    if IsObject(failure)
        throw failure
}

; Crop out a collapsed tab or adjacent island. Fall back to the neutral plate on large overlaps.
GlassClearRect(r, x, y, w, h) {
    right := r.x + r.w, bottom := r.y + r.h
    if x >= right || y >= bottom || x+w <= r.x || y+h <= r.y
        return r
    if y+h <= r.y + r.h * 0.35
        return {x:r.x, y:y+h, w:r.w, h:bottom-y-h}
    if y >= bottom - r.h * 0.35
        return {x:r.x, y:r.y, w:r.w, h:y-r.y}
    if x+w <= r.x + r.w * 0.35
        return {x:x+w, y:r.y, w:right-x-w, h:r.h}
    if x >= right - r.w * 0.35
        return {x:r.x, y:r.y, w:x-r.x, h:r.h}
    return 0
}

BackdropRefresh(store, rect, now, sourceDC := 0, excludeHwnd := 0) {
    if !IsObject(store)
        return false
    ; A sample taken for another size stops short of the card that shows it, so a card that
    ; changed its size while it was open drops the old sample instead of painting bare strips.
    askW := Round(rect.w), askH := Round(rect.h)
    if store.captured && store.HasOwnProp("askW") && (store.askW != askW || store.askH != askH)
        BackdropInvalidate(store)
    if store.captured || (!sourceDC && !BackdropLive())
        return false
    ; A failed capture (occluded rect, lost DC) must stay retryable, but the blur is too expensive
    ; to retry on every frame slot, so a failure backs off for a second instead of latching forever.
    if store.at && now - store.at < 1000
        return false
    ; The stamp goes on the way out: BackdropCapture frees the store when the size changed, which
    ; zeroes store.at, so stamping before the attempt would lose the backoff on the first failure.
    requested := {x: rect.x, y: rect.y}
    try {
        if !sourceDC {
            for hwnd in WinGetList("ahk_pid " DllCall("GetCurrentProcessId")) {
                ; A panel that covers its own sample rect would otherwise cut it away entirely and
                ; never capture, so the caller excludes its own window.
                if excludeHwnd && hwnd = excludeHwnd
                    continue
                try WinGetPos(&x, &y, &w, &h, hwnd)
                catch
                    return false
                if w > 0 && h > 0 && !(rect := GlassClearRect(rect, x, y, w, h))
                    return false
            }
        }
        try {
            if !BackdropCapture(store, rect, sourceDC)
                return false
        } catch as err {
            LogDockError(err, "Backdrop")
            return false
        }
        store.key := Round(rect.x) "|" Round(rect.y) "|" Round(rect.w) "|" Round(rect.h)
        store.askW := askW, store.askH := askH
        ; Where the sample sits relative to the rect the caller asked for, when a window of this
        ; process cut a strip off it.
        store.shiftX := Round(rect.x - requested.x), store.shiftY := Round(rect.y - requested.y)
        return true
    } finally {
        store.at := Max(1, now)
    }
}

; Draws the captured backdrop inside `path`, following the fade the panel itself uses.
; `origin` is the position of the image's top-left pixel in the caller's space; a backdrop
; drawn without it is aligned with the bounds.
PaintBackdropImage(g, store, path, x, y, w, h, alpha := 1.0, origin := 0) {
    if !IsObject(store) || !store.image
        return false
    state := 0
    Gp("SaveGraphics", "Ptr", g, "UInt*", &state)
    m := 0
    try {
        ; Resampling the image into bounds that differ from it by a fraction of a pixel
        ; costs several times a plain copy, and a world transform takes the draw off its
        ; fast path as well. The backdrop is blurred, so where the image covers the bounds
        ; its pixels are drawn where they were sampled, clipped by the same path.
        Gp("CreateMatrix", "Ptr*", &m)
        Gp("GetWorldTransform", "Ptr", g, "Ptr", m)
        e := Buffer(24, 0)
        Gp("GetMatrixElements", "Ptr", m, "Ptr", e)
        m11 := NumGet(e, 0, "Float"), m12 := NumGet(e, 4, "Float"), m21 := NumGet(e, 8, "Float")
        m22 := NumGet(e, 12, "Float"), dx := NumGet(e, 16, "Float"), dy := NumGet(e, 20, "Float")
        ax := m11 * x + m21 * y + dx, ay := m12 * x + m22 * y + dy
        bx := m11 * (x + w) + m21 * (y + h) + dx, by := m12 * (x + w) + m22 * (y + h) + dy
        cx := m11 * (x + w) + m21 * y + dx, cy := m12 * (x + w) + m22 * y + dy
        ex := m11 * x + m21 * (y + h) + dx, ey := m12 * x + m22 * (y + h) + dy
        left := Min(ax, bx, cx, ex), top := Min(ay, by, cy, ey)
        right := Max(ax, bx, cx, ex), bottom := Max(ay, by, cy, ey)
        imgW := imgH := 0
        Gp("GetImageWidth", "Ptr", store.image, "UInt*", &imgW)
        Gp("GetImageHeight", "Ptr", store.image, "UInt*", &imgH)
        ox := IsObject(origin) ? m11 * origin.x + m21 * origin.y + dx : left
        oy := IsObject(origin) ? m12 * origin.x + m22 * origin.y + dy : top
        ; A scaled world can leave the origin on a fraction of a pixel; the backdrop is
        ; blurred, so placing it on the whole pixel above costs nothing and keeps the draw a
        ; plain copy.
        ox := Floor(ox + 0.01), oy := Floor(oy + 0.01)
        if ox <= left && oy <= top && ox + imgW >= right && oy + imgH >= bottom {
            Gp("ResetWorldTransform", "Ptr", g)
            clone := 0
            Gp("ClonePath", "Ptr", path, "Ptr*", &clone)
            try {
                Gp("TransformPath", "Ptr", clone, "Ptr", m)
                Gp("SetClipPath", "Ptr", g, "Ptr", clone, "Int", 1)
            } finally Gp("DeletePath", "Ptr", clone)
            GlassImage(g, store.image, ox, oy, imgW, imgH, alpha, true)
        } else {
            Gp("SetClipPath", "Ptr", g, "Ptr", path, "Int", 1)
            GlassImage(g, store.image, x, y, w, h, alpha, true)
        }
    } finally {
        if m
            Gp("DeleteMatrix", "Ptr", m)
        Gp("RestoreGraphics", "Ptr", g, "UInt", state)
    }
    return true
}

; One entry point for every glass panel: the blurred backdrop when the app is live, the neutral
; placeholder in previews and headless runs.
PaintPanelBackdrop(g, frame, path, x, y, w, h, alpha := 1.0, origin := 0) {
    store := frame.HasOwnProp("backdrop") ? frame.backdrop : 0
    if IsObject(store) && store.captured && PaintBackdropImage(g, store, path, x, y, w, h, alpha, origin)
        return true
    PaintGlassPath(g, path, x, y, w, h, BackdropTint(BackdropPlaceholderTop(), alpha), 0, 0,
        BackdropTint(BackdropPlaceholderBot(), alpha))
    return false
}

GlassGradientFunction() {
    static fn := -1
    if fn = -1 {
        fn := 0
        module := DllCall("LoadLibraryW", "Str", DeckGlassModulePath(), "Ptr")
        if module
            fn := DllCall("GetProcAddress", "Ptr", module, "AStr", "GradientGlass", "Ptr")
    }
    return fn
}

; Width of the band between the outline and the full frost, in device pixels. It follows the
; short side, so a thin bar and a tall card fade over the same share of their shape, and the
; edge fade setting widens or narrows it.
GlassBandPx(w, h, scale, fade := 100) {
    short := Min(w, h) / Max(0.25, scale)
    return Max(4.0, Min(44.0, 0.12 * short) * Max(0.25, scale) * Min(1.8, Max(0.4, fade / 100.0)))
}

; Room a card of `w` by `h` device pixels keeps between its outline and its content, so the
; content sits on the full frost instead of the fade band. The band widens with the outline and
; the outline grows by this room, so the room is where band(card + 2 * room) meets room.
GlassContentInset(w, h, scale, fade) {
    f := Min(1.8, Max(0.4, fade / 100.0)), s := Max(0.25, scale)
    room := (0.12 * f * Min(w, h) + 2) / Max(0.05, 1 - 0.24 * f)
    if 0.12 * (Min(w, h) + 2 * room) / s >= 44
        room := 44 * s * f + 2
    return Round(room)
}

; Borderless glass: nothing at the outline, the full frost one band inside it, a smooth falloff
; in between, and no rim anywhere. The outline is rasterized once as a coverage mask and the
; native compositor fades blur and tint along the distance to that mask, so any outline works,
; the wavy capsule included. `path` and `origin` (the backdrop image's top-left pixel) are in the
; caller's space. Returns false when there is no backdrop or no compositor, so the caller can
; fall back to the flat tint.
PaintGradientGlass(g, frame, path, x, y, w, h, opts) {
    store := frame.HasOwnProp("backdrop") ? frame.backdrop : 0
    fn := GlassGradientFunction()
    if !fn || !IsObject(store) || !store.captured || !IsObject(store.sharp)
        return false
    origin := opts.HasOwnProp("origin") && IsObject(opts.origin) ? opts.origin : {x: x, y: y}
    m := 0
    Gp("CreateMatrix", "Ptr*", &m)
    try {
        Gp("GetWorldTransform", "Ptr", g, "Ptr", m)
        e := Buffer(24, 0)
        Gp("GetMatrixElements", "Ptr", m, "Ptr", e)
        m11 := NumGet(e, 0, "Float"), m12 := NumGet(e, 4, "Float"), m21 := NumGet(e, 8, "Float")
        m22 := NumGet(e, 12, "Float"), dx := NumGet(e, 16, "Float"), dy := NumGet(e, 20, "Float")
    } finally Gp("DeleteMatrix", "Ptr", m)
    ax := m11 * x + m21 * y + dx, ay := m12 * x + m22 * y + dy
    bx := m11 * (x + w) + m21 * y + dx, by := m12 * (x + w) + m22 * y + dy
    cx := m11 * x + m21 * (y + h) + dx, cy := m12 * x + m22 * (y + h) + dy
    ex := m11 * (x + w) + m21 * (y + h) + dx, ey := m12 * (x + w) + m22 * (y + h) + dy
    left := Min(ax, bx, cx, ex), top := Min(ay, by, cy, ey)
    right := Max(ax, bx, cx, ex), bottom := Max(ay, by, cy, ey)
    ; The backdrop is drawn on whole pixels, so the mask and the composited glass use the same grid.
    ox := Floor(m11 * origin.x + m21 * origin.y + dx + 0.01) + store.shiftX
    oy := Floor(m12 * origin.x + m22 * origin.y + dy + 0.01) + store.shiftY
    ; One pixel of clear backdrop around the outline: the distance to the outline is measured
    ; inside the composed region, so the region has to contain the outside of the shape.
    sx := Max(0, Floor(left - ox) - 1), sy := Max(0, Floor(top - oy) - 1)
    sw := Min(store.w, Ceil(right - ox) + 1) - sx, sh := Min(store.h, Ceil(bottom - oy) + 1) - sy
    if sw < 3 || sh < 3
        return false
    if !IsObject(store.mask)
        store.mask := LayeredSurface()
    mask := store.mask
    mask.Ensure(store.w, store.h)
    mg := mask.graphics
    Gp("ResetWorldTransform", "Ptr", mg)
    Gp("ResetClip", "Ptr", mg)
    mask.ClearRect(store.w, store.h)
    ; A sample cropped by a window of this process leaves the outline touching the edge of the
    ; store. The outermost pixels on that side are cleared so the glass still fades out there.
    clipL := Floor(left - ox) < 1 ? 1 : 0, clipT := Floor(top - oy) < 1 ? 1 : 0
    clipR := Ceil(right - ox) > store.w - 1 ? 1 : 0, clipB := Ceil(bottom - oy) > store.h - 1 ? 1 : 0
    if clipL || clipT || clipR || clipB
        Gp("SetClipRectI", "Ptr", mg, "Int", clipL, "Int", clipT, "Int", store.w - clipL - clipR,
            "Int", store.h - clipT - clipB, "Int", 0)
    Gp("SetSmoothingMode", "Ptr", mg, "Int", 4)
    Gp("SetPixelOffsetMode", "Ptr", mg, "Int", 4)
    mm := 0, brush := 0
    try {
        Gp("CreateMatrix2", "Float", m11, "Float", m12, "Float", m21, "Float", m22,
            "Float", dx - ox, "Float", dy - oy, "Ptr*", &mm)
        Gp("SetWorldTransform", "Ptr", mg, "Ptr", mm)
        Gp("CreateSolidFill", "UInt", 0xFFFFFFFF, "Ptr*", &brush)
        Gp("FillPath", "Ptr", mg, "Ptr", brush, "Ptr", path)
    } finally {
        if brush
            Gp("DeleteBrush", "Ptr", brush)
        if mm
            Gp("DeleteMatrix", "Ptr", mm)
    }
    Gp("Flush", "Ptr", mg, "Int", 1)
    Gp("ResetClip", "Ptr", mg)
    if !store.gradImage {
        image := 0
        Gp("CreateBitmapFromScan0", "Int", store.w, "Int", store.h, "Int", store.w * 4,
            "Int", 0x000E200B, "Ptr", store.grad.bits, "Ptr*", &image)
        store.gradImage := image
    }
    ; Outside the outline the mask is empty and the compositor writes zero, so the glass can be
    ; copied over the outline's box without clipping.
    core := Min(1.0, Max(0.0, opts.HasOwnProp("core") ? opts.core : 0.985))
    core *= Min(1.0, Max(0.0, opts.HasOwnProp("alpha") ? opts.alpha : 1.0))
    tint := Min(1.0, Max(0.0, opts.HasOwnProp("tint") ? opts.tint : 0.7))
    band := Max(1.0, opts.HasOwnProp("band") ? opts.band
        : GlassBandPx(right - left, bottom - top, Sqrt(Abs(m11 * m22 - m12 * m21))))
    ; The frost arrives together with the opacity. A sharp sample in the band left the content
    ; behind the glass readable as a faint copy; blurring it as the glass appears melts it into
    ; the desktop before the band can show it.
    blurBias := Min(4.0, Max(0.05, opts.HasOwnProp("blurBias") ? opts.blurBias : 1.0))
    t0 := FrameLogOn() ? QpcMs() : 0
    ok := DllCall(fn, "Ptr", store.sharp.bits + sy * store.sharp.stride + sx * 3, "Int", store.sharp.stride,
        "Ptr", store.big.bits + sy * store.big.stride + sx * 3, "Int", store.big.stride,
        "Ptr", mask.bits + (sy * store.w + sx) * 4, "Int", store.w,
        "Ptr", store.grad.bits + (sy * store.w + sx) * 4, "Int", store.w,
        "Int", sw, "Int", sh, "Float", band, "Float", blurBias, "Float", core, "Float", tint,
        "UInt", opts.HasOwnProp("top") ? opts.top : 0x1A1E27, "UInt", opts.HasOwnProp("bot") ? opts.bot : 0x0C1018,
        "Int")
    ProfEnd("gradientGlass", t0)
    if !ok
        return false
    state := 0
    Gp("SaveGraphics", "Ptr", g, "UInt*", &state)
    try {
        Gp("ResetWorldTransform", "Ptr", g)
        Gp("SetInterpolationMode", "Ptr", g, "Int", 3)
        Gp("SetPixelOffsetMode", "Ptr", g, "Int", 4)
        Gp("DrawImageRectRect", "Ptr", g, "Ptr", store.gradImage,
            "Float", ox + sx, "Float", oy + sy, "Float", sw, "Float", sh,
            "Float", sx, "Float", sy, "Float", sw, "Float", sh, "Int", 2, "Ptr", 0, "Ptr", 0, "Ptr", 0)
    } finally Gp("RestoreGraphics", "Ptr", g, "UInt", state)
    return true
}


PaintCollapsedPill(frame, g) {
    S(px) => Max(1, Round(px * frame.scale))
    r := frame.rect
    edge := frame.HasOwnProp("edge") ? frame.edge : (r.vertical ? "left" : "top")
    depth := SurfaceDepthMode(frame)
    luma := frame.HasOwnProp("backdropLuma") ? frame.backdropLuma : 0.2
    detached := frame.HasOwnProp("detached") ? frame.detached : false
    hasTelemetry := frame.HasOwnProp("hasTelemetry") && frame.hasTelemetry
    theme := ComputeBackdropTheme(luma)
    innerR := Min(r.w, r.h) * (detached ? 0.5 : 0.78)
    outerR := detached ? Min(r.w, r.h) * 0.5 : 0.0
    top := hasTelemetry ? theme.telTop : frame.sticky ? 0xE23B82F6 : theme.fillTop
    bottom := hasTelemetry ? theme.telBot : frame.sticky ? 0xEC2563EB : theme.fillBot
    if depth {
        top := LerpArgb(top, 0xFFFFFFFF, 0.1), bottom := LerpArgb(bottom, 0xFF000000, 0.3)
    }
    if !frame.HasOwnProp("contentOnly") || !frame.contentOnly
        PaintPillGlass(g, frame, r.w, r.h, edge, innerR, outerR, top, bottom, hasTelemetry, theme, depth,
            frame.HasOwnProp("glassOrigin") ? frame.glassOrigin : 0)
    fade := frame.HasOwnProp("glassAlpha") ? frame.glassAlpha : 1.0
    if !hasTelemetry {
        thin := Max(1.0, 1.5 * frame.scale)
        bw := r.vertical ? thin : r.w * 0.42, bh := r.vertical ? r.h * 0.42 : thin
        GlassShape(g, (r.w - bw) / 2, (r.h - bh) / 2, bw, bh, thin / 2,
            ScaleArgbAlpha(theme.coreAccent, frame.HasOwnProp("glassAlpha") ? frame.glassAlpha : 1.0))
        return
    }
    ctx := frame.context, q := frame.quota
    long := r.vertical ? r.h : r.w
    cross := r.vertical ? r.w : r.h
    pad := S(3.5), gap := S(5)
    thickness := Max(1, cross - 2 * Min(S(2.5), (cross - 1) // 2))
    crossStart := (cross - thickness) / 2
    if !detached
        crossStart += (edge = "left" || edge = "top" ? 0.5 : -0.5) * frame.scale
    span := Max(2, long - 2 * pad - gap)
    first := Round(span * 0.48)
    PaintPillMeter(g, r.vertical, pad, crossStart, first, thickness,
        ctx.ok ? Max(8, ctx.pct) : 0, ScaleArgbAlpha(ContextColor(ctx.tier), fade), -1, depth, fade)
    PaintPillMeter(g, r.vertical, pad + first + gap, crossStart, span - first, thickness,
        q && q.ok ? Max(8, q.pct) : 0, ScaleArgbAlpha(RingColor(1, q && q.ok ? q.pct : 0), fade),
        QuotaTimePct(q), depth, fade)
}

; The pill's glass is composed for the rect the pill has on screen right now, so the
; wallpaper behind it stays put while the pill breathes. The origin is where the backdrop sample
; sits relative to the pill.
PaintPillGlass(g, frame, w, h, edge, innerR, outerR, top, bottom, hasTelemetry, theme, depth, origin := 0) {
    fade := frame.HasOwnProp("edgeFade") ? frame.edgeFade : 100
    ; A pill on a light backdrop is light glass, on a dark one it is dark glass.
    if frame.HasOwnProp("sticky") && frame.sticky && !hasTelemetry
        glassTop := depth ? 0x5B98F8 : 0x3B82F6, glassBot := depth ? 0x1B48B8 : 0x2563EB
    else if theme.isLight
        glassTop := depth ? 0xF2F7FD : 0xE8F0FA, glassBot := depth ? 0xA9B9CD : 0xBCCAD9
    else
        glassTop := depth ? 0x28303E : 0x1B202C, glassBot := depth ? 0x0B0E14 : 0x12151E
    pillPath := CreateRoundedRectPath(1, 1, w - 2, h - 2, EdgeTabRadii(edge, innerR, outerR))
    try {
        if !PaintGradientGlass(g, frame, pillPath, 1, 1, w - 2, h - 2,
            {alpha: frame.HasOwnProp("glassAlpha") ? frame.glassAlpha : 1.0,
            tint: GlassCoreTint(GlassTintPct) * (theme.isLight ? 0.85 : 1.0), top: glassTop, bot: glassBot,
            origin: IsObject(origin) ? origin : {x: 0, y: 0}, band: GlassBandPx(w, h, frame.scale, fade)}) {
            fade := frame.HasOwnProp("glassAlpha") ? frame.glassAlpha : 1.0
        top := ScaleArgbAlpha(top, fade), bottom := ScaleArgbAlpha(bottom, fade)
        GlassEdgeTab(g, 1, 1, w - 2, h - 2, edge, innerR, outerR, top,
                ScaleArgbAlpha(hasTelemetry ? theme.telOuterRim : theme.outerRim, 0.5 * fade), Max(1.0, frame.scale * 0.7), bottom)
        GlassEdgeTab(g, 2, 2, w - 4, h - 4, edge, Max(0, innerR - 1), Max(0, outerR - 1),
            0, ScaleArgbAlpha(hasTelemetry ? theme.telInnerRim : theme.innerRim, 0.35 * fade), Max(0.9, frame.scale * 0.55))
        }
    } finally Gp("DeletePath", "Ptr", pillPath)
}

; One collapsed pill frame: the glass for the rect on screen now, then the meters.
PaintCollapsedPillLayer(layer, g) {
    pf := layer.frame.Clone()
    pf.rect := layer.rect
    pf.glassOrigin := {x: layer.storeRect.x - layer.rect.x, y: layer.storeRect.y - layer.rect.y}
    PaintCollapsedPill(pf, g)
}

PaintPillMeter(g, vertical, start, cross, length, thickness, pct, color, timePct := -1, depth := 0, fade := 1.0) {
    Bar(offset, span, fill) => GlassShape(g, vertical ? cross : start + offset, vertical ? start + offset : cross,
        vertical ? thickness : span, vertical ? span : thickness, Min(thickness, span) / 2, fill)
    sc := SurfaceDepthMode(depth)
    tx := vertical ? cross : start, ty := vertical ? start : cross
    tw := vertical ? thickness : length, th := vertical ? length : thickness
    PaintRecessedGroove(g, tx, ty, tw, th, Min(thickness, length) / 2, ScaleArgbAlpha(0x28FFFFFF, fade),
        Max(1.0, thickness / 4.0), sc, fade)
    if pct > 0 {
        span := length * Min(100, pct) / 100
        Bar(0, span, color)
        if span >= 3 && thickness >= 3 {
            sheenA := sc ? 0x52 : 0x34
            if vertical
                GlassShape(g, cross + 0.4, start + 0.5, Max(1.0, thickness * 0.4), Max(1.0, span - 1.0),
                    Min(thickness * 0.2, (span - 1.0) / 2), (Round(sheenA * fade) << 24) | 0xFFFFFF)
            else
                GlassShape(g, start + 0.5, cross + 0.4, Max(1.0, span - 1.0), Max(1.0, thickness * 0.4),
                    Min(span - 1.0, thickness * 0.4) / 2, (Round(sheenA * fade) << 24) | 0xFFFFFF)
        }
    }
    if timePct >= 0 {
        pip := Min(thickness / 2, length)
        Bar((length - pip) * Min(100, timePct) / 100, pip, ScaleArgbAlpha(0xC0FFFFFF, fade))
    }
}

PaintIslandShell(frame, g, palette) {
    r := frame.rect, depth := SurfaceDepthMode(frame)
    radius := Round(24 * frame.scale)
    shellPath := CreateRoundedRectPath(1, 1, r.w - 2, r.h - 2, radius)
    try {
        fade := frame.HasOwnProp("edgeFade") ? frame.edgeFade : 100
        if !PaintGradientGlass(g, frame, shellPath, 1, 1, r.w - 2, r.h - 2,
            {tint: GlassCoreTint(GlassTintPct) * 0.9, top: depth ? 0x22252D : 0x16171B, bot: depth ? 0x0B0C0F : 0x131418, origin: {x: 0, y: 0},
            band: GlassBandPx(r.w, r.h, frame.scale, fade)}) {
            PaintPanelBackdrop(g, frame, shellPath, 1, 1, r.w - 2, r.h - 2)
            PaintGlassPath(g, shellPath, 1, 1, r.w - 2, r.h - 2,
                BackdropTint(depth ? 0xDF22252D : 0xDF16171B, 0.55 * GlassTintGain()), 0, 1,
                BackdropTint(depth ? 0xEA0C0D10 : 0xEA101114, 0.55 * GlassTintGain()))
        }
    } finally Gp("DeletePath", "Ptr", shellPath)
}

PaintMemoryIsland(frame, g) {
    S(px) => Round(px * frame.scale)
    r := frame.rect, depth := SurfaceDepthMode(frame), state := MemoryStatusState(frame.memory)
    PaintIslandShell(frame, g, SurfaceGlowPalette("memory", state.key))
    size := S(42), x := (r.w - size) // 2, y := (r.h - size - S(16)) // 2
    if frame.HasOwnProp("icon") && frame.icon
        GlassImage(g, frame.icon, x, y, size, size)
    else
        GlassShape(g, x + S(5), y + S(5), S(32), S(32), S(9), 0x524F46E5, 0xDFB4C6FF, S(2))
    hasCoach := frame.memory.HasOwnProp("coach") && frame.memory.coach.ok
    if hasCoach {
        PaintSculptedDot(g, r.w / 2 - S(22), r.h - S(17), S(2.8), state.color, frame.scale, depth)
        GlassText(g, "MEM", r.w / 2 - S(16), r.h - S(25), S(32), S(16), S(9.5), 1, 0xFFE2E8F0, 1)
        PaintSculptedDot(g, r.w / 2 + S(22), r.h - S(17), S(2.8), CoachStatusState(frame.memory.coach).color, frame.scale, depth)
    } else {
        PaintSculptedDot(g, r.w / 2 - S(17), r.h - S(17), S(3), state.color, frame.scale, depth)
        GlassText(g, "MEM", r.w / 2 - S(11), r.h - S(25), S(34), S(16), S(10), 1, 0xFFE2E8F0, 1)
    }
    if state.badgeText != "" {
        w := S(Min(48, 13 + 7 * StrLen(state.badgeText))), x := r.w - w - S(8)
        PaintRaisedPill(g, x, S(8), w, S(18), S(9), state.pillFill, 0xF5191C26, state.pillEdge, frame.scale, depth)
        GlassText(g, state.badgeText, x, S(8), w, S(18), S(10), 1, 0xFFFFFFFF, 1)
    }
}

MemoryAuthorColor(name) {
    key := StrLower(Trim(TelemetryUiText(name, "")))
    if key = "antigravity"
        return 0xFFFBBF24
    if key = "codex"
        return 0xFF34D399
    if key = "qoder cn" || key = "qoder"
        return 0xFF38BDF8
    return 0xFFA78BFA
}

MemoryAgentStatusColor(status) {
    key := StrLower(Trim(status))
    if key = "ok" || key = "synced" || key = "online"
        return 0xFF34D399
    if key = "attention" || key = "warn" || key = "warning" || key = "stale" || key = "studying"
        return 0xFFFBBF24
    if key = "failed" || key = "error"
        return 0xFFF87171
    return 0xFF94A3B8
}

; One count with a bar that shows its share of the largest count.
PaintMemoryStatTile(g, x, y, w, value, label, color, frac, scale) {
    S(px) => Max(1, Round(px * scale))
    valueSize := Min(S(18), S(18) * (w - S(4)) / Max(1, GlassTextWidth(g, value, S(18), 1)))
    GlassText(g, value, x, y, w, S(24), valueSize, 1, 0xFFF4F8FD, 1)
    GlassText(g, label, x, y + S(25), w, S(13), S(8.5), 0, 0xFF94A3B8, 1)
    GlassShape(g, x, y + S(43), w, S(3), S(1.5), 0x2EFFFFFF)
    fill := Round(w * Min(1.0, Max(0.0, frac)))
    if fill > S(2)
        GlassShape(g, x, y + S(43), fill, S(3), S(1.5), color)
}

PaintMemoryPopover(frame, g) {
    S(px) => Round(px * frame.scale)
    mem := frame.memoryDetail, state := MemoryStatusState(mem), depth := SurfaceDepthMode(frame)
    muted := 0xFF94A3B8, light := 0xFFCBD5E1
    ; The state of the hub: one line and a dot at the top right.
    GlassText(g, state.label, S(14), S(6), S(280), S(18), S(10.5), 1, state.color, 2)
    PaintSculptedDot(g, S(303), S(15), S(3), state.color, frame.scale, depth)
    stats := [["pending", "Waiting", 0xFFFBBF24], ["running", "In progress", 0xFF38BDF8],
        ["handoffs", "Handoffs", 0xFF34D399], ["projects", "Projects", 0xFFA78BFA]]
    largest := 1
    for stat in stats
        largest := Max(largest, mem.%stat[1]%)
    for stat in stats {
        x := S(14 + (A_Index - 1) * 73)
        PaintMemoryStatTile(g, x, S(28), S(66), String(mem.%stat[1]%), stat[2], stat[3],
            mem.%stat[1]% / largest, frame.scale)
    }
    ; The latest handoff: who wrote it, what it is, what comes next.
    author := GlassTextFit(g, TelemetryUiText(mem.latestAuthor, "Unknown"), S(9.5), 1, S(120))
    authorColor := MemoryAuthorColor(author)
    authorW := Ceil(GlassTextWidth(g, author, S(9.5), 1)) + S(20)
    GlassShape(g, S(14), S(86), authorW, S(17), S(8.5), (0x30 << 24) | (authorColor & 0xFFFFFF))
    PaintSculptedDot(g, S(23), S(94.5), S(2.6), authorColor, frame.scale, depth)
    GlassText(g, author, S(28), S(86), authorW - S(15), S(17), S(9.5), 1, authorColor)
    GlassText(g, GlassTextFit(g, MemoryCacheText(mem.latestTitle, "No pending handoffs", 120), S(12), 1, S(288)),
        S(14), S(108), S(288), S(20), S(12), 1, 0xFFFFFFFF)
    if mem.latestNext != ""
        GlassText(g, GlassTextFit(g, "›  " MemoryCacheText(mem.latestNext, "", 120), S(10.5), 0, S(288)),
            S(14), S(128), S(288), S(15), S(10.5), 0, light)
    if MemoryHasDispatch(mem) {
        dispatch := "Dispatch · " TelemetryUiText(mem.latestJobTarget, "--") " · " TelemetryUiText(mem.latestJobStatus, "--")
            . " — " MemoryCacheText(mem.latestJobTitle, "", 120)
        PaintSculptedDot(g, S(17), S(153), S(2.4), state.color, frame.scale, depth)
        GlassText(g, GlassTextFit(g, dispatch, S(9.5), 0, S(279)), S(23), S(145), S(279), S(16), S(9.5), 0, state.color)
    }
    footer := frame.HasOwnProp("full") ? frame.full.h : frame.rect.h
    if mem.HasOwnProp("coach") && mem.coach.ok {
        coach := mem.coach, cState := CoachStatusState(coach)
        top := MemoryHasDispatch(mem) ? 166 : 146
        ; A ring shows how far through its stages the coach is; the bar shows the playbook length.
        stageFrac := coach.stageTotal > 0 ? Min(1.0, coach.stage / coach.stageTotal) : 0
        cx := S(33), cy := S(top + 32), r := S(17)
        GlassEllipseArc(g, cx, cy, r, r, S(4), -90, 360, 0x30FFFFFF, 0)
        GlassEllipseArc(g, cx, cy, r, r, S(4), -90, 360 * stageFrac, 0, cState.color)
        GlassText(g, coach.stage "/" coach.stageTotal, cx - S(17), cy - S(8), S(34), S(16), S(9.5), 1, 0xFFFFFFFF, 1)
        PaintSculptedDot(g, cx, cy + S(11), S(1.8), cState.color, frame.scale, depth)
        GlassText(g, GlassTextFit(g, "Playbook v" TelemetryUiText(coach.version, "--"), S(11), 1, S(150)),
            S(60), S(top + 8), S(150), S(18), S(11), 1, 0xFFFFFFFF)
        GlassText(g, cState.label, S(212), S(top + 8), S(90), S(18), S(10), 1, cState.color, 2)
        textFrac := coach.maxChars > 0 ? Min(1.0, coach.chars / coach.maxChars) : 0
        GlassShape(g, S(60), S(top + 30), S(242), S(3), S(1.5), 0x2EFFFFFF)
        if textFrac > 0.01
            GlassShape(g, S(60), S(top + 30), Max(S(3), Round(S(242) * textFrac)), S(3), S(1.5), cState.color)
        GlassText(g, coach.chars " / " coach.maxChars " chars", S(60), S(top + 36), S(242), S(14), S(9), 0, muted)
        ; One pill per agent, coloured by the state it reported. The row stops short of the drafts
        ; badge, or of the panel edge when there is none.
        badge := "", badgeW := 0
        if coach.staging > 0 {
            badge := coach.staging " draft" (coach.staging = 1 ? "" : "s")
            badgeW := Max(S(40), Ceil(GlassTextWidth(g, badge, S(8.5), 1)) + S(12))
        }
        rowRight := badgeW ? S(302) - badgeW - S(6) : S(302)
        x := S(14)
        for part in StrSplit(TelemetryUiText(coach.agentsLine, ""), "|") {
            entry := Trim(part)
            if entry = ""
                continue
            colon := InStr(entry, ":")
            name := colon ? Trim(SubStr(entry, 1, colon - 1)) : entry
            status := colon ? Trim(SubStr(entry, colon + 1)) : ""
            color := MemoryAgentStatusColor(status)
            pillW := Ceil(GlassTextWidth(g, name, S(8.5), 1)) + S(16)
            if x + pillW > rowRight
                break
            GlassShape(g, x, S(top + 58), pillW, S(15), S(7.5), (0x26 << 24) | (color & 0xFFFFFF))
            PaintSculptedDot(g, x + S(6), S(top + 65.5), S(2.2), color, frame.scale, depth)
            GlassText(g, name, x + S(10), S(top + 58), pillW - S(12), S(15), S(8.5), 1, color)
            x += pillW + S(6)
        }
        if badgeW {
            badgeX := S(302) - badgeW
            GlassShape(g, badgeX, S(top + 58), badgeW, S(15), S(7.5), (0x30 << 24) | 0xFBBF24)
            GlassText(g, badge, badgeX, S(top + 58), badgeW, S(15), S(8.5), 1, 0xFFFBBF24, 1)
        }
        noteColor := cState.key = "attention" || cState.key = "studying" ? cState.color : muted
        GlassText(g, GlassTextFit(g, TelemetryUiText(coach.note, coach.exemplars " exemplars"), S(9.5), 0, S(288)),
            S(14), S(top + 78), S(288), S(16), S(9.5), 0, noteColor)
    }
    GlassText(g, TelemetryUiText(mem.updatedAt, "--"), S(14), footer - S(21), S(200), S(16), S(9), 0, muted)
    GlassText(g, "Open ›", S(226), footer - S(21), S(76), S(16), S(9.5), 1, light, 2)
}

RenderGlassPreviewCrops(outDir, png) {
    crops := [
        ["ag-extract-2", "quota-extracted", 253, 244, 168, 174],
        ["ag-rest", "quota-two-layer", 131, 257, 178, 154],
        ["codex-rest", "quota-rest", 124, 144, 176, 162],
        ["dock-hover-1", "dock-capsule-rim", 42, 124, 187, 107],
        ["popover-glow-200", "popover-rim", 0, 0, 115, 87]]
    for mode in ["r5-thin", "r5-clip", "r5-both"]
        crops.Push(["border-" mode, "border-" mode, 0, 0, 202, 122])
    for spec in crops {
        source := bmp := 0
        Gp("CreateBitmapFromFile", "WStr", outDir "\" spec[1] ".png", "Ptr*", &source)
        try {
            bmp := RenderToCachedBitmap(4 * spec[5], 4 * spec[6], PaintPreviewCrop.Bind(source, spec))
            Gp("SaveImageToFile", "Ptr", bmp, "WStr", outDir "\" spec[2] "-4x.png", "Ptr", png, "Ptr", 0)
        } finally {
            DisposeCachedBitmap(&bmp)
            DisposeCachedBitmap(&source)
        }
    }
}

PaintPreviewCrop(source, spec, g) {
    Gp("SetInterpolationMode", "Ptr", g, "Int", 5)
    Gp("SetPixelOffsetMode", "Ptr", g, "Int", 4)
    Gp("DrawImageRectRectI", "Ptr", g, "Ptr", source, "Int", 0, "Int", 0, "Int", 4 * spec[5], "Int", 4 * spec[6],
        "Int", spec[3], "Int", spec[4], "Int", spec[5], "Int", spec[6], "Int", 2, "Ptr", 0, "Ptr", 0, "Ptr", 0)
}

QpcMs() {
    static freq := 0
    if !freq
        DllCall("kernel32\QueryPerformanceFrequency", "Int64*", &freq)
    t := 0
    DllCall("kernel32\QueryPerformanceCounter", "Int64*", &t)
    return t / freq * 1000.0
}

DockLiveFrameKey(contentKey, now, timeKey, inside, pointerX, pointerY) {
    if inside
        return contentKey "|pointer|" pointerX "|" pointerY (timeKey != "" ? "|" timeKey : "")
    return contentKey "|time|" (timeKey != "" ? timeKey : Round(now / 50))
}

; Quantised so an idle dock does not repaint the capsule on every frame slot. Magnification is not
; an exemption: a pointer resting on a magnified dock still breathes, on a coarser bucket because
; the magnified canvas costs several times a plain capsule paint.
DockBreathTimeKey(settled, magnified, indActive, now, fade, settingsAnim, prev) {
    if !settled || indActive
        return ""
    if !settingsAnim || prev = ""
        return Round(now / (magnified ? 150 : 100)) "|" fade
    return prev
}

; The Codex popover runs on the route clock, but a deck that is still entering, hovering or lifting
; a petal must not be throttled down to the settled glint bucket.
PopoverRouteGap(routeAnim, deckActive, mixMoving) {
    return routeAnim || deckActive || mixMoving ? 30 : 100
}

PaintContextIsland(frame, g) {
    S(px) => Round(px * frame.scale)
    r := frame.rect, ctx := frame.context, q := frame.quota
    depth := SurfaceDepthMode(frame)
    tier := ctx.ok ? ctx.tier : 0
    color := ContextColor(tier)
    pct := ctx.ok ? ctx.pct "%" : "--"
    model := ctx.ok ? (ctx.hasTokens ? TelemetryUiText(ctx.short) (r.vertical ? " / " : "/") TelemetryUiText(ctx.windowShort) : TelemetryUiText(ctx.model, "Active Session")) : "No session"
    quota := q && q.ok ? TelemetryUiText(q.short) : "--"
    PaintIslandShell(frame, g, SurfaceGlowPalette("context", tier))
    if r.vertical {
        PaintSculptedDot(g, S(15), S(18), S(3), color, frame.scale, depth)
        GlassText(g, "CTX", S(22), S(10), S(31), S(16), S(9.5), 1, 0xFF94A3B8)
        GlassText(g, frame.badge, S(54), S(10), S(26), S(16), S(9.5), 1, 0xFFCBD5E1, 2)
        GlassText(g, pct, S(8), S(26), S(76), S(24), S(18.5), 1, tier >= 1 ? color : 0xFFFFFFFF, 1)
        GlassText(g, model, S(7), S(50), S(78), S(15), S(9.5), 0, 0xFFCBD5E1, 1)
        PaintEtchedDivider(g, S(14), S(81), S(64), frame.scale, depth)
        meterW := S(68), ctxY := S(68), ctxH := S(5), quotaY := S(105), rowY := S(87)
    } else {
        PaintSculptedDot(g, S(15), S(16), S(3), color, frame.scale, depth)
        GlassText(g, "CTX " Chr(183) " " frame.badge, S(22), S(8), S(53), S(16), S(9.5), 1, 0xFF94A3B8)
        GlassText(g, model, S(75), S(8), S(53), S(16), S(9.5), 0, 0xFFCBD5E1, 2)
        GlassText(g, pct, S(12), S(27), S(55), S(21), S(17), 1, tier >= 1 ? color : 0xFFFFFFFF)
        GlassText(g, ctx.ok ? ContextTierLabel(tier) : "--", S(67), S(27), S(61), S(21), S(9.5), 1, color, 2)
        meterW := S(116), ctxY := S(50), ctxH := S(4.5), quotaY := S(75), rowY := S(60)
    }
    GlassText(g, "Quota", S(12), rowY, meterW / 2, S(15), S(9.5), 0, 0xFF94A3B8)
    GlassText(g, quota, S(12) + meterW / 2, rowY, meterW / 2, S(15), S(9.5), 1, 0xFFFFFFFF, 2)
    QuotaMeter(g, S(12), ctxY, meterW, ctxH, ctx.ok ? ctx.pct : 0, 0x28FFFFFF, color, depth)
    quotaPct := q && q.ok ? q.pct : 0
    linePct := q && q.ok && q.lines.Length ? q.lines[1].pct : quotaPct
    QuotaMeter(g, S(12), quotaY, meterW, S(r.vertical ? 4 : 3.5), linePct,
        0x28FFFFFF, RingColor(1, quotaPct), depth)
}

PaintContextPopover(frame, g) {
    S(px) => Round(px * frame.scale)
    ctx := frame.contextDetail, q := frame.quota, full := frame.full
    depth := SurfaceDepthMode(frame)
    color := ContextColor(ctx.tier)
    tier := ctx.ok ? (ctx.tier >= 2 ? "Run /compact" : ContextTierLabel(ctx.tier)) : "--"
    GlassText(g, frame.name " " Chr(183) " Context", S(14), S(7), S(178), S(24), S(13), 1, 0xFFFFFFFF)
    GlassText(g, tier, S(193), S(7), S(109), S(24), S(11), 1, color, 2)
    model := ctx.ok ? (TelemetryUiText(ctx.model, "Active Session")) : "No session"
    value := ctx.ok ? (ctx.hasTokens ? TelemetryUiText(ctx.short) " / " TelemetryUiText(ctx.windowShort) " " Chr(183) " " : "") ctx.pct "%" : "--"
    GlassText(g, model, S(14), S(41), S(144), S(20), S(11.5), 0, 0xFFCBD5E1)
    GlassText(g, value, S(158), S(41), S(144), S(20), S(12), 1, 0xFFFFFFFF, 2)
    QuotaMeter(g, S(14), S(67), S(288), S(5), ctx.ok ? ctx.pct : 0, 0x28FFFFFF, color, depth)
    alert := ctx.ok && ctx.tier >= 1
    GlassText(g, ctx.ok ? TelemetryUiText(ctx.detail) : "Context telemetry unavailable", S(14), S(80), S(alert ? 192 : 288),
        S(27), S(10.5), 0, 0xFFCBD5E1)
    if alert
        GlassText(g, "Run /compact", S(206), S(80), S(96), S(27), S(10.5), 1, color, 2)
    hasTime := false
    if q && q.ok {
        for idx, row in q.lines {
            if idx > 2
                break
            y := S(119 + (idx - 1) * 50)
            GlassText(g, TelemetryUiText(row.label), S(14), y, S(186), S(18), S(11.5), 1, 0xFFF1F5F9)
            GlassText(g, TelemetryUiText(row.value), S(202), y, S(100), S(18), S(11.5), 1, 0xFFFFFFFF, 2)
            QuotaMeter(g, S(14), y + S(20), S(288), S(4), row.pct, 0x28FFFFFF, RingColor(idx, row.pct), depth)
            meta := TelemetryUiText(row.reset) != "" ? TelemetryUiText(row.reset) : "No reset cycle"
            if row.timePct >= 0 {
                hasTime := true
                pace := PaceInfo(row.pct, row.timePct)
                meta := (TelemetryUiText(row.reset) != "" ? TelemetryUiText(row.reset) " " Chr(183) " " : "") "Time " Round(row.timePct) "%"
                GlassText(g, pace.text, S(236), y + S(27), S(66), S(16), S(10.5), 1, pace.color, 2)
            }
            GlassText(g, meta, S(14), y + S(27), S(220), S(16), S(10.5), 0, 0xFFCBD5E1)
        }
    }
    y := full.h - S(24)
    updated := TelemetryUiText(ctx.updatedAt) != "" ? TelemetryUiText(ctx.updatedAt) : q && q.ok ? TelemetryUiText(q.updatedAt) : ""
    if updated != ""
        GlassText(g, "Updated " updated, S(14), y, S(143), S(20), S(10), 0, 0xFFA8B3C5)
    warnK := frame.HasOwnProp("warnTokensK") ? frame.warnTokensK : 150
    critK := frame.HasOwnProp("critTokensK") ? frame.critTokensK : 250
    GlassText(g, hasTime ? "Time left" : "Thresholds " warnK "k / " critK "k", S(157), y, S(145), S(20), S(10), 0, 0xFFA8B3C5, 2)
}


GlassDisc(g, cx, cy, radius, color) {
    brush := 0
    Gp("CreateSolidFill", "UInt", color, "Ptr*", &brush)
    try Gp("FillEllipse", "Ptr", g, "Ptr", brush, "Float", cx - radius, "Float", cy - radius,
        "Float", 2 * radius, "Float", 2 * radius)
    finally Gp("DeleteBrush", "Ptr", brush)
}


; GdipSetPathGradientPresetBlend takes ARGB colours, not weights; the weights go to
; GdipSetPathGradientBlend.
GlassSoftDiscRaw(g, cx, cy, rx, ry, color, shape := "falloff") {
    a := (color >> 24) & 255, rgb := color & 0xFFFFFF
    if a <= 0 || rx <= 0 || ry <= 0
        return
    ; Blend weights run from the centre colour to the surround colour, so the rim swaps them.
    curve := shape = "rim" ? [[0.0, 0.0], [0.26, 0.0], [0.56, 0.11], [0.82, 0.46], [1.0, 1.0]]
        : [[0.0, 0.0], [0.34, 0.38], [0.68, 0.78], [1.0, 1.0]]
    centre := shape = "rim" ? rgb : color, edge := shape = "rim" ? color : rgb
    path := brush := 0
    try {
        Gp("CreatePath", "Int", 0, "Ptr*", &path)
        Gp("AddPathEllipse", "Ptr", path, "Float", cx - rx, "Float", cy - ry, "Float", 2 * rx, "Float", 2 * ry)
        Gp("CreatePathGradientFromPath", "Ptr", path, "Ptr*", &brush)
        Gp("SetPathGradientCenterColor", "Ptr", brush, "UInt", centre)
        surround := Buffer(4)
        NumPut("UInt", edge, surround)
        cnt := 1
        Gp("SetPathGradientSurroundColorsWithCount", "Ptr", brush, "Ptr", surround, "Int*", &cnt)
        blend := Buffer(curve.Length * 4), offsets := Buffer(curve.Length * 4)
        for i, stop in curve {
            NumPut("Float", stop[2], blend, (i - 1) * 4)
            NumPut("Float", stop[1], offsets, (i - 1) * 4)
        }
        Gp("SetPathGradientBlend", "Ptr", brush, "Ptr", blend, "Ptr", offsets, "Int", curve.Length)
        Gp("FillPath", "Ptr", g, "Ptr", brush, "Ptr", path)
    } finally {
        status := 0
        if brush
            status |= DllCall("gdiplus\GdipDeleteBrush", "Ptr", brush)
        if path
            status |= DllCall("gdiplus\GdipDeletePath", "Ptr", path)
        if status
            throw Error("GDI+ soft disc cleanup failed",, status)
    }
}

; A tinted sprite would need a per-pixel colour matrix, which costs more than the gradient it
; replaces, so the falloff is drawn directly.
GlassSoftDisc(g, cx, cy, rx, ry, color, shape := "falloff") {
    GlassSoftDiscRaw(g, cx, cy, rx, ry, color, shape)
}

GlassRimRing(g, cx, cy, radius, strokeW, colors, positions) {
    path := 0
    try {
        Gp("CreatePath", "Int", 0, "Ptr*", &path)
        Gp("AddPathEllipse", "Ptr", path, "Float", cx - radius, "Float", cy - radius,
            "Float", 2 * radius, "Float", 2 * radius)
        PaintPresetGradientStroke(g, path, {x: cx - radius, y: cy - radius, w: 2 * radius, h: 2 * radius},
            strokeW, colors, positions)
    } finally {
        if path
            Gp("DeletePath", "Ptr", path)
    }
}


SurfaceDepthMode(frameOrDepth) => IsObject(frameOrDepth)
    ? (frameOrDepth.HasOwnProp("surfaceDepth") && frameOrDepth.surfaceDepth ? 1 : 0)
    : (frameOrDepth ? 1 : 0)

ScaleArgbAlpha(color, factor) {
    a := Min(255, Max(0, Round(((color >> 24) & 255) * factor)))
    return (a << 24) | (color & 0xFFFFFF)
}

PaintPresetGradientStroke(g, path, bounds, strokeW, colors, positions) {
    if !path || bounds.w <= 0 || bounds.h <= 0
        return
    box := Buffer(16), stops := Buffer(colors.Length * 4), offsets := Buffer(positions.Length * 4)
    NumPut("Float", bounds.x, "Float", bounds.y, "Float", bounds.w, "Float", bounds.h, box)
    for i, color in colors {
        NumPut("UInt", color, stops, (i - 1) * 4)
        NumPut("Float", positions[i], offsets, (i - 1) * 4)
    }
    brush := pen := 0
    try {
        Gp("CreateLineBrushFromRect", "Ptr", box, "UInt", colors[1], "UInt", colors[-1],
            "Int", 1, "Int", 3, "Ptr*", &brush)
        Gp("SetLinePresetBlend", "Ptr", brush, "Ptr", stops, "Ptr", offsets, "Int", colors.Length)
        Gp("CreatePen2", "Ptr", brush, "Float", strokeW, "Int", 2, "Ptr*", &pen)
        Gp("DrawPath", "Ptr", g, "Ptr", pen, "Ptr", path)
    } finally {
        status := 0
        if pen
            status |= DllCall("gdiplus\GdipDeletePen", "Ptr", pen)
        if brush
            status |= DllCall("gdiplus\GdipDeleteBrush", "Ptr", brush)
        if status
            throw Error("GDI+ bevel cleanup failed",, status)
    }
}

EdgeTabRadii(edge, innerR, outerR) {
    switch edge {
        case "top": return [outerR, outerR, innerR, innerR]
        case "bottom": return [innerR, innerR, outerR, outerR]
        case "left": return [outerR, innerR, innerR, outerR]
        case "right": return [innerR, outerR, outerR, innerR]
        default: return [innerR, innerR, innerR, innerR]
    }
}

PaintCapsuleDropShadow(g, path, scale, depth := 0, opacity := 1.0, edge := "top") {
    if !path || opacity <= 0.01
        return
    sc := SurfaceDepthMode(depth), op := Min(1.0, Max(0.0, opacity))
    sx := edge = "left" ? 1.2 : edge = "right" ? -1.2 : 0.0
    sy := edge = "bottom" ? -1.5 : 1.6
    layers := sc
        ? [[sx * 1.4 * scale, sy * 2.2 * scale, 0x16], [sx * 0.9 * scale, sy * 1.4 * scale, 0x26], [sx * 0.4 * scale, sy * 0.7 * scale, 0x36]]
        : [[sx * 1.0 * scale, sy * 1.5 * scale, 0x14], [sx * 0.5 * scale, sy * 0.8 * scale, 0x22]]
    curX := 0.0, curY := 0.0
    try {
        for layer in layers {
            dx := layer[1] - curX, dy := layer[2] - curY
            Gp("TranslateWorldTransform", "Ptr", g, "Float", dx, "Float", dy, "Int", 0)
            curX := layer[1], curY := layer[2]
            brush := 0
            Gp("CreateSolidFill", "UInt", (Round(layer[3] * op) << 24), "Ptr*", &brush)
            try Gp("FillPath", "Ptr", g, "Ptr", brush, "Ptr", path)
            finally Gp("DeleteBrush", "Ptr", brush)
        }
    } finally {
        if curX != 0 || curY != 0
            Gp("TranslateWorldTransform", "Ptr", g, "Float", -curX, "Float", -curY, "Int", 0)
    }
}

PaintEtchedDivider(g, x, y, w, scale, depth := 0) {
    sc := SurfaceDepthMode(depth), h := Max(1, Round(scale * 0.6))
    GlassShape(g, x, y, w, h, 0, sc ? 0x6A000000 : 0x3C000000)
    GlassShape(g, x, y + h, w, h, 0, sc ? 0x2CFFFFFF : 0x18FFFFFF)
}

PaintRecessedGroove(g, x, y, w, h, radius, baseFill, scale, depth := 0, fade := 1.0) {
    if w <= 0 || h <= 0
        return
    sc := SurfaceDepthMode(depth)
    r := Min(radius, w / 2, h / 2)
    if baseFill
        GlassShape(g, x, y, w, h, r, baseFill)
    topColor := ScaleArgbAlpha(sc ? 0x42000000 : 0x24000000, fade)
    botColor := ScaleArgbAlpha(sc ? 0x10000000 : 0x06000000, fade)
    rimColor := ScaleArgbAlpha(sc ? 0x26FFFFFF : 0x16FFFFFF, fade)
    if w >= 4 && h >= 4 {
        GlassShape(g, x, y, w, h, r, topColor, ScaleArgbAlpha(sc ? 0x44000000 : 0x26000000, fade),
            Max(0.8, 0.85 * scale), botColor)
        if w > 2 * scale
            GlassShape(g, x + Max(1.0, r * 0.4), y + h - Max(1.0, 0.8 * scale), Max(1.0, w - 2 * Max(1.0, r * 0.4)),
                Max(1.0, 0.9 * scale), 0, rimColor)
    } else {
        GlassShape(g, x, y, w, h, r, topColor)
    }
}

PaintRaisedPill(g, x, y, w, h, radius, topFill, botFill, rimColor, scale, depth := 0, pressed := false) {
    if w <= 0 || h <= 0
        return
    sc := SurfaceDepthMode(depth), r := Min(radius, w / 2, h / 2)
    if !pressed {
        if sc
            GlassShape(g, x, y + 1.8 * scale, w, h, r, 0x32000000)
        GlassShape(g, x, y + 0.9 * scale, w, h, r, sc ? 0x3C000000 : 0x22000000)
    } else {
        GlassShape(g, x, y + 0.4 * scale, w, h, r, 0x1E000000)
    }
    GlassShape(g, x, y, w, h, r, topFill, rimColor ? rimColor : (sc ? 0x52FFFFFF : 0x34FFFFFF),
        Max(0.85, (sc ? 1.15 : 0.9) * scale), botFill)
    if h >= 6 && w >= 6 {
        sheenH := Max(2.0, h * (pressed ? 0.28 : 0.44))
        sheenA := pressed ? (sc ? 0x1E : 0x12) : (sc ? 0x3C : 0x24)
        path := CreateRoundedRectPath(x + 1, y + 1, w - 2, h - 2, Max(1.0, r - 1))
        try {
            Gp("SetClipPath", "Ptr", g, "Ptr", path, "Int", 0)
            try {
                box := Buffer(16), brush := 0
                NumPut("Float", x + 1, "Float", y + 1, "Float", w - 2, "Float", sheenH, box)
                Gp("CreateLineBrushFromRect", "Ptr", box, "UInt", (sheenA << 24) | 0xFFFFFF,
                    "UInt", 0x00FFFFFF, "Int", 1, "Int", 3, "Ptr*", &brush)
                try Gp("FillPath", "Ptr", g, "Ptr", brush, "Ptr", path)
                finally Gp("DeleteBrush", "Ptr", brush)
            } finally Gp("ResetClip", "Ptr", g)
        } finally Gp("DeletePath", "Ptr", path)
    }
}

PaintSculptedDot(g, cx, cy, radius, color, scale, depth := 0) {
    sc := SurfaceDepthMode(depth)
    GlassDisc(g, cx, cy, radius + (sc ? 1.8 : 1.0) * scale, (Round(((color >> 24) & 255) * (sc ? 0.28 : 0.16)) << 24) | (color & 0xFFFFFF))
    GlassDisc(g, cx, cy + 0.5 * scale, radius, 0x48000000)
    GlassDisc(g, cx, cy, radius, color)
    if radius >= 2.2
        GlassDisc(g, cx - radius * 0.22, cy - radius * 0.28, radius * 0.42, (sc ? 0x76FFFFFF : 0x4CFFFFFF))
}

PaintDockGlass(frame, g) {
    S(px) => Round(px * frame.scale)
    opacity := Min(1, Max(0, frame.expandT))
    Fade(color) => (Round((color >> 24) * opacity) << 24) | (color & 0xFFFFFF)
    r := frame.rect
    depth := SurfaceDepthMode(frame)
    if frame.expandT <= 0.04 {
        PaintCollapsedPill(frame, g)
        return
    }
    breathMs := frame.HasOwnProp("breathMs") ? frame.breathMs : -1
    breathStrength := frame.HasOwnProp("breathStrength") ? frame.breathStrength : 1.0
    if frame.HasOwnProp("breathLevel")
        breathStrength *= frame.breathLevel >= 2 ? 1 : 0.65 * frame.breathLevel
    stretch := frame.HasOwnProp("breathScale") ? frame.breathScale / 100.0 : 0.45
    hasCanvas := frame.HasOwnProp("canvas") && frame.canvas
    capX := hasCanvas ? frame.canvas.capX : 0, capY := hasCanvas ? frame.canvas.capY : 0
    edge := frame.HasOwnProp("edge") ? frame.edge : r.vertical ? "left" : "top"
    layout := frame.HasOwnProp("magLayout") && frame.magLayout ? frame.magLayout
        : ComputeMagLayout(edge, frame.full, frame.apps.Length, frame.scale)
    edge := layout.edge
    items := layout.items, cap := layout.capsule, grip := layout.grip
    if capX || capY
        Gp("TranslateWorldTransform", "Ptr", g, "Float", capX, "Float", capY, "Int", 0)
    if !hasCanvas && (r.w != frame.full.w || r.h != frame.full.h)
        Gp("ScaleWorldTransform", "Ptr", g, "Float", r.w / frame.full.w, "Float", r.h / frame.full.h, "Int", 0)
    radius := S(26)
    glass := frame.HasOwnProp("glassOpacity") ? frame.glassOpacity : 88
    topA := Min(255, Max(64, Round(0xDF * glass / 88)))
    botA := Min(255, Max(72, Round(0xEA * glass / 88)))
    bounds := {x: cap.x + 0.75, y: cap.y + 0.75, w: cap.w - 1.5, h: cap.h - 1.5}
    capPath := 0
    try {
        capPath := CreateLiquidCapsulePath(bounds.x, bounds.y, bounds.w, bounds.h, radius, edge, items, frame.scale)
        if hasCanvas
            PaintCapsuleDropShadow(g, capPath, frame.scale, depth, opacity, edge)
        ; The box is the outline's own bounds, so the wave is never cut off where it lifts.
        glassBox := {x: bounds.x, y: bounds.y, w: bounds.w, h: bounds.h}
        try {
            pathBounds := Buffer(16)
            Gp("GetPathWorldBounds", "Ptr", capPath, "Ptr", pathBounds, "Ptr", 0, "Int", 0)
            pathBox := {x: NumGet(pathBounds, 0, "Float"), y: NumGet(pathBounds, 4, "Float"),
                w: NumGet(pathBounds, 8, "Float"), h: NumGet(pathBounds, 12, "Float")}
            if pathBox.w > 0 && pathBox.h > 0
                glassBox := pathBox
        } catch {
        }
        ; The blurred backdrop replaces the opaque backing: the shell still separates from the
        ; desktop, but what is behind it is blurred instead of hidden.
        backdropOrigin := frame.HasOwnProp("backdropOrigin") ? frame.backdropOrigin : 0
        edgeFade := frame.HasOwnProp("edgeFade") ? frame.edgeFade : 100
        if !PaintGradientGlass(g, frame, capPath, glassBox.x, glassBox.y, glassBox.w, glassBox.h,
            {alpha: opacity, tint: GlassCoreTint(GlassTintPct), top: depth ? 0x2F3847 : 0x242A35, bot: depth ? 0x080B11 : 0x12161E,
            band: GlassBandPx(glassBox.w, glassBox.h, frame.scale, edgeFade), origin: backdropOrigin}) {
            PaintPanelBackdrop(g, frame, capPath, glassBox.x, glassBox.y, glassBox.w, glassBox.h, opacity, backdropOrigin)
            PaintGlassPath(g, capPath, glassBox.x, glassBox.y, glassBox.w, glassBox.h,
                BackdropTint(Fade((topA << 24) | (depth ? 0x2F3847 : 0x242A35)), 0.61 * GlassTintGain()), 0, 0,
                BackdropTint(Fade((botA << 24) | (depth ? 0x0A0D13 : 0x0D111A)), 0.79 * GlassTintGain()))
        }
        ; Carry keyboard focus across adjacent logos without adding a selection plate.
        focusPos := frame.selection > 0 && frame.highlight > 0 ? Min(items.Length, Max(1, frame.highlight)) : 0
        for idx, item in items {
            f := item.factor
            focusWeight := Max(0, 1 - Abs(idx - focusPos))
            hoverWeight := idx = frame.hover && idx != frame.selection ? Max(0, 1 - 5 * f) : 0
            item.breath := EvalIconBreath(breathMs, idx, !!frame.windows[idx], idx = frame.active, f, breathStrength)
            item.iconSize := S(34) * item.scale * (1 + (item.breath.scaleMul - 1) * stretch) * (1 + 0.12 * focusWeight + 0.025 * hoverWeight)
            glyphDy := f > 0.02 ? -S(1.6) * f : 0
            item.iconY := item.cy - f * S(7) + glyphDy - S(3) * focusWeight - item.breath.floatPx * frame.scale
        }
    } finally {
        if capPath
            Gp("DeletePath", "Ptr", capPath)
    }
    gripColor := frame.dragging ? 0xCC60A5FA : frame.hover = -1 ? 0x78FFFFFF : 0x38FFFFFF
    dot := S(4.5)
    if r.vertical {
        gripX := grip.x + (grip.w - S(32)) / 2
        gripY := grip.y + (grip.h - S(4)) / 2
        PaintRecessedGroove(g, gripX, gripY, S(32), S(4), S(2), Fade(gripColor), frame.scale, depth)
        indicatorX := gripX + S(32) + S(6)
        indicatorY := grip.y + (grip.h - dot) / 2
    } else {
        gripX := grip.x + (grip.w - S(4)) / 2
        gripY := grip.y + (grip.h - S(32)) / 2
        PaintRecessedGroove(g, gripX, gripY, S(4), S(32), S(2), Fade(gripColor), frame.scale, depth)
        indicatorX := grip.x + (grip.w - dot) / 2
        indicatorY := gripY + S(32) + S(6)
    }
    if frame.snapHint != ""
        GlassText(g, frame.snapHint, indicatorX + (dot - S(14)) / 2, indicatorY + (dot - S(16)) / 2,
            S(14), S(16), S(9.5), 0, Fade(0xD093C5FD), 1)
    else if frame.sticky
        PaintSculptedDot(g, indicatorX + dot / 2, indicatorY + dot / 2, dot / 2, Fade(0xD060A5FA), frame.scale, depth)

    ; Bars belong to the shelf. Raised logos pass over them.
    hasInd := frame.HasOwnProp("indicators") && frame.indicators && frame.indicators.initialized && frame.indicators.vis.Length >= items.Length
    for idx, item in items {
        active := idx = frame.active, running := !!frame.windows[idx]
        ib := item.breath
        v := hasInd ? frame.indicators.vis[idx] : (active || running ? 1.0 : 0.0)
        f := hasInd ? frame.indicators.focus[idx] : (active ? 1.0 : 0.0)
        if v <= 0.02 && !active && !running
            continue
        v01 := Min(1.0, Max(0.0, v))
        f01 := Min(1.0, Max(0.0, f))
        length := Max(2.0, S(Max(3.5, (10.0 + 8.0 * f) * v)))
        thickness := Max(2.0, S(Max(1.6, (2.5 + 0.5 * f) * Min(1.18, Max(0.60, v)))))
        w := r.vertical ? thickness : length, h := r.vertical ? length : thickness
        hw := w + S(r.vertical ? 4 : 6), hh := h + S(r.vertical ? 6 : 4)
        glow := ((0x16 + (0x38 - 0x16) * f01) + ib.dotGlowAlpha * 0.65) * v01
        sw := w + Max(1, S(depth ? 1.8 : 1.0)), sh := h + Max(1, S(depth ? 1.8 : 1.0))
        GlassShape(g, item.dotX - sw / 2, item.dotY - sh / 2 + (r.vertical ? 0 : 0.4 * frame.scale),
            sw, sh, Min(sw, sh) / 2, (Round(opacity * v01 * (depth ? 0x4E : 0x2E)) << 24))
        GlassShape(g, item.dotX - hw / 2, item.dotY - hh / 2, hw, hh, Min(hw, hh) / 2,
            Argb(Round(opacity * glow), f01 >= 0.5 ? "BAE6FD" : "E0F2FE"))
        baseA := Round((0x88 + 0x30 * ib.wave) + (0xFF - (0x88 + 0x30 * ib.wave)) * f01)
        ink := (Min(255, Max(0, baseA)) << 24) | LerpArgb(0x00E2E8F0, 0x00F8FAFC, f01)
        GlassShape(g, item.dotX - w / 2, item.dotY - h / 2, w, h, thickness / 2, Fade(ink))
        if length > 4 && thickness >= 2 {
            specW := r.vertical ? Max(1.0, thickness * 0.42) : Max(2.0, length - S(2))
            specH := r.vertical ? Max(2.0, length - S(2)) : Max(1.0, thickness * 0.42)
            specX := item.dotX - (r.vertical ? w * 0.24 : specW / 2)
            specY := item.dotY - (r.vertical ? specH / 2 : h * 0.24)
            specA := Round(opacity * v01 * (depth ? 0x70 : 0x46))
            GlassShape(g, specX, specY, specW, specH, Min(specW, specH) / 2, (specA << 24) | 0xFFFFFF)
        }
    }

    for idx in layout.order {
        app := frame.apps[idx], item := items[idx]
        active := idx = frame.active, running := !!frame.windows[idx]
        ib := item.breath, f := item.factor, iconSize := item.iconSize
        bx := item.cx - iconSize / 2, by := item.iconY - iconSize / 2
        iconAlpha := opacity * (active ? 1.0 : running ? 0.92 + 0.06 * ib.wave : 0.86)
        if frame.icons && frame.icons.Length >= idx && frame.icons[idx] {
            tile := frame.icons[idx]
            ; While the magnification is moving the icons are drawn with GDI; the frame where
            ; it comes to rest is still drawn through GDI+ at full quality. GDI works in device
            ; space, so the canvas offset that GDI+ applies as a world transform goes in by hand.
            blit := IsObject(tile) && frame.HasOwnProp("blitDC") && frame.blitDC
                && IsObject(tile.iconDib) && IsObject(tile.shadowDib)
            if IsObject(tile) {
                span := iconSize * (1 + 2 * tile.pad / tile.size) * (1 + 0.05 * f)
                ; Keep the contact shadow close to the flatter end of the shelf.
                shadowY := item.cy + S(2) + f * S(8) + ib.floatPx * frame.scale
                if edge = "top"
                    shadowY := Min(shadowY, cap.h + item.rimBulge - iconSize / 2 - S(4))
                shadowAlpha := opacity * (0.55 + 0.35 * f + ib.shadowGain)
                if blit {
                    ; GDI+ queues the shell it has drawn so far; GDI has to see it first.
                    Gp("Flush", "Ptr", g, "Int", 1)
                    AlphaBlitPixels(frame.blitDC, tile.shadowDib.dc, item.cx - span / 2 + capX, shadowY - span / 2 + capY,
                        span, span, 0, 0, tile.shadowDib.w, tile.shadowDib.h, shadowAlpha)
                } else
                    GlassImage(g, tile.shadow, item.cx - span / 2, shadowY - span / 2, span, span, shadowAlpha, true)
            }
            if blit {
                padPx := iconSize * tile.pad / tile.size
                AlphaBlitPixels(frame.blitDC, tile.iconDib.dc, bx - padPx + capX, by - padPx + capY, iconSize + 2 * padPx,
                    iconSize + 2 * padPx, 0, 0, tile.iconDib.w, tile.iconDib.h, iconAlpha)
            } else
                GlassImage(g, tile, bx, by, iconSize, iconSize, iconAlpha)
        } else
            GlassText(g, app.badge, bx, by, iconSize, iconSize, S(14), 1,
                Argb(Round(iconAlpha * 0xCC), "FFFFFF"), 1)
    }
}

ShouldIgnoreZOrderBlocker(className) {
    switch className {
        case "Progman", "WorkerW", "Shell_TrayWnd", "Shell_SecondaryTrayWnd",
            "Windows.UI.Core.CoreWindow", "XamlExplorerHostIslandWindow":
            return true
    }
    return false
}

HasNonTopmostBlocker(entries) {
    for entry in entries {
        if entry.visible && !entry.topmost && !entry.cloaked && entry.w > 1 && entry.h > 1
            && !ShouldIgnoreZOrderBlocker(entry.className)
            return true
    }
    return false
}

IsWindowBelowNonTopmost(hwnd) {
    cur := hwnd
    Loop 128 {
        cur := DllCall("user32\GetWindow", "Ptr", cur, "UInt", 3, "Ptr") ; GW_HWNDPREV
        if !cur
            break
        if !DllCall("user32\IsWindowVisible", "Ptr", cur, "Int")
            || (DllCall("user32\GetWindowLongPtrW", "Ptr", cur, "Int", -20, "Ptr") & 0x8)
            continue
        rect := Buffer(16)
        if !DllCall("user32\GetWindowRect", "Ptr", cur, "Ptr", rect, "Int")
            continue
        w := NumGet(rect, 8, "Int") - NumGet(rect, 0, "Int")
        h := NumGet(rect, 12, "Int") - NumGet(rect, 4, "Int")
        if w <= 1 || h <= 1
            continue
        DllCall("dwmapi\DwmGetWindowAttribute", "Ptr", cur, "UInt", 14, "UInt*", &cloaked := 0, "UInt", 4, "Int")
        if cloaked
            continue
        name := Buffer(512)
        if DllCall("user32\GetClassNameW", "Ptr", cur, "Ptr", name, "Int", 256, "Int")
            && !ShouldIgnoreZOrderBlocker(StrGet(name, "UTF-16"))
            return true
    }
    return false
}

RaiseTopmostWindow(hwnd, fullReset := true) {
    ; A stale WS_EX_TOPMOST bit can survive a Z-order change. Re-link both bands.
    if fullReset
        DllCall("user32\SetWindowPos", "Ptr", hwnd, "Ptr", -2, "Int", 0, "Int", 0, "Int", 0, "Int", 0, "UInt", 0x0413)
    DllCall("user32\SetWindowPos", "Ptr", hwnd, "Ptr", -1, "Int", 0, "Int", 0, "Int", 0, "Int", 0, "UInt", 0x0413)
}

class AIDock {
    __New(apps) {
        this.allApps := apps
        this.settingsWin := 0
        this.lastTopmostCheck := this.lastTopmostRecover := 0
        this.appStateStore := Map()
        this.bindingWriteRetryAt := 0
        this.allIcons := Map()
        this.state := {current: 0, previous: 0}
        this.dockState := NewDockState()
        metrics := QueryDisplayMetrics(0, 0)
        this.wa := metrics.wa
        this.rawScale := this.scale := metrics.scale
        this.displayDirty := false
        this.lastDisplayCheck := 0
        this.displayTimer := ObjBindMethod(this, "OnDisplayDebounce")
        this.displayHandler := ObjBindMethod(this, "OnDisplayMessage")
        this.lastScan := this.lastQuotaPoll := this.lastQuotaRefresh := this.lastDragMs := 0
        this.drawnW := this.drawnH := 0
        this.drawnAlpha := -1
        this.hiResTimer := false
        this.dockSurface := LayeredSurface()
        this.popSurface := LayeredSurface()
        this.popCache := LayeredSurface()
        this.islandSurface := LayeredSurface()
        this.pillFrame := 0, this.islandCacheBmp := 0
        this.pillCacheKey := this.islandCacheKey := this.islandDrawKey := this.islandPresentedKey := ""
        this.breath := NewBreathState()
        this.breathFloat := 0.0
        this.backdropLuma := this.targetBackdropLuma := 0.2
        this.lastBackdropSample := this.lastBackdropHwnd := 0
        this.breathBaseFloat := 0.0
        this.breathNudgeElapsed := -1.0
        this.breathNudgeAmp := 9.5
        this.breathAlertTier := 0
        this.contextMenu := 0
        this.contextMenuOpen := false
        this.pendingMenuX := 0
        this.pendingMenuY := 0
        this.breathAlpha := 0.76
        this.lastBreathAt := 0
        this.iconBreathFade := 0.0
        this.focusedTelemetry := this.activeTelemetryApp := 0
        this.pillMorphT := this.pillMotion := this.islandT := this.islandMotion := 0
        this.islandDisplay := this.islandRect := 0
        this.contextRevision := 0
        this.emptyContext := EmptyContext()
        this.dockCacheBmp := this.popCacheBmp := 0
        this.dockCacheKey := this.popCacheKey := ""
        this.startupLink := A_Startup "\AI-Dock.lnk"
        this.wantedExes := Map()
        this.wantedExes.CaseSense := "Off"
        this.statePath := A_ScriptDir "\data\state.ini"
        this.edge := StrLower(IniRead(this.statePath, "Dock", "edge", "left"))
        if !RegExMatch(this.edge, "^(left|right|top|bottom)$")
            this.edge := "left"
        this.settingsPath := A_ScriptDir "\data\settings.ini"
        this.settings := LoadSettings(this.settingsPath, this.edge)
        global GlassTintPct
        GlassTintPct := this.settings.glassTint
        enabledCount := Max(1, ResolveEffectiveApps(apps, this.settings).enabled.Length)
        this.scale := ComputeFitScale(this.rawScale, this.wa, this.settings.edge, enabledCount)
        this.pendingLaunch := 0
        this.targetUntil := this.targetApp := this.activeApp := 0
        this.expandMotion := this.highlightMotion := this.snapMotion := 0
        this.expandT := this.highlightPos := this.highlightTarget := this.selection := 0
        this.dragging := this.dismissedOverTrigger := false
        this.lastFrame := ""
        this.framePeriod := 0
        this.magSpringStepped := false
        for idx, app in apps {
            trackedHwnd := 0
            try trackedHwnd := Integer(IniRead(this.statePath, app.name, "trackedHwnd", "0"))
            this.appStateStore[app.name] := {hwnd: trackedHwnd,
                appId: IniRead(this.statePath, app.name, "trackedAppId", "")}
        }
        StartDockGdi()
        OnExit(ObjBindMethod(this, "CleanupGraphics"), -1)
        for i, bitmap in LoadDockIcons(apps, this.S(96))
            this.allIcons[apps[i].name] := bitmap
        PrewarmQuotaIconDepths(this.allIcons)
        this.gui := Gui("-Caption +ToolWindow +AlwaysOnTop -DPIScale +E0x80000 +E0x08000000", "AI Dock")
        this.popGui := Gui("-Caption +ToolWindow +AlwaysOnTop -DPIScale +E0x80000 +E0x08000000 +E0x20", "AI Dock Quota")
        this.islandGui := Gui("-Caption +ToolWindow +AlwaysOnTop -DPIScale +E0x80000 +E0x08000000", "AI Dock Context")
        this.memIslandGui := Gui("-Caption +ToolWindow +AlwaysOnTop -DPIScale +E0x80000 +E0x08000000", "AI Dock Memory")
        this.memCachePath := A_ScriptDir "\data\memory-cache.ini"
        this.memCacheMtime := ""
        this.memoryCache := this.LoadCurrentMemoryCache()
        this.lastMemPoll := 0
        this.memIcon := this.LoadMemoryIcon()
        this.memIslandSurface := LayeredSurface()
        this.memIslandCacheBmp := this.memIslandT := this.memIslandMotion := this.memIslandRect := 0
        this.memIslandCacheKey := this.memIslandDrawKey := this.memIslandPresentedKey := ""
        this.contextPath := A_ScriptDir "\data\context-cache.ini"
        this.contextMtime := ""
        this.contexts := this.LoadCurrentContext()
        this.contextPid := this.contextStartedAt := this.lastContextRefresh := this.lastContextPoll := this.contextBusyUntil := 0
        this.quotaPath := A_ScriptDir "\data\quota-cache.ini"
        this.quotaMtime := ""
        this.quotas := this.LoadCurrentQuota()
        this.quotaBusyUntil := 0
        this.quotaPid := 0
        this.quotaStartedAt := 0
        this.popHover := this.popSince := 0
        this.popVisible := false
        this.popKey := "", this.popShapeKey := ""
        this.popT := 0
        this.popMotion := 0
        this.popDisplay := 0
        this.ResetQuotaDeck()
        this.magFrame := {iconsBaked: true, scale: this.scale,
            expandT: 1.0, snapHint: "", dragging: false}
        this.magPainter := PaintDockGlass.Bind(this.magFrame)
        this.stretchedRect := {}
        this.frameTimer := ObjBindMethod(this, "Tick")
        this.scanTimer := ObjBindMethod(this, "ScanWindowCandidates")
        this.scanDeferred := false
        ; A frame paints without the message lock, so anything a handler releases during a paint is
        ; queued here and freed once the frame has finished with it.
        this.frameLocked := false
        this.frameRunning := false
        this.deferredSurfaces := []
        this.deferredBitmaps := []
        this.deferredIcons := []
        this.quotaTimer := ObjBindMethod(this, "RefreshQuota")
        this.quotaDeferred := false
        this.ApplySettings(false, true)
        this.baseCollapsedRect := this.winRect
        this.presentedRect := this.winRect
        this.RenderFrame()
        this.gui.Show("NA x" this.winRect.x " y" this.winRect.y " w" this.winRect.w " h" this.winRect.h)
        OnMessage(0x02E0, this.displayHandler)
        OnMessage(0x007E, this.displayHandler)
        OnMessage(0x001A, this.displayHandler)
        this.SetupTray()
        Hotkey("<^<!PgUp", ObjBindMethod(this, "Navigate", -1))
        Hotkey("<^<!PgDn", ObjBindMethod(this, "Navigate", 1))
        Hotkey("<^<!Home", ObjBindMethod(this, "ToggleDock"))
        Hotkey("<^<!End", ObjBindMethod(this, "PingPong"))
        Hotkey("<^<!m", ObjBindMethod(this, "OpenMemoryHub"))
        Hotkey("~*LButton", ObjBindMethod(this, "OnGlobalClick"))
        Hotkey("~*RButton", ObjBindMethod(this, "OnGlobalClick"))
        OnMessage(0x0201, ObjBindMethod(this, "OnDockClick"))
        OnMessage(0x0205, ObjBindMethod(this, "OnDockRightClick"))
        this.SetFrameRate(32)
        SetTimer(this.scanTimer, 400)
        SetTimer(ObjBindMethod(this, "RefreshQuota"), -1500)
        SetTimer(ObjBindMethod(this, "WarmSettingsWindow"), -1500)
        SetTimer(ObjBindMethod(this, "EnsureMemoryHubServer"), -2000)
    }

    IsOwnHwnd(hwnd) {
        return hwnd = this.gui.Hwnd || hwnd = this.popGui.Hwnd || hwnd = this.islandGui.Hwnd || (this.HasOwnProp("memIslandGui") && hwnd = this.memIslandGui.Hwnd)
            || (this.settingsWin && hwnd = this.settingsWin.gui.Hwnd)
            || (this.contextMenu && hwnd = this.contextMenu.gui.Hwnd)
    }

    IsDisplayBusy() {
        win := this.settingsWin, menu := this.contextMenu
        ; The whole paint section is locked, not just the individual surfaces: a DPI change between
        ; two paints of the same frame would still dispose canvases the frame goes on to use.
        return (this.HasOwnProp("frameLocked") && this.frameLocked)
            || this.dragging || this.dockSurface.painting || this.popSurface.painting
            || this.islandSurface.painting || (this.HasOwnProp("memIslandSurface") && this.memIslandSurface.painting) || this.popCache.painting
            || (win && (win.inPaint || win.uiCache.painting || win.surface.painting))
            || (menu && (menu.inStep || menu.cache.painting || menu.surface.painting))
    }

    OnDisplayMessage(wParam, lParam, msg, hwnd) {
        if msg = 0x02E0 {
            if !this.IsOwnHwnd(hwnd)
                return
            this.displayDirty := true
            SetTimer(this.displayTimer, -60)
            return 0
        }
        if msg = 0x007E || (msg = 0x001A && (wParam = 47 || wParam = 0x009F)) {
            this.displayDirty := true
            SetTimer(this.displayTimer, -80)
        }
    }

    OnDisplayDebounce(*) {
        Critical(100)
        if this.IsDisplayBusy() {
            SetTimer(this.displayTimer, -40)
            return
        }
        this.displayDirty := false
        this.SyncDisplayMetrics()
    }

    SyncDisplayMetrics(force := false) {
        if !force && this.IsDisplayBusy()
            return false
        metrics := QueryDisplayMetrics(this.gui.Hwnd, this.wa)
        return this.ApplyDisplayMetrics(metrics.wa, metrics.scale, force)
    }

    ApplyDisplayMetrics(newWa, newRawScale, force := false) {
        Critical(100)
        newRawScale := ClampDockScale(newRawScale)
        appCount := this.HasOwnProp("apps") && this.apps ? Max(1, this.apps.Length) : Max(1, this.allApps.Length)
        newScale := ComputeFitScale(newRawScale, newWa, this.edge, appCount)
        scaleChanged := Abs(newScale - this.scale) > 0.001
        waChanged := !DisplayAreasEqual(this.wa, newWa)
        this.rawScale := newRawScale
        if !force && !scaleChanged && !waChanged
            return false
        this.wa := newWa
        this.scale := this.magFrame.scale := newScale
        if scaleChanged {
            this.DisposeAllIcons()
            for i, bitmap in LoadDockIcons(this.allApps, this.S(56))
                this.allIcons[this.allApps[i].name] := bitmap
            PrewarmQuotaIconDepths(this.allIcons)
            this.icons := []
            for app in this.apps
                this.icons.Push(this.allIcons[app.name])
            this.magFrame.icons := this.icons
            if !this.DeferSurface(this.dockSurface)
                this.dockSurface.Dispose()
            if !this.DeferSurface(this.popSurface)
                this.popSurface.Dispose()
            if !this.DeferSurface(this.islandSurface)
                this.islandSurface.Dispose()
            if this.HasOwnProp("memIslandSurface") && !this.DeferSurface(this.memIslandSurface)
                this.memIslandSurface.Dispose()
        }
        this.snapMotion := 0
        this.breath.nudgeActive := false
        this.breath.nudgeStart := -10000.0
        this.lastBackdropSample := 0
        this.fullRect := this.DockRect(true)
        this.baseCollapsedRect := this.DockRect(false)
        this.winRect := InterpolateDockRect(this.baseCollapsedRect, this.fullRect, this.expandT)
        this.presentedRect := this.winRect
        this.ResetLayout()
        this.ReleaseDockCache()
        this.ReleasePopCache()
        this.ReleaseTelemetryCaches()
        this.HideMemoryIsland()
        this.pillCacheKey := this.islandCacheKey := this.islandDrawKey := this.islandPresentedKey := ""
        this.lastFrame := ""
        this.drawnX := this.drawnY := this.drawnW := this.drawnH := 0
        this.drawnAlpha := -1
        this.HideQuotaPopover()
        this.popHover := 0
        this.HideIsland()
        if this.contextMenu {
            this.contextMenu.OnDisplayChange(this.scale)
            this.contextMenuOpen := false
        }
        if this.settingsWin
            this.settingsWin.OnDisplayChange(this.scale)
        this.RenderFrame()
        this.EnsureTopmost(true, NowMs())
        this.SetFrameRate(8)
        return true
    }

    WarmSettingsWindow(*) {
        Critical()
        if !this.HasOwnProp("settingsWin") || !this.settingsWin
            this.settingsWin := SettingsWindow(this, ObjBindMethod(this, "OnSettingsChanged"))
        this.settingsWin.WarmUp()
    }

    S(px) => Round(px * this.scale)

    OpenSettings(origin := 0, *) {
        fromPt := IsObject(origin) && origin.HasOwnProp("x") && origin.HasOwnProp("y")
            && IsNumber(origin.x) && IsNumber(origin.y) ? origin : 0
        if !this.settingsWin
            this.settingsWin := SettingsWindow(this, ObjBindMethod(this, "OnSettingsChanged"))
        this.settingsWin.Show(fromPt)
    }

    OnSettingsChanged(copy, rebuildApps, save) {
        this.settings := copy
        this.ApplySettings(save, rebuildApps)
    }

    RebuildApps() {
        data := ResolveEffectiveApps(this.allApps, this.settings)
        this.apps := data.enabled
        this.settings.disabledApps := data.disabled
        this.icons := [], this.trackedHwnds := [], this.trackedAppIds := []
        this.wantedExes.Clear()
        for app in this.apps {
            binding := this.appStateStore[app.name]
            this.icons.Push(this.allIcons[app.name])
            this.trackedHwnds.Push(binding.hwnd)
            this.trackedAppIds.Push(binding.appId)
            needsIdentity := app.title_contains != "" || app.appid_contains != ""
            for exe in app.match_exes
                this.wantedExes[exe] := needsIdentity || this.wantedExes.Get(exe, false)
        }
        this.magFrame.apps := this.apps, this.magFrame.icons := this.icons
        this.mag := NewMagState(this.apps.Length)
        this.magTargets := this.mag.scales.Clone()
        this.indicators := NewIndicatorState(this.apps.Length)
        this.lastIndAt := 0
        this.state := {current: 0, previous: 0}
        this.pendingLaunch := this.highlightMotion := this.activeTelemetryApp := this.focusedTelemetry := 0
        this.selection := this.highlightTarget := this.highlightPos := this.activeApp := this.targetApp := 0
        this.RefreshWindows(true)
        SyncIndicatorState(this.indicators, this.activeApp, this.HasOwnProp("windows") ? this.windows : 0)
    }

    ResetLayout() {
        s := this.settings
        ResetMagState(this.mag)
        this.lastMagAt := 0
        this.visualCapsuleRect := this.fullRect
        this.magLayout := ComputeMagLayout(this.edge, this.fullRect, this.apps.Length, this.scale, 0, s.magMaxScale, s.magLift)
        this.magCanvas := ComputeDockCanvasMetrics(this.edge, this.fullRect, this.scale, s.magMaxScale, s.magLift)
        this.dockSurface.Preallocate(this.magCanvas.w, this.magCanvas.h)
    }

    ApplySettings(save := true, rebuildApps := false) {
        Critical()
        global GlassTintPct
        ; A paint runs unlocked, so a commit that lands mid-frame has to wait: growing a surface
        ; here would free the canvas the frame is still drawing into. The frame end runs it, which
        ; cannot starve the way a re-armed timer can, and the intents are merged so nothing is lost.
        if this.HasOwnProp("frameLocked") && this.frameLocked {
            prev := this.HasOwnProp("applyPending") && this.applyPending ? this.applyPending : {save: false, rebuild: false}
            ; The snapshot is what the commit saw; a preview that slips in before the frame end must
            ; not become the value that gets saved.
            this.applyPending := {save: prev.save || save, rebuild: prev.rebuild || rebuildApps,
                settings: CloneSettings(this.settings)}
            ; The commit carries newer settings than any preview queued during this paint, and the
            ; frame end runs the preview first, so leaving it queued would overwrite the commit.
            this.livePending := 0
            return
        }
        ; A direct commit supersedes a queued one, but it still owes the queued save and rebuild.
        if this.HasOwnProp("applyPending") && this.applyPending {
            save := save || this.applyPending.save, rebuildApps := rebuildApps || this.applyPending.rebuild
            this.applyPending := 0
        }
        ; A full commit carries the newest settings, so a preview queued during the paint must not
        ; be replayed over it afterwards.
        this.livePending := 0
        s := ClampSettings(this.settings)
        GlassTintPct := s.glassTint
        if this.HasOwnProp("settingsWin") && this.settingsWin && this.settingsWin.HasOwnProp("visible") && !this.settingsWin.visible
            this.settingsWin.InvalidateCache()
        if rebuildApps
            this.RebuildApps()
        if this.edge != s.edge {
            this.edge := s.edge
            this.snapMotion := 0
            try IniWrite(this.edge, this.statePath, "Dock", "edge")
        }
        if save
            SaveSettings(this.settingsPath, s)
        if !this.HasOwnProp("quotaPeriod") || this.quotaPeriod != s.quotaRefreshSec * 1000 {
            this.quotaPeriod := s.quotaRefreshSec * 1000
            SetTimer(this.quotaTimer, this.quotaPeriod)
        }
        this.contextBusyUntil := this.lastContextRefresh + s.contextRefreshSec * 1000
        for name, ctx in this.contexts
            ctx.tier := ComputeContextTier(ctx, s)
        this.contextRevision += 1
        this.magFrame.glassOpacity := s.glassOpacity
        this.magFrame.edgeFade := s.edgeFade
        this.magFrame.surfaceDepth := s.HasOwnProp("surfaceDepth") ? s.surfaceDepth : 0
        fitScale := ComputeFitScale(this.rawScale, this.wa, this.edge, Max(1, this.apps.Length))
        if Abs(fitScale - this.scale) > 0.001 {
            this.ApplyDisplayMetrics(this.wa, this.rawScale, true)
            return
        }
        this.fullRect := this.DockRect(true)
        this.winRect := InterpolateDockRect(this.DockRect(false), this.fullRect, this.expandT)
        this.ResetLayout()
        this.ReleaseDockCache()
        this.ReleasePopCache()
        this.ReleaseTelemetryCaches()
        this.HideMemoryIsland()
        this.HideQuotaPopover()
        this.popHover := 0
        this.lastFrame := this.islandDrawKey := this.islandPresentedKey := ""
        if rebuildApps || !s.showSecondIsland
            this.HideIsland()
        this.SetFrameRate(8)
    }

    ; A live slider preview must not tear the dock down on every pixel: only what the dock reads
    ; every frame is refreshed here, and the static layers are re-rendered only when one of the
    ; three settings they are baked from actually changed.
    ApplySettingsLive(copy) {
        global GlassTintPct
        Critical()
        ; Same hazard as the full apply: ResetLayout can grow the canvas, so a preview that lands
        ; mid-paint waits for the frame end instead of freeing the canvas being drawn into.
        if this.HasOwnProp("frameLocked") && this.frameLocked {
            this.livePending := copy
            return
        }
        s := ClampSettings(copy)
        depth := s.HasOwnProp("surfaceDepth") ? s.surfaceDepth : 0
        wasDepth := this.settings.HasOwnProp("surfaceDepth") ? this.settings.surfaceDepth : 0
        staticChanged := this.settings.glassOpacity != s.glassOpacity || wasDepth != depth
            || this.settings.edgeFade != s.edgeFade
            || this.settings.glassTint != s.glassTint
        ; The collapsed pill is cached at the largest rect the breath float can reach, and that rect
        ; is derived from the breath settings, so a change to either of them has to drop the cache
        ; key as well or the pill keeps the size it was baked at.
        pillChanged := this.settings.breathScale != s.breathScale || this.settings.breathLevel != s.breathLevel
        this.settings := copy
        GlassTintPct := s.glassTint
        this.magFrame.glassOpacity := s.glassOpacity
        this.magFrame.edgeFade := s.edgeFade
        this.magFrame.surfaceDepth := depth
        if !this.HasOwnProp("quotaPeriod") || this.quotaPeriod != s.quotaRefreshSec * 1000 {
            this.quotaPeriod := s.quotaRefreshSec * 1000
            SetTimer(this.quotaTimer, this.quotaPeriod)
        }
        this.contextBusyUntil := this.lastContextRefresh + s.contextRefreshSec * 1000
        for name, ctx in this.contexts
            ctx.tier := ComputeContextTier(ctx, s)
        this.contextRevision += 1
        this.fullRect := this.DockRect(true)
        this.winRect := InterpolateDockRect(this.DockRect(false), this.fullRect, this.expandT)
        this.ResetLayout()
        if staticChanged {
            this.ReleaseDockCache()
            this.popCacheKey := ""
        }
        if pillChanged
            this.pillCacheKey := ""
        this.lastFrame := ""
        this.SetFrameRate(8)
    }

    DisposeAllIcons() {
        old := this.allIcons
        this.allIcons := Map()
        if this.HasOwnProp("frameLocked") && this.frameLocked {
            this.deferredIcons.Push(old)
            return
        }
        DisposeDockIcons(old)
    }

    DockRect(expanded) {
        rect := ComputeDockedRect(this.edge, expanded, this.wa, this.scale, this.apps.Length)
        if expanded || this.pillMorphT = 0
            return rect
        focused := ComputeDockedRect(this.edge, false, this.wa, this.scale, this.apps.Length, true)
        return InterpolateDockRect(rect, focused, this.pillMorphT)
    }

    CleanupGraphics(*) {
        SetTimer(this.displayTimer, 0)
        if this.HasOwnProp("applyPending")
            this.applyPending := 0
        if this.HasOwnProp("livePending")
            this.livePending := 0
        if this.HasOwnProp("scanTimer")
            SetTimer(this.scanTimer, 0)
        for msg in [0x02E0, 0x007E, 0x001A]
            OnMessage(msg, this.displayHandler, 0)
        if this.contextMenu
            this.contextMenu.Dispose()
        if this.settingsWin
            this.settingsWin.Dispose()
        this.DisposeAllIcons()
        this.SetHiResTimer(false)
        this.ReleaseDockCache()
        this.ReleasePopCache()
        this.ReleaseBackdrops()
        this.dockSurface.Dispose()
        this.popSurface.Dispose()
        this.islandSurface.Dispose()
        this.memIslandSurface.Dispose()
        this.DisposeMemoryIcon()
        this.ReleaseTelemetryCaches()
        this.HideMemoryIsland()
    }

    ReleaseTelemetryCaches() {
        this.pillFrame := 0
        bmp := this.islandCacheBmp
        this.islandCacheBmp := 0
        if !this.DeferBitmap(bmp)
            DisposeCachedBitmap(&bmp)
        if this.HasOwnProp("memIslandCacheBmp") {
            bmp := this.memIslandCacheBmp
            this.memIslandCacheBmp := 0
            if !this.DeferBitmap(bmp)
                DisposeCachedBitmap(&bmp)
        }
    }

    ReleaseDockCache() {
        bmp := this.dockCacheBmp
        this.dockCacheBmp := 0
        this.dockCacheKey := ""
        if !this.DeferBitmap(bmp)
            DisposeCachedBitmap(&bmp)
    }

    ReleasePopCache() {
        if this.HasOwnProp("popCache") && this.popCache {
            if this.DeferSurface(this.popCache) {
                ; The queued surface is destroyed when the frame ends, so the dock must not keep
                ; drawing with it: it gets a fresh one right away and the bitmap pointer is dropped.
                this.popCache := LayeredSurface()
            } else {
                this.popCache.Dispose()
            }
        }
        this.popCacheBmp := 0, this.popCacheKey := ""
    }

    ; One frozen sample per opening, shared by all animation frames.
    BackdropStore(name) {
        prop := name "Backdrop"
        if !this.HasOwnProp(prop)
            this.%prop% := NewBackdrop()
        return this.%prop%
    }

    ReleaseBackdrops() {
        for name in ["dockBackdrop", "popBackdrop", "islandBackdrop", "memIslandBackdrop", "pillBackdrop"] {
            if this.HasOwnProp(name)
                FreeBackdrop(this.%name%)
        }
    }

    SetHiResTimer(enabled) {
        if enabled = this.hiResTimer
            return
        DllCall(enabled ? "winmm\timeBeginPeriod" : "winmm\timeEndPeriod", "UInt", 1)
        this.hiResTimer := enabled
    }

    SetFrameRate(period) {
        ; Re-arming SetTimer restarts its countdown, so a period that follows the measured paint
        ; cost re-arms on nearly every frame and every frame then idles for a whole extra period.
        ; Stay on the coarse phase steps and let the timer fire as soon as the last frame is done.
        period := Min(33, Max(8, period))
        if this.framePeriod != period {
            ; Without the high-resolution timer a 23 ms period rounds up to the next 15.6 ms
            ; tick, so an adaptive period has to keep it on or animation drops to 30 fps.
            this.SetHiResTimer(period < 32)
            this.framePeriod := period
            SetTimer(this.frameTimer, period)
        }
    }

    SetupTray() {
        if FileExist(A_ScriptDir "\assets\icons\ai-dock.ico")
            TraySetIcon(A_ScriptDir "\assets\icons\ai-dock.ico")
        A_TrayMenu.Delete()
        A_TrayMenu.Add("Show / Hide Dock", ObjBindMethod(this, "ToggleDock"))
        A_TrayMenu.Add("Settings...", ObjBindMethod(this, "OpenSettings"))
        A_TrayMenu.Add("Pin / Auto-Hide", ObjBindMethod(this, "ToggleDock"))
        A_TrayMenu.Add("Refresh Quotas", ObjBindMethod(this, "RefreshQuota", true))
        A_TrayMenu.Add("Open Memory Hub", ObjBindMethod(this, "OpenMemoryHub"))
        A_TrayMenu.Add("Open Config (apps.ini)", (*) => RunHiddenNoWindow('notepad.exe "' A_ScriptDir '\data\apps.ini"', A_ScriptDir, true))
        A_TrayMenu.Add("Launch at Startup", ObjBindMethod(this, "ToggleStartup"))
        A_TrayMenu.Add("Reload", ReloadDesktop)
        A_TrayMenu.Add("Exit", (*) => ExitApp())
        A_TrayMenu.Default := "Show / Hide Dock"
        if this.IsStartupEnabled()
            A_TrayMenu.Check("Launch at Startup")
        A_IconHidden := false
    }

    EnsureTopmost(forceOrder := false, now := 0) {
        if !now
            now := NowMs()
        demoted := IsWindowBelowNonTopmost(this.gui.Hwnd)
        recovered := false
        if demoted {
            if forceOrder || !this.lastTopmostRecover || now - this.lastTopmostRecover >= 800 {
                RaiseTopmostWindow(this.gui.Hwnd, true)
                this.lastTopmostRecover := now
                recovered := true
            }
        } else if forceOrder {
            RaiseTopmostWindow(this.gui.Hwnd, false)
        }
        if recovered || forceOrder {
            if this.islandRect
                RaiseTopmostWindow(this.islandGui.Hwnd, recovered)
            if this.memIslandRect
                RaiseTopmostWindow(this.memIslandGui.Hwnd, recovered)
            popAbove := this.popVisible && this.popHover != 0
            if this.popVisible && !popAbove
                RaiseTopmostWindow(this.popGui.Hwnd, recovered)
            if this.settingsWin && (this.settingsWin.visible || this.settingsWin.closing)
                RaiseTopmostWindow(this.settingsWin.gui.Hwnd, recovered)
            if popAbove
                RaiseTopmostWindow(this.popGui.Hwnd, recovered)
            if this.contextMenu && this.contextMenu.IsVisible()
                RaiseTopmostWindow(this.contextMenu.gui.Hwnd, recovered)
        }
    }

    ToggleDock(*) {
        now := NowMs()
        DockToggleSticky(this.dockState)
        if this.dockState.expanded {
            this.EnsureTopmost(true, now)
            this.MaybeRefreshQuotaOnDemand(now)
        } else {
            this.popHover := 0
            this.StartPopoverDismiss(NowMs())
        }
        this.dismissedOverTrigger := false
        this.SyncTray()
        this.SetFrameRate(8)
    }

    SyncTray() {
        if this.dockState.stickyOpen
            A_TrayMenu.Check("Pin / Auto-Hide")
        else
            A_TrayMenu.Uncheck("Pin / Auto-Hide")
    }

    Peek() {
        now := NowMs()
        DockTriggerPeek(this.dockState, now, 1500)
        this.EnsureTopmost(true, now)
        this.dismissedOverTrigger := false
        this.SetFrameRate(8)
    }

    IsStartupEnabled() => !!FileExist(this.startupLink)

    ToggleStartup(*) => this.SetStartupEnabled(!this.IsStartupEnabled())

    SetStartupEnabled(enabled) {
        try {
            if enabled {
                icon := A_ScriptDir "\assets\icons\ai-dock.ico"
                FileCreateShortcut(A_AhkPath, this.startupLink, A_ScriptDir,
                    '"' A_ScriptFullPath '"', "AI Dock", FileExist(icon) ? icon : "", , 1)
                A_TrayMenu.Check("Launch at Startup")
            } else {
                if this.IsStartupEnabled()
                    FileDelete(this.startupLink)
                A_TrayMenu.Uncheck("Launch at Startup")
            }
            if this.settingsWin && this.settingsWin.visible
                this.settingsWin.Paint()
            return true
        } catch {
            TrayTip("Could not update the startup shortcut.", "AI Dock")
            return false
        }
    }

    EnsureQuotaLayers(appName, q) {
        if !q || !q.ok
            return []
        path := this.HasOwnProp("statePath") ? this.statePath : ""
        if !this.HasOwnProp("quotaOrderState")
            this.quotaOrderState := ReadQuotaSourceOrders(path)
        return OrderQuotaLayers(appName, QuotaLayerDefinitions(appName, q), this.quotaOrderState, A_Now, path)
    }

    LoadCurrentQuota(mtime := "") {
        if mtime = "" && FileExist(this.quotaPath)
            try mtime := FileGetTime(this.quotaPath) "|" FileGetSize(this.quotaPath)
        try {
            quotas := LoadQuotaCache(this.quotaPath)
            for name, q in quotas
                q.layers := this.EnsureQuotaLayers(name, q)
            this.tangmao := LoadTangmaoCache(this.quotaPath)
            this.quotaMtime := mtime
            return quotas
        }
        return this.HasOwnProp("quotas") ? this.quotas : Map()
    }

    IsQuotaCollectorRunning() {
        if !this.quotaPid
            return false
        processName := ""
        if ProcessExist(this.quotaPid)
            try processName := ProcessGetName(this.quotaPid)
        if processName != "node.exe" {
            this.quotaPid := 0
            this.quotaStartedAt := 0
            return false
        }
        if this.quotaStartedAt && NowMs() - this.quotaStartedAt > 60000 {
            try ProcessClose(this.quotaPid)
            this.quotaPid := 0
            this.quotaStartedAt := 0
            return false
        }
        return true
    }

    RefreshQuota(manual := false, *) {
        if !manual && this.HasOwnProp("settingsWin") && this.settingsWin && this.settingsWin.animMotion {
            this.quotaDeferred := true
            return
        }
        this.quotaDeferred := false
        if NowMs() < this.quotaBusyUntil || this.IsQuotaCollectorRunning()
            return
        if !FileExist(A_ScriptDir "\scripts\quota-collector.cjs")
            return
        this.quotaBusyUntil := NowMs() + (manual ? 10000 : 25000)
        nodeExe := FileExist("C:\Program Files\nodejs\node.exe") ? '"C:\Program Files\nodejs\node.exe"' : "node.exe"
        try {
            pid := RunHiddenNoWindow(nodeExe ' "' A_ScriptDir '\scripts\quota-collector.cjs"', A_ScriptDir)
            this.quotaPid := pid
            this.quotaStartedAt := NowMs()
            this.lastQuotaRefresh := NowMs()
        } catch as err {
            this.quotaPid := 0
            this.quotaStartedAt := 0
            if manual
                TrayTip("Could not start the quota collector.", "AI Dock " Chr(183) " Refresh Quotas")
        }
    }

    MaybeRefreshQuotaOnDemand(now) {
        if now - this.lastQuotaRefresh >= this.quotaPeriod
            this.RefreshQuota(false)
    }

    LoadCurrentContext(mtime := "") {
        if mtime = "" && FileExist(this.contextPath)
            try mtime := FileGetTime(this.contextPath)
        try {
            contexts := LoadContextCache(this.contextPath)
            for name, ctx in contexts
                ctx.tier := ComputeContextTier(ctx, this.settings)
            this.contextMtime := mtime
            this.contextRevision += 1
            return contexts
        }
        return this.HasOwnProp("contexts") ? this.contexts : Map()
    }

    IsContextCollectorRunning() {
        if !this.contextPid
            return false
        processName := ""
        if ProcessExist(this.contextPid)
            try processName := ProcessGetName(this.contextPid)
        if processName = "node.exe" {
            if NowMs() - this.contextStartedAt <= 60000
                return true
            try ProcessClose(this.contextPid)
        }
        this.contextPid := this.contextStartedAt := 0
        return false
    }

    RefreshContext(manual := false, *) {
        Critical()
        now := NowMs()
        if (!manual && now < this.contextBusyUntil) || this.IsContextCollectorRunning()
            return
        collector := A_ScriptDir "\scripts\context-collector.cjs"
        if !FileExist(collector)
            return
        this.contextBusyUntil := now + this.settings.contextRefreshSec * 1000
        nodeExe := FileExist("C:\Program Files\nodejs\node.exe") ? '"C:\Program Files\nodejs\node.exe"' : "node.exe"
        try {
            this.contextPid := RunHiddenNoWindow(nodeExe ' "' collector '"', A_ScriptDir)
            this.contextStartedAt := this.lastContextRefresh := now
        } catch {
            if manual
                TrayTip("Could not start the context collector.", "AI Dock")
        }
    }

    MaybeRefreshContextOnDemand(now) {
        if !this.lastContextRefresh || now - this.lastContextRefresh >= this.settings.contextRefreshSec * 1000
            this.RefreshContext()
    }

    TelemetryFrame(idx) {
        app := this.apps[idx]
        ctx := this.contexts.Get(app.name, this.emptyContext)
        if !ctx.ok
            ctx := this.emptyContext
        ctx.tier := ComputeContextTier(ctx, this.settings)
        return {name: app.name, badge: app.badge, context: ctx,
            quota: this.quotas.Get(app.name, 0), key: idx "|" this.contextRevision "|" this.quotaMtime}
    }

    LoadCurrentMemoryCache(mtime := unset) {
        if !IsSet(mtime) {
            mtime := ""
            try mtime := FileGetTime(this.memCachePath)
        }
        this.memCacheMtime := mtime
        return LoadMemoryCache(this.memCachePath)
    }

    LoadMemoryIcon() {
        path := A_ScriptDir "\assets\icons\memory-hub.png"
        img := 0
        if FileExist(path) && !DllCall("gdiplus\GdipLoadImageFromFile", "WStr", path, "Ptr*", &img)
            return img
        return 0
    }

    DisposeMemoryIcon() {
        bmp := this.memIcon
        this.memIcon := 0
        if !this.DeferBitmap(bmp)
            DisposeCachedBitmap(&bmp)
    }

    HideMemoryIsland() {
        if this.HasOwnProp("memIslandRect") && this.memIslandRect
            this.memIslandGui.Hide()
        this.memIslandRect := 0
        this.memIslandDrawKey := this.memIslandPresentedKey := ""
        this.memIslandCacheKey := ""
        BackdropInvalidate(this.BackdropStore("memIsland"))
    }

    IsMainDockReadyForIslands() => !this.HasOwnProp("expandT") || this.expandT >= 0.62

    ; Both islands share this tail; only the property names and the painter differ. One copy means a
    ; fix here cannot land in one island and miss the other.
    PresentIslandFrame(prefix, key, frame, full, r, painter, t, now) {
        surface := this.%prefix%Surface, gui := this.%prefix%Gui
        bmpName := prefix "CacheBmp", keyName := prefix "CacheKey"
        drawName := prefix "DrawKey", presentedName := prefix "PresentedKey", rectName := prefix "Rect"
        rebuilt := key != this.%keyName% || !this.%bmpName%
        if rebuilt {
            bmp := this.%bmpName%
            this.%bmpName% := 0
            DisposeCachedBitmap(&bmp)
            this.%bmpName% := RenderToCachedBitmap(full.w, full.h, painter.Bind(frame))
            this.%keyName% := key
        }
        alphaByte := Round(255 * Min(1, t))
        drawKey := key "|" r.x "|" r.y "|" r.w "|" r.h "|" alphaByte
        ; While the island moves it is drawn inside one window rectangle that covers its whole
        ; motion. The window shrinks to the island once the motion is over, so the margin around
        ; it does not take clicks meant for what lies behind.
        settled := !this.%prefix%Motion && r.w = full.w && r.h = full.h && r.x = full.x && r.y = full.y
        bounds := settled ? full : IslandWindowRect(full)
        inner := {x: r.x - bounds.x, y: r.y - bounds.y, w: r.w, h: r.h}
        drawKey .= "|" bounds.x "|" bounds.y "|" bounds.w "|" bounds.h
        repaint := !surface.lastBmp
        if rebuilt || repaint || drawKey != this.%drawName% {
            ; A rebuild must reach the screen even when the key is unchanged: SetAlpha only re-presents
            ; the pixels the surface already holds, which after a backdrop retry are the old ones.
            ; The same goes for a frame that moved inside the window: what is on screen is still the
            ; previous frame, so the frame has to be drawn again.
            if rebuilt || !surface.lastBmp || key != this.%presentedName% || drawKey != this.%drawName%
                || surface.lastW != bounds.w || surface.lastH != bounds.h
                || !surface.SetAlpha(bounds, gui.Hwnd, alphaByte / 255)
                surface.PresentBitmap(this.%bmpName%, inner, gui.Hwnd, alphaByte / 255, !!this.%prefix%Motion, bounds)
            this.%presentedName% := key
            if !this.%rectName% {
                gui.Show("NA x" bounds.x " y" bounds.y " w" bounds.w " h" bounds.h)
                this.%rectName% := r
                this.EnsureTopmost(true, now)
            }
            this.%drawName% := drawKey
        }
        this.%rectName% := r
    }

    UpdateMemoryIsland(now, mx, my, settingsAnim := false) {
        target := this.dockState.expanded && !this.dragging && this.IsMainDockReadyForIslands() ? 1 : 0
        if (this.memIslandMotion && this.memIslandMotion.to != target) || (!this.memIslandMotion && this.memIslandT != target)
            this.memIslandMotion := {from: this.memIslandT, to: target, start: now}
        if this.memIslandMotion {
            durs := ComputeAnimDurations(this.settings)
            step := StepPopoverMotion(this.memIslandMotion, now, durs.islandOpenMs, durs.islandCloseMs,
                this.settings.jellyBounce, this.settings.jellyBounce)
            this.memIslandT := step.t
            if step.done
                this.memIslandMotion := 0
        }
        if this.memIslandT <= 0.01 {
            if this.memIslandRect
                this.HideMemoryIsland()
            return false
        }
        dockAnchor := this.CanMagnify() && this.mag.active ? this.visualCapsuleRect : this.fullRect
        contextRect := this.islandRect ? ComputeIslandRect(this.edge, dockAnchor, this.wa, this.scale) : 0
        full := ComputeMemoryIslandRect(this.edge, dockAnchor, this.wa, this.scale, contextRect)
        if !this.memIslandRect && full.w
            this.memIslandSurface.Preallocate(full.w, full.h)
        r := ComputeIslandAnimatedRect(dockAnchor, full, this.memIslandT)
        hover := !!target && DockContains(r, mx, my)
        depth := this.settings.surfaceDepth
        memBackdrop := this.BackdropStore("memIsland")
        if BackdropRefresh(memBackdrop, full, now)
            this.memIslandCacheKey := ""
        frame := {rect: full, scale: this.scale, hover: hover, surfaceDepth: depth, icon: this.memIcon,
            memory: this.memoryCache, backdrop: memBackdrop, edgeFade: this.settings.edgeFade}
        key := this.memCacheMtime "|" full.w "|" full.h "|" full.vertical "|" hover "|" depth
            . "|" this.settings.edgeFade "|" this.settings.glassTint
        this.PresentIslandFrame("memIsland", key, frame, full, r, PaintMemoryIsland, this.memIslandT, now)
        return hover
    }

    HideIsland() {
        if this.islandRect
            this.islandGui.Hide()
        this.islandRect := this.islandDisplay := 0
        this.islandDrawKey := ""
        this.islandCacheKey := ""
        BackdropInvalidate(this.BackdropStore("island"))
    }

    UpdateIsland(now, mx, my, settingsAnim := false) {
        if !this.settings.showSecondIsland {
            this.islandT := this.islandMotion := 0
            this.HideIsland()
            return false
        }
        idx := this.activeTelemetryApp
        target := this.dockState.expanded && idx > 0 && !this.dragging && this.IsMainDockReadyForIslands() ? 1 : 0
        if target {
            if this.islandDisplay && this.islandDisplay.idx != idx {
                this.islandT := Min(this.islandT, 0.42)
                this.islandMotion := 0
                if this.popDisplay && this.popDisplay.hover = -2
                    this.HideQuotaPopover()
            }
            key := idx "|" this.contextRevision "|" this.quotaMtime
            if !this.islandDisplay || this.islandDisplay.key != key {
                this.islandDisplay := this.TelemetryFrame(idx)
                this.islandDisplay.idx := idx
            }
        }
        if (this.islandMotion && this.islandMotion.to != target) || (!this.islandMotion && this.islandT != target)
            this.islandMotion := {from: this.islandT, to: target, start: now}
        if this.islandMotion {
            durs := ComputeAnimDurations(this.settings)
            step := StepPopoverMotion(this.islandMotion, now, durs.islandOpenMs, durs.islandCloseMs,
                this.settings.jellyBounce, this.settings.jellyBounce)
            this.islandT := step.t
            if step.done
                this.islandMotion := 0
        }
        if this.islandT <= 0.01 || !this.islandDisplay {
            ; Keep a pending opening snapshot through its first frame.
            if this.islandRect
                this.islandGui.Hide()
            this.islandRect := 0
            this.islandDrawKey := ""
            if !target
                this.HideIsland()
            return false
        }
        dockAnchor := this.CanMagnify() && this.mag.active ? this.visualCapsuleRect : this.fullRect
        full := ComputeIslandRect(this.edge, dockAnchor, this.wa, this.scale)
        if !this.islandRect && full.w
            this.islandSurface.Preallocate(full.w, full.h)
        r := ComputeIslandAnimatedRect(dockAnchor, full, this.islandT)
        hover := !!target && DockContains(r, mx, my)
        frame := this.islandDisplay
        depth := this.settings.HasOwnProp("surfaceDepth") ? this.settings.surfaceDepth : 0
        frame.rect := full, frame.scale := this.scale, frame.hover := hover, frame.surfaceDepth := depth
        islandBackdrop := this.BackdropStore("island")
        if BackdropRefresh(islandBackdrop, full, now)
            this.islandCacheKey := ""
        frame.backdrop := islandBackdrop, frame.edgeFade := this.settings.edgeFade
        key := frame.key "|" full.w "|" full.h "|" full.vertical "|" hover "|" depth
            . "|" this.settings.edgeFade "|" this.settings.glassTint
        this.PresentIslandFrame("island", key, frame, full, r, PaintContextIsland, this.islandT, now)
        return hover
    }

    UpdateFocusedTelemetry(now, settingsAnim := false) {
        focused := this.activeApp
        idx := this.dockState.expanded && this.targetApp ? this.targetApp : focused
        this.activeTelemetryApp := idx && HasTelemetryForApp(this.apps[idx].name, this.quotas, this.contexts) ? idx : 0
        this.focusedTelemetry := this.settings.showTelemetryPill && !!this.activeTelemetryApp
        if this.activeTelemetryApp && !settingsAnim
            this.MaybeRefreshContextOnDemand(now)
        target := this.focusedTelemetry ? 1 : 0
        if (this.pillMotion && this.pillMotion.to != target) || (!this.pillMotion && this.pillMorphT != target)
            this.pillMotion := {from: this.pillMorphT, to: target, start: now}
        if this.pillMotion {
            motion := this.pillMotion
            durs := ComputeAnimDurations(this.settings)
            step := StepPopoverMotion(motion, now, durs.islandOpenMs, durs.islandCloseMs,
                this.settings.jellyBounce, this.settings.jellyBounce)
            this.pillMorphT := Min(1, Max(0, step.t))
            if step.done
                this.pillMotion := 0
        }
    }


    HideQuotaPopover() {
        this.ReleasePopCache()
        BackdropInvalidate(this.BackdropStore("pop"))
        if this.popVisible
            this.popGui.Hide()
        this.popVisible := false
        this.popKey := "", this.popShapeKey := ""
        this.popT := 0
        this.popMotion := 0
        this.popDisplay := 0
        this.SetPopoverClickThrough(true)
        this.ResetQuotaDeck()
    }

    RouteUiFrame(disp) {
        return {rect: disp.fullRect, full: disp.fullRect, scale: disp.scale, quota: disp.quota,
            routeUi: disp.HasOwnProp("routeUi") ? disp.routeUi : false,
            deck: disp.HasOwnProp("deck") ? disp.deck : 0, inset: PopoverInset(disp),
            surfaceDepth: this.settings.HasOwnProp("surfaceDepth") ? this.settings.surfaceDepth : 0}
    }

    RouteUiLayout(frame) {
        if !frame.deck || !frame.deck.layers.Length
            return 0
        layout := ComputeQuotaDeckLayout(frame)
        calloutKey := frame.deck.HasOwnProp("calloutKey") ? frame.deck.calloutKey : ""
        if calloutKey = "" || !frame.deck.HasOwnProp("lifts") || !frame.deck.lifts.Has(calloutKey)
            return layout
        parts := StrSplit(calloutKey, "|")
        item := layout.items[Integer(parts[1])]
        lift := frame.deck.lifts[calloutKey]
        if !RouteSwitchReady(lift) || QuotaCalloutAlpha(frame, layout, item, lift) <= 0.01
            return layout
        layout.calloutBox := QuotaCalloutBox(0, frame, layout, item, Integer(parts[2]))
        return layout
    }

    ; Card coordinates of a screen point, by the transform the card is presented with.
    RouteUiPoint(disp, animRect, px, py) {
        x := px - animRect.x, y := py - animRect.y
        if animRect.w != disp.fullRect.w || animRect.h != disp.fullRect.h {
            xf := UnfoldContentTransform(animRect, disp.fullRect, PopoverContentInset() * disp.scale)
            x := (x - xf.dx) / xf.cs, y := (y - xf.dy) / xf.cs
        }
        return {x: x, y: y}
    }

    RouteMixValue(now) {
        if !this.HasOwnProp("routeMixAt") || !this.routeMixAt || this.routeMixFrom = this.routeMixTo
            return this.routeMixTo
        t := Min(1.0, Max(0.0, (now - this.routeMixAt) / 460.0))
        return this.routeMixFrom + (this.routeMixTo - this.routeMixFrom) * (1 - (1 - t) ** 3)
    }

    RouteMix(now) {
        target := SettingsCodexRoute(this.settings) = "tangmao" ? 1.0 : 0.0
        if !this.HasOwnProp("routeMixTo") {
            this.routeMixFrom := target, this.routeMixTo := target, this.routeMixAt := 0
        }
        if this.routeMixTo != target {
            this.routeMixFrom := this.RouteMixValue(now), this.routeMixTo := target, this.routeMixAt := now
        }
        return this.RouteMixValue(now)
    }

    UpdateRouteButtonState(disp, now, mx, my, animRect) {
        if !this.HasOwnProp("routeBtn") {
            this.routeBtn := {hover: 0, sel: [0.0, 0.0], selVel: [0.0, 0.0], press: [0.0, 0.0], pressVel: [0.0, 0.0],
                hot: [0.0, 0.0], hotVel: [0.0, 0.0], last: 0}
        }
        btn := this.routeBtn
        live := disp.HasOwnProp("routeUi") && disp.routeUi && this.popT >= 0.995 && !this.popMotion
        hit := 0
        if live && IsSet(mx) && IsSet(my) {
            frame := this.RouteUiFrame(disp)
            pt := this.RouteUiPoint(disp, animRect, mx, my)
            hit := RouteButtonHitTest(frame, pt.x, pt.y, this.RouteUiLayout(frame))
        }
        btn.hover := hit
        dt := btn.last ? Min(40.0, Max(1.0, now - btn.last)) : 16.0
        btn.last := now
        selected := SettingsCodexRoute(this.settings) = "tangmao" ? 2 : 1
        held := hit > 0 && GetKeyState("LButton", "P")
        for i in [1, 2] {
            step := StepRouteSpring(btn.sel[i], btn.selVel[i], i = selected ? 1.0 : 0.0, dt, 170.0, 24.0)
            btn.sel[i] := step.value, btn.selVel[i] := step.velocity
            step := StepRouteSpring(btn.press[i], btn.pressVel[i], i = hit && held ? 1.0 : 0.0, dt, 320.0, 30.0)
            btn.press[i] := step.value, btn.pressVel[i] := step.velocity
            step := StepRouteSpring(btn.hot[i], btn.hotVel[i], i = hit ? 1.0 : 0.0, dt, 200.0, 26.0)
            btn.hot[i] := step.value, btn.hotVel[i] := step.velocity
        }
        settled := true
        for i in [1, 2] {
            if btn.sel[i] != (i = selected ? 1.0 : 0.0) || btn.press[i] != (i = hit && held ? 1.0 : 0.0)
                || btn.hot[i] != (i = hit ? 1.0 : 0.0)
                settled := false
        }
        this.routeAnim := !settled
        return live && hit > 0
    }

    SetPopoverClickThrough(through) {
        want := through ? 0x20 : 0
        if !this.HasOwnProp("popGui") || (this.HasOwnProp("popThrough") && this.popThrough = want)
            return
        style := DllCall("GetWindowLongPtr", "Ptr", this.popGui.Hwnd, "Int", -20, "Ptr")
        DllCall("SetWindowLongPtr", "Ptr", this.popGui.Hwnd, "Int", -20, "Ptr", (style & ~0x20) | want)
        this.popThrough := want
    }

    SetCodexRoute(route) {
        Critical()
        route := NormalizeCodexRoute(route)
        if SettingsCodexRoute(this.settings) = route
            return
        if route = "tangmao" && !CodexRouteKeyAvailable(true) {
            TrayTip("TANGMAO key missing. Route stays OpenAI.", "AI Dock")
            return
        }
        this.settings.codexCliRoute := route
        this.ApplySettings(true)
        if this.HasOwnProp("settingsWin") && this.settingsWin && this.settingsWin.visible
            this.settingsWin.Sync()
    }

    ; Opening asks for the full dwell so a fast sweep never expands anything. Switching an already
    ; open panel asks for a shorter one: deliberate browsing still feels instant, while sweeping
    ; across icons no longer rebuilds and re-entrances the deck once per icon.
    PopoverDwellMs(hasQuota) {
        delay := this.settings.popoverDelayMs
        return this.popVisible && hasQuota ? Max(60, Round(delay * 0.4)) : delay
    }

    StartPopoverDismiss(now) {
        if !this.popVisible || !this.popDisplay {
            this.HideQuotaPopover()
            return
        }
        if !this.popMotion || this.popMotion.to != 0
            this.popMotion := {from: this.popT, to: 0, start: now}
    }

    ResetQuotaDeck() {
        this.deckKey := "", this.deckLastTick := 0
        this.deckEntranceStarted := false, this.deckRevealAt := 0
        this.deckValues := [], this.deckAnim := [], this.deckTargets := []
        this.deckPendingLayer := 0, this.deckPendingSince := 0
        this.deckHoverLayer := 0, this.deckActive := false, this.lastPopDeckSig := ""
        this.deckPetal := 0
        this.petalLifts := Map()
        this.calloutKey := ""
        this.deckCommitX := -9999, this.deckCommitY := -9999, this.deckLeftAt := -99999, this.deckLinger := false
    }

    QuotaDeckSignature(deck) {
        if !deck
            return ""
        ; The entrance is fully described by reveal, which saturates once it is over. Raw elapsed
        ; time keeps climbing for ten seconds and would force a full popover repaint every frame.
        sig := Round(deck.reveal * 10000) "|" deck.hover
        if deck.HasOwnProp("petal")
            sig .= "|" deck.petal
        if deck.HasOwnProp("petalT")
            sig .= "|" Round(deck.petalT * 10000)
        if deck.HasOwnProp("lifts")
            for key, value in deck.lifts
                sig .= "|" key "=" Round(value * 10000)
        for _, value in deck.values
            sig .= "|" Round(value * 10000)
        return sig
    }

    UpdateQuotaDeckState(disp, now, mx := unset, my := unset) {
        if !disp.HasOwnProp("layers") || !disp.layers.Length || !disp.quota {
            disp.deck := 0, this.deckActive := false
            return false
        }
        key := disp.HasOwnProp("deckStructKey") ? disp.deckStructKey : (disp.hover "|" disp.contentKey)
        if !this.HasOwnProp("deckKey") || key != this.deckKey {
            this.ResetQuotaDeck()
            this.deckKey := key, this.deckLastTick := now
            Loop disp.layers.Length {
                this.deckValues.Push(0.0)
                this.deckAnim.Push({val: 0.0, from: 0.0, to: 0.0, t0: 0.0, vel: 0.0})
                this.deckTargets.Push(0.0)
            }
        }
        dtMs := Min(40.0, Max(1.0, now - this.deckLastTick))
        this.deckLastTick := now
        if !this.deckEntranceStarted && this.popT >= 0.78 {
            this.deckEntranceStarted := true
            this.deckRevealAt := now
        }
        elapsedMs := this.deckEntranceStarted ? Max(0.0, now - this.deckRevealAt) : 0.0
        totalMs := 110.0 + Max(0, disp.layers.Length - 1) * 115.0 + 750.0
        revealT := Min(1.0, elapsedMs / totalMs)
        r := disp.fullRect
        tracking := this.popT >= 0.995 && !this.popMotion && IsSet(mx) && IsSet(my) && DockContains(r, mx, my)
        x := tracking ? mx - r.x : -1, y := tracking ? my - r.y : -1
        ; A pointer that rests on a still deck changes nothing, unless a lingering petal is still
        ; waiting for its moment to pass. The resting pointer counts as still on its petal.
        if !this.deckActive && disp.HasOwnProp("deck") && disp.deck
            && disp.deck.pointerX = x && disp.deck.pointerY = y
            && !(this.HasOwnProp("deckLinger") && this.deckLinger) {
            this.deckLeftAt := now
            return false
        }
        this.deckLinger := false
        disp.deck := {layers: disp.layers, values: this.deckValues,
            reveal: 1.0 - (1.0 - revealT) ** 3,
            elapsedMs: elapsedMs, pointerX: x, pointerY: y,
            hover: this.deckHoverLayer, petal: this.deckPetal}
        ; The hit test has to see last frame's lifts, or a band that already moved outwards can no
        ; longer be reached by the pointer that is following it.
        previousLifts := Map()
        for liftKey, liftState in this.petalLifts
            previousLifts[liftKey] := liftState.val
        disp.deck.lifts := previousLifts
        hitFrame := {rect: r, full: r, scale: disp.scale, quota: disp.quota, deck: disp.deck,
            inset: PopoverInset(disp)}
        hit := tracking ? QuotaDeckHitDetail(hitFrame, x, y) : {index: 0, petal: 0}
        rawTarget := hit.index
        if tracking && rawTarget && hit.petal && rawTarget = this.deckHoverLayer && hit.petal = this.deckPetal
            this.deckLeftAt := now
        ; A pointer parked where the layer was committed keeps that layer even when the ring has
        ; moved out from under it, so an extracted layer does not drop back and re-catch.
        ; The callout hangs off the petal, so a pointer moving onto it has left the band. It
        ; counts as still hovering that petal, or the callout would retract before it could be read
        ; or its route switch clicked. The petal also lingers for a moment after the pointer leaves
        ; it, which bridges the gap between the petal and the box.
        if tracking && this.HasOwnProp("calloutKey") && this.calloutKey != "" {
            parts := StrSplit(this.calloutKey, "|")
            calloutLayer := Integer(parts[1]), calloutPetal := Integer(parts[2])
            ; The petal is only held while the pointer is on nothing else: off every band, or on
            ; its own layer's band between petals.
            if calloutLayer <= disp.layers.Length && (rawTarget = 0 || (rawTarget = calloutLayer && !hit.petal)) {
                ; The same card the switch is painted and hit-tested on, switch row included.
                calloutFrame := {rect: r, full: r, scale: disp.scale, quota: disp.quota, deck: disp.deck,
                    routeUi: disp.HasOwnProp("routeUi") ? disp.routeUi : false, inset: PopoverInset(disp)}
                layout := ComputeQuotaDeckLayout(calloutFrame)
                calloutItem := layout.items[calloutLayer]
                box := QuotaCalloutBox(0, calloutFrame, layout, calloutItem, calloutPetal)
                lift := disp.deck.lifts.Has(this.calloutKey) ? disp.deck.lifts[this.calloutKey] : 0
                if IsObject(box) && QuotaCalloutAlpha(calloutFrame, layout, calloutItem, lift) > 0.01 {
                    inside := x >= box.x && x <= box.x + box.w && y >= box.y && y <= box.y + box.h
                    ; Only a pointer that is really on the callout picks a dropped petal up again.
                    if inside
                        this.deckHoverLayer := calloutLayer, this.deckLeftAt := now
                    ; A pointer that has just left the petal keeps it a moment longer, so it can cross
                    ; the gap to the callout without the callout retracting.
                    if inside || (this.deckPetal = calloutPetal && this.deckHoverLayer = calloutLayer
                        && now - (this.HasOwnProp("deckLeftAt") ? this.deckLeftAt : -99999) <= 180) {
                        rawTarget := calloutLayer, hit.petal := calloutPetal
                        this.deckLinger := !inside
                    }
                }
            }
        }
        if tracking && this.deckHoverLayer > 0 && rawTarget != this.deckHoverLayer
            && Abs(x - this.deckCommitX) <= Round(5 * disp.scale)
            && Abs(y - this.deckCommitY) <= Round(5 * disp.scale) {
            rawTarget := this.deckHoverLayer
            ; The petal number belongs to the layer that was hit, so it cannot be carried over.
            hit.petal := 0
        }
        ; The petal is kept the same way, and only after the layer is settled, or a ring that slid
        ; away would clear the petal before the layer protection had a chance to run. A pointer that
        ; has not moved also keeps its petal when the moving ring would hand it a different one.
        if tracking && this.deckHoverLayer && this.deckPetal && rawTarget = this.deckHoverLayer
            && hit.petal != this.deckPetal
            && Abs(x - this.deckCommitX) <= Round(6 * disp.scale)
            && Abs(y - this.deckCommitY) <= Round(6 * disp.scale)
            hit.petal := this.deckPetal
        ; A petal only counts once its layer is committed, so a pending layer switch can never paint
        ; the new petal number on the old layer.
        this.deckPetal := (rawTarget && rawTarget = this.deckHoverLayer) ? hit.petal : 0
        disp.deck.petal := this.deckPetal
        previousHover := this.deckHoverLayer
        if !tracking {
            this.deckHoverLayer := 0, this.deckPendingLayer := 0, this.deckPendingSince := 0
        } else if rawTarget = this.deckHoverLayer {
            this.deckPendingLayer := rawTarget, this.deckPendingSince := 0
        } else {
            if rawTarget != this.deckPendingLayer
                this.deckPendingLayer := rawTarget, this.deckPendingSince := now
            dwellMs := this.deckHoverLayer = 0 ? 135 : (rawTarget > 0 ? 110 : 90)
            if now - this.deckPendingSince >= dwellMs
                this.deckHoverLayer := rawTarget, this.deckPendingSince := 0
        }
        if this.deckHoverLayer != previousHover {
            if this.deckHoverLayer > 0
                this.deckCommitX := x, this.deckCommitY := y
            else
                this.deckCommitX := -9999, this.deckCommitY := -9999
        }
        target := this.deckHoverLayer
        disp.deck.hover := target
        pendingDwell := (this.deckPendingLayer != this.deckHoverLayer)
        ; Springs keep their velocity, so a target that flips mid-flight carries its momentum instead
        ; of restarting from rest.
        steps := Ceil(dtMs / 8.0), dtSec := dtMs / (1000.0 * steps)
        StepSpring(state, desired, stiffness, damping, maxMs := 0) {
            if state.to != desired {
                state.from := state.val, state.to := desired, state.t0 := now
            }
            if state.val = desired && state.vel = 0
                return false
            Loop steps {
                state.vel += (stiffness * (desired - state.val) - damping * state.vel) * dtSec
                state.val += state.vel * dtSec
            }
            ; The velocity gate is loose enough that a lightly damped spring stops repainting for an
            ; invisible wobble around its target. The time cap only applies where a spring is allowed
            ; to ring, so a stall cannot skip a layer straight to its end.
            if Abs(desired - state.val) < 0.002 && Abs(state.vel) < 0.015
                || (maxMs > 0 && now - state.t0 > maxMs) {
                state.val := desired, state.vel := 0.0
                return false
            }
            return true
        }
        anyLayerMoving := false
        Loop disp.layers.Length {
            i := A_Index, desired := this.deckTargets[i] := i = target ? 1.0 : 0.0
            if StepSpring(this.deckAnim[i], desired, 115.0, 20.5)
                anyLayerMoving := true
            this.deckValues[i] := this.deckAnim[i].val
        }
        ; Every petal keeps its own lift, so the one being left finishes its own retraction while the
        ; next one rises. A petal only starts once its layer has finished growing, otherwise the petal
        ; races ahead of the ring and the whole move reads as a stutter.
        lifts := this.petalLifts
        activeKey := (this.deckHoverLayer && this.deckPetal) ? this.deckHoverLayer "|" this.deckPetal : ""
        layerReady := false
        if activeKey != "" {
            layerIndex := Integer(StrSplit(activeKey, "|")[1])
            if layerIndex <= this.deckValues.Length
                layerReady := this.deckValues[layerIndex] >= 0.98
                    && QuotaDeckLayerAppear(disp.deck, layerIndex) >= 0.99
        }
        if activeKey != "" && !lifts.Has(activeKey)
            lifts[activeKey] := {val: 0.0, from: 0.0, to: 0.0, t0: 0.0, vel: 0.0}
        petalMoving := false
        expired := []
        for key, state in lifts {
            if StepSpring(state, (key = activeKey && layerReady) ? 1.0 : 0.0, 180.0, 22.0, 1200)
                petalMoving := true
            else if key != activeKey
                expired.Push(key)
        }
        for key in expired
            lifts.Delete(key)
        liftValues := Map()
        for key, state in lifts
            liftValues[key] := state.val
        disp.deck.lifts := liftValues
        disp.deck.petal := this.deckPetal
        disp.deck.petalT := activeKey != "" ? lifts[activeKey].val : 0.0
        ; The callout belongs to the petal that was committed, not to whichever lift happens to be the
        ; largest this frame, and it keeps that petal while it fades out.
        if activeKey != ""
            this.calloutKey := activeKey
        else if this.calloutKey != "" {
            held := lifts.Has(this.calloutKey) ? lifts[this.calloutKey].val : 0.0
            if held <= 0.001
                this.calloutKey := ""
        }
        disp.deck.calloutKey := this.calloutKey
        this.deckActive := !this.deckEntranceStarted || elapsedMs < totalMs || pendingDwell || petalMoving || anyLayerMoving
        return this.deckActive
    }

    PopoverSnapshotKey(hover) {
        ; Position is deliberately absent. The magnified card moves every frame, and keying on it
        ; threw the popover cache away on every frame too, so the cheap move path never ran. The
        ; animated rect follows the anchor instead.
        wa := this.wa
        fade := this.EdgeFadeSetting()
        key := hover "|" this.edge "|" this.scale "|" wa.l "," wa.t "," wa.r "," wa.b "|" fade
        if hover = -3
            return key "|" this.memCacheMtime
        if hover = -2
            return key "|" this.activeTelemetryApp "|" this.contextRevision "|" this.quotaMtime
        app := this.apps[hover], q := this.quotas.Get(app.name, 0)
        active := this.targetApp ? this.targetApp : this.activeApp
        key .= "|" app.name "|" (hover = active ? "active" : this.windows[hover] ? "running" : "idle")
        if q && q.ok
            key .= "|" QuotaContentSignature(q)
        if app.name = "Codex"
            key .= "|" TangmaoSignature(this.HasOwnProp("tangmao") ? this.tangmao : 0)
        return key "|" this.fullRect.w "|" this.fullRect.h
    }

    PopoverAnchor(hover) {
        if hover = -3 {
            r := this.memIslandRect
            return r ? {r: r, card: {x: 0, y: 0, w: r.w, h: r.h}} : 0
        }
        if hover = -2 {
            r := this.islandRect
            return r ? {r: r, card: {x: 0, y: 0, w: r.w, h: r.h}} : 0
        }
        if this.mag.active && this.CanMagnify() {
            item := this.magLayout.items[hover]
            r := this.fullRect.Clone(), card := item.cardRect.Clone()
            bulge := Round(item.bulge)
            if r.vertical
                r.w += bulge
            else
                r.h += bulge
            if this.edge = "right"
                r.x -= bulge, card.x += bulge
            if this.edge = "bottom"
                r.y -= bulge, card.y += bulge
            return {r: r, card: card}
        }
        r := this.winRect
        card := DockCardRect(r.vertical, hover, this.scale)
        sx := r.w / this.fullRect.w, sy := r.h / this.fullRect.h
        return {r: r, card: {x: Round(card.x * sx), y: Round(card.y * sy), w: Round(card.w * sx), h: Round(card.h * sy)}}
    }

    ; The anchor moves with the dock; only the position has to follow, and the painted pixels do not.
    FollowPopoverAnchor(disp) {
        if !disp.HasOwnProp("popW") || !disp.HasOwnProp("fullRect")
            return true
        anchor := this.PopoverAnchor(disp.hover)
        if !anchor
            return true
        rect := ComputePopoverRect(this.edge, anchor.r, anchor.card, this.wa, this.scale,
            disp.lineCount, disp.popW, disp.popH, this.SettingsAvoidRect())
        if rect.w != disp.fullRect.w || rect.h != disp.fullRect.h
            return false
        disp.fullRect.x := rect.x, disp.fullRect.y := rect.y
        return true
    }

    SettingsAvoidRect() {
        if !this.HasOwnProp("settingsWin")
            return 0
        win := this.settingsWin
        return win && win.visible && win.HasOwnProp("rect") ? win.rect : 0
    }

    ; A card grows by the room its glass needs to fade out in, so its content sits on the full
    ; frost. The fade is the one the snapshot was taken with, read once.
    BuildPopoverSnapshot(hover) {
        avoid := this.SettingsAvoidRect()
        fade := this.EdgeFadeSetting()
        if hover = -3 {
            mem := this.memoryCache
            popHeight := (MemoryHasDispatch(mem) ? 196 : 174) + (mem.HasOwnProp("coach") && mem.coach.ok ? 116 : 0)
            anchor := this.PopoverAnchor(hover)
            sized := SizePopoverCard(316, popHeight, this.scale, fade)
            rect := ComputePopoverRect(this.edge, anchor.r, anchor.card, this.wa, this.scale, 0, sized.w, sized.h, avoid)
            return {hover: hover, edge: this.edge, fullRect: rect, scale: this.scale, quota: 0, name: "Memory Hub",
                activeStatus: MemoryStatusState(mem).key, contentKey: "memory|" this.memCacheMtime, memoryDetail: mem,
                lineCount: 0, popW: sized.w, popH: sized.h, inset: sized.inset, edgeFade: fade}
        }
        if hover = -2 {
            active := this.activeTelemetryApp
            frame := this.TelemetryFrame(active)
            q := frame.quota
            lines := q && q.ok ? Min(2, q.lines.Length) : 0
            anchor := this.PopoverAnchor(hover)
            sized := SizePopoverCard(316, 148 + lines * 50, this.scale, fade)
            rect := ComputePopoverRect(this.edge, anchor.r, anchor.card, this.wa, this.scale, lines, sized.w, sized.h, avoid)
            return {hover: hover, edge: this.edge, fullRect: rect, scale: this.scale, quota: q,
                name: frame.name, activeStatus: "active", contentKey: frame.key, contextDetail: frame.context,
                lineCount: lines, popW: sized.w, popH: sized.h, inset: sized.inset, edgeFade: fade}
        }
        app := this.apps[hover]
        q := this.quotas.Get(app.name, 0)
        layers := q && q.ok && q.lines.Length > 0
            ? (q.HasOwnProp("layers") ? q.layers : this.EnsureQuotaLayers(app.name, q)) : []
        hasQuota := layers.Length > 0
        if hasQuota
            q.layers := layers
        lineCount := hasQuota ? q.lines.Length : 0
        routeUi := hasQuota && app.name = "Codex"
        tangmao := routeUi && this.HasOwnProp("tangmao") ? this.tangmao : 0
        popW := hasQuota ? (layers.Length ? QuotaDeckWidth(layers.Length, routeUi) : 316) : 164
        popH := hasQuota ? QuotaDeckHeight(layers.Length) + 2 * QuotaDeckPadPx() : 40
        sized := SizePopoverCard(popW, popH, this.scale, fade)
        active := this.targetApp ? this.targetApp : this.activeApp
        activeStatus := hover = active ? "active" : this.windows[hover] ? "running" : "idle"
        anchor := this.PopoverAnchor(hover)
        rect := ComputePopoverRect(this.edge, anchor.r, anchor.card, this.wa, this.scale, lineCount, sized.w, sized.h, avoid)
        contentKey := hasQuota ? "quota|" QuotaContentSignature(q) : activeStatus
        if routeUi
            contentKey .= "|" TangmaoSignature(tangmao)
        deckStructKey := hover "|" app.name
        for layer in layers {
            contentKey .= "|" layer.id ":" layer.order
            deckStructKey .= "|" layer.id ":" layer.order
        }
        return {hover: hover, edge: this.edge, fullRect: rect, scale: this.scale,
            quota: hasQuota ? q : 0, layers: layers, name: app.name, activeStatus: activeStatus, contentKey: contentKey,
            deckStructKey: deckStructKey, icon: this.allIcons.Get(app.name, 0), badge: app.badge,
            routeUi: routeUi, tangmao: tangmao,
            lineCount: lineCount, popW: sized.w, popH: sized.h, inset: sized.inset, edgeFade: fade}
    }

    EdgeFadeSetting() {
        return this.HasOwnProp("settings") && IsObject(this.settings) && this.settings.HasOwnProp("edgeFade")
            ? this.settings.edgeFade : 100
    }

    UpdateQuotaPopover(hover, now, mx := unset, my := unset, settingsAnim := false) {
        effectiveHover := ((hover <= 0 && hover != -2 && hover != -3) || this.dragging || !this.dockState.expanded || this.expandT < 0.85) ? 0 : hover
        if this.HasOwnProp("settingsWin") && this.settingsWin && this.settingsWin.visible && !this.settingsWin.closing
            && IsSet(mx) && IsSet(my) && DockContains(this.settingsWin.curRect, mx, my)
            effectiveHover := 0
        if effectiveHover != this.popHover {
            this.popHover := effectiveHover
            this.popSince := now
            if effectiveHover = 0
                this.StartPopoverDismiss(now)
            else if this.popDisplay && this.popDisplay.hover = effectiveHover && this.popVisible {
                ; Returning to the icon that is already shown must not start a 1 to 1 animation.
                if this.popT < 1
                    this.popMotion := {from: this.popT, to: 1, start: now}
            } else if this.popVisible && (effectiveHover < 0 || !this.quotas.Has(this.apps[effectiveHover].name))
                this.StartPopoverDismiss(now)
            else if this.popVisible && this.popMotion && this.popMotion.to = 0
                ; Moving to another icon that has quota holds the open panel steady until the switch
                ; dwell elapses, so a fast sweep neither fades it out nor rebuilds it once per icon.
                ; A fade that was already running has to be turned around first or it would finish.
                this.popMotion := {from: this.popT, to: 1, start: now}
        }
        if effectiveHover != 0 {
            hasQuota := effectiveHover = -3 || effectiveHover = -2 || this.quotas.Has(this.apps[effectiveHover].name)
            if this.popDisplay && this.popDisplay.hover = effectiveHover && this.popVisible {
                snapshotKey := this.PopoverSnapshotKey(effectiveHover)
                if !this.popDisplay.HasOwnProp("snapshotKey") || this.popDisplay.snapshotKey != snapshotKey
                    || !this.FollowPopoverAnchor(this.popDisplay) {
                    this.popDisplay := this.BuildPopoverSnapshot(effectiveHover)
                    this.popDisplay.snapshotKey := snapshotKey
                    this.popKey := "", this.popShapeKey := ""
                }
                if (!this.popMotion && this.popT < 1) || (this.popMotion && this.popMotion.to = 0)
                    this.popMotion := {from: this.popT, to: 1, start: now}
            } else if now - this.popSince >= this.PopoverDwellMs(hasQuota) {
                if hasQuota && effectiveHover != -3
                    this.MaybeRefreshQuotaOnDemand(now)
                if this.popVisible {
                    this.popGui.Hide()
                    this.popVisible := false
                    this.popCacheKey := ""
                    BackdropInvalidate(this.BackdropStore("pop"))
                }
                this.popDisplay := this.BuildPopoverSnapshot(effectiveHover)
                this.popDisplay.snapshotKey := this.PopoverSnapshotKey(effectiveHover)
                this.popSurface.Preallocate(PopoverWindowRect(this.popDisplay.edge, this.popDisplay.fullRect,
                    this.popDisplay.scale).w, PopoverWindowRect(this.popDisplay.edge, this.popDisplay.fullRect,
                    this.popDisplay.scale).h)
                this.popT := 0
                this.popMotion := {from: 0, to: 1, start: now}
                this.popKey := "", this.popShapeKey := ""
            }
        }
        if this.popMotion {
            durs := ComputeAnimDurations(this.settings)
            step := StepPopoverMotion(this.popMotion, now, durs.popOpenMs, durs.popCloseMs,
                this.settings.jellyBounce, this.settings.jellyBounce)
            this.popT := step.t
            if step.done {
                closing := this.popMotion.to = 0
                this.popMotion := 0
                if closing {
                    this.HideQuotaPopover()
                    return
                }
            }
        }
        if !this.popDisplay || (!this.popMotion && this.popT <= 0) {
            if this.popVisible
                this.HideQuotaPopover()
            return
        }
        disp := this.popDisplay
        p0 := FrameLogOn() ? QpcMs() : 0
        this.UpdateQuotaDeckState(disp, now, mx, my)
        ProfEnd("popDeckState", p0)
        animRect := ComputePopoverAnimatedRect(disp.edge, disp.fullRect, disp.scale, this.popT)
        ; The window keeps one rectangle for the whole motion; the animated frame and the full
        ; card are placed inside it.
        canvas := PopoverWindowRect(disp.edge, disp.fullRect, disp.scale)
        anim := {x: animRect.x - canvas.x, y: animRect.y - canvas.y, w: animRect.w, h: animRect.h}
        full := {x: disp.fullRect.x - canvas.x, y: disp.fullRect.y - canvas.y,
            w: disp.fullRect.w, h: disp.fullRect.h}
        routeLive := disp.HasOwnProp("routeUi") && disp.routeUi
        this.SetPopoverClickThrough(!this.UpdateRouteButtonState(disp, now, mx, my, animRect))
        alphaByte := Round(255 * Min(1.0, Max(0.0, this.popT * 1.4)))
        depth := this.settings.HasOwnProp("surfaceDepth") ? this.settings.surfaceDepth : 0
        p0 := FrameLogOn() ? QpcMs() : 0
        deckSig := this.QuotaDeckSignature(disp.deck)
        ProfEnd("popDeckSig", p0)
        route := SettingsCodexRoute(this.settings)
        cacheKey := disp.hover "|" disp.contentKey "|" disp.scale "|" disp.fullRect.w "|" disp.fullRect.h "|" depth
            . "|" route "|" PopoverFade(disp) "|" this.settings.glassTint
        popBackdrop := this.BackdropStore("pop")
        ; A card that changed its size while it was open needs a sample of the new size, and its
        ; own window would cut that capture short or block it, so the window hides for that one
        ; capture and is shown again below, whether or not the rest of this paint completes.
        resized := false
        if this.popVisible && popBackdrop.captured && popBackdrop.HasOwnProp("askW")
            && (popBackdrop.askW != Round(disp.fullRect.w) || popBackdrop.askH != Round(disp.fullRect.h)) {
            this.popGui.Hide()
            this.popVisible := false
            this.popKey := "", this.popShapeKey := ""
            BackdropInvalidate(popBackdrop)
            resized := true
        }
        try {
            ; A sample is only taken while the card is hidden or while the store is still valid: a
            ; capture with the card visible would see the card itself and crop or reject it.
            if (!this.popVisible || popBackdrop.captured) && BackdropRefresh(popBackdrop, disp.fullRect, now) {
                this.popCacheKey := ""
                ; Only the first sample of a card starts its unfold; one taken for a new size
                ; leaves the motion where it is.
                if !resized && this.popMotion && this.popMotion.from = 0 && this.popMotion.to = 1
                    this.popMotion.start := NowMs()
            }
            if cacheKey != this.popCacheKey || !this.popCacheBmp {
                if !this.HasOwnProp("popCache") || !this.popCache
                    this.popCache := LayeredSurface()
                ; PresentBitmap scales the entire source DIB, including unused capacity.
                if this.popCache.w > disp.fullRect.w || this.popCache.h > disp.fullRect.h
                    this.ReleasePopCache()
                this.popKey := "", this.popShapeKey := "", this.lastPopDeckSig := ""
                frame := {rect: disp.fullRect, full: disp.fullRect, scale: disp.scale, backdrop: popBackdrop,
                    warnTokensK: this.settings.warnTokensK,
                    critTokensK: this.settings.critTokensK, warnPct: this.settings.warnPct, critPct: this.settings.critPct,
                    surfaceDepth: depth, route: route, edgeFade: PopoverFade(disp), inset: PopoverInset(disp),
                    quota: disp.quota, name: disp.name, activeStatus: disp.activeStatus, deck: disp.deck,
                    tangmao: disp.HasOwnProp("tangmao") ? disp.tangmao : 0,
                    icon: disp.HasOwnProp("icon") ? disp.icon : 0, badge: disp.HasOwnProp("badge") ? disp.badge : ""}
                if disp.HasOwnProp("contextDetail")
                    frame.contextDetail := disp.contextDetail
                if disp.HasOwnProp("memoryDetail")
                    frame.memoryDetail := disp.memoryDetail
                p0 := FrameLogOn() ? QpcMs() : 0
                this.popCache.RenderToSelf(disp.fullRect.w, disp.fullRect.h, PaintQuotaPopoverStatic.Bind(frame))
                ProfEnd("popStatic", p0)
                this.popCacheBmp := this.popCache.image
                this.popCacheKey := cacheKey
            }
            shapeKey := cacheKey "|" animRect.w "|" animRect.h "|" alphaByte
            key := shapeKey "|" animRect.x "|" animRect.y
            ; The liquid glint runs on a 6.2 s clock even after every spring settled, so a settled deck
            ; still repaints on a coarse bucket instead of freezing until the next pointer event.
            glintBucket := Round(now / 100)
            if !this.HasOwnProp("popGlintBucket")
                this.popGlintBucket := -1
            routeGap := PopoverRouteGap(this.HasOwnProp("routeAnim") && this.routeAnim,
                this.HasOwnProp("deckActive") && this.deckActive,
                this.HasOwnProp("routeMixTo") && this.RouteMixValue(now) != this.routeMixTo)
            if routeLive && !this.popMotion && shapeKey = this.popShapeKey && !this.popSurface.lastBmp
                && deckSig = this.lastPopDeckSig && this.HasOwnProp("lastRoutePaintAt")
                && now - this.lastRoutePaintAt < routeGap
                return this.MovePopover(animRect, alphaByte, key)
            if !routeLive && disp.deck && !this.popMotion && shapeKey = this.popShapeKey && !this.popSurface.lastBmp
                && !this.deckActive && deckSig = this.lastPopDeckSig && glintBucket = this.popGlintBucket
                return this.MovePopover(animRect, alphaByte, key)
            if disp.deck || routeLive || this.popMotion || this.popT != 1 {
                deckOverlay := 0
                if disp.deck || routeLive {
                    deck := disp.deck
                    if deck && this.popT < 0.995 {
                        deck := deck.Clone()
                        deck.contentA := UnfoldContentAlpha(this.popT)
                        deck.reveal *= deck.contentA
                    }
                    deckFrame := {rect: disp.fullRect, full: disp.fullRect, scale: disp.scale, deck: deck, quota: disp.quota,
                        inset: PopoverInset(disp),
                        icon: disp.icon, badge: disp.badge, 
                        surfaceDepth: depth, route: route, routeUi: routeLive, nowMs: now,
                        tangmao: disp.HasOwnProp("tangmao") ? disp.tangmao : 0,
                        routeMix: this.RouteMix(now), routeBtn: this.routeBtn}
                    deckOverlay := PaintGlassPopoverOverlay.Bind(deckFrame)
                }
                radius := disp.quota || disp.HasOwnProp("contextDetail") || disp.HasOwnProp("memoryDetail") ? 13 : 11
                p0 := FrameLogOn() ? QpcMs() : 0
                this.popSurface.PresentUnfolding(this.popCache, anim, full, disp.scale, this.popT,
                    radius, PopoverContentInset(), this.popGui.Hwnd, alphaByte / 255.0, deckOverlay, canvas)
                ProfEnd("popPresent", p0)
                if disp.deck
                    this.lastDeckPaintAt := now, this.lastPopDeckSig := deckSig, this.popGlintBucket := glintBucket
                if routeLive
                    this.lastRoutePaintAt := now
            } else if shapeKey = this.popShapeKey && this.popSurface.lastBmp
                return this.MovePopover(animRect, alphaByte, key)
            else {
                p0 := FrameLogOn() ? QpcMs() : 0
                this.popSurface.PresentBitmap(this.popCacheBmp, anim, this.popGui.Hwnd, alphaByte / 255.0, !!this.popMotion, canvas)
                ProfEnd("popPresent", p0)
            }
            if !this.popVisible {
                this.popGui.Show("NA x" canvas.x " y" canvas.y " w" canvas.w " h" canvas.h)
                this.popVisible := true
                this.EnsureTopmost(true, now)
            }
            this.popKey := key, this.popShapeKey := shapeKey
        } finally {
            if resized && !this.popVisible {
                this.popGui.Show("NA x" canvas.x " y" canvas.y " w" canvas.w " h" canvas.h)
                this.popVisible := true
            }
        }
    }

    ; The magnification moves the popover anchor every frame. When nothing else about the popover
    ; changed, re-presenting the surface that is already painted costs a fraction of a full repaint.
    MovePopover(animRect, alphaByte, key) {
        disp := this.popDisplay
        canvas := PopoverWindowRect(disp.edge, disp.fullRect, disp.scale)
        if key != this.popKey && this.popVisible && this.popSurface.lastW = canvas.w
            && this.popSurface.lastH = canvas.h
            this.popSurface.SetAlpha(canvas, this.popGui.Hwnd, alphaByte / 255.0)
        this.popKey := key
    }

    CanMagnify() => this.settings.magEnabled && this.dockState.expanded && this.expandT >= 0.99 && !this.expandMotion && !this.dragging && !this.snapMotion

    UpdateMagnification(now, mx, my) {
        full := this.fullRect
        if this.magLayout.edge != this.edge
            this.ResetLayout()
        layout := this.magLayout, mag := this.mag
        this.magSpringStepped := false
        dt := this.lastMagAt ? now - this.lastMagAt : 8.0
        this.lastMagAt := now
        this.visualCapsuleRect := full
        canMag := this.CanMagnify()
        if !canMag && (this.dragging || this.snapMotion || this.expandT < 0.99) {
            if mag.active || layout.totalExtra {
                ResetMagState(mag)
                UpdateMagLayout(layout, full, this.scale, 0, this.settings.magMaxScale, this.settings.magLift)
            }
            return false
        }
        lx := mx - full.x, ly := my - full.y
        trigger := canMag && DockVisualContains(layout, full, mx, my) && !DockContains(layout.grip, lx, ly)
        if !trigger && !mag.active
            return canMag
        axis := full.vertical ? ly : lx
        radius := this.settings.magRadius * 74 * this.scale
        settled := canMag && mag.active
        for i, item in layout.items {
            base := full.vertical ? item.base.y : item.base.x
            this.magTargets[i] := trigger ? ComputeMagTargetScale(axis, base, radius, this.settings.magMaxScale) : 1.0
            if mag.vels[i] || mag.scales[i] != this.magTargets[i] || item.scale != mag.scales[i]
                settled := false
        }
        if !settled {
            this.magSpringStepped := true
            StepMagState(mag, this.magTargets, dt, this.settings.jellyBounce)
            UpdateMagLayout(layout, full, this.scale, canMag && mag.active ? mag.scales : 0, this.settings.magMaxScale, this.settings.magLift)
        }
        if canMag && mag.active {
            cap := layout.capsule, visual := this.stretchedRect
            visual.x := full.x + cap.x, visual.y := full.y + cap.y
            visual.w := cap.w, visual.h := cap.h, visual.vertical := full.vertical
            this.visualCapsuleRect := visual
        }
        return canMag
    }

    HasRunningWindow() {
        for w in this.windows
            if w
                return true
        return false
    }

    ; Opt-in frame timing log (AIDOCK_FRAME_LOG=<path>): state update, paint and total per frame,
    ; flushed in batches so the logging itself cannot become the stutter it is measuring.
    LogFrame(stateMs, paintMs, totalMs, flags, slowName, slowMs) {
        static path := "", buf := [], seq := 0
        if path = "" {
            path := EnvGet("AIDOCK_FRAME_LOG")
            if path = ""
                return
        }
        seq += 1
        buf.Push(Format("{},{},{},{},{},{},{},{}{}", Round(stateMs, 2), Round(paintMs, 2), Round(totalMs, 2),
            flags, seq, Round(QpcMs(), 3), slowName, Round(slowMs, 2), FrameLogOn() ? "," FrameProfileText() : ""))
        if buf.Length >= 90 {
            text := ""
            for line in buf
                text .= line "`n"
            FileAppend(text, path)
            buf.Length := 0
        }
    }

    Tick() {
        ; While anything animates, frames run back to back in this thread. A timer wake-up
        ; carries up to 25 ms of jitter, which reads as a stutter even when frames are cheap.
        if this.frameRunning
            return
        this.frameRunning := true
        try {
            Loop {
                this.RunFrame()
                if !this.requestedFast
                    break
            }
        } finally {
            this.frameRunning := false
            ; Nothing animates (or the frame failed): a timer brings the loop back.
            SetTimer(this.frameTimer, Max(1, Round(FRAME_TARGET_MS)))
        }
    }

    RunFrame() {
        frameT0 := QpcMs()
        slowMs := 0.0, slowName := ""
        Critical()
        SetTimer(this.frameTimer, 0)
        CoordMode("Mouse", "Screen")
        if this.HasOwnProp("probePointer") {
            probe := this.probePointer
            pt := probe is Func ? probe.Call() : probe
            mx := pt.x, my := pt.y
        } else
            MouseGetPos(&mx, &my)
        now := NowMs()
        settingsAnim := !!(this.settingsWin && this.settingsWin.animMotion)
        if !settingsAnim && !this.dragging && (this.displayDirty || !this.lastDisplayCheck || now - this.lastDisplayCheck >= 500) {
            this.lastDisplayCheck := now
            this.displayDirty := false
            m0 := QpcMs(), this.SyncDisplayMetrics(), m1 := QpcMs()
            if m1 - m0 > slowMs
                slowMs := m1 - m0, slowName := "display"
        }
        if settingsAnim {
            this.settingsWin.StepAnim(now)
            settingsAnim := !!(this.settingsWin && this.settingsWin.animMotion)
        }
        settingsFx := this.settingsWin && this.settingsWin.FxLive() ? this.settingsWin.StepFx(now) : false
        if this.contextMenu && this.contextMenu.IsVisible()
            this.contextMenu.Step(now, mx, my)
        this.contextMenuOpen := !!(this.contextMenu && this.contextMenu.IsOpen())
        if !settingsAnim && (!this.lastTopmostCheck || now - this.lastTopmostCheck >= 400) {
            this.lastTopmostCheck := now
            m0 := QpcMs(), this.EnsureTopmost(false, now), m1 := QpcMs()
            if m1 - m0 > slowMs
                slowMs := m1 - m0, slowName := "topmost"
        }
        if !settingsAnim && this.HasOwnProp("quotaDeferred") && this.quotaDeferred {
            m0 := QpcMs(), this.RefreshQuota(), m1 := QpcMs()
            if m1 - m0 > slowMs
                slowMs := m1 - m0, slowName := "quotaSpawn"
        }
        if !settingsAnim && !this.dragging && now - this.lastQuotaPoll >= 1000 {
            this.lastQuotaPoll := now
            m0 := QpcMs()
            mtime := ""
            if FileExist(this.quotaPath)
                try mtime := FileGetTime(this.quotaPath) "|" FileGetSize(this.quotaPath)
            if mtime != this.quotaMtime {
                this.quotas := this.LoadCurrentQuota(mtime)
                this.popKey := "", this.popShapeKey := ""
            }
            m1 := QpcMs()
            if m1 - m0 > slowMs
                slowMs := m1 - m0, slowName := "quotaPoll"
        }
        if !settingsAnim && now - this.lastMemPoll >= 1000 {
            this.lastMemPoll := now
            m0 := QpcMs()
            mtime := ""
            try mtime := FileGetTime(this.memCachePath)
            if mtime != this.memCacheMtime {
                this.memoryCache := this.LoadCurrentMemoryCache(mtime)
                this.popKey := "", this.popShapeKey := ""
            }
            m1 := QpcMs()
            if m1 - m0 > slowMs
                slowMs := m1 - m0, slowName := "memPoll"
        }
        if !settingsAnim && now - this.lastContextPoll >= 1000 {
            this.lastContextPoll := now
            m0 := QpcMs()
            mtime := ""
            if FileExist(this.contextPath)
                try mtime := FileGetTime(this.contextPath)
            if mtime != this.contextMtime
                this.contexts := this.LoadCurrentContext(mtime)
            m1 := QpcMs()
            if m1 - m0 > slowMs
                slowMs := m1 - m0, slowName := "ctxPoll"
        }
        collapsed := this.DockRect(false)
        canMag := this.UpdateMagnification(now, mx, my)
        inside := (canMag ? DockVisualContains(this.magLayout, this.fullRect, mx, my) : DockContains(this.winRect, mx, my))
            || DockContains(DockEdgeStrip(this.edge, this.wa, collapsed, this.S(4)), mx, my)
        if !inside && this.islandRect && this.dockState.expanded
            inside := DockContains(this.islandRect, mx, my)
                || DockContains(ComputeDockBridgeRect(this.visualCapsuleRect, this.islandRect), mx, my)
        if !inside && this.memIslandRect && this.dockState.expanded
            inside := DockContains(this.memIslandRect, mx, my)
                || DockContains(ComputeDockBridgeRect(this.visualCapsuleRect, this.memIslandRect), mx, my)
        overSettings := this.settingsWin && this.settingsWin.visible && !this.settingsWin.closing
            && DockContains(this.settingsWin.curRect, mx, my)
        overPopover := false
        if !inside && !overSettings && this.popVisible && this.popDisplay {
            popRect := ComputePopoverAnimatedRect(this.popDisplay.edge, this.popDisplay.fullRect, this.popDisplay.scale, this.popT)
            overPopover := DockContains(popRect, mx, my)
            inside := overPopover
        }
        if this.contextMenuOpen
            inside := true
        if !inside
            this.dismissedOverTrigger := false
        if !this.dragging && !this.snapMotion && !this.dismissedOverTrigger {
            wasExpanded := this.dockState.expanded
            DockUpdateHover(this.dockState, inside, now, this.settings.hideDelayMs)
            if !wasExpanded && this.dockState.expanded
                this.EnsureTopmost(true, now)
        }
        if this.dragging
            this.MoveDrag(mx, my, now)
        this.AdvanceAnimations(now)
        baseCollapsed := this.DockRect(false)
        ctx := this.focusedTelemetry ? this.contexts.Get(this.apps[this.activeTelemetryApp].name, this.emptyContext) : this.emptyContext
        distance := ComputeEdgeDistance(this.edge, this.wa, baseCollapsed, mx, my)
        this.baseCollapsedRect := baseCollapsed
        this.breathAlertTier := ComputeContextTier(ctx, this.settings)
        breath := StepBreathState(this.breath, mx, my, now, now - this.lastBreathAt, distance,
            this.scale, this.focusedTelemetry, this.breathAlertTier, this.settings.breathLevel)
        if this.dockState.expanded {
            this.breath.nudgeActive := false
            this.breath.nudgeStart := -10000.0
            this.breath.nearZone := false
        }
        this.breathBaseFloat := breath.baseFloatPx
        this.breathNudgeElapsed := breath.nudgeElapsed
        this.breathNudgeAmp := breath.nudgeAmp
        breathDt := this.lastBreathAt ? Max(0, Min(64, now - this.lastBreathAt)) : 16
        this.lastBreathAt := now
        if !this.dockState.expanded && !this.dragging && !this.snapMotion {
            diff := this.targetBackdropLuma - this.backdropLuma
            this.backdropLuma += Abs(diff) < 0.004 ? diff : diff * (1 - Exp(-breathDt / 160.0))
        }
        this.breathAlpha := breath.alpha
        this.breathFloat := breath.floatPx
        floatedCollapsed := ApplyBreathFloat(baseCollapsed, this.edge, this.breathFloat, this.scale, this.settings.breathScale)

        this.fullRect := this.DockRect(true)
        if this.dragging {
            this.winRect := {x: Round(this.dragX), y: Round(this.dragY),
                w: this.dragSize.w, h: this.dragSize.h, vertical: this.dragSize.vertical}
        } else {
            rect := InterpolateDockRect(floatedCollapsed, this.fullRect, this.expandT)
            if this.snapMotion {
                t := (now - this.snapMotion.start) / 300
                rect := InterpolateDockRect(this.snapMotion.from, rect, EvalAppleSpring(t, this.settings.jellyBounce))
                if t >= 1
                    this.snapMotion := 0
            }
            this.winRect := rect
        }
        ; The state update above is the part that must not be interrupted. Everything below paints,
        ; and a paint can take a whole slot, so it runs unlocked and the surfaces it presents are
        ; protected by frameLocked instead of by the message lock.
        frameState := QpcMs() - frameT0
        Critical("Off")
        ; Window matching and the telemetry refresh both touch other processes: matching walks the
        ; window list, and the refresh spawns the context collector. They run unlocked so a slow
        ; window or a process launch cannot extend the state section that must not be interrupted.
        m0 := QpcMs(), this.RefreshWindows(), m1 := QpcMs()
        if m1 - m0 > slowMs
            slowMs := m1 - m0, slowName := "windows"
        indDt := this.HasOwnProp("lastIndAt") && this.lastIndAt ? Max(1, now - this.lastIndAt) : 8.0
        this.lastIndAt := now
        activeForInd := this.targetApp ? this.targetApp : this.activeApp
        indActive := this.HasOwnProp("indicators") && this.indicators
            ? StepIndicatorState(this.indicators, activeForInd, this.windows, indDt, this.settings.jellyBounce) : false
        m0 := QpcMs(), this.UpdateFocusedTelemetry(now, settingsAnim), m1 := QpcMs()
        if m1 - m0 > slowMs
            slowMs := m1 - m0, slowName := "telemetry"
        ; Sampling the desktop is a screen BitBlt that costs several milliseconds, so it runs
        ; unlocked here instead of extending the state section that must not be interrupted.
        if !this.dockState.expanded && !this.dragging && !this.snapMotion {
            foreground := DllCall("GetForegroundWindow", "Ptr")
            if now - this.lastBackdropSample >= 1500 || foreground != this.lastBackdropHwnd {
                this.lastBackdropSample := now, this.lastBackdropHwnd := foreground
                m0 := QpcMs()
                sample := SampleBackdropLuma(this.baseCollapsedRect, this.edge, this.wa, this.scale)
                m1 := QpcMs()
                if m1 - m0 > slowMs
                    slowMs := m1 - m0, slowName := "luma"
                if sample >= 0
                    this.targetBackdropLuma := sample
            }
        }
        this.frameLocked := true
        try {
            p0 := FrameLogOn() ? QpcMs() : 0
            islandHover := this.UpdateIsland(now, mx, my, settingsAnim)
            memHover := this.UpdateMemoryIsland(now, mx, my, settingsAnim)
            ProfEnd("islands", p0)
            hover := islandHover ? -2 : memHover ? -3 : this.dragging ? -1
                : canMag ? HitTestMagLayout(this.magLayout, mx - this.fullRect.x, my - this.fullRect.y)
                : this.HitTest(mx - this.winRect.x, my - this.winRect.y)
            if overPopover && this.popDisplay
                hover := this.popDisplay.hover
            if !this.contextMenuOpen {
                p0 := FrameLogOn() ? QpcMs() : 0
                this.UpdateQuotaPopover(hover, now, mx, my, settingsAnim)
                ProfEnd("popover", p0)
            }
            yieldActive := this.settingsWin && this.settingsWin.visible && !this.settingsWin.closing
                ? this.settingsWin.UpdateYield(now) : false
            settled := this.dockState.expanded && this.expandT >= 0.99 && !this.expandMotion && !this.dragging && !this.snapMotion
            canBreatheIcons := settled && this.settings.breathLevel > 0 && this.HasRunningWindow()
            this.iconBreathFade := canBreatheIcons ? Min(1.0, this.iconBreathFade + breathDt / 260.0) : 0.0
            pointerMoved := !this.HasOwnProp("lastFrameMouseX") || mx != this.lastFrameMouseX || my != this.lastFrameMouseY
            this.lastFrameMouseX := mx, this.lastFrameMouseY := my
            p0 := FrameLogOn() ? QpcMs() : 0
            this.RenderFrame(hover, now, mx, my, settingsAnim)
            ProfEnd("dockPaint", p0)
            framePaint := QpcMs() - frameT0 - frameState
            moving := this.dragging || this.expandMotion || this.highlightMotion || this.snapMotion
            || (!this.dockState.expanded && this.expandT > 0)
            || this.popMotion || (this.HasOwnProp("deckActive") && this.deckActive) || this.islandMotion || this.memIslandMotion || this.pillMotion || indActive
            || (this.popVisible && this.popDisplay && this.popDisplay.HasOwnProp("routeUi") && this.popDisplay.routeUi)
            || (this.contextMenu && this.contextMenu.IsAnimating())
            || settingsAnim
            fast := yieldActive || moving || this.magSpringStepped || (inside && pointerMoved) || settingsFx
            || (!this.dockState.expanded && (this.breath.energy > 0.06 || this.breath.nudgeActive))
            this.requestedFast := fast
        } finally {
            this.frameLocked := false
            this.FlushDeferredDisposes()
        }
        if fast
            this.WaitFrameSlot()
        this.LogFrame(frameState, framePaint, QpcMs() - frameT0,
            (moving ? "M" : "") (this.popVisible ? "P" : "") (this.HasOwnProp("mag") && this.mag.active ? "G" : "")
            (this.islandRect ? "I" : "") (this.memIslandRect ? "m" : ""),
            slowName, slowMs)
        ; Settings that arrived while the frame was painting are applied once no canvas is in
        ; use. The drain is atomic: an interruption between the two applies could otherwise let a
        ; newer commit run after the preview was dequeued and then be overwritten by the stale
        ; replay.
        Critical()
        try {
            if this.HasOwnProp("livePending") && this.livePending {
                copy := this.livePending, this.livePending := 0
                this.ApplySettingsLive(copy)
            }
            if this.HasOwnProp("applyPending") && this.applyPending {
                pending := this.applyPending, this.applyPending := 0
                ; Restore the committed snapshot: a preview that ran between the commit and the
                ; drain is unconfirmed and must not be what the save writes.
                if IsObject(pending.settings)
                    this.settings := pending.settings
                this.ApplySettings(pending.save, pending.rebuild)
            }
        } finally Critical("Off")
        Sleep(-1)
    }


    WaitFrameSlot() {
        ; One accumulated deadline. A frame that finishes inside its slot keeps the cadence; a
        ; frame that overran it starts the next one at once instead of waiting for a later slot,
        ; or a paint that is only slightly too slow would halve the frame rate.
        now := QpcMs()
        this.SetHiResTimer(true)
        next := this.HasOwnProp("nextFrameAt") ? this.nextFrameAt : now
        target := next + FRAME_TARGET_MS
        if target < now
            target := now
        this.nextFrameAt := target
        ; timeBeginPeriod makes DllCall("Sleep") accurate to about a millisecond, so the frame
        ; waits on a high-resolution timer in short chunks and only falls back to Sleep where the
        ; system has none. The remaining time is measured again after every chunk, so a hotkey or
        ; settings callback that used up the slot does not delay the next frame further.
        timer := this.WaitTimerHandle()
        if timer {
            due := Buffer(8, 0)
            Loop {
                remaining := target - QpcMs()
                if remaining <= 0.15
                    return
                ; Short chunks keep the window messages flowing while the frame waits.
                chunk := Min(remaining, 5)
                NumPut("Int64", -Round(chunk * 10000), due)
                if !DllCall("kernel32\SetWaitableTimer", "Ptr", timer, "Ptr", due,
                    "Int", 0, "Ptr", 0, "Ptr", 0, "Int", 0) {
                    ; A timer the system will not arm is as good as none: the next frames wait with Sleep.
                    this.WaitTimerHandle(true)
                    timer := 0
                    break
                }
                DllCall("kernel32\WaitForSingleObjectEx", "Ptr", timer, "UInt", Ceil(chunk) + 1, "Int", 0)
                Sleep(-1)
            }
        }
        Loop {
            remaining := target - QpcMs()
            if remaining <= 1.5
                break
            DllCall("Sleep", "UInt", Min(5, Max(1, Floor(remaining) - 1)))
            Sleep(-1)
        }
        if remaining > 0.2
            DllCall("Sleep", "UInt", 1)
    }

    ; The one-shot timer the frame waits on, created once. A system without high-resolution
    ; timers returns zero and the frame waits with Sleep instead. `drop` gives up a timer that
    ; the system refuses to arm, so the next frames wait with Sleep.
    WaitTimerHandle(drop := false) {
        global FrameWaitTimer
        if drop {
            if FrameWaitTimer
                DllCall("kernel32\CloseHandle", "Ptr", FrameWaitTimer)
            FrameWaitTimer := 0
            return 0
        }
        if !FrameWaitTimer {
            try FrameWaitTimer := DllCall("kernel32\CreateWaitableTimerExW", "Ptr", 0, "Ptr", 0,
                "UInt", CREATE_WAITABLE_TIMER_HIGH_RESOLUTION, "UInt", TIMER_ALL_ACCESS, "Ptr")
            catch
                FrameWaitTimer := 0
        }
        return FrameWaitTimer
    }

    ; A paint runs without the message lock, so a handler can reach a release while a frame is
    ; still drawing. Anything a frame might still touch is queued here and freed when the frame ends.
    DeferSurface(surface) {
        if !surface || !this.HasOwnProp("frameLocked") || !this.frameLocked
            return false
        this.deferredSurfaces.Push(surface)
        return true
    }

    DeferBitmap(bmp) {
        if !bmp || !this.HasOwnProp("frameLocked") || !this.frameLocked
            return false
        this.deferredBitmaps.Push(bmp)
        return true
    }

    FlushDeferredDisposes() {
        if !this.HasOwnProp("deferredSurfaces")
            return
        for icons in this.deferredIcons
            try DisposeDockIcons(icons)
        this.deferredIcons.Length := 0
        for surface in this.deferredSurfaces
            try surface.Dispose()
        this.deferredSurfaces.Length := 0
        for bmp in this.deferredBitmaps {
            try {
                stale := bmp
                DisposeCachedBitmap(&stale)
            }
        }
        this.deferredBitmaps.Length := 0
    }

    AdvanceAnimations(now) {
        bounce := this.settings.jellyBounce
        islandsOpen := (this.HasOwnProp("islandT") ? this.islandT : 0) > 0.35
            || (this.HasOwnProp("memIslandT") ? this.memIslandT : 0) > 0.35
        target := (this.dockState.expanded || islandsOpen) ? 1 : 0
        if this.expandMotion && this.expandMotion.to != target || !this.expandMotion && this.expandT != target
            this.expandMotion := {from: this.expandT, to: target, start: now}
        if this.expandMotion {
            motion := this.expandMotion
            durs := ComputeAnimDurations(this.settings)
            t := (now - motion.start) / (target ? durs.expandMs : durs.collapseMs)
            eased := target ? EvalAppleSpring(t, bounce) : EvalDismissEase(t, bounce)
            this.expandT := motion.from + (target - motion.from) * eased
            if t >= 1 {
                this.expandT := target
                this.expandMotion := 0
            }
        }
        if this.highlightMotion {
            motion := this.highlightMotion
            t := (now - motion.start) / 280
            pos := motion.from + (this.highlightTarget - motion.from) * EvalAppleSpring(t, bounce)
            this.highlightPos := Min(this.apps.Length, Max(1, pos))
            if t >= 1
                this.highlightMotion := 0
        }
    }

    DockQuotaKey() {
        ; The quota half of the frame key only changes when the quota data does, so it is built
        ; once per reload instead of on every frame.
        static sig := "", cached := ""
        cur := (this.HasOwnProp("quotaMtime") ? this.quotaMtime : "") "|"
            . (this.HasOwnProp("contextRevision") ? this.contextRevision : 0) "|" ObjPtr(this.quotas)
        if cur = sig
            return cached
        key := ""
        for name, quota in this.quotas {
            key .= "|" name "|" quota.ok "|" quota.lines.Length
            for idx, row in quota.lines {
                if idx > 2
                    break
                key .= "|" row.pct "|" row.timePct
            }
        }
        sig := cur, cached := key
        return key
    }

    PillCacheRect(liveRect) {
        ; The largest rect the breath float can reach from the resting pill. Rendering here once and
        ; scaling on present keeps the cache from being rebuilt on every frame of the float.
        base := this.HasOwnProp("baseCollapsedRect") && this.baseCollapsedRect ? this.baseCollapsedRect : liveRect
        maxFloat := this.settings.breathLevel >= 2 ? 8.7 : 6.2
        rect := ApplyBreathFloat(base, this.edge, maxFloat, this.scale, this.settings.breathScale)
        if liveRect.w > rect.w || liveRect.h > rect.h
            return liveRect
        return rect
    }

    ; The screen rect the capsule actually covers: the resting rect, widened by the magnification
    ; bulge when the layout is magnified.
    ; The backdrop is sampled over the whole canvas so the magnified capsule never needs the
    ; image resampled: its pixels stay where they were sampled.
    DockBackdropRect() {
        full := this.fullRect, canvas := this.magCanvas
        return {x: full.x - canvas.capX, y: full.y - canvas.capY, w: canvas.w, h: canvas.h}
    }

    DockBackdropOrigin() => {x: -this.magCanvas.capX, y: -this.magCanvas.capY}

    BreathTimeKey(settled, magnified, indActive, now, settingsAnim) {
        prev := this.HasOwnProp("idleGlowKey") ? this.idleGlowKey : ""
        key := DockBreathTimeKey(settled, magnified, indActive, now, this.iconBreathFade, settingsAnim, prev)
        if key != ""
            this.idleGlowKey := key
        return key
    }

    RenderFrame(hover := 0, now := 0, mx := unset, my := unset, settingsAnim := false) {
        if !now
            now := NowMs()
        static hints := Map("left", "←", "right", "→", "top", "↑", "bottom", "↓")
        hint := this.dragging ? hints.Get(this.dragEdge, "") : ""
        active := this.targetApp ? this.targetApp : this.activeApp
        r := this.winRect
        full := this.fullRect
        sticky := this.dockState.stickyOpen
        collapsed := this.expandT <= 0.04
        depth := this.settings.HasOwnProp("surfaceDepth") ? this.settings.surfaceDepth : 0
        alphaByte := Round(255 * (collapsed ? this.breathAlpha : Min(1.0, Max(0.25, this.expandT))))
        if collapsed {
            this.dockCacheKey := ""
            BackdropInvalidate(this.BackdropStore("dock"))
        }
        dockBackdrop := this.BackdropStore("dock")
        this.presentedRect := r
        if collapsed {
            lumaBucket := Round(this.backdropLuma * 24), detached := this.breathFloat >= 1.4
            ; The breath lengthens the pill on every frame of the float, so the size stays out of the
            ; key: the bitmap is rendered once at the largest rect the breath can reach and
            ; PresentBitmap scales it into the live rect.
            contentKey := "pill|" r.vertical "|" sticky "|" this.activeTelemetryApp
                . "|" this.edge "|" lumaBucket "|" detached "|d" depth
            if this.focusedTelemetry
                contentKey .= "|" this.contextRevision "|" this.quotaMtime
            pillBackdrop := this.BackdropStore("pill")
            ; The sample covers the pill at rest and at the top of its float, so the glass stays
            ; registered to the desktop through the whole breath. A failed sample drops to the
            ; flat plate and is tried again a second later.
            rest := this.HasOwnProp("baseCollapsedRect") && IsObject(this.baseCollapsedRect) ? this.baseCollapsedRect : r
            peak := this.PillCacheRect(r)
            sample := {x: Min(rest.x, peak.x) - 4, y: Min(rest.y, peak.y) - 4,
                w: Max(rest.x + rest.w, peak.x + peak.w) - Min(rest.x, peak.x) + 8,
                h: Max(rest.y + rest.h, peak.y + peak.h) - Min(rest.y, peak.y) + 8}
            stored := this.HasOwnProp("pillStoreRect") && IsObject(this.pillStoreRect) ? this.pillStoreRect : 0
            if stored && (sample.x < stored.x || sample.y < stored.y
                || sample.x + sample.w > stored.x + stored.w || sample.y + sample.h > stored.y + stored.h)
                pillBackdrop.captured := false
            if BackdropLive() && now - pillBackdrop.at >= 1000 {
                try {
                    if BackdropCapture(pillBackdrop, sample)
                        this.pillStoreRect := sample
                } catch as err {
                    pillBackdrop.captured := false
                    LogDockError(err, "PillBackdrop")
                }
                ; A resize inside the capture clears the stamp, so it is written once the attempt is over.
                pillBackdrop.at := now
                this.pillCacheKey := ""
            }
            if !this.HasOwnProp("pillStoreRect") || !IsObject(this.pillStoreRect)
                this.pillStoreRect := this.PillCacheRect(r)
            contentKey .= "|b" pillBackdrop.serial "|f" this.settings.edgeFade "|t" this.settings.glassTint
            if !pillBackdrop.captured
                contentKey .= "|plate"
            if contentKey != this.pillCacheKey || !this.pillFrame {
                telemetry := this.focusedTelemetry ? this.TelemetryFrame(this.activeApp) : 0
                this.pillFrame := {scale: this.scale, sticky: sticky, hasTelemetry: !!telemetry, 
                    edge: this.edge, backdropLuma: lumaBucket / 24.0, detached: detached, surfaceDepth: depth,
                    backdrop: pillBackdrop, edgeFade: this.settings.edgeFade,
                    context: telemetry ? telemetry.context : this.emptyContext, quota: telemetry ? telemetry.quota : 0}
                this.pillCacheKey := contentKey
            }
            if this.breath.nudgeActive && !this.dragging && !this.snapMotion {
                trailCanvas := ComputePillTrailCanvas(this.edge, this.baseCollapsedRect, this.scale, this.breathNudgeAmp, this.settings.breathScale)
                trailFrame := {canvas: trailCanvas, baseRect: this.baseCollapsedRect, edge: this.edge,
                    backdropLuma: lumaBucket / 24.0, scale: this.scale, alpha: this.breathAlpha, baseFloatPx: this.breathBaseFloat,
                    floatPx: this.breathFloat, nudgeElapsed: this.breathNudgeElapsed, nudgeAmp: this.breathNudgeAmp,
                    breathScale: this.settings.breathScale, alertTier: this.breathAlertTier, pillFrame: this.pillFrame,
                    storeRect: this.pillStoreRect}
                trailKey := "trail|" this.pillCacheKey "|" this.edge "|" trailCanvas.x "|" trailCanvas.y
                    . "|" trailCanvas.w "|" trailCanvas.h "|" this.settings.breathScale "|" Round(this.breathNudgeElapsed)
                    . "|" Round(this.breathAlpha * 255) "|" this.breathAlertTier
                this.presentedRect := trailCanvas
                if trailKey = this.lastFrame && trailCanvas.x = this.drawnX && trailCanvas.y = this.drawnY
                    && trailCanvas.w = this.drawnW && trailCanvas.h = this.drawnH && this.drawnAlpha = 255
                    return
                p0 := FrameLogOn() ? QpcMs() : 0
                this.dockSurface.PresentPainted(trailCanvas, PaintCollapsedPillTrail.Bind(trailFrame), this.gui.Hwnd, 1.0)
                ProfEnd("pillPresent", p0)
                this.lastFrame := trailKey
                this.drawnX := trailCanvas.x, this.drawnY := trailCanvas.y
                this.drawnW := trailCanvas.w, this.drawnH := trailCanvas.h
                this.drawnAlpha := 255
                return
            }
        } else {
            contentKey := this.edge "|" full.w "|" full.h "|" full.vertical "|" sticky "|" active
                . "|" this.highlightPos "|" this.selection "|" hover "|" hint "|" this.dragging
            for window in this.windows
                contentKey .= "|" (!!window)
            contentKey .= this.DockQuotaKey() "|d" depth "|f" this.settings.edgeFade
            settled := this.expandT >= 0.99 && !this.expandMotion && !this.dragging && !this.snapMotion
            breathActive := settled && this.HasRunningWindow() && this.iconBreathFade > 0.001
            magnified := this.CanMagnify() && this.mag.active
            indActive := this.HasOwnProp("indicators") && this.indicators && this.indicators.active
            if BackdropRefresh(dockBackdrop, this.DockBackdropRect(), now)
                this.dockCacheKey := "", this.lastFrame := ""
            if magnified || breathActive || indActive {
                canvas := magnified ? this.magCanvas : full
                if magnified
                    canvas.x := full.x - canvas.capX, canvas.y := full.y - canvas.capY
                this.presentedRect := canvas
                key := (magnified ? "mag|" : "live|") contentKey
                hasPointer := IsSet(mx) && IsSet(my)
                pointerInside := hasPointer && (magnified
                    ? DockVisualContains(this.magLayout, full, mx, my) : DockContains(full, mx, my))
                timeKey := ""
                if breathActive {
                    timeKey := this.BreathTimeKey(settled, magnified, indActive, now, settingsAnim)
                    key .= "|" this.iconBreathFade
                }
                ; Nothing in a settled magnified dock depends on the pointer or the clock
                ; unless the icons breathe, so a resting pointer must not repaint it.
                if magnified || breathActive
                    key := DockLiveFrameKey(key, now, breathActive ? timeKey : "rest", false, 0, 0)
                if magnified {
                    for zoom in this.mag.scales
                        key .= "|" Round(zoom * 1000)
                ; The frame where the magnification comes to rest is drawn through GDI+ and
                ; has to replace the last GDI frame even though nothing else changed.
                if magnified && this.magSpringStepped
                    key .= "|gdi"
                }
                if indActive {
                    for v in this.indicators.vis
                        key .= "|" Round(v * 1000)
                    for f in this.indicators.focus
                        key .= "|" Round(f * 1000)
                }
                if !(magnified && this.magSpringStepped)
                    && key = this.lastFrame && canvas.x = this.drawnX && canvas.y = this.drawnY
                    && canvas.w = this.drawnW && canvas.h = this.drawnH && alphaByte = this.drawnAlpha
                    return
                frame := this.magFrame
                frame.edge := this.edge, frame.snapHint := hint, frame.dragging := false
                frame.breathMs := breathActive ? now : -1
                frame.breathStrength := breathActive ? this.iconBreathFade : 0.0
                frame.breathLevel := this.settings.breathLevel
                frame.breathScale := this.settings.breathScale
                frame.rect := frame.full := full
                frame.canvas := magnified ? canvas : 0
                frame.magLayout := (this.magLayout && this.magLayout.edge = this.edge
                    && this.magLayout.items.Length = this.apps.Length) ? this.magLayout : 0
                frame.windows := this.windows, frame.quotas := this.quotas
                frame.sticky := sticky, frame.active := active, frame.selection := this.selection
                frame.highlight := this.highlightPos, frame.hover := hover
                frame.surfaceDepth := depth
                frame.indicators := this.HasOwnProp("indicators") ? this.indicators : 0
                frame.backdrop := dockBackdrop
                frame.backdropOrigin := this.DockBackdropOrigin()
                frame.blitDC := magnified && this.magSpringStepped ? this.dockSurface.dc : 0
                p0 := FrameLogOn() ? QpcMs() : 0
                this.dockSurface.PresentPainted(canvas, this.magPainter, this.gui.Hwnd, alphaByte / 255.0)
                ProfEnd("magPaint", p0)
                this.lastFrame := key
                this.drawnX := canvas.x, this.drawnY := canvas.y
                this.drawnW := canvas.w, this.drawnH := canvas.h, this.drawnAlpha := alphaByte
                return
            }
            if contentKey != this.dockCacheKey || !this.dockCacheBmp {
                this.ReleaseDockCache()
                frame := {edge: this.edge, rect: full, full: full, apps: this.apps, icons: this.icons, iconsBaked: true,
                    windows: this.windows, scale: this.scale, quotas: this.quotas, backdrop: dockBackdrop,
                    backdropOrigin: this.DockBackdropOrigin(),
                    glassOpacity: this.settings.glassOpacity, 
                    edgeFade: this.settings.edgeFade,
                    surfaceDepth: depth, indicators: this.HasOwnProp("indicators") ? this.indicators : 0,
                    expandT: 1.0, sticky: sticky, active: active, selection: this.selection,
                    highlight: this.highlightPos, hover: hover, snapHint: hint, dragging: this.dragging}
                p0 := FrameLogOn() ? QpcMs() : 0
                this.dockCacheBmp := RenderToCachedBitmap(full.w, full.h, PaintDockGlass.Bind(frame))
                ProfEnd("dockStatic", p0)
                this.dockCacheKey := contentKey
            }
        }
        ; Drag and snap can update position while the pixels stay identical.
        if contentKey = this.lastFrame && r.w = this.drawnW && r.h = this.drawnH && alphaByte = this.drawnAlpha
            && (!collapsed || (r.x = this.drawnX && r.y = this.drawnY)) {
            if r.x != this.drawnX || r.y != this.drawnY {
                if !DllCall("SetWindowPos", "Ptr", this.gui.Hwnd, "Ptr", 0, "Int", r.x, "Int", r.y,
                    "Int", 0, "Int", 0, "UInt", 0x15)
                    throw OSError()
                this.drawnX := r.x, this.drawnY := r.y
            }
            return
        }
        if collapsed {
            layer := {frame: this.pillFrame, rect: r, storeRect: this.pillStoreRect}
            if contentKey != this.lastFrame || r.w != this.drawnW || r.h != this.drawnH || alphaByte != this.drawnAlpha
                || r.x != this.drawnX || r.y != this.drawnY
                this.dockSurface.PresentPainted(r, PaintCollapsedPillLayer.Bind(layer), this.gui.Hwnd, alphaByte / 255.0)
        } else {
            bmp := this.dockCacheBmp
            if contentKey != this.lastFrame || this.dockSurface.lastBmp != bmp
                || !this.dockSurface.SetAlpha(r, this.gui.Hwnd, alphaByte / 255.0)
                this.dockSurface.PresentBitmap(bmp, r, this.gui.Hwnd, alphaByte / 255.0, !!this.expandMotion)
        }
        this.lastFrame := contentKey
        this.drawnX := r.x, this.drawnY := r.y
        this.drawnW := r.w, this.drawnH := r.h, this.drawnAlpha := alphaByte
    }

    HitTest(lx, ly) {
        if this.expandT <= 0.04 || !DockContains(this.winRect, this.winRect.x + lx, this.winRect.y + ly)
            return 0
        x := lx * this.fullRect.w / this.winRect.w
        y := ly * this.fullRect.h / this.winRect.h
        vertical := this.winRect.vertical
        dragRect := {x: 0, y: 0, w: vertical ? this.fullRect.w : this.S(22),
            h: vertical ? this.S(24) : this.fullRect.h}
        if DockContains(dragRect, x, y)
            return -1
        Loop this.apps.Length {
            if DockContains(DockCardRect(vertical, A_Index, this.scale), x, y)
                return A_Index
        }
        return 0
    }

    OnGlobalClick(*) {
        CoordMode("Mouse", "Screen")
        MouseGetPos(&mx, &my)
        if this.contextMenu && this.contextMenu.IsOpen() {
            if DockContains(this.contextMenu.curRect, mx, my)
                return
            this.contextMenu.Close()
            this.SetFrameRate(8)
        }
        if this.dragging || !this.dockState.expanded
            return
        if this.settingsWin && (this.settingsWin.visible || this.settingsWin.closing)
            && DockContains(this.settingsWin.curRect, mx, my)
            return
        inside := this.CanMagnify() ? DockVisualContains(this.magLayout, this.fullRect, mx, my)
            : DockContains(this.winRect, mx, my)
        if inside || (this.islandRect && DockContains(this.islandRect, mx, my))
            || (this.memIslandRect && DockContains(this.memIslandRect, mx, my))
            || (this.popVisible && this.popDisplay && DockContains(ComputePopoverAnimatedRect(this.popDisplay.edge,
                this.popDisplay.fullRect, this.popDisplay.scale, this.popT), mx, my))
            return
        DockDismiss(this.dockState)
        this.popHover := 0
        this.StartPopoverDismiss(NowMs())
        this.dismissedOverTrigger := DockContains(DockEdgeStrip(this.edge, this.wa,
            this.DockRect(false), this.S(4)), mx, my)
        this.SyncTray()
        this.SetFrameRate(8)
    }

    OnDockRightClick(wParam, lParam, msg, hwnd) {
        if !this.dockState.expanded || this.dragging
            || (hwnd != this.gui.Hwnd && hwnd != this.islandGui.Hwnd && hwnd != this.memIslandGui.Hwnd)
            return
        CoordMode("Mouse", "Screen")
        MouseGetPos(&mx, &my)
        inside := hwnd = this.gui.Hwnd
            ? (this.CanMagnify() ? DockVisualContains(this.magLayout, this.fullRect, mx, my) : DockContains(this.winRect, mx, my))
            : hwnd = this.memIslandGui.Hwnd ? this.memIslandRect && DockContains(this.memIslandRect, mx, my)
            : this.islandRect && DockContains(this.islandRect, mx, my)
        if !inside
            return
        this.pendingMenuX := mx
        this.pendingMenuY := my
        SetTimer(ObjBindMethod(this, "ShowDockContextMenu"), -1)
        return 0
    }

    ShowDockContextMenu(*) {
        if !this.dockState.expanded || this.dragging
            return
        this.HideQuotaPopover()
        this.popHover := 0
        if !this.contextMenu
            this.contextMenu := DockContextMenu(this)
        this.contextMenu.Open(this.pendingMenuX, this.pendingMenuY)
        this.contextMenuOpen := true
        this.EnsureTopmost(true)
    }

    HandleContextMenuAction(key, origin := 0) {
        switch key {
            case "settings": this.OpenSettings(origin)
            case "pin": this.ToggleDock()
            case "refresh": this.RefreshQuota(true)
            case "hide": this.HideDockFromMenu()
        }
    }

    HideDockFromMenu(*) {
        if this.contextMenu && this.contextMenu.IsOpen()
            this.contextMenu.Close()
        DockDismiss(this.dockState)
        this.HideQuotaPopover()
        this.popHover := 0
        this.SyncTray()
        this.SetFrameRate(8)
    }

    OnDockClick(wParam, lParam, msg, hwnd) {
        if hwnd = this.popGui.Hwnd {
            if this.popVisible && this.popDisplay && this.popDisplay.HasOwnProp("routeUi") && this.popDisplay.routeUi
                && this.popT >= 0.995 {
                lx := lParam & 0xFFFF, ly := (lParam >> 16) & 0xFFFF
                disp := this.popDisplay
                rect := ComputePopoverAnimatedRect(disp.edge, disp.fullRect, disp.scale, this.popT)
                canvas := PopoverWindowRect(disp.edge, disp.fullRect, disp.scale)
                frame := this.RouteUiFrame(disp)
                pt := this.RouteUiPoint(disp, rect, lx + canvas.x, ly + canvas.y)
                hit := RouteButtonHitTest(frame, pt.x, pt.y, this.RouteUiLayout(frame))
                if hit > 0
                    this.SetCodexRoute(hit = 2 ? "tangmao" : "openai")
            }
            return 0
        }
        if hwnd = this.memIslandGui.Hwnd && this.dockState.expanded {
            this.OpenMemoryHub()
            return 0
        }
        if hwnd = this.islandGui.Hwnd && this.dockState.expanded && this.activeTelemetryApp {
            now := NowMs()
            this.MaybeRefreshContextOnDemand(now)
            this.MaybeRefreshQuotaOnDemand(now)
            this.popHover := -2
            this.popSince := now - this.settings.popoverDelayMs
            if this.expandT >= 0.85
                this.UpdateQuotaPopover(-2, now)
            this.SetFrameRate(8)
            return 0
        }
        if hwnd != this.gui.Hwnd || !this.dockState.expanded
            return
        lx := lParam & 0xFFFF, ly := (lParam >> 16) & 0xFFFF
        sx := this.presentedRect.x + lx, sy := this.presentedRect.y + ly
        hit := this.CanMagnify() ? HitTestMagLayout(this.magLayout, sx - this.fullRect.x, sy - this.fullRect.y)
            : this.HitTest(sx - this.winRect.x, sy - this.winRect.y)
        if hit = -1 {
            if this.contextMenu && this.contextMenu.IsOpen()
                this.contextMenu.Close()
            ResetMagState(this.mag)
            this.lastDragMs := NowMs()
            this.dragging := true
            this.popHover := 0
            this.HideQuotaPopover()
            this.dragEdge := this.edge
            this.snapMotion := 0
            this.grabX := sx - this.winRect.x, this.grabY := sy - this.winRect.y
            this.dragX := this.winRect.x, this.dragY := this.winRect.y
            this.dragSize := this.winRect
            this.SetFrameRate(8)
        } else if hit > 0 {
            this.ActivateApp(hit)
        }
        return 0
    }

    MoveDrag(mx, my, now) {
        dtMs := this.lastDragMs ? now - this.lastDragMs : 8.0
        this.lastDragMs := now
        size := this.dragSize
        targetX := mx - this.grabX, targetY := my - this.grabY
        cx := targetX + size.w / 2, cy := targetY + size.h / 2
        wa := DockAreaAt(cx, cy, this.wa)
        edge := PickSnapEdge(cx, cy, wa)
        this.dragEdge := edge
        if GetKeyState("LButton", "P") {
            threshold := this.S(70)
            inset := this.S(10)
            snapX := edge = "left" ? wa.l + inset : wa.r - size.w - inset
            snapY := edge = "top" ? wa.t + inset : wa.b - size.h - inset
            vertical := edge = "left" || edge = "right"
            this.dragX := ApplyDragDamping(this.dragX, targetX, snapX, Abs(targetX - snapX), vertical ? threshold : 0, dtMs)
            this.dragY := ApplyDragDamping(this.dragY, targetY, snapY, Abs(targetY - snapY), vertical ? 0 : threshold, dtMs)
            return
        }
        cx := this.dragX + size.w / 2, cy := this.dragY + size.h / 2
        oldWa := this.wa
        this.wa := DockAreaAt(cx, cy, wa)
        this.edge := PickSnapEdge(cx, cy, this.wa)
        this.dragging := false
        this.snapMotion := {from: this.winRect, start: now}
        if this.settings.edge != this.edge {
            this.settings.edge := this.edge
            try SaveSettings(this.settingsPath, this.settings)
            catch
                TrayTip("Could not save dock settings.", "AI Dock")
            if this.settingsWin && this.settingsWin.visible
                this.settingsWin.Sync()
        }
        metrics := QueryDisplayMetrics(this.gui.Hwnd, this.wa)
        this.rawScale := metrics.scale
        fitScale := ComputeFitScale(metrics.scale, metrics.wa, this.edge, Max(1, this.apps.Length))
        if Abs(fitScale - this.scale) > 0.001 || !DisplayAreasEqual(oldWa, metrics.wa)
            this.ApplyDisplayMetrics(metrics.wa, metrics.scale, true)
        try IniWrite(this.edge, this.statePath, "Dock", "edge")
        catch as err
            TrayTip("Could not save the dock edge.", "AI Dock")
    }

    SaveBinding(idx, hwnd, appId) {
        name := this.apps[idx].name
        binding := this.appStateStore[name]
        binding.hwnd := hwnd, binding.appId := appId
        binding.writeHwnd := (binding.HasOwnProp("writeHwnd") && binding.writeHwnd) || hwnd != this.trackedHwnds[idx]
        binding.writeAppId := (binding.HasOwnProp("writeAppId") && binding.writeAppId) || appId != this.trackedAppIds[idx]
        this.appStateStore[name] := binding
        this.trackedHwnds[idx] := hwnd, this.trackedAppIds[idx] := appId
        if (!binding.writeHwnd && !binding.writeAppId) || NowMs() < this.bindingWriteRetryAt
            return
        try {
            if binding.writeHwnd {
                IniWrite(hwnd, this.statePath, name, "trackedHwnd")
                binding.writeHwnd := false
            }
            if binding.writeAppId {
                IniWrite(appId, this.statePath, name, "trackedAppId")
                binding.writeAppId := false
            }
            this.bindingWriteRetryAt := 0
        } catch {
            this.bindingWriteRetryAt := NowMs() + 3000
        }
    }

    CapturePendingLaunch(candidates) {
        pending := this.pendingLaunch
        if !pending
            return
        if NowMs() - pending.startedAt > 8000 {
            this.pendingLaunch := 0
            return
        }
        app := this.apps[pending.idx]
        for candidate in candidates {
            if !pending.knownHwnds.Has(candidate.hwnd) && MatchesAppExe(app, candidate.exe)
                && !HasExcludedSuffix(app, candidate.title) {
                appId := IsGenericBrowserAppId(candidate.appId)
                    ? this.trackedAppIds[pending.idx] : candidate.appId
                this.SaveBinding(pending.idx, candidate.hwnd, appId)
                this.pendingLaunch := 0
                return
            }
        }
    }

    ; Magnification, the indicator springs, the islands and the breathing pill all own the frame while
    ; they run, so the window walk waits for them instead of stalling a paint. The quota deck entrance
    ; shades four tubes per frame, so it owns the frame for exactly the same reason.
    IsWindowScanBusy() {
        return this.dragging || this.expandMotion || this.snapMotion || this.popMotion
            || (this.HasOwnProp("settingsWin") && this.settingsWin && this.settingsWin.animMotion)
            || this.highlightMotion || this.magSpringStepped
            || (this.HasOwnProp("indicators") && this.indicators && this.indicators.active)
            || this.islandMotion || this.memIslandMotion || this.pillMotion
            || (this.HasOwnProp("deckActive") && this.deckActive)
            || (!this.dockState.expanded && this.breath.energy > 0.06)
    }

    ScanWindowCandidates(*) {
        ; The window walk costs tens of milliseconds, so it never runs inside a frame, and while the
        ; dock is animating it is skipped outright instead of enumerating and then waiting to be
        ; consumed. The consumer re-runs it as soon as the dock has been starved for long enough.
        if this.IsWindowScanBusy() {
            this.scanDeferred := true
            return
        }
        this.scanDeferred := false
        try this.windowCandidates := GetWindowCandidates(this.wantedExes)
    }

    RefreshWindows(force := false) {
        now := NowMs()
        if !force && now - this.lastScan < 250
            return
        if !force && this.IsWindowScanBusy() && now - this.lastScan < 1500
            return
        this.lastScan := now
        ; The window walk is the expensive half and it runs on its own timer, unless that timer
        ; skipped it while the dock was animating.
        ; The walk itself only ever runs on the scan timer. Doing it here would put tens of
        ; milliseconds inside the frame's critical section and stall every message behind it.
        if force || !this.HasOwnProp("windowCandidates") {
            this.windowCandidates := GetWindowCandidates(this.wantedExes)
            this.scanDeferred := false
        }
        candidates := this.windowCandidates
        this.CapturePendingLaunch(candidates)
        foreground := WinExist("A")
        active := 0
        this.windows := []
        for idx, app in this.apps {
            hwnd := this.trackedHwnds[idx]
            appId := this.trackedAppIds[idx]
            best := PickBestWindowCandidate(app, candidates, hwnd, appId)
            if best && !HasExcludedSuffix(app, best.title) {
                hwnd := best.hwnd
                if !IsGenericBrowserAppId(best.appId)
                    appId := best.appId
            } else if hwnd {
                present := false
                for candidate in candidates {
                    if candidate.hwnd = hwnd {
                        present := true
                        break
                    }
                }
                if !present
                    hwnd := 0
            }
            this.SaveBinding(idx, hwnd, appId)
            this.windows.Push(best)
            for candidate in candidates {
                if candidate.hwnd = foreground && WindowMatches(app, candidate, hwnd, appId) {
                    active := idx
                    break
                }
            }
        }
        if active != this.activeApp && active && IsTelemetryApp(this.apps[active].name) {
            this.breath.switchUntil := now + 900
            this.RefreshContext(true)
        }
        RecordActiveApp(this.state, active)
        this.activeApp := active
        if this.targetApp && (active = this.targetApp || now >= this.targetUntil
            && !(this.pendingLaunch && this.pendingLaunch.idx = this.targetApp))
            this.targetApp := 0
        this.Highlight(this.targetApp ? this.targetApp : active)
    }

    Highlight(idx) {
        this.selection := idx
        if !idx || idx = this.highlightTarget
            return
        this.highlightTarget := idx
        if this.highlightPos
            this.highlightMotion := {from: this.highlightPos, start: NowMs()}
        else
            this.highlightPos := idx
    }

    Navigate(direction, *) {
        this.RefreshWindows(true)
        current := this.targetApp ? this.targetApp : this.state.current
        idx := GetNextRunningIndex(current, direction, this.windows)
        this.Peek()
        if idx > 0
            this.ActivateApp(idx, false)
    }

    EnsureMemoryHubServer(*) {
        hubDir := EnvGet("AMH_DIR") != "" ? EnvGet("AMH_DIR") : A_ScriptDir "\memory-hub"
        script := hubDir "\ensure-server.mjs"
        if !FileExist(script)
            return
        nodeExe := FileExist("C:\Program Files\nodejs\node.exe") ? '"C:\Program Files\nodejs\node.exe"' : "node.exe"
        try RunHiddenNoWindow(nodeExe ' "' script '" --port 47891', hubDir)
    }

    OpenMemoryHub(*) {
        for candidate in GetWindowCandidates(["chrome.exe", "msedge.exe"]) {
            if ((InStr(candidate.title, "共享记忆侧边栏") || InStr(candidate.title, "Memory Hub"))
                && !RegExMatch(candidate.title, "i)- (Google Chrome|Microsoft Edge)\s*$"))
                || InStr(candidate.appId, "memory-hub") {
                try {
                    if candidate.minmax = -1
                        WinRestore(candidate.hwnd)
                    WinActivate(candidate.hwnd)
                    return
                }
            }
        }
        hubDir := EnvGet("AMH_DIR") != "" ? EnvGet("AMH_DIR") : A_ScriptDir "\memory-hub"
        this.EnsureMemoryHubServer()
        try RunHiddenNoWindow('wscript.exe "' hubDir '\open-memory-hub.vbs"', A_ScriptDir, true)
    }

    PingPong(*) {
        this.Peek()
        this.RefreshWindows(true)
        idx := GetRunningPingPongTarget(this.state, this.windows)
        if idx > 0
            this.ActivateApp(idx, false)
    }

    ActivateApp(idx, allowLaunch := true, *) {
        this.targetApp := idx
        this.targetUntil := NowMs() + 1500
        this.Highlight(idx)
        this.SetFrameRate(8)
        app := this.apps[idx]
        candidates := GetWindowCandidates(this.wantedExes)
        candidate := PickBestWindowCandidate(app, candidates,
            this.trackedHwnds[idx], this.trackedAppIds[idx])
        try {
            if candidate {
                if WinGetMinMax(candidate.hwnd) = -1
                    WinRestore(candidate.hwnd)
                WinActivate(candidate.hwnd)
                now := NowMs()
                this.EnsureTopmost(true, now)
            } else {
                if !allowLaunch {
                    this.targetApp := 0
                    this.Highlight(this.activeApp)
                    return
                }
                if this.pendingLaunch && this.pendingLaunch.idx = idx
                    && NowMs() - this.pendingLaunch.startedAt < 3000
                    return
                if app.title_contains != "" || app.appid_contains != "" {
                    knownHwnds := Map()
                    for current in candidates {
                        if MatchesAppExe(app, current.exe) && !HasExcludedSuffix(app, current.title)
                            knownHwnds[current.hwnd] := true
                    }
                    this.pendingLaunch := {idx: idx, startedAt: NowMs(), knownHwnds: knownHwnds}
                }
                RunHiddenNoWindow(app.launch, A_ScriptDir, true)
            }
            this.RefreshWindows()
        } catch as err {
            this.targetApp := 0
            this.Highlight(this.activeApp)
            TrayTip("Could not activate " app.name ".", "AI Dock")
        }
    }
}

