#Requires AutoHotkey v2.0
#SingleInstance Off
; UI copy rule: English-only for all user-facing strings.
#NoTrayIcon
#Warn VarUnset, StdOut
#Warn Unreachable, StdOut
#Include settings-ui.ahk

MAG_SPREAD_PX := 52.0
OnError(HandleDockError)
EnablePerMonitorDpi()

if A_Args.Length >= 1 && A_Args[1] == "--selftest" {
    try {
        ExitApp(RunSelfTest())
    } catch as err {
        FileAppend("FAIL " err.Message " (line " err.Line ")`n", "*")
        ExitApp(1)
    }
}

; Keep headless tests outside the desktop instance guard.
dockMutex := AcquireDesktopMutex()
if !dockMutex
    ExitApp()

try {
    dock := AIDock(LoadApps(A_ScriptDir "\apps.ini"))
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
        path := logPath != "" ? logPath : A_ScriptDir "\ai-dock-error.log"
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
    SplitPath(path,, &dir)
    dir := dir != "" ? dir : A_WorkingDir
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
            icon := dir "\" icon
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
    for name in ["Codex", "Antigravity", "Qoder CN"] {
        if !sections.Has(name)
            continue
        entry := sections[name]
        lines := []
        count := entry.Get("line_count", "0")
        Loop (IsInteger(count) ? Max(0, Min(1000, Integer(count))) : 0) {
            fields := StrSplit(entry.Get("line" A_Index, ""), "|")
            if fields.Length >= 4 && IsNumber(fields[2]) {
                timePct := fields.Length >= 5 && IsNumber(fields[5]) ? Number(fields[5]) : -1
                lines.Push({label: fields[1], pct: Number(fields[2]), value: fields[3], reset: fields[4],
                    timePct: timePct})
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

EmptyMemoryCache() {
    return {ok: false, updatedAt: "", pending: 0, running: 0, failed: 0, handoffs: 0, projects: 0,
        latestTitle: "", latestAuthor: "", latestStatus: "", latestNext: "",
        latestJobTitle: "", latestJobTarget: "", latestJobStatus: ""}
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
        mem.%prop% := MemoryCacheText(meta.Get(key, ""))
    return mem
}

MemoryStatusState(mem) {
    if mem.running > 0
        key := "running", label := "Running " mem.running, color := 0xFF34D399
    else if mem.failed > 0
        key := "failed", label := "Failed " mem.failed, color := 0xFFF87171
    else if mem.pending > 0
        key := "pending", label := "Pending " mem.pending, color := 0xFFFBBF24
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

ComputePopoverRect(edge, dockRect, cardRect, wa, scale, lineCount, popW := 316, popH := 0) {
    S(px) => Round(px * scale)
    if popH = 0
        popH := 38 + lineCount * 50 + 28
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
    return {x: Max(wa.l + margin, Min(x, wa.r - margin - w)),
        y: Max(wa.t + margin, Min(y, wa.b - margin - h)), w: w, h: h}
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

QuotaMeter(g, x, y, w, h, pct, track, fill, timePct := -1, depth := 0) {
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
    if timePct >= 0 {
        tx := x + Round(w * Min(1, Max(0, timePct / 100)))
        casingW := Max(4, Round(h * 1.35)), casingH := Round(h * 2.5)
        coreW := Max(2.2, Round(h * 0.75)), coreH := Round(h * 1.9)
        GlassShape(g, tx - casingW / 2, y + (h - casingH) / 2, casingW, casingH, casingW / 2, 0xE00E1015)
        GlassShape(g, tx - coreW / 2, y + (h - coreH) / 2, coreW, coreH, coreW / 2, 0xFFFFFFFF,
            sc ? 0x48FFFFFF : 0x24FFFFFF, 0.75)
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
    S(px) => Round(px * frame.scale)
    full := frame.HasOwnProp("full") ? frame.full : frame.rect
    r := frame.rect, q := frame.HasOwnProp("quota") ? frame.quota : 0
    contextDetail := frame.HasOwnProp("contextDetail") && frame.contextDetail
    memoryDetail := frame.HasOwnProp("memoryDetail") && frame.memoryDetail
    depth := SurfaceDepthMode(frame)
    radius := S(q || contextDetail || memoryDetail ? 14 : 12)
    if r.w != full.w || r.h != full.h
        Gp("ScaleWorldTransform", "Ptr", g, "Float", r.w / full.w, "Float", r.h / full.h, "Int", 0)
    GlassShape(g, 0.75, 0.75, full.w - 1.5, full.h - 1.5, radius, 0xFA17191F, 0x90000000, 1, 0xFC101217)
    GlassShape(g, 1.75, 1.75, full.w - 3.5, full.h - 3.5, radius - 1, 0, depth ? 0x22FFFFFF : 0x36FFFFFF)
    PaintGlassRectDepth(g, 0.75, 0.75, full.w - 1.5, full.h - 1.5, radius, frame.scale, depth)
    if frame.HasOwnProp("glowMs")
        PaintPanelGlow(g, frame, full.w, full.h, frame.scale, q || contextDetail || memoryDetail ? 13 : 11, PopoverPalette(frame))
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
    GlassText(g, TelemetryUiText(q.header, "Quota"), S(14), S(7), S(q.stale ? 228 : 288), S(24), S(13), 1, 0xFFFFFFFF)
    if q.stale
        GlassText(g, "Cached", S(246), S(7), S(56), S(24), S(11), 1, 0xFFFBBF24, 2)
    PaintEtchedDivider(g, S(14), S(34), S(288), frame.scale, depth)
    for idx, row in q.lines {
        y := S(41 + (idx - 1) * 50)
        color := RingColor(Min(idx, 2), row.pct)
        if idx <= 2 {
            dot := S(6.5)
            PaintSculptedDot(g, S(14) + dot / 2, y + S(10), dot / 2, color, frame.scale, depth)
        }
        labelX := idx <= 2 ? S(26) : S(14)
        labelW := idx <= 2 ? S(186) : S(198)
        GlassText(g, TelemetryUiText(row.label), labelX, y, labelW, S(20), S(12), 1, 0xFFF1F5F9)
        GlassText(g, TelemetryUiText(row.value), S(214), y, S(88), S(20), S(12.5), 1, 0xFFFFFFFF, 2)
        QuotaMeter(g, S(14), y + S(23), S(288), S(4), row.pct, 0x28FFFFFF, color, ShowPaceTicks(frame) ? row.timePct : -1, depth)
        if row.timePct >= 0 {
            pace := PaceInfo(row.pct, row.timePct)
            meta := (TelemetryUiText(row.reset) != "" ? TelemetryUiText(row.reset) " · " : "") "Time " Round(row.timePct) "%"
            GlassText(g, meta, S(14), y + S(31), S(220), S(16), S(10.5), 0, 0xFFCBD5E1)
            GlassText(g, pace.text, S(236), y + S(31), S(66), S(16), S(10.5), 1, pace.color, 2)
        } else {
            meta := TelemetryUiText(row.reset) = "Full" ? "Full · timer idle" : (TelemetryUiText(row.reset) != "" ? TelemetryUiText(row.reset) " · " : "") "No reset cycle"
            GlassText(g, meta, S(14), y + S(31), S(288), S(16), S(10.5), 0, 0xFF94A3B8)
        }
    }
    y := full.h - S(24)
    PaintEtchedDivider(g, S(14), full.h - S(26), S(288), frame.scale, depth)
    GlassText(g, (q.stale ? "Cached · " : "Updated ") TelemetryUiText(q.updatedAt), S(14), y, S(170), S(20), S(10), 0, 0xFFA8B3C5)
    if !ShowPaceTicks(frame)
        return
    GlassShape(g, S(240), y + (S(20) - S(9)) / 2, S(2.6), S(9), S(1.3), 0xFFFFFFFF)
    GlassText(g, "Time left", S(247), y, S(55), S(20), S(10), 0, 0xFFA8B3C5, 2)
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
        return {wave: 0.0, scaleMul: 1.0, glowAlpha: 0.0, rimAlpha: 0.0, dotGlowAlpha: 0.0}
    s := Min(1.0, Max(0.0, strength)), mf := Min(1.0, Max(0.0, magFactor))
    angle := (nowMs / 3600.0) * 6.283185307179586 + (idx - 1) * 1.15
    raw := 0.5 - 0.5 * Cos(angle)
    wave := raw * raw * (3.0 - 2.0 * raw) * s
    calm := 1.0 - 0.65 * mf
    scaleAmp := active ? 0.032 : 0.024
    scaleMul := 1.0 + wave * scaleAmp * calm
    glowAlpha := active ? (6.0 * s + wave * (14.0 + 10.0 * calm)) : (wave * (10.0 + 10.0 * calm))
    rimAlpha := active ? (10.0 * s + wave * 46.0) : (wave * 34.0)
    dotGlowAlpha := active ? (20.0 * s + wave * 34.0) : (8.0 * s + wave * 22.0)
    return {wave: wave, scaleMul: scaleMul, glowAlpha: glowAlpha, rimAlpha: rimAlpha, dotGlowAlpha: dotGlowAlpha}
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
    try DllCall("gdiplus\GdiplusShutdown", "Ptr", token)
    finally {
        DllCall("FreeLibrary", "Ptr", blendModule)
        DllCall("FreeLibrary", "Ptr", module)
    }
}

Gp(name, args*) {
    ; Startup is exported without the Gdip prefix.
    status := DllCall("gdiplus\" (name = "Startup" ? "GdiplusStartup" : "Gdip" name), args*)
    if status
        throw Error("GDI+ " name " failed",, status)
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

    PresentCachedGlow(srcSurface, rect, scale, nowMs, glowPct, neonPct, pointer, radius, pal, inset, hwnd, windowAlpha := 1.0) {
        if !srcSurface || !srcSurface.dc || !srcSurface.image
            return false
        if this.painting || srcSurface.painting
            return false
        this.painting := true
        try {
            this.Ensure(rect.w, rect.h)
            this.lastBmp := 0
            g := this.graphics
            Gp("ResetWorldTransform", "Ptr", g)
            Gp("ResetClip", "Ptr", g)
            if rect.w = srcSurface.lastW && rect.h = srcSurface.lastH {
                if !DllCall("gdi32\BitBlt", "Ptr", this.dc, "Int", 0, "Int", 0, "Int", rect.w, "Int", rect.h,
                    "Ptr", srcSurface.dc, "Int", 0, "Int", 0, "UInt", 0x00CC0020)
                    throw OSError()
                DllCall("gdi32\GdiFlush")
            } else {
                this.ClearRect(rect.w, rect.h)
                Gp("SetCompositingQuality", "Ptr", g, "Int", 1)
                Gp("SetInterpolationMode", "Ptr", g, "Int", 3)
                Gp("DrawImageRectI", "Ptr", g, "Ptr", srcSurface.image, "Int", 0, "Int", 0, "Int", rect.w, "Int", rect.h)
            }
            if glowPct > 0
                PaintPanelGlow(g, {glowMs: nowMs, glowStrength: glowPct / 100.0, neonPct: neonPct, pointerLocal: pointer},
                    rect.w, rect.h, scale, radius, pal, inset)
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

    PresentUnfolding(srcSurface, curRect, fullRect, scale, t, nowMs, glowPct, neonPct, pointer, radius,
        fillTop, fillBot, rimColor, pal, inset, hwnd, windowAlpha := 1.0, depth := -1) {
        if !srcSurface || !srcSurface.dc || !srcSurface.image
            return false
        if t >= 0.995 && curRect.w = fullRect.w && curRect.h = fullRect.h
            return this.PresentCachedGlow(srcSurface, curRect, scale, nowMs, glowPct, neonPct, pointer, radius,
                pal, inset, hwnd, windowAlpha)
        if this.painting || srcSurface.painting
            return false
        this.painting := true
        try {
            this.Ensure(curRect.w, curRect.h)
            this.lastBmp := 0
            g := this.graphics
            Gp("ResetWorldTransform", "Ptr", g)
            Gp("ResetClip", "Ptr", g)
            this.ClearRect(curRect.w, curRect.h)
            Gp("SetCompositingQuality", "Ptr", g, "Int", 1)
            Gp("SetSmoothingMode", "Ptr", g, "Int", 4)
            Gp("SetPixelOffsetMode", "Ptr", g, "Int", 4)
            p := inset * scale
            w := Max(1, curRect.w - 2 * p), h := Max(1, curRect.h - 2 * p)
            r := Max(1, Min(radius * scale, w / 2, h / 2))
            shellPath := CreateRoundedRectPath(p, p, w, h, r)
            try {
                PaintGlassPath(g, shellPath, p, p, w, h, fillTop, 0x5A000000, 1, fillBot, true)
                Gp("Flush", "Ptr", g, "Int", 1)
                contentA := Min(1.0, Max(0.0, (t - 0.14) / 0.55))
                if contentA > 0.01 {
                    m := Max(2, Round((inset + 1) * scale))
                    clipW := Max(1, curRect.w - 2 * m), clipH := Max(1, curRect.h - 2 * m)
                    copyW := Min(fullRect.w, clipW), copyH := Min(fullRect.h, clipH)
                    srcX := (fullRect.w - copyW) // 2, srcY := (fullRect.h - copyH) // 2
                    dstX := (curRect.w - copyW) // 2, dstY := (curRect.h - copyH) // 2
                    r2 := Max(2, Round(2 * Max(1, r - 1)))
                    rgn := DllCall("gdi32\CreateRoundRectRgn", "Int", m, "Int", m, "Int", curRect.w - m + 1,
                        "Int", curRect.h - m + 1, "Int", r2, "Int", r2, "Ptr")
                    if !rgn
                        throw OSError()
                    try {
                        if !DllCall("gdi32\SelectClipRgn", "Ptr", this.dc, "Ptr", rgn)
                            throw OSError()
                        blend := 0x01000000 | (Round(255 * contentA) << 16)
                        if !DllCall("msimg32\AlphaBlend", "Ptr", this.dc, "Int", dstX, "Int", dstY,
                            "Int", copyW, "Int", copyH, "Ptr", srcSurface.dc, "Int", srcX, "Int", srcY,
                            "Int", copyW, "Int", copyH, "UInt", blend)
                            throw OSError()
                        DllCall("gdi32\GdiFlush")
                    } finally {
                        DllCall("gdi32\SelectClipRgn", "Ptr", this.dc, "Ptr", 0)
                        DllCall("gdi32\DeleteObject", "Ptr", rgn)
                    }
                }
                GlassShape(g, p + 1, p + 1, w - 2, h - 2, Max(1, r - 1), 0, rimColor)
                if depth >= 0
                    PaintUnfoldingBevel(g, shellPath, {x: p, y: p, w: w, h: h}, scale, depth, Min(1.0, Max(0.15, t * 1.15)))
                if glowPct > 0 && t > 0.05
                    PaintGlassBorderEffects(g, shellPath, {x: p, y: p, w: w, h: h}, nowMs, scale,
                        glowPct / 100.0 * Min(1.0, t * 1.3), pointer, pal.primary, pal.tint, neonPct / 100.0, pal.secondary)
                Gp("Flush", "Ptr", g, "Int", 1)
            } finally Gp("DeletePath", "Ptr", shellPath)
            this.lastW := curRect.w, this.lastH := curRect.h
            return this.SetAlpha(curRect, hwnd, windowAlpha)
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

    PresentBitmap(bmp, rect, hwnd, windowAlpha := 1.0, fastMode := false) {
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
            this.ClearRect(rect.w, rect.h)
            Gp("DrawImageRectI", "Ptr", g, "Ptr", bmp, "Int", 0, "Int", 0, "Int", rect.w, "Int", rect.h)
            Gp("Flush", "Ptr", g, "Int", 1)
            this.lastW := rect.w, this.lastH := rect.h, this.lastBmp := bmp
            this.SetAlpha(rect, hwnd, windowAlpha)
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
        alphaByte := Round(255 * Min(1, Max(0, windowAlpha)))
        NumPut("UInt", 0x01000000 | (alphaByte << 16), this.blend)
        if !DllCall("user32\UpdateLayeredWindow", "Ptr", hwnd, "Ptr", 0, "Ptr", this.point,
            "Ptr", this.size, "Ptr", this.dc, "Ptr", this.source, "UInt", 0, "Ptr", this.blend, "UInt", 2)
            throw OSError()
        return true
    }

    Dispose(*) {
        if this.graphics
            DllCall("gdiplus\GdipDeleteGraphics", "Ptr", this.graphics)
        if this.image
            DllCall("gdiplus\GdipDisposeImage", "Ptr", this.image)
        if this.oldBitmap
            DllCall("gdi32\SelectObject", "Ptr", this.dc, "Ptr", this.oldBitmap, "Ptr")
        if this.dib
            DllCall("gdi32\DeleteObject", "Ptr", this.dib)
        if this.dc
            DllCall("gdi32\DeleteDC", "Ptr", this.dc)
        this.graphics := this.image := this.oldBitmap := this.dib := this.dc := this.w := this.h := 0
        this.lastW := this.lastH := this.lastBmp := 0
    }

    __Delete() {
        this.Dispose()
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

EvalLiquidBulgeAt(u, items, vertical, scale, maxBulgeCap, bounds := 0) {
    if !items
        return 0.0
    if !bounds && items.HasOwnProp("rimBounds")
        bounds := items.rimBounds
    if bounds && (u <= bounds.lo || u >= bounds.hi)
        return 0.0
    sum := 0.0, sigma := 58.0 * scale
    for item in items {
        if item.factor <= 0.001
            continue
        center := vertical ? item.cy : item.cx
        peak := Min(maxBulgeCap, item.bulge * 0.46 + item.factor * 4.2 * scale)
        d := (u - center) / sigma
        sum += peak * Exp(-d * d)
    }
    if !sum || !bounds
        return sum
    d0 := Min(1.0, (u - bounds.lo) / bounds.taper)
    d1 := Min(1.0, (bounds.hi - u) / bounds.taper)
    return sum * d0 * d0 * (3 - 2 * d0) * d1 * d1 * (3 - 2 * d1)
}

CreateLiquidCapsulePath(x, y, w, h, radius, edge, items := 0, scale := 1.0) {
    if items {
        for item in items {
            if item.factor <= 0.001
                continue
            vertical := edge = "left" || edge = "right"
            r := Min(radius, w / 2, h / 2)
            bounds := vertical ? LiquidRimBounds(y, y + h, r) : LiquidRimBounds(x, x + w, r)
            if r <= 0 || bounds.hi <= bounds.lo
                break
            near := edge = "left" || edge = "top"
            axis := vertical ? (near ? x + w : x) : (near ? y + h : y)
            reverse := edge = "top" || edge = "right"
            ; GdipAddPathLine2 submits all 60 segments in a single call.
            points := Buffer(61 * 8)
            Loop 61 {
                t := (A_Index - 1) / 60.0
                u := bounds.lo + (bounds.hi - bounds.lo) * (reverse ? 1 - t : t)
                b := EvalLiquidBulgeAt(u, items, vertical, scale, 15.0 * scale, bounds)
                cross := near ? axis + b : axis - b
                NumPut("Float", vertical ? cross : u, "Float", vertical ? u : cross, points, (A_Index - 1) * 8)
            }
            return CreateRoundedRectPath(x, y, w, h, r, edge, points)
        }
    }
    return CreateRoundedRectPath(x, y, w, h, radius)
}

CreateRoundedRectPath(x, y, w, h, radius, edge := "", points := 0) {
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
            ; Clockwise arcs connect with straight tangents except at the liquid rim.
            static innerEdges := ["bottom", "left", "top", "right"]
            Loop 4 {
                i := A_Index
                ax := i = 2 || i = 3 ? x + w - diameter : x
                ay := i >= 3 ? y + h - diameter : y
                Gp("AddPathArc", "Ptr", path, "Float", ax, "Float", ay,
                    "Float", diameter, "Float", diameter, "Float", Mod(i + 1, 4) * 90, "Float", 90)
                if points && edge = innerEdges[i]
                    Gp("AddPathLine2", "Ptr", path, "Ptr", points, "Int", points.Size // 8)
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

PaintRadialBorderStroke(g, borderPath, cx, cy, spotR, strokeW, peakArgb) {
    spotPath := pBrush := pen := 0
    try {
        Gp("CreatePath", "Int", 0, "Ptr*", &spotPath)
        Gp("AddPathEllipse", "Ptr", spotPath, "Float", cx - spotR, "Float", cy - spotR,
            "Float", 2 * spotR, "Float", 2 * spotR)
        Gp("CreatePathGradientFromPath", "Ptr", spotPath, "Ptr*", &pBrush)
        Gp("SetPathGradientCenterColor", "Ptr", pBrush, "UInt", peakArgb)
        zeroBuf := Buffer(4, 0), cnt := 1
        NumPut("UInt", peakArgb & 0xFFFFFF, zeroBuf)
        Gp("SetPathGradientSurroundColorsWithCount", "Ptr", pBrush, "Ptr", zeroBuf, "Int*", &cnt)
        Gp("CreatePen2", "Ptr", pBrush, "Float", strokeW, "Int", 2, "Ptr*", &pen)
        Gp("DrawPath", "Ptr", g, "Ptr", pen, "Ptr", borderPath)
    } finally {
        status := 0
        if pen
            status |= DllCall("gdiplus\GdipDeletePen", "Ptr", pen)
        if pBrush
            status |= DllCall("gdiplus\GdipDeleteBrush", "Ptr", pBrush)
        if spotPath
            status |= DllCall("gdiplus\GdipDeletePath", "Ptr", spotPath)
        if status
            throw Error("GDI+ spotlight cleanup failed",, status)
    }
}

PaintLinearSweepStroke(g, borderPath, bounds, angleDeg, strokeW, colors, positions) {
    box := Buffer(16), stops := Buffer(colors.Length * 4), offsets := Buffer(positions.Length * 4)
    NumPut("Float", bounds.x, "Float", bounds.y, "Float", bounds.w, "Float", bounds.h, box)
    for i, color in colors {
        NumPut("UInt", color, stops, (i - 1) * 4)
        NumPut("Float", positions[i], offsets, (i - 1) * 4)
    }
    brush := pen := 0
    try {
        Gp("CreateLineBrushFromRectWithAngle", "Ptr", box, "UInt", colors[1], "UInt", colors[-1],
            "Float", angleDeg, "Int", 0, "Int", 3, "Ptr*", &brush)
        Gp("SetLinePresetBlend", "Ptr", brush, "Ptr", stops, "Ptr", offsets, "Int", colors.Length)
        Gp("CreatePen2", "Ptr", brush, "Float", strokeW, "Int", 2, "Ptr*", &pen)
        Gp("DrawPath", "Ptr", g, "Ptr", pen, "Ptr", borderPath)
    } finally {
        status := 0
        if pen
            status |= DllCall("gdiplus\GdipDeletePen", "Ptr", pen)
        if brush
            status |= DllCall("gdiplus\GdipDeleteBrush", "Ptr", brush)
        if status
            throw Error("GDI+ sweep cleanup failed",, status)
    }
}

PaintGlassBorderEffects(g, borderPath, bounds, nowMs, scale, intensity01, pointerLocal := 0, accentRgb := 0x38BDF8, tintStrength := 0.0, neon01 := 0.65, secondaryRgb := 0) {
    if !borderPath || intensity01 <= 0.005 || nowMs < 0
        return
    strength := Min(1.0, Max(0.0, intensity01)), tint := Min(1.0, Max(0.0, tintStrength))
    neon := Min(1.0, Max(0.0, neon01))
    c1 := accentRgb & 0xFFFFFF, c2 := (secondaryRgb ? secondaryRgb : c1) & 0xFFFFFF
    blendedRgb := LerpArgb(0x00FFFFFF, c1, Min(1.0, tint + 0.48 * neon))
    core := LerpArgb(0x00FFFFFF, c1, 0.35 * neon)
    tau := 6.283185307179586
    breath := 0.5 - 0.5 * Cos(tau * Mod(nowMs, 5200.0) / 5200.0)
    StrokeGlassPath(g, borderPath, Max(1.8, (3 + neon) * scale), (Round(strength * (8 + 14 * breath + 7 * neon)) << 24) | blendedRgb)
    StrokeGlassPath(g, borderPath, Max(0.9, scale), (Round(strength * (18 + 26 * breath)) << 24) | blendedRgb)

    angleDeg := Mod(nowMs, 6400.0) / 6400.0 * 360.0
    PaintLinearSweepStroke(g, borderPath, bounds, angleDeg, (2.2 + neon) * scale,
        [(Round(strength * 86 * neon) << 24) | c2, c2, c1, (Round(strength * (28 + 48 * neon)) << 24) | c1],
        [0.0, 0.34, 0.66, 1.0])
    PaintLinearSweepStroke(g, borderPath, bounds, angleDeg, 1.1 * scale,
        [core, core, (Round(strength * 96) << 24) | core], [0.0, 0.64, 1.0])

    if IsObject(pointerLocal) && pointerLocal.HasOwnProp("x") && pointerLocal.HasOwnProp("y") {
        px := pointerLocal.x, py := pointerLocal.y
        dx := Max(0.0, bounds.x - px, px - bounds.x - bounds.w)
        dy := Max(0.0, bounds.y - py, py - bounds.y - bounds.h)
        dist := Sqrt(dx * dx + dy * dy), reach := 120.0 * scale
        if dist < reach {
            prox := (1.0 - dist / reach) ** 1.4
            PaintRadialBorderStroke(g, borderPath, px, py, 85 * scale, (2.4 + 1.6 * neon) * scale,
                (Round(strength * prox * (42 + 64 * neon)) << 24) | c1)
            PaintRadialBorderStroke(g, borderPath, px, py, 62 * scale, 1.25 * scale, (Round(strength * prox * 145) << 24) | 0xFFFFFF)
        }
    }
}

PointerInRect(rect) {
    CoordMode("Mouse", "Screen")
    MouseGetPos(&mx, &my)
    return {x: mx - rect.x, y: my - rect.y}
}

PaintPanelGlow(g, frame, w, h, scale, radius, pal, inset := 1.5) {
    if !frame.HasOwnProp("glowMs") || frame.glowMs < 0
        return
    strength := frame.HasOwnProp("glowStrength") ? frame.glowStrength : 1.0
    pointer := frame.HasOwnProp("pointerLocal") ? frame.pointerLocal : 0
    p := inset * scale
    bounds := {x: p, y: p, w: w - 2 * p, h: h - 2 * p}
    path := CreateRoundedRectPath(p, p, bounds.w, bounds.h, radius * scale)
    neon := frame.HasOwnProp("neonPct") ? frame.neonPct / 100.0 : 0.65
    try PaintGlassBorderEffects(g, path, bounds, frame.glowMs, scale, strength, pointer, pal.primary, pal.tint, neon, pal.secondary)
    finally Gp("DeletePath", "Ptr", path)
}

PaintCachedGlass(bmp, rect, scale, now, percent, neonPct, pointer, radius, pal, inset, g) {
    Gp("DrawImageRectI", "Ptr", g, "Ptr", bmp, "Int", 0, "Int", 0, "Int", rect.w, "Int", rect.h)
    if percent > 0 {
        frame := {glowMs: now, glowStrength: percent / 100.0, neonPct: neonPct, pointerLocal: pointer}
        PaintPanelGlow(g, frame, rect.w, rect.h, scale, radius, pal, inset)
    }
}

UnfoldContentScale(t) => 0.88 + 0.12 * Min(1.06, Max(0.0, t))

PaintUnfoldingGlass(bmp, curRect, fullRect, scale, t, nowMs, glowPct, neonPct, pointer,
    radius, fillTop, fillBot, rimColor, pal, inset, g) {
    if t >= 0.995 && curRect.w = fullRect.w && curRect.h = fullRect.h
        return PaintCachedGlass(bmp, curRect, scale, nowMs, glowPct, neonPct, pointer, radius, pal, inset, g)

    p := inset * scale
    w := Max(1, curRect.w - 2 * p), h := Max(1, curRect.h - 2 * p)
    r := Max(1, Min(radius * scale, w / 2, h / 2))
    shellPath := CreateRoundedRectPath(p, p, w, h, r)
    try {
        PaintGlassPath(g, shellPath, p, p, w, h, fillTop, 0x5A000000, 1, fillBot)
        GlassShape(g, p + 1, p + 1, w - 2, h - 2, Max(1, r - 1), 0, rimColor)
        contentA := Min(1.0, Max(0.0, (t - 0.14) / 0.55))
        if contentA > 0.01 {
            cs := UnfoldContentScale(t)
            drawW := fullRect.w * cs, drawH := fullRect.h * cs
            dx := (curRect.w - drawW) / 2, dy := (curRect.h - drawH) / 2
            Gp("SetClipPath", "Ptr", g, "Ptr", shellPath, "Int", 0)
            try GlassImage(g, bmp, dx, dy, drawW, drawH, contentA, true)
            finally Gp("ResetClip", "Ptr", g)
        }
        if glowPct > 0 && t > 0.05
            PaintGlassBorderEffects(g, shellPath, {x: p, y: p, w: w, h: h}, nowMs, scale,
                glowPct / 100.0 * Min(1.0, t * 1.3), pointer, pal.primary, pal.tint, neonPct / 100.0, pal.secondary)
    } finally Gp("DeletePath", "Ptr", shellPath)
}

GlassText(graphics, label, x, y, w, h, px, style, color, align := 0) {
    static familyName := "Segoe UI Variable Text"
    family := font := format := brush := 0
    try {
        if DllCall("gdiplus\GdipCreateFontFamilyFromName", "WStr", familyName,
            "Ptr", 0, "Ptr*", &family) {
            familyName := "Segoe UI"
            Gp("CreateFontFamilyFromName", "WStr", familyName, "Ptr", 0, "Ptr*", &family)
        }
        Gp("CreateFont", "Ptr", family, "Float", px, "Int", style, "Int", 2, "Ptr*", &font)
        Gp("CreateStringFormat", "Int", 0x1000, "UShort", 0, "Ptr*", &format)
        Gp("SetStringFormatAlign", "Ptr", format, "Int", align)
        Gp("SetStringFormatLineAlign", "Ptr", format, "Int", 1)
        Gp("SetStringFormatTrimming", "Ptr", format, "Int", 3)
        Gp("CreateSolidFill", "UInt", color, "Ptr*", &brush)
        box := Buffer(16)
        NumPut("Float", x, "Float", y, "Float", w, "Float", h, box)
        Gp("DrawString", "Ptr", graphics, "WStr", label, "Int", -1,
            "Ptr", font, "Ptr", box, "Ptr", format, "Ptr", brush)
    } finally {
        releaseStatus := 0
        if brush
            releaseStatus |= DllCall("gdiplus\GdipDeleteBrush", "Ptr", brush)
        if format
            releaseStatus |= DllCall("gdiplus\GdipDeleteStringFormat", "Ptr", format)
        if font
            releaseStatus |= DllCall("gdiplus\GdipDeleteFont", "Ptr", font)
        if family
            releaseStatus |= DllCall("gdiplus\GdipDeleteFontFamily", "Ptr", family)
        if releaseStatus
            throw Error("GDI+ text cleanup failed",, releaseStatus)
    }
}

BakeCircleIcon(srcBitmap, diameter) {
    baked := graphics := path := srcW := srcH := 0
    try {
        Gp("CreateBitmapFromScan0", "Int", diameter, "Int", diameter, "Int", 0,
            "Int", 0x000E200B, "Ptr", 0, "Ptr*", &baked)
        try {
            Gp("GetImageGraphicsContext", "Ptr", baked, "Ptr*", &graphics)
            Gp("SetSmoothingMode", "Ptr", graphics, "Int", 4)
            Gp("SetInterpolationMode", "Ptr", graphics, "Int", 7)
            Gp("SetPixelOffsetMode", "Ptr", graphics, "Int", 4)
            Gp("GraphicsClear", "Ptr", graphics, "UInt", 0)
            Gp("GetImageWidth", "Ptr", srcBitmap, "UInt*", &srcW)
            Gp("GetImageHeight", "Ptr", srcBitmap, "UInt*", &srcH)
            Gp("CreatePath", "Int", 0, "Ptr*", &path)
            Gp("AddPathEllipse", "Ptr", path, "Float", 0, "Float", 0, "Float", diameter, "Float", diameter)
            Gp("SetClipPath", "Ptr", graphics, "Ptr", path, "Int", 0)
            Gp("DrawImageRectRectI", "Ptr", graphics, "Ptr", srcBitmap,
                "Int", 0, "Int", 0, "Int", diameter, "Int", diameter,
                "Int", 0, "Int", 0, "Int", srcW, "Int", srcH, "Int", 2,
                "Ptr", 0, "Ptr", 0, "Ptr", 0)
            Gp("ResetClip", "Ptr", graphics)
        } finally {
            try {
                if path
                    Gp("DeletePath", "Ptr", path)
            } finally {
                if graphics
                    Gp("DeleteGraphics", "Ptr", graphics)
            }
        }
    } catch as err {
        DisposeCachedBitmap(&baked)
        throw err
    }
    return baked
}

LoadDockIcons(apps, targetPx := 0) {
    icons := []
    try {
        for app in apps {
            img := 0
            if app.icon != "" && FileExist(app.icon)
                DllCall("gdiplus\GdipLoadImageFromFile", "WStr", app.icon, "Ptr*", &img)
            if targetPx > 0 && img {
                try icons.Push(BakeCircleIcon(img, targetPx))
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
                Gp("DisposeImage", "Ptr", img)
                icons[idx] := 0
            }
        }
    }
}

GlassImage(g, bitmap, x, y, w, h, alpha := 1.0, fastMode := false) {
    srcW := srcH := attr := 0
    Gp("GetImageWidth", "Ptr", bitmap, "UInt*", &srcW)
    Gp("GetImageHeight", "Ptr", bitmap, "UInt*", &srcH)
    exact := Abs(w - srcW) < 0.01 && Abs(h - srcH) < 0.01
    Gp("SetInterpolationMode", "Ptr", g, "Int", exact || fastMode ? 3 : 7)
    Gp("SetPixelOffsetMode", "Ptr", g, "Int", 4)
    if alpha >= 0.995 {
        Gp("DrawImageRect", "Ptr", g, "Ptr", bitmap, "Float", x, "Float", y, "Float", w, "Float", h)
        return
    }
    Gp("CreateImageAttributes", "Ptr*", &attr)
    try {
        matrix := Buffer(100, 0)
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
    } finally {
        DllCall("gdiplus\GdipDisposeImageAttributes", "Ptr", attr)
    }
}

GlassRing(g, cx, cy, radius, stroke, pct, trackColor, arcColor) {
    track := arc := 0
    x := cx - radius, y := cy - radius, diameter := radius * 2
    try {
        Gp("CreatePen1", "UInt", trackColor, "Float", stroke, "Int", 2, "Ptr*", &track)
        Gp("DrawEllipse", "Ptr", g, "Ptr", track, "Float", x, "Float", y, "Float", diameter, "Float", diameter)
        if pct > 0 {
            Gp("CreatePen1", "UInt", arcColor, "Float", stroke, "Int", 2, "Ptr*", &arc)
            Gp("SetPenStartCap", "Ptr", arc, "Int", 2)
            Gp("SetPenEndCap", "Ptr", arc, "Int", 2)
            if pct >= 99.5
                Gp("DrawEllipse", "Ptr", g, "Ptr", arc, "Float", x, "Float", y, "Float", diameter, "Float", diameter)
            else
                Gp("DrawArc", "Ptr", g, "Ptr", arc, "Float", x, "Float", y, "Float", diameter,
                    "Float", diameter, "Float", -90.0, "Float", 360.0 * Min(1, Max(0, pct / 100.0)))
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

GlassRingPaceTick(g, cx, cy, radius, stroke, timePct, casingColor, tickColor) {
    if timePct < 0
        return
    clamped := Min(100, Max(0, timePct))
    rad := (-90.0 + 360.0 * (clamped / 100.0)) * 0.017453292519943295
    ux := Cos(rad), uy := Sin(rad)
    for layer in [[0.46, Max(3.6, stroke * 0.96), casingColor],
        [0.44, Max(2.2, stroke * 0.58), tickColor]] {
        pen := 0
        rIn := radius - stroke * layer[1], rOut := radius + stroke * layer[1]
        try {
            Gp("CreatePen1", "UInt", layer[3], "Float", layer[2], "Int", 2, "Ptr*", &pen)
            Gp("SetPenStartCap", "Ptr", pen, "Int", 2)
            Gp("SetPenEndCap", "Ptr", pen, "Int", 2)
            Gp("DrawLine", "Ptr", g, "Ptr", pen, "Float", cx + rIn * ux, "Float", cy + rIn * uy,
                "Float", cx + rOut * ux, "Float", cy + rOut * uy)
        } finally {
            if pen
                Gp("DeletePen", "Ptr", pen)
        }
    }
}

GlassCircleImage(g, bitmap, cx, cy, diameter, alpha) {
    path := 0
    x := cx - diameter / 2, y := cy - diameter / 2
    Gp("CreatePath", "Int", 0, "Ptr*", &path)
    try {
        Gp("AddPathEllipse", "Ptr", path, "Float", x, "Float", y, "Float", diameter, "Float", diameter)
        Gp("SetClipPath", "Ptr", g, "Ptr", path, "Int", 0)
        GlassImage(g, bitmap, x, y, diameter, diameter, alpha)
    } finally {
        try Gp("ResetClip", "Ptr", g)
        finally Gp("DeletePath", "Ptr", path)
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
    if frame.HasOwnProp("pillBmp") && frame.pillBmp
        GlassImage(g, frame.pillBmp, curX, curY, curW, curH, frame.alpha)
    else {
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
    GlassEdgeTab(g, 0.5, 0.5, r.w - 1, r.h - 1, edge, innerR, outerR, top,
        hasTelemetry ? theme.telOuterRim : theme.outerRim, Max(1.0, frame.scale * 0.7), bottom)
    GlassEdgeTab(g, 1.5, 1.5, r.w - 3, r.h - 3, edge, Max(0, innerR - 1), Max(0, outerR - 1),
        0, hasTelemetry ? theme.telInnerRim : theme.innerRim, Max(0.9, frame.scale * 0.55))
    PaintEdgeTabDepth(g, 0.5, 0.5, r.w - 1, r.h - 1, edge, innerR, outerR, frame.scale, depth)
    if !hasTelemetry {
        thin := Max(1.0, 1.5 * frame.scale)
        bw := r.vertical ? thin : r.w * 0.42, bh := r.vertical ? r.h * 0.42 : thin
        GlassShape(g, (r.w - bw) / 2, (r.h - bh) / 2, bw, bh, thin / 2, theme.coreAccent)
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
        ctx.ok ? Max(8, ctx.pct) : 0, ContextColor(ctx.tier), -1, depth)
    PaintPillMeter(g, r.vertical, pad + first + gap, crossStart, span - first, thickness,
        q && q.ok ? Max(8, q.pct) : 0, RingColor(1, q && q.ok ? q.pct : 0), ShowPaceTicks(frame) ? QuotaTimePct(q) : -1, depth)
}

PaintPillMeter(g, vertical, start, cross, length, thickness, pct, color, timePct := -1, depth := 0) {
    Bar(offset, span, fill) => GlassShape(g, vertical ? cross : start + offset, vertical ? start + offset : cross,
        vertical ? thickness : span, vertical ? span : thickness, Min(thickness, span) / 2, fill)
    sc := SurfaceDepthMode(depth)
    tx := vertical ? cross : start, ty := vertical ? start : cross
    tw := vertical ? thickness : length, th := vertical ? length : thickness
    PaintRecessedGroove(g, tx, ty, tw, th, Min(thickness, length) / 2, 0x28FFFFFF, Max(1.0, thickness / 4.0), sc)
    if pct > 0 {
        span := length * Min(100, pct) / 100
        Bar(0, span, color)
        if span >= 3 && thickness >= 3 {
            sheenA := sc ? 0x52 : 0x34
            if vertical
                GlassShape(g, cross + 0.4, start + 0.5, Max(1.0, thickness * 0.4), Max(1.0, span - 1.0),
                    Min(thickness * 0.2, (span - 1.0) / 2), (sheenA << 24) | 0xFFFFFF)
            else
                GlassShape(g, start + 0.5, cross + 0.4, Max(1.0, span - 1.0), Max(1.0, thickness * 0.4),
                    Min(span - 1.0, thickness * 0.4) / 2, (sheenA << 24) | 0xFFFFFF)
        }
    }
    if timePct >= 0 {
        pip := Min(thickness / 2, length)
        Bar((length - pip) * Min(100, timePct) / 100, pip, 0xC0FFFFFF)
    }
}

PaintIslandShell(frame, g, palette) {
    S(px) => Round(px * frame.scale)
    r := frame.rect, depth := SurfaceDepthMode(frame)
    radius := S(24)
    GlassShape(g, 0.75, 0.75, r.w - 1.5, r.h - 1.5, radius, 0xDF16171B, 0x5A000000, 1, 0xEA101114)
    GlassShape(g, 1.75, 1.75, r.w - 3.5, r.h - 3.5, radius - 1, 0, frame.HasOwnProp("hover") && frame.hover ? (depth ? 0x34FFFFFF : 0x46FFFFFF) : (depth ? 0x1CFFFFFF : 0x28FFFFFF))
    PaintGlassRectDepth(g, 0.75, 0.75, r.w - 1.5, r.h - 1.5, radius, frame.scale, depth)
    PaintPanelGlow(g, frame, r.w, r.h, frame.scale, 23, palette)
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
    PaintSculptedDot(g, r.w / 2 - S(17), r.h - S(17), S(3), state.color, frame.scale, depth)
    GlassText(g, "MEM", r.w / 2 - S(11), r.h - S(25), S(34), S(16), S(10), 1, 0xFFE2E8F0, 1)
    if state.badgeText != "" {
        w := S(Min(48, 13 + 7 * StrLen(state.badgeText))), x := r.w - w - S(8)
        PaintRaisedPill(g, x, S(8), w, S(18), S(9), state.pillFill, 0xF5191C26, state.pillEdge, frame.scale, depth)
        GlassText(g, state.badgeText, x, S(8), w, S(18), S(10), 1, 0xFFFFFFFF, 1)
    }
}

PaintMemoryPopover(frame, g) {
    S(px) => Round(px * frame.scale)
    mem := frame.memoryDetail, state := MemoryStatusState(mem), depth := SurfaceDepthMode(frame)
    muted := 0xFF94A3B8, light := 0xFFCBD5E1
    GlassText(g, "Memory Hub", S(14), S(5), S(130), S(24), S(13), 1, 0xFFFFFFFF)
    GlassText(g, state.label, S(144), S(5), S(144), S(24), S(11), 1, state.color, 2)
    PaintSculptedDot(g, S(297), S(17), S(3), state.color, frame.scale, depth)
    PaintEtchedDivider(g, S(14), S(33), S(288), frame.scale, depth)
    for i, label in ["Pending", "Running", "Handoffs", "Projects"] {
        x := S(14 + (i - 1) * 72)
        GlassText(g, String(mem.%label%), x, S(36), S(72), S(22), S(16), 1, 0xFFF1F5F9, 1)
        GlassText(g, label, x, S(57), S(72), S(15), S(10), 0, muted, 1)
    }
    PaintEtchedDivider(g, S(14), S(77), S(288), frame.scale, depth)
    GlassText(g, "Latest Handoff", S(14), S(81), S(140), S(18), S(10.5), 1, light)
    GlassText(g, TelemetryUiText(mem.latestAuthor), S(154), S(81), S(148), S(18), S(10), 0, muted, 2)
    GlassText(g, MemoryCacheText(mem.latestTitle, "No pending handoffs"), S(14), S(100), S(288), S(20), S(12), 1, 0xFFFFFFFF)
    if mem.latestNext != ""
        GlassText(g, "Next: " mem.latestNext, S(14), S(121), S(288), S(18), S(10.5), 0, light)
    if MemoryHasDispatch(mem) {
        dispatch := "Dispatch · " TelemetryUiText(mem.latestJobTarget, "--") " · " TelemetryUiText(mem.latestJobStatus, "--") " — " mem.latestJobTitle
        GlassText(g, dispatch, S(14), S(142), S(288), S(18), S(10), 0, state.color)
    }
    footer := frame.HasOwnProp("full") ? frame.full.h : frame.rect.h
    PaintEtchedDivider(g, S(14), footer - S(28), S(288), frame.scale, depth)
    GlassText(g, "Updated " TelemetryUiText(mem.updatedAt, "--"), S(14), footer - S(24), S(173), S(18), S(10), 0, muted)
    GlassText(g, "Click to open", S(187), footer - S(24), S(115), S(18), S(10), 1, light, 2)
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
    QuotaMeter(g, S(12), ctxY, meterW, ctxH, ctx.ok ? ctx.pct : 0, 0x28FFFFFF, color, -1, depth)
    quotaPct := q && q.ok ? q.pct : 0
    linePct := q && q.ok && q.lines.Length ? q.lines[1].pct : quotaPct
    QuotaMeter(g, S(12), quotaY, meterW, S(r.vertical ? 4 : 3.5), linePct,
        0x28FFFFFF, RingColor(1, quotaPct), ShowPaceTicks(frame) ? QuotaTimePct(q) : -1, depth)
}

PaintContextPopover(frame, g) {
    S(px) => Round(px * frame.scale)
    ctx := frame.contextDetail, q := frame.quota, full := frame.full
    depth := SurfaceDepthMode(frame)
    color := ContextColor(ctx.tier)
    tier := ctx.ok ? (ctx.tier >= 2 ? "Run /compact" : ContextTierLabel(ctx.tier)) : "--"
    GlassText(g, frame.name " " Chr(183) " Context", S(14), S(7), S(178), S(24), S(13), 1, 0xFFFFFFFF)
    GlassText(g, tier, S(193), S(7), S(109), S(24), S(11), 1, color, 2)
    PaintEtchedDivider(g, S(14), S(34), S(288), frame.scale, depth)
    model := ctx.ok ? (TelemetryUiText(ctx.model, "Active Session")) : "No session"
    value := ctx.ok ? (ctx.hasTokens ? TelemetryUiText(ctx.short) " / " TelemetryUiText(ctx.windowShort) " " Chr(183) " " : "") ctx.pct "%" : "--"
    GlassText(g, model, S(14), S(41), S(144), S(20), S(11.5), 0, 0xFFCBD5E1)
    GlassText(g, value, S(158), S(41), S(144), S(20), S(12), 1, 0xFFFFFFFF, 2)
    QuotaMeter(g, S(14), S(67), S(288), S(5), ctx.ok ? ctx.pct : 0, 0x28FFFFFF, color, -1, depth)
    for threshold in frame.HasOwnProp("warnPct") ? [frame.warnPct / 100, frame.critPct / 100] : [0.5, 0.75]
        GlassShape(g, S(14 + 288 * threshold), S(65), Max(1, S(1)), S(9), 0, 0x60FFFFFF)
    alert := ctx.ok && ctx.tier >= 1
    GlassText(g, ctx.ok ? TelemetryUiText(ctx.detail) : "Context telemetry unavailable", S(14), S(80), S(alert ? 192 : 288),
        S(27), S(10.5), 0, 0xFFCBD5E1)
    if alert
        GlassText(g, "Run /compact", S(206), S(80), S(96), S(27), S(10.5), 1, color, 2)
    PaintEtchedDivider(g, S(14), S(114), S(288), frame.scale, depth)
    hasTime := false
    if q && q.ok {
        for idx, row in q.lines {
            if idx > 2
                break
            y := S(119 + (idx - 1) * 50)
            GlassText(g, TelemetryUiText(row.label), S(14), y, S(186), S(18), S(11.5), 1, 0xFFF1F5F9)
            GlassText(g, TelemetryUiText(row.value), S(202), y, S(100), S(18), S(11.5), 1, 0xFFFFFFFF, 2)
            QuotaMeter(g, S(14), y + S(20), S(288), S(4), row.pct, 0x28FFFFFF, RingColor(idx, row.pct), ShowPaceTicks(frame) ? row.timePct : -1, depth)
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
    if q && q.ok && q.lines.Length
        PaintEtchedDivider(g, S(14), y - S(2), S(288), frame.scale, depth)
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

PaintUnfoldingBevel(g, path, bounds, scale, depth := 0, opacity := 1.0) {
    sc := SurfaceDepthMode(depth), op := Min(1.0, Max(0.0, opacity))
    if op <= 0.01
        return
    PaintPresetGradientStroke(g, path, bounds, Max(1.0, (sc ? 1.85 : 1.15) * scale),
        [ScaleArgbAlpha(sc ? 0xCEFFFFFF : 0x86FFFFFF, op),
         ScaleArgbAlpha(sc ? 0x42DCEBFF : 0x24DCEBFF, op),
         ScaleArgbAlpha(sc ? 0x5803060C : 0x2403060C, op),
         ScaleArgbAlpha(sc ? 0x5688C8FF : 0x3288C8FF, op)],
        [0.0, 0.25, 0.78, 1.0])
}

PaintGlassDepthOverlay(g, path, bounds, scale, depth := 0, radius := 16, opacity := 1.0) {
    if !path || bounds.w <= 2 || bounds.h <= 2 || opacity <= 0.01
        return
    sc := SurfaceDepthMode(depth), op := Min(1.0, Max(0.0, opacity))
    domeH := Max(4.0, bounds.h * (sc ? 0.48 : 0.36))
    lipH := Max(4.0 * scale, bounds.h * (sc ? 0.24 : 0.14))
    Gp("SetClipPath", "Ptr", g, "Ptr", path, "Int", 0)
    try {
        box := Buffer(16), brush := 0
        NumPut("Float", bounds.x, "Float", bounds.y, "Float", bounds.w, "Float", domeH, box)
        Gp("CreateLineBrushFromRect", "Ptr", box, "UInt", ScaleArgbAlpha(sc ? 0x46F4F9FF : 0x26F4F9FF, op),
            "UInt", 0x00F4F9FF, "Int", 1, "Int", 3, "Ptr*", &brush)
        try Gp("FillPath", "Ptr", g, "Ptr", brush, "Ptr", path)
        finally Gp("DeleteBrush", "Ptr", brush)
        if sc {
            sheenH := Max(3.0, bounds.h * 0.14)
            NumPut("Float", bounds.x, "Float", bounds.y, "Float", bounds.w, "Float", sheenH, box)
            brush2 := 0
            Gp("CreateLineBrushFromRect", "Ptr", box, "UInt", ScaleArgbAlpha(0x28FFFFFF, op),
                "UInt", 0x00FFFFFF, "Int", 1, "Int", 3, "Ptr*", &brush2)
            try Gp("FillPath", "Ptr", g, "Ptr", brush2, "Ptr", path)
            finally Gp("DeleteBrush", "Ptr", brush2)
        }
        NumPut("Float", bounds.x, "Float", bounds.y + bounds.h - lipH, "Float", bounds.w, "Float", lipH, box)
        lipBrush := 0
        Gp("CreateLineBrushFromRect", "Ptr", box, "UInt", 0x0004060B,
            "UInt", ScaleArgbAlpha(sc ? 0x7604060B : 0x3C04060B, op), "Int", 1, "Int", 3, "Ptr*", &lipBrush)
        try Gp("FillPath", "Ptr", g, "Ptr", lipBrush, "Ptr", path)
        finally Gp("DeleteBrush", "Ptr", lipBrush)
        if sc && bounds.w > 16 * scale && bounds.h > 14 * scale {
            insetX := Min(bounds.w * 0.22, Max(6.0 * scale, radius * 0.65))
            spanW := bounds.w - 2 * insetX
            if spanW > 4 * scale {
                GlassShape(g, bounds.x + insetX, bounds.y + 1.4 * scale, spanW, Max(1.0, 1.3 * scale),
                    Max(0.5, 0.65 * scale), ScaleArgbAlpha(0x38FFFFFF, op))
                GlassShape(g, bounds.x + insetX, bounds.y + bounds.h - 2.3 * scale, spanW, Max(1.0, 1.1 * scale),
                    Max(0.5, 0.55 * scale), ScaleArgbAlpha(0x44020408, op))
            }
        }
    } finally Gp("ResetClip", "Ptr", g)
    PaintUnfoldingBevel(g, path, bounds, scale, sc, op)
}

PaintGlassRectDepth(g, x, y, w, h, radius, scale, depth := 0, opacity := 1.0) {
    if w <= 2 || h <= 2 || opacity <= 0.01
        return
    path := CreateRoundedRectPath(x, y, w, h, radius)
    try PaintGlassDepthOverlay(g, path, {x: x, y: y, w: w, h: h}, scale, depth, radius, opacity)
    finally Gp("DeletePath", "Ptr", path)
}

PaintEdgeTabDepth(g, x, y, w, h, edge, innerRadius, outerRadius, scale, depth := 0) {
    if w <= 2 || h <= 2
        return
    iR := Min(innerRadius, w / 2, h / 2), outerR := Min(outerRadius, w / 2, h / 2)
    switch edge {
        case "top": radii := [outerR, outerR, iR, iR]
        case "bottom": radii := [iR, iR, outerR, outerR]
        case "left": radii := [outerR, iR, iR, outerR]
        case "right": radii := [iR, outerR, outerR, iR]
        default: radii := [iR, iR, iR, iR]
    }
    path := CreateRoundedRectPath(x, y, w, h, radii)
    try PaintGlassDepthOverlay(g, path, {x: x, y: y, w: w, h: h}, scale, depth, iR, 0.92)
    finally Gp("DeletePath", "Ptr", path)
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

PaintRecessedGroove(g, x, y, w, h, radius, baseFill, scale, depth := 0) {
    if w <= 0 || h <= 0
        return
    sc := SurfaceDepthMode(depth)
    r := Min(radius, w / 2, h / 2)
    if baseFill
        GlassShape(g, x, y, w, h, r, baseFill)
    topColor := sc ? 0x42000000 : 0x24000000
    botColor := sc ? 0x10000000 : 0x06000000
    rimColor := sc ? 0x26FFFFFF : 0x16FFFFFF
    if w >= 4 && h >= 4 {
        GlassShape(g, x, y, w, h, r, topColor, sc ? 0x44000000 : 0x26000000, Max(0.8, 0.85 * scale), botColor)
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

PaintSculptedKnob(g, cx, cy, radius, color, scale, depth := 0, haloColor := 0, haloR := 0) {
    sc := SurfaceDepthMode(depth)
    if haloColor && haloR > 0
        GlassDisc(g, cx, cy, haloR, haloColor)
    if sc
        GlassDisc(g, cx, cy + 1.6 * scale, radius + 0.8 * scale, 0x2C000000)
    GlassDisc(g, cx, cy + 0.9 * scale, radius + 0.3 * scale, sc ? 0x52000000 : 0x38000000)
    x := cx - radius, y := cy - radius, d := radius * 2
    box := Buffer(16), brush := pen := 0
    NumPut("Float", x, "Float", y, "Float", d, "Float", d, box)
    topC := color, botC := LerpArgb(color, 0xFF94A3B8, sc ? 0.34 : 0.20)
    try {
        Gp("CreateLineBrushFromRect", "Ptr", box, "UInt", topC, "UInt", botC, "Int", 1, "Int", 3, "Ptr*", &brush)
        Gp("FillEllipse", "Ptr", g, "Ptr", brush, "Float", x, "Float", y, "Float", d, "Float", d)
        Gp("CreatePen1", "UInt", sc ? 0x90FFFFFF : 0x58FFFFFF, "Float", Max(0.75, 0.85 * scale), "Int", 2, "Ptr*", &pen)
        Gp("DrawEllipse", "Ptr", g, "Ptr", pen, "Float", x + 0.4, "Float", y + 0.4, "Float", d - 0.8, "Float", d - 0.8)
    } finally {
        if pen
            DllCall("gdiplus\GdipDeletePen", "Ptr", pen)
        if brush
            DllCall("gdiplus\GdipDeleteBrush", "Ptr", brush)
    }
    if radius >= 3
        GlassDisc(g, cx, cy - radius * 0.34, radius * 0.48, sc ? 0x66FFFFFF : 0x3EFFFFFF)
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
    capPath := rimPath := 0
    try {
        capPath := CreateLiquidCapsulePath(bounds.x, bounds.y, bounds.w, bounds.h, radius, edge, items, frame.scale)
        rimPath := CreateLiquidCapsulePath(cap.x + 1.75, cap.y + 1.75, cap.w - 3.5, cap.h - 3.5,
            radius - 1, edge, items, frame.scale)
        if hasCanvas
            PaintCapsuleDropShadow(g, capPath, frame.scale, depth, opacity, edge)
        ; Extend the vertical brush beyond the curved edge to avoid wrapping its colors.
        extra := !r.vertical && layout.totalExtra ? S(20) : 0
        PaintGlassPath(g, capPath, bounds.x, bounds.y - (edge = "bottom" ? extra : 0), bounds.w, bounds.h + extra,
            Fade((topA << 24) | 0x16171B), 0x5A000000, 1, Fade((botA << 24) | 0x101114))
        StrokeGlassPath(g, rimPath, 1, depth ? 0x1CFFFFFF : 0x26FFFFFF)
        PaintGlassDepthOverlay(g, capPath, bounds, frame.scale, depth, radius, opacity)
        if layout.totalExtra {
            Gp("SetClipPath", "Ptr", g, "Ptr", capPath, "Int", 0)
            try {
                for item in items {
                    if item.factor <= 0.02
                        continue
                    shift := (edge = "top" || edge = "left" ? 1 : -1) * S(14) * item.factor
                    cx := item.cx + (r.vertical ? shift : 0), cy := item.cy + (r.vertical ? 0 : shift)
                    strength := opacity * item.factor
                    GlassDisc(g, cx, cy, item.rOuter + S(10), Argb(Round(12 * strength), "BAE6FD"))
                    GlassDisc(g, cx, cy, item.rOuter + S(3), Argb(Round(19 * strength), "F0F9FF"))
                }
            } finally Gp("ResetClip", "Ptr", g)
        }
        glowMs := frame.HasOwnProp("glowMs") ? frame.glowMs : -1
        glowStrength := frame.HasOwnProp("glowStrength") ? frame.glowStrength : 0.0
        ptrLocal := frame.HasOwnProp("pointerLocal") ? frame.pointerLocal : 0
        idx := frame.hover > 0 ? frame.hover : frame.active
        name := idx > 0 ? frame.apps[idx].name : ""
        q := frame.HasOwnProp("quotas") ? frame.quotas.Get(name, 0) : 0
        pal := SurfaceGlowPalette("dock", LowGlowQuota(q) ? "low" : "normal")
        neon := frame.HasOwnProp("neonPct") ? frame.neonPct / 100.0 : 0.65
        PaintGlassBorderEffects(g, capPath, bounds, glowMs, frame.scale, glowStrength * opacity,
            ptrLocal, pal.primary, pal.tint, neon, pal.secondary)
    } finally {
        try {
            if rimPath
                Gp("DeletePath", "Ptr", rimPath)
        } finally {
            if capPath
                Gp("DeletePath", "Ptr", capPath)
        }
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

    if frame.hover > 0 && frame.hover != frame.selection {
        item := items[frame.hover]
        GlassDisc(g, item.cx, item.cy, S(64) * item.scale / 2, Fade(0x10FFFFFF))
    }
    if frame.highlight > 0 && frame.selection > 0 {
        pos := Max(1, Min(items.Length, frame.highlight))
        a := items[Floor(pos)], b := items[Ceil(pos)], t := pos - Floor(pos)
        cx := a.cx + (b.cx - a.cx) * t, cy := a.cy + (b.cy - a.cy) * t
        halo := S(64) * (a.scale + (b.scale - a.scale) * t)
        GlassShape(g, cx - halo / 2, cy - halo / 2, halo, halo, halo / 2,
            Fade(0x1CFFFFFF), Fade(depth ? 0x3EFFFFFF : 0x28FFFFFF), 1)
    }

    ; Bars belong to the shelf. Raised rings and logos pass over them.
    hasInd := frame.HasOwnProp("indicators") && frame.indicators && frame.indicators.initialized && frame.indicators.vis.Length >= items.Length
    for idx, item in items {
        active := idx = frame.active, running := !!frame.windows[idx]
        ib := item.breath := EvalIconBreath(breathMs, idx, running, active, item.factor, breathStrength)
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

    shadowX := edge = "left" ? -1 : edge = "right" ? 1 : 0
    shadowY := r.vertical ? 0.35 : edge = "top" ? -0.5 : 0.8
    for idx in layout.order {
        app := frame.apps[idx], item := items[idx]
        active := idx = frame.active
        running := !!frame.windows[idx]
        ib := item.breath
        zoom := item.scale * ib.scaleMul, f := item.factor, cx := item.cx, cy := item.cy
        rOuter := item.rOuter * ib.scaleMul, rInner := S(20.5) * zoom, iconSize := S(30) * zoom
        thickness := 1.0 + 0.35 * (item.scale - 1.0)
        outerStroke := S(4) * thickness, innerStroke := S(3.6) * thickness
        q := frame.HasOwnProp("quotas") ? frame.quotas.Get(app.name, 0) : 0
        if running && (ib.glowAlpha > 0.5 || ib.rimAlpha > 0.5) {
            hasQuota := !!(q && q.ok && q.lines.Length)
            lowQuota := hasQuota && q.lines[1].pct < 15
            auraHex := lowQuota ? "FCA5A5" : hasQuota ? "7DD3FC" : active ? "BAE6FD" : "E2E8F0"
            rimHex := lowQuota ? "FECACA" : "E0F2FE"
            GlassDisc(g, cx, cy, rOuter + S(5.5) * zoom, Argb(Round(opacity * ib.glowAlpha * 0.42), auraHex))
            GlassDisc(g, cx, cy, rOuter + S(2.0) * zoom, Argb(Round(opacity * ib.glowAlpha), auraHex))
            GlassRing(g, cx, cy, rOuter + outerStroke * 0.54, S(1.0), 0, Argb(Round(opacity * ib.rimAlpha), rimHex), 0)
        }
        ; Contact drop shadow gives resting icons subtle depth and grows smoothly during magnification.
        restShadowA := (depth ? 0x2A : 0x16) * (1.0 - Min(1.0, f)) * opacity
        if restShadowA > 1
            GlassDisc(g, cx, cy + S(1.4) * zoom, rOuter + outerStroke * 0.35, Round(restShadowA) << 24)
        if f > 0.02 {
            offset := f * S(depth ? 4.2 : 3.5), strength := opacity * f
            dx := cx + shadowX * offset, dy := cy + shadowY * offset
            GlassDisc(g, dx, dy, rOuter + S(depth ? 8 : 7) * f, Round(strength * (depth ? 0x18 : 0x10)) << 24)
            GlassDisc(g, dx, dy, rOuter + S(4.5) * f, Round(strength * (depth ? 0x24 : 0x1A)) << 24)
            GlassDisc(g, dx, dy, rOuter + S(2) * f, Round(strength * (depth ? 0x30 : 0x24)) << 24)
            GlassDisc(g, cx, cy, rOuter + offset, Argb(Round(strength * (depth ? 0x20 : 0x16)), "FFFFFF"))
            GlassRing(g, cx, cy, rOuter + outerStroke * 0.52, S(1), 0, Argb(Round(strength * (depth ? 0x4E : 0x38)), "FFFFFF"), 0)
        }
        if q && q.ok && q.lines.Length {
            outerPct := q.lines[1].pct
            GlassRing(g, cx, cy, rOuter, outerStroke + S(1.0), 0, Fade(depth ? 0x48000000 : 0x26000000), 0)
            GlassRing(g, cx, cy, rOuter, outerStroke, outerPct, Fade(0x1CFFFFFF), Fade(RingColor(1, outerPct)))
            if ShowPaceTicks(frame)
                GlassRingPaceTick(g, cx, cy, rOuter, outerStroke, q.lines[1].timePct, Fade(0xD80E1015), Fade(0xFFFFFFFF))
            if q.lines.Length >= 2 {
                innerPct := q.lines[2].pct
                GlassRing(g, cx, cy, rInner, innerStroke + S(0.8), 0, Fade(depth ? 0x3C000000 : 0x20000000), 0)
                GlassRing(g, cx, cy, rInner, innerStroke, innerPct, Fade(0x18FFFFFF), Fade(RingColor(2, innerPct)))
                if ShowPaceTicks(frame)
                    GlassRingPaceTick(g, cx, cy, rInner, innerStroke, q.lines[2].timePct, Fade(0xD80E1015), Fade(0xFFFFFFFF))
            }
        } else {
            GlassRing(g, cx, cy, rOuter, S(1.8) * (1 + 0.2 * (zoom - 1)), 0, Fade(active ? (depth ? 0x50FFFFFF : 0x36FFFFFF) : (depth ? 0x2CFFFFFF : 0x1EFFFFFF)), 0)
        }

        bx := cx - iconSize / 2, by := cy - iconSize / 2
        GlassDisc(g, cx, cy + S(1.0) * zoom, iconSize / 2 + S(0.6) * zoom, Fade(depth ? 0x48000000 : 0x26000000))
        GlassDisc(g, cx, cy, iconSize / 2, Fade(0x40101116))
        if running && ib.wave > 0
            iconAlpha := Min(1.0, opacity * (active ? (0.94 + 0.06 * ib.wave) : (0.86 + 0.10 * ib.wave)))
        else
            iconAlpha := opacity * (active ? 1.0 : running ? 0.92 : 0.52)
        if frame.icons && frame.icons.Length >= idx && frame.icons[idx] {
            if frame.HasOwnProp("iconsBaked") && frame.iconsBaked
                GlassImage(g, frame.icons[idx], bx, by, iconSize, iconSize, iconAlpha)
            else
                GlassCircleImage(g, frame.icons[idx], cx, cy, iconSize, iconAlpha)
        } else
            GlassText(g, app.badge, bx, by, iconSize, iconSize, S(14), 1,
                Argb(Round(iconAlpha * 0xCC), "FFFFFF"), 1)
        if iconAlpha > 0.25 {
            GlassRing(g, cx, cy, iconSize / 2 - S(0.5), Max(0.75, S(0.8)), 0,
                (Round(iconAlpha * (depth ? 0x3C : 0x22)) << 24) | 0xFFFFFF, 0)
        }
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
        this.lastIslandGlowAt := this.lastPopGlowAt := 0
        this.lastIslandGlowSig := this.lastPopGlowSig := ""
        this.islandSurface := LayeredSurface()
        this.pillCacheBmp := this.islandCacheBmp := 0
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
        this.borderGlowFade := 0.0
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
        this.statePath := A_ScriptDir "\state.ini"
        this.edge := StrLower(IniRead(this.statePath, "Dock", "edge", "left"))
        if !RegExMatch(this.edge, "^(left|right|top|bottom)$")
            this.edge := "left"
        this.settingsPath := A_ScriptDir "\settings.ini"
        this.settings := LoadSettings(this.settingsPath, this.edge)
        enabledCount := Max(1, ResolveEffectiveApps(apps, this.settings).enabled.Length)
        this.scale := ComputeFitScale(this.rawScale, this.wa, this.settings.edge, enabledCount)
        this.pendingLaunch := 0
        this.targetUntil := this.targetApp := this.activeApp := 0
        this.expandMotion := this.highlightMotion := this.snapMotion := 0
        this.expandT := this.highlightPos := this.highlightTarget := this.selection := 0
        this.dragging := this.dismissedOverTrigger := false
        this.lastFrame := ""
        this.framePeriod := 0
        for idx, app in apps {
            trackedHwnd := 0
            try trackedHwnd := Integer(IniRead(this.statePath, app.name, "trackedHwnd", "0"))
            this.appStateStore[app.name] := {hwnd: trackedHwnd,
                appId: IniRead(this.statePath, app.name, "trackedAppId", "")}
        }
        StartDockGdi()
        OnExit(ObjBindMethod(this, "CleanupGraphics"), -1)
        for i, bitmap in LoadDockIcons(apps, this.S(46))
            this.allIcons[apps[i].name] := bitmap
        this.gui := Gui("-Caption +ToolWindow +AlwaysOnTop -DPIScale +E0x80000 +E0x08000000", "AI Dock")
        this.popGui := Gui("-Caption +ToolWindow +AlwaysOnTop -DPIScale +E0x80000 +E0x08000000 +E0x20", "AI Dock Quota")
        this.islandGui := Gui("-Caption +ToolWindow +AlwaysOnTop -DPIScale +E0x80000 +E0x08000000", "AI Dock Context")
        this.memIslandGui := Gui("-Caption +ToolWindow +AlwaysOnTop -DPIScale +E0x80000 +E0x08000000", "AI Dock Memory")
        this.memCachePath := A_ScriptDir "\memory-cache.ini"
        this.memCacheMtime := ""
        this.memoryCache := this.LoadCurrentMemoryCache()
        this.lastMemPoll := 0
        this.memIcon := this.LoadMemoryIcon()
        this.memIslandSurface := LayeredSurface()
        this.memIslandCacheBmp := this.memIslandT := this.memIslandMotion := this.memIslandRect := 0
        this.memIslandCacheKey := this.memIslandDrawKey := this.memIslandPresentedKey := ""
        this.lastMemGlowAt := 0, this.lastMemGlowSig := ""
        this.contextPath := A_ScriptDir "\context-cache.ini"
        this.contextMtime := ""
        this.contexts := this.LoadCurrentContext()
        this.contextPid := this.contextStartedAt := this.lastContextRefresh := this.lastContextPoll := this.contextBusyUntil := 0
        this.quotaPath := A_ScriptDir "\quota-cache.ini"
        this.quotaMtime := ""
        this.quotas := this.LoadCurrentQuota()
        this.quotaBusyUntil := 0
        this.quotaPid := 0
        this.quotaStartedAt := 0
        this.popHover := this.popSince := 0
        this.popVisible := false
        this.popKey := ""
        this.popT := 0
        this.popMotion := 0
        this.popDisplay := 0
        this.magFrame := {iconsBaked: true, scale: this.scale,
            expandT: 1.0, snapHint: "", dragging: false}
        this.magPainter := PaintDockGlass.Bind(this.magFrame)
        this.stretchedRect := {}
        this.frameTimer := ObjBindMethod(this, "Tick")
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
        return this.dragging || this.dockSurface.painting || this.popSurface.painting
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
            for i, bitmap in LoadDockIcons(this.allApps, this.S(46))
                this.allIcons[this.allApps[i].name] := bitmap
            this.icons := []
            for app in this.apps
                this.icons.Push(this.allIcons[app.name])
            this.magFrame.icons := this.icons
            this.dockSurface.Dispose()
            this.popSurface.Dispose()
            this.islandSurface.Dispose()
            if this.HasOwnProp("memIslandSurface")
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
        this.lastFrame := this.lastIslandGlowSig := ""
        this.lastIslandGlowAt := 0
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
        s := ClampSettings(this.settings)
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
        this.magFrame.showPaceTicks := s.showPaceTicks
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

    DisposeAllIcons() {
        DisposeDockIcons(this.allIcons)
        this.allIcons.Clear()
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
        this.dockSurface.Dispose()
        this.popSurface.Dispose()
        this.islandSurface.Dispose()
        this.memIslandSurface.Dispose()
        this.DisposeMemoryIcon()
        this.ReleaseTelemetryCaches()
        this.HideMemoryIsland()
    }

    ReleaseTelemetryCaches() {
        bmp := this.pillCacheBmp
        this.pillCacheBmp := 0
        DisposeCachedBitmap(&bmp)
        bmp := this.islandCacheBmp
        this.islandCacheBmp := 0
        DisposeCachedBitmap(&bmp)
        if this.HasOwnProp("memIslandCacheBmp") {
            bmp := this.memIslandCacheBmp
            this.memIslandCacheBmp := 0
            DisposeCachedBitmap(&bmp)
        }
    }

    ReleaseDockCache() {
        bmp := this.dockCacheBmp
        this.dockCacheBmp := 0
        this.dockCacheKey := ""
        DisposeCachedBitmap(&bmp)
    }

    ReleasePopCache() {
        if this.HasOwnProp("popCache") && this.popCache
            this.popCache.Dispose()
        this.popCacheBmp := 0, this.popCacheKey := ""
        this.lastPopGlowAt := 0, this.lastPopGlowSig := ""
    }

    SetHiResTimer(enabled) {
        if enabled = this.hiResTimer
            return
        DllCall(enabled ? "winmm\timeBeginPeriod" : "winmm\timeEndPeriod", "UInt", 1)
        this.hiResTimer := enabled
    }

    SetFrameRate(period) {
        if this.framePeriod != period {
            this.SetHiResTimer(period <= 16)
            this.framePeriod := period
            SetTimer(this.frameTimer, period)
        }
    }

    SetupTray() {
        if FileExist(A_ScriptDir "\icons\ai-dock.ico")
            TraySetIcon(A_ScriptDir "\icons\ai-dock.ico")
        A_TrayMenu.Delete()
        A_TrayMenu.Add("Show / Hide Dock", ObjBindMethod(this, "ToggleDock"))
        A_TrayMenu.Add("Settings...", ObjBindMethod(this, "OpenSettings"))
        A_TrayMenu.Add("Pin / Auto-Hide", ObjBindMethod(this, "ToggleDock"))
        A_TrayMenu.Add("Refresh Quotas", ObjBindMethod(this, "RefreshQuota", true))
        A_TrayMenu.Add("Open Memory Hub", ObjBindMethod(this, "OpenMemoryHub"))
        A_TrayMenu.Add("Open Config (apps.ini)", (*) => RunHiddenNoWindow('notepad.exe "' A_ScriptDir '\apps.ini"', A_ScriptDir, true))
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
            if this.settingsWin && (this.settingsWin.visible || this.settingsWin.closing)
                RaiseTopmostWindow(this.settingsWin.gui.Hwnd, recovered)
            if this.popVisible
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
                icon := A_ScriptDir "\icons\ai-dock.ico"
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

    LoadCurrentQuota(mtime := "") {
        if mtime = "" && FileExist(this.quotaPath)
            try mtime := FileGetTime(this.quotaPath)
        try {
            quotas := LoadQuotaCache(this.quotaPath)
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
        if !FileExist(A_ScriptDir "\quota-collector.cjs")
            return
        this.quotaBusyUntil := NowMs() + (manual ? 10000 : 25000)
        nodeExe := FileExist("C:\Program Files\nodejs\node.exe") ? '"C:\Program Files\nodejs\node.exe"' : "node.exe"
        try {
            pid := RunHiddenNoWindow(nodeExe ' "' A_ScriptDir '\quota-collector.cjs"', A_ScriptDir)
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
        if now - this.lastQuotaRefresh >= 25000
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
        collector := A_ScriptDir "\context-collector.cjs"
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
        return {name: app.name, badge: app.badge, context: ctx, showPaceTicks: this.settings.showPaceTicks,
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
        path := A_ScriptDir "\icons\memory-hub.png"
        img := 0
        if FileExist(path) && !DllCall("gdiplus\GdipLoadImageFromFile", "WStr", path, "Ptr*", &img)
            return img
        return 0
    }

    DisposeMemoryIcon() {
        bmp := this.memIcon
        this.memIcon := 0
        DisposeCachedBitmap(&bmp)
    }

    HideMemoryIsland() {
        if this.HasOwnProp("memIslandRect") && this.memIslandRect
            this.memIslandGui.Hide()
        this.memIslandRect := 0
        this.memIslandDrawKey := this.memIslandPresentedKey := ""
    }

    IsMainDockReadyForIslands() => !this.HasOwnProp("expandT") || this.expandT >= 0.62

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
        frame := {rect: full, scale: this.scale, hover: hover, surfaceDepth: depth, icon: this.memIcon, memory: this.memoryCache}
        key := this.memCacheMtime "|" full.w "|" full.h "|" full.vertical "|" hover "|" depth
        rebuilt := key != this.memIslandCacheKey || !this.memIslandCacheBmp
        if rebuilt {
            bmp := this.memIslandCacheBmp
            this.memIslandCacheBmp := 0
            DisposeCachedBitmap(&bmp)
            this.memIslandCacheBmp := RenderToCachedBitmap(full.w, full.h, PaintMemoryIsland.Bind(frame))
            this.memIslandCacheKey := key
        }
        alphaByte := Round(255 * Min(1, this.memIslandT))
        drawKey := key "|" r.x "|" r.y "|" r.w "|" r.h "|" alphaByte
        glow := this.memIslandT > 0.06 && this.settings.borderGlow > 0
        glowSig := this.settings.borderGlow "|" this.settings.glowNeon
        repaint := glow ? this.memIslandMotion || this.memIslandSurface.lastBmp || !this.HasOwnProp("lastMemGlowSig")
            || glowSig != this.lastMemGlowSig || (!settingsAnim && now - this.lastMemGlowAt >= 28)
            : !this.memIslandSurface.lastBmp
        if rebuilt || repaint || drawKey != this.memIslandDrawKey {
            if glow {
                glowStrength := this.settings.borderGlow * Min(1.0, this.memIslandT * 1.25)
                painter := PaintCachedGlass.Bind(this.memIslandCacheBmp, r, this.scale, now, glowStrength, this.settings.glowNeon,
                    {x: mx - r.x, y: my - r.y}, 23, SurfaceGlowPalette("memory", MemoryStatusState(frame.memory).key), 1.5)
                this.memIslandSurface.PresentPainted(r, painter, this.memIslandGui.Hwnd, alphaByte / 255, !!this.memIslandMotion)
                this.lastMemGlowAt := now, this.lastMemGlowSig := glowSig
            } else if !this.memIslandSurface.lastBmp || key != this.memIslandPresentedKey || !this.memIslandSurface.SetAlpha(r, this.memIslandGui.Hwnd, alphaByte / 255)
                this.memIslandSurface.PresentBitmap(this.memIslandCacheBmp, r, this.memIslandGui.Hwnd, alphaByte / 255, !!this.memIslandMotion)
            this.memIslandPresentedKey := key
            if !this.memIslandRect {
                this.memIslandGui.Show("NA x" r.x " y" r.y " w" r.w " h" r.h)
                this.memIslandRect := r
                this.EnsureTopmost(true, now)
            }
            this.memIslandDrawKey := drawKey
        }
        this.memIslandRect := r
        return hover
    }

    HideIsland() {
        if this.islandRect
            this.islandGui.Hide()
        this.islandRect := this.islandDisplay := 0
        this.islandDrawKey := ""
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
        key := frame.key "|" full.w "|" full.h "|" full.vertical "|" hover "|" depth
        rebuilt := key != this.islandCacheKey || !this.islandCacheBmp
        if rebuilt {
            bmp := this.islandCacheBmp
            this.islandCacheBmp := 0
            DisposeCachedBitmap(&bmp)
            this.islandCacheBmp := RenderToCachedBitmap(full.w, full.h, PaintContextIsland.Bind(frame))
            this.islandCacheKey := key
        }
        alphaByte := Round(255 * Min(1, this.islandT))
        drawKey := key "|" r.x "|" r.y "|" r.w "|" r.h "|" alphaByte
        glow := this.islandT > 0.06 && this.settings.borderGlow > 0
        glowSig := this.settings.borderGlow "|" this.settings.glowNeon
        repaint := glow ? this.islandMotion || this.islandSurface.lastBmp || !this.HasOwnProp("lastIslandGlowSig")
            || glowSig != this.lastIslandGlowSig || (!settingsAnim && now - this.lastIslandGlowAt >= 28)
            : !this.islandSurface.lastBmp
        if rebuilt || repaint || drawKey != this.islandDrawKey {
            if glow {
                glowStrength := this.settings.borderGlow * Min(1.0, this.islandT * 1.25)
                painter := PaintCachedGlass.Bind(this.islandCacheBmp, r, this.scale, now, glowStrength, this.settings.glowNeon,
                    {x: mx - r.x, y: my - r.y}, 23, SurfaceGlowPalette("context", frame.context.tier), 1.5)
                this.islandSurface.PresentPainted(r, painter, this.islandGui.Hwnd, alphaByte / 255, !!this.islandMotion)
                this.lastIslandGlowAt := now, this.lastIslandGlowSig := glowSig
            } else if !this.islandSurface.lastBmp || key != this.islandPresentedKey || !this.islandSurface.SetAlpha(r, this.islandGui.Hwnd, alphaByte / 255)
                this.islandSurface.PresentBitmap(this.islandCacheBmp, r, this.islandGui.Hwnd, alphaByte / 255, !!this.islandMotion)
            this.islandPresentedKey := key
            if !this.islandRect {
                this.islandGui.Show("NA x" r.x " y" r.y " w" r.w " h" r.h)
                this.islandRect := r
                this.EnsureTopmost(true, now)
            }
            this.islandDrawKey := drawKey
        }
        this.islandRect := r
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
        if this.popVisible
            this.popGui.Hide()
        this.popVisible := false
        this.popKey := ""
        this.popT := 0
        this.popMotion := 0
        this.popDisplay := 0
    }

    StartPopoverDismiss(now) {
        if !this.popVisible || !this.popDisplay {
            this.HideQuotaPopover()
            return
        }
        if !this.popMotion || this.popMotion.to != 0
            this.popMotion := {from: this.popT, to: 0, start: now}
    }

    BuildPopoverSnapshot(hover) {
        if hover = -3 {
            mem := this.memoryCache, r := this.memIslandRect
            card := {x: 0, y: 0, w: r.w, h: r.h}
            rect := ComputePopoverRect(this.edge, r, card, this.wa, this.scale, 0, 316, MemoryHasDispatch(mem) ? 196 : 174)
            return {hover: hover, edge: this.edge, fullRect: rect, scale: this.scale, quota: 0, name: "Memory Hub",
                activeStatus: MemoryStatusState(mem).key, contentKey: "memory|" this.memCacheMtime, memoryDetail: mem}
        }
        if hover = -2 {
            active := this.activeTelemetryApp
            frame := this.TelemetryFrame(active)
            q := frame.quota
            lines := q && q.ok ? Min(2, q.lines.Length) : 0
            r := this.islandRect
            card := {x: 0, y: 0, w: r.w, h: r.h}
            rect := ComputePopoverRect(this.edge, r, card, this.wa, this.scale, lines, 316, 148 + lines * 50)
            return {hover: hover, edge: this.edge, fullRect: rect, scale: this.scale, quota: q,
                name: frame.name, activeStatus: "active", contentKey: frame.key, contextDetail: frame.context}
        }
        app := this.apps[hover]
        q := this.quotas.Get(app.name, 0)
        hasQuota := q && q.ok && q.lines.Length > 0
        lineCount := hasQuota ? q.lines.Length : 0
        popW := hasQuota ? 316 : 164
        popH := hasQuota ? 38 + lineCount * 50 + 28 : 40
        active := this.targetApp ? this.targetApp : this.activeApp
        activeStatus := hover = active ? "active" : this.windows[hover] ? "running" : "idle"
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
        } else {
            r := this.winRect
            card := DockCardRect(r.vertical, hover, this.scale)
            sx := r.w / this.fullRect.w, sy := r.h / this.fullRect.h
            card := {x: Round(card.x * sx), y: Round(card.y * sy), w: Round(card.w * sx), h: Round(card.h * sy)}
        }
        rect := ComputePopoverRect(this.edge, r, card, this.wa, this.scale, lineCount, popW, popH)
        contentKey := hasQuota ? "quota|" this.quotaMtime : activeStatus
        return {hover: hover, edge: this.edge, fullRect: rect, scale: this.scale,
            quota: hasQuota ? q : 0, name: app.name, activeStatus: activeStatus, contentKey: contentKey}
    }

    UpdateQuotaPopover(hover, now, mx := unset, my := unset, settingsAnim := false) {
        effectiveHover := ((hover <= 0 && hover != -2 && hover != -3) || this.dragging || !this.dockState.expanded || this.expandT < 0.85) ? 0 : hover
        if effectiveHover != this.popHover {
            this.popHover := effectiveHover
            this.popSince := now
            if effectiveHover = 0
                this.StartPopoverDismiss(now)
            else if this.popDisplay && this.popDisplay.hover = effectiveHover && this.popVisible
                this.popMotion := {from: this.popT, to: 1, start: now}
            else if this.popVisible
                this.StartPopoverDismiss(now)
        }
        if effectiveHover != 0 {
            hasQuota := effectiveHover = -3 || effectiveHover = -2 || this.quotas.Has(this.apps[effectiveHover].name)
            if this.popDisplay && this.popDisplay.hover = effectiveHover && this.popVisible {
                this.popDisplay := this.BuildPopoverSnapshot(effectiveHover)
                if (!this.popMotion && this.popT < 1) || (this.popMotion && this.popMotion.to = 0)
                    this.popMotion := {from: this.popT, to: 1, start: now}
            } else if now - this.popSince >= this.settings.popoverDelayMs || (this.popVisible && hasQuota) {
                if hasQuota && effectiveHover != -3
                    this.MaybeRefreshQuotaOnDemand(now)
                this.popDisplay := this.BuildPopoverSnapshot(effectiveHover)
                this.popSurface.Preallocate(this.popDisplay.fullRect.w, this.popDisplay.fullRect.h)
                this.popT := 0
                this.popMotion := {from: 0, to: 1, start: now}
                this.popKey := ""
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
        animRect := ComputePopoverAnimatedRect(disp.edge, disp.fullRect, disp.scale, this.popT)
        alphaByte := Round(255 * Min(1.0, Max(0.0, this.popT * 1.4)))
        depth := this.settings.HasOwnProp("surfaceDepth") ? this.settings.surfaceDepth : 0
        cacheKey := disp.hover "|" disp.contentKey "|" disp.scale "|" disp.fullRect.w "|" disp.fullRect.h "|" depth
        if cacheKey != this.popCacheKey || !this.popCacheBmp {
            if !this.HasOwnProp("popCache") || !this.popCache
                this.popCache := LayeredSurface()
            ; PresentBitmap scales the entire source DIB, including unused capacity.
            if this.popCache.w > disp.fullRect.w || this.popCache.h > disp.fullRect.h
                this.ReleasePopCache()
            this.popKey := ""
            frame := {rect: disp.fullRect, full: disp.fullRect, scale: disp.scale,
                showPaceTicks: this.settings.showPaceTicks, warnTokensK: this.settings.warnTokensK,
                critTokensK: this.settings.critTokensK, warnPct: this.settings.warnPct, critPct: this.settings.critPct,
                surfaceDepth: depth,
                quota: disp.quota, name: disp.name, activeStatus: disp.activeStatus}
            if disp.HasOwnProp("contextDetail")
                frame.contextDetail := disp.contextDetail
            if disp.HasOwnProp("memoryDetail")
                frame.memoryDetail := disp.memoryDetail
            this.popCache.RenderToSelf(disp.fullRect.w, disp.fullRect.h, PaintQuotaPopover.Bind(frame))
            this.popCacheBmp := this.popCache.image
            this.popCacheKey := cacheKey
        }
        key := cacheKey "|" animRect.x "|" animRect.y "|" animRect.w "|" animRect.h "|" alphaByte
        glow := this.popT > 0.06 && this.settings.borderGlow > 0
        glowSig := this.settings.borderGlow "|" this.settings.glowNeon
        if glow && !this.popMotion && this.popT = 1 && key = this.popKey && !this.popSurface.lastBmp
            && this.HasOwnProp("lastPopGlowSig") && glowSig = this.lastPopGlowSig
            && (settingsAnim || now - this.lastPopGlowAt < 28)
            return
        if this.popMotion || glow || this.popT != 1 {
            pointer := !glow ? 0 : IsSet(mx) && IsSet(my) ? {x: mx - animRect.x, y: my - animRect.y} : PointerInRect(animRect)
            radius := disp.quota || disp.HasOwnProp("contextDetail") || disp.HasOwnProp("memoryDetail") ? 13 : 11
            this.popSurface.PresentUnfolding(this.popCache, animRect, disp.fullRect, disp.scale, this.popT,
                now, glow ? this.settings.borderGlow : 0, this.settings.glowNeon, pointer, radius,
                0xFA17191F, 0xFC101217, 0x36FFFFFF, PopoverPalette(disp), 1.5, this.popGui.Hwnd, alphaByte / 255.0, depth)
            this.lastPopGlowAt := now, this.lastPopGlowSig := glowSig
        } else if key = this.popKey && this.popSurface.lastBmp
            return
        else
            this.popSurface.PresentBitmap(this.popCacheBmp, animRect, this.popGui.Hwnd, alphaByte / 255.0, !!this.popMotion)
        if !this.popVisible {
            this.popGui.Show("NA x" animRect.x " y" animRect.y " w" animRect.w " h" animRect.h)
            this.popVisible := true
            this.EnsureTopmost(true, now)
        }
        this.popKey := key
    }

    CanMagnify() => this.settings.magEnabled && this.dockState.expanded && this.expandT >= 0.99 && !this.expandMotion && !this.dragging && !this.snapMotion

    UpdateMagnification(now, mx, my) {
        full := this.fullRect
        if this.magLayout.edge != this.edge
            this.ResetLayout()
        layout := this.magLayout, mag := this.mag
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

    Tick() {
        Critical()
        CoordMode("Mouse", "Screen")
        MouseGetPos(&mx, &my)
        now := NowMs()
        settingsAnim := !!(this.settingsWin && this.settingsWin.animMotion)
        if !settingsAnim && !this.dragging && (this.displayDirty || !this.lastDisplayCheck || now - this.lastDisplayCheck >= 500) {
            this.lastDisplayCheck := now
            this.displayDirty := false
            this.SyncDisplayMetrics()
        }
        if settingsAnim {
            this.settingsWin.StepAnim(now)
            settingsAnim := !!(this.settingsWin && this.settingsWin.animMotion)
        }
        if this.contextMenu && this.contextMenu.IsVisible()
            this.contextMenu.Step(now, mx, my)
        this.contextMenuOpen := !!(this.contextMenu && this.contextMenu.IsOpen())
        if !settingsAnim && this.settingsWin && this.settingsWin.visible && this.settingsWin.glowOnTick
            && this.settings.borderGlow > 0 && (!this.settingsWin.HasOwnProp("lastGlowAt") || now - this.settingsWin.lastGlowAt >= 28)
            this.settingsWin.StepGlow({x: mx - this.settingsWin.rect.x, y: my - this.settingsWin.rect.y})
        if !settingsAnim && (!this.lastTopmostCheck || now - this.lastTopmostCheck >= 400) {
            this.lastTopmostCheck := now
            this.EnsureTopmost(false, now)
        }
        if !settingsAnim && this.HasOwnProp("quotaDeferred") && this.quotaDeferred
            this.RefreshQuota()
        if !settingsAnim && !this.dragging && now - this.lastQuotaPoll >= 1000 {
            this.lastQuotaPoll := now
            mtime := ""
            if FileExist(this.quotaPath)
                try mtime := FileGetTime(this.quotaPath)
            if mtime != this.quotaMtime {
                this.quotas := this.LoadCurrentQuota(mtime)
                this.popKey := ""
            }
        }
        if !settingsAnim && now - this.lastMemPoll >= 1000 {
            this.lastMemPoll := now
            mtime := ""
            try mtime := FileGetTime(this.memCachePath)
            if mtime != this.memCacheMtime {
                this.memoryCache := this.LoadCurrentMemoryCache(mtime)
                this.popKey := ""
            }
        }
        if !settingsAnim && now - this.lastContextPoll >= 1000 {
            this.lastContextPoll := now
            mtime := ""
            if FileExist(this.contextPath)
                try mtime := FileGetTime(this.contextPath)
            if mtime != this.contextMtime
                this.contexts := this.LoadCurrentContext(mtime)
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
        this.RefreshWindows()
        indDt := this.HasOwnProp("lastIndAt") && this.lastIndAt ? Max(1, now - this.lastIndAt) : 8.0
        this.lastIndAt := now
        activeForInd := this.targetApp ? this.targetApp : this.activeApp
        indActive := this.HasOwnProp("indicators") && this.indicators
            ? StepIndicatorState(this.indicators, activeForInd, this.windows, indDt, this.settings.jellyBounce) : false
        this.UpdateFocusedTelemetry(now, settingsAnim)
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
            foreground := DllCall("GetForegroundWindow", "Ptr")
            if now - this.lastBackdropSample >= 350 || foreground != this.lastBackdropHwnd {
                this.lastBackdropSample := now, this.lastBackdropHwnd := foreground
                sample := SampleBackdropLuma(this.baseCollapsedRect, this.edge, this.wa, this.scale)
                if sample >= 0
                    this.targetBackdropLuma := sample
            }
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
        islandHover := this.UpdateIsland(now, mx, my, settingsAnim)
        memHover := this.UpdateMemoryIsland(now, mx, my, settingsAnim)
        hover := islandHover ? -2 : memHover ? -3 : this.dragging ? -1
            : canMag ? HitTestMagLayout(this.magLayout, mx - this.fullRect.x, my - this.fullRect.y)
            : this.HitTest(mx - this.winRect.x, my - this.winRect.y)
        if !this.contextMenuOpen
            this.UpdateQuotaPopover(hover, now, mx, my, settingsAnim)
        yieldActive := this.settingsWin && this.settingsWin.visible && !this.settingsWin.closing
            ? this.settingsWin.UpdateYield(now) : false
        settled := this.dockState.expanded && this.expandT >= 0.99 && !this.expandMotion && !this.dragging && !this.snapMotion
        canBreatheIcons := settled && this.HasRunningWindow()
        this.iconBreathFade := canBreatheIcons ? Min(1.0, this.iconBreathFade + breathDt / 260.0) : 0.0
        this.borderGlowFade := !this.dragging && this.expandT > 0.04 && this.settings.borderGlow > 0
            ? Min(1.0, this.expandT * 1.25) : 0.0
        glowActive := this.borderGlowFade > 0.001
        this.RenderFrame(hover, now, mx, my, settingsAnim)
        moving := this.dragging || this.expandMotion || this.highlightMotion || this.snapMotion
            || (!this.dockState.expanded && this.expandT > 0)
            || this.popMotion || this.islandMotion || this.memIslandMotion || this.pillMotion || indActive
            || (this.contextMenu && this.contextMenu.IsAnimating())
            || settingsAnim
        fast := yieldActive || moving || this.mag.active || (!this.dockState.expanded && (this.breath.energy > 0.06 || this.breath.nudgeActive))
        this.SetFrameRate(fast ? 8 : (canBreatheIcons || glowActive) ? 16 : 32)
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
        this.presentedRect := r
        if collapsed {
            lumaBucket := Round(this.backdropLuma * 24), detached := this.breathFloat >= 1.4
            contentKey := "pill|" r.w "|" r.h "|" r.vertical "|" sticky "|" this.activeTelemetryApp
                . "|" this.edge "|" lumaBucket "|" detached "|d" depth
            if this.focusedTelemetry
                contentKey .= "|" this.contextRevision "|" this.quotaMtime
            if contentKey != this.pillCacheKey || !this.pillCacheBmp {
                telemetry := this.focusedTelemetry ? this.TelemetryFrame(this.activeTelemetryApp) : 0
                bmp := this.pillCacheBmp
                this.pillCacheBmp := 0
                DisposeCachedBitmap(&bmp)
                frame := {rect: r, scale: this.scale, sticky: sticky, hasTelemetry: !!telemetry, showPaceTicks: this.settings.showPaceTicks,
                    edge: this.edge, backdropLuma: lumaBucket / 24.0, detached: detached, surfaceDepth: depth,
                    context: telemetry ? telemetry.context : this.emptyContext, quota: telemetry ? telemetry.quota : 0}
                this.pillCacheBmp := RenderToCachedBitmap(r.w, r.h, PaintCollapsedPill.Bind(frame))
                this.pillCacheKey := contentKey
            }
            if this.breath.nudgeActive && !this.dragging && !this.snapMotion {
                trailCanvas := ComputePillTrailCanvas(this.edge, this.baseCollapsedRect, this.scale, this.breathNudgeAmp, this.settings.breathScale)
                trailFrame := {canvas: trailCanvas, baseRect: this.baseCollapsedRect, edge: this.edge,
                    backdropLuma: lumaBucket / 24.0, scale: this.scale, alpha: this.breathAlpha, baseFloatPx: this.breathBaseFloat,
                    floatPx: this.breathFloat, nudgeElapsed: this.breathNudgeElapsed, nudgeAmp: this.breathNudgeAmp,
                    breathScale: this.settings.breathScale, alertTier: this.breathAlertTier, pillBmp: this.pillCacheBmp}
                trailKey := "trail|" this.pillCacheKey "|" this.edge "|" trailCanvas.x "|" trailCanvas.y
                    . "|" trailCanvas.w "|" trailCanvas.h "|" this.settings.breathScale "|" Round(this.breathNudgeElapsed)
                    . "|" Round(this.breathAlpha * 255) "|" this.breathAlertTier
                this.presentedRect := trailCanvas
                if trailKey = this.lastFrame && trailCanvas.x = this.drawnX && trailCanvas.y = this.drawnY
                    && trailCanvas.w = this.drawnW && trailCanvas.h = this.drawnH && this.drawnAlpha = 255
                    return
                this.dockSurface.PresentPainted(trailCanvas, PaintCollapsedPillTrail.Bind(trailFrame), this.gui.Hwnd, 1.0)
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
            for name, quota in this.quotas {
                contentKey .= "|" name "|" quota.ok "|" quota.lines.Length
                for idx, row in quota.lines {
                    if idx > 2
                        break
                    contentKey .= "|" row.pct "|" row.timePct
                }
            }
            contentKey .= "|d" depth
            settled := this.expandT >= 0.99 && !this.expandMotion && !this.dragging && !this.snapMotion
            breathActive := settled && this.HasRunningWindow() && this.iconBreathFade > 0.001
            glowActive := this.settings.borderGlow > 0 && this.borderGlowFade > 0.001
            magnified := this.CanMagnify() && this.mag.active
            indActive := this.HasOwnProp("indicators") && this.indicators && this.indicators.active
            if magnified || breathActive || indActive || (glowActive && !this.expandMotion) {
                canvas := magnified ? this.magCanvas : full
                if magnified
                    canvas.x := full.x - canvas.capX, canvas.y := full.y - canvas.capY
                this.presentedRect := canvas
                key := (magnified ? "mag|" : "live|") contentKey
                if breathActive || glowActive {
                    idle := settled && !magnified && !indActive
                    if idle {
                        if !settingsAnim || !this.HasOwnProp("idleGlowKey")
                            this.idleGlowKey := "|" Round(now / 28) "|" this.iconBreathFade
                        key .= this.idleGlowKey
                    } else
                        key .= "|" Round(now / 16) "|" this.iconBreathFade
                    key .= "|" this.borderGlowFade "|" this.settings.borderGlow "|" this.settings.glowNeon
                }
                if magnified {
                    for zoom in this.mag.scales
                        key .= "|" Round(zoom * 1000)
                }
                if indActive {
                    for v in this.indicators.vis
                        key .= "|" Round(v * 1000)
                    for f in this.indicators.focus
                        key .= "|" Round(f * 1000)
                }
                if key = this.lastFrame && canvas.x = this.drawnX && canvas.y = this.drawnY
                    && canvas.w = this.drawnW && canvas.h = this.drawnH && alphaByte = this.drawnAlpha
                    return
                frame := this.magFrame
                frame.edge := this.edge, frame.snapHint := hint, frame.dragging := false
                frame.breathMs := breathActive ? now : -1
                frame.breathStrength := breathActive ? this.iconBreathFade : 0.0
                frame.glowMs := glowActive ? now : -1
                frame.glowStrength := glowActive ? this.borderGlowFade * this.settings.borderGlow / 100.0 : 0.0
                frame.neonPct := this.settings.glowNeon
                frame.pointerLocal := !glowActive ? 0 : IsSet(mx) && IsSet(my)
                    ? {x: mx - full.x, y: my - full.y} : PointerInRect(full)
                frame.rect := frame.full := full
                frame.canvas := magnified ? canvas : 0
                frame.magLayout := (this.magLayout && this.magLayout.edge = this.edge
                    && this.magLayout.items.Length = this.apps.Length) ? this.magLayout : 0
                frame.windows := this.windows, frame.quotas := this.quotas
                frame.sticky := sticky, frame.active := active, frame.selection := this.selection
                frame.highlight := this.highlightPos, frame.hover := hover
                frame.surfaceDepth := depth
                frame.indicators := this.HasOwnProp("indicators") ? this.indicators : 0
                this.dockSurface.PresentPainted(canvas, this.magPainter, this.gui.Hwnd, alphaByte / 255.0)
                this.lastFrame := key
                this.drawnX := canvas.x, this.drawnY := canvas.y
                this.drawnW := canvas.w, this.drawnH := canvas.h, this.drawnAlpha := alphaByte
                return
            }
            if contentKey != this.dockCacheKey || !this.dockCacheBmp {
                this.ReleaseDockCache()
                frame := {edge: this.edge, rect: full, full: full, apps: this.apps, icons: this.icons, iconsBaked: true,
                    windows: this.windows, scale: this.scale, quotas: this.quotas,
                    glassOpacity: this.settings.glassOpacity, showPaceTicks: this.settings.showPaceTicks,
                    surfaceDepth: depth, indicators: this.HasOwnProp("indicators") ? this.indicators : 0,
                    expandT: 1.0, sticky: sticky, active: active, selection: this.selection,
                    highlight: this.highlightPos, hover: hover, snapHint: hint, dragging: this.dragging}
                this.dockCacheBmp := RenderToCachedBitmap(full.w, full.h, PaintDockGlass.Bind(frame))
                this.dockCacheKey := contentKey
            }
            if glowActive && this.expandMotion {
                idx := hover > 0 ? hover : active
                q := idx > 0 ? this.quotas.Get(this.apps[idx].name, 0) : 0
                pal := SurfaceGlowPalette("dock", LowGlowQuota(q) ? "low" : "normal")
                pointer := IsSet(mx) && IsSet(my) ? {x: mx - r.x, y: my - r.y} : PointerInRect(r)
                painter := PaintCachedGlass.Bind(this.dockCacheBmp, r, this.scale, now,
                    this.borderGlowFade * this.settings.borderGlow, this.settings.glowNeon, pointer, 26, pal, 1)
                this.dockSurface.PresentPainted(r, painter, this.gui.Hwnd, alphaByte / 255.0, true)
                this.lastFrame := "unfold|" contentKey
                this.drawnX := r.x, this.drawnY := r.y
                this.drawnW := r.w, this.drawnH := r.h, this.drawnAlpha := alphaByte
                return
            }
        }
        ; Drag and snap can update position while the pixels stay identical.
        if contentKey = this.lastFrame && r.w = this.drawnW && r.h = this.drawnH && alphaByte = this.drawnAlpha {
            if r.x != this.drawnX || r.y != this.drawnY {
                if !DllCall("SetWindowPos", "Ptr", this.gui.Hwnd, "Ptr", 0, "Int", r.x, "Int", r.y,
                    "Int", 0, "Int", 0, "UInt", 0x15)
                    throw OSError()
                this.drawnX := r.x, this.drawnY := r.y
            }
            return
        }
        bmp := collapsed ? this.pillCacheBmp : this.dockCacheBmp
        if contentKey != this.lastFrame || this.dockSurface.lastBmp != bmp
            || !this.dockSurface.SetAlpha(r, this.gui.Hwnd, alphaByte / 255.0)
            this.dockSurface.PresentBitmap(bmp, r, this.gui.Hwnd, alphaByte / 255.0, !!this.expandMotion)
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
        this.appStateStore[name] := {hwnd: hwnd, appId: appId}
        if hwnd != this.trackedHwnds[idx] {
            IniWrite(hwnd, this.statePath, name, "trackedHwnd")
            this.trackedHwnds[idx] := hwnd
        }
        if appId != this.trackedAppIds[idx] {
            IniWrite(appId, this.statePath, name, "trackedAppId")
            this.trackedAppIds[idx] := appId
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

    RefreshWindows(force := false) {
        now := NowMs()
        if !force && (this.dragging || this.expandMotion || this.snapMotion || this.popMotion
            || (this.HasOwnProp("settingsWin") && this.settingsWin && this.settingsWin.animMotion)
            || this.highlightMotion || now - this.lastScan < 250)
            return
        this.lastScan := now
        candidates := GetWindowCandidates(this.wantedExes)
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
                || InStr(candidate.appId, "127.0.0.1") {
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

RunSelfTest() {
    checks := {failures: 0}
    TestDockAnimationOrder(checks)
    awareness := DllCall("user32\GetAwarenessFromDpiAwarenessContext",
        "Ptr", DllCall("user32\GetThreadDpiAwarenessContext", "Ptr"), "Int")
    Check(checks, awareness = 2, "Per-monitor DPI awareness enabled")
    metrics := QueryDisplayMetrics(0, 0)
    screen := metrics.wa
    Check(checks, screen.r > screen.l && screen.b > screen.t && screen.sr > screen.sl && screen.sb > screen.st
        && metrics.scale >= 0.75 && metrics.scale <= 4.0, "Display metrics and effective DPI")
    Check(checks, ClampDockScale(0.4) = 0.75 && ClampDockScale(6) = 4 && ClampDockScale(1.23456) = 1.2346,
        "Dock scale bounds and precision")
    changed := screen.Clone()
    changed.b -= 1
    moved := screen.Clone()
    moved.sl -= 1
    Check(checks, DisplayAreasEqual(screen, screen.Clone()) && !DisplayAreasEqual(screen, changed)
        && !DisplayAreasEqual(screen, moved) && !DisplayAreasEqual(screen, 0), "Work and monitor bounds comparison")
    cramped := ComputeFitScale(2, {l: 0, t: 0, r: 1280, b: 720}, "left", 7)
    Check(checks, ComputeFitScale(2, {l: 0, t: 0, r: 2880, b: 1800}, "left", 7) = 2
        && ComputeFitScale(1.25, {l: 0, t: 0, r: 1920, b: 1080}, "right", 7) = 1.25
        && cramped >= 0.5 && cramped < 2, "Dock fits large and cramped displays")
    nodeExe := FileExist("C:\Program Files\nodejs\node.exe") ? '"C:\Program Files\nodejs\node.exe"' : "node.exe"
    pid := RunHiddenNoWindow(nodeExe ' -e "process.exit(0)"', A_ScriptDir)
    Check(checks, Type(pid) = "Integer" && pid > 0, "hidden process returns a positive PID")
    t1 := NowMs(), t2 := NowMs()
    Check(checks, t2 >= t1, "performance clock is monotonic")
    drag8 := ApplyDragDamping(0, 100, 100, 30, 20, 8.0)
    drag16 := ApplyDragDamping(0, 100, 100, 30, 20, 16.0)
    Check(checks, drag8 > 0 && drag8 < drag16
        && Abs(ApplyDragDamping(drag8, 100, 100, 30, 20, 8.0) - drag16) < 0.0001,
        "two 8 ms drag steps match one 16 ms step")
    apps := LoadApps(A_ScriptDir "\apps.ini")
    expected := ["ChatGPT", "Codex", "Gemini", "Antigravity", "Claude", "Qoder CN", "Doubao"]
    Check(checks, apps.Length = expected.Length, "load all seven apps")
    for idx, app in apps {
        Check(checks, idx <= expected.Length && app.name == expected[idx]
            && app.match_exes.Length && app.match_exes[1] != "" && app.launch != "",
            "config entry " idx ": " app.name)
    }

    Check(checks, GetNextIndex(5, 5) = 1 && GetNextIndex(1, 5) = 2, "next wraps")
    Check(checks, GetPrevIndex(1, 5) = 5 && GetPrevIndex(5, 5) = 4, "previous wraps")
    state := {current: 0, previous: 0}
    RecordActiveApp(state, 1)
    Check(checks, GetPingPongTarget(state) = 0, "first activation has no previous app")
    RecordActiveApp(state, 2)
    RecordActiveApp(state, 2)
    RecordActiveApp(state, 0)
    Check(checks, GetPingPongTarget(state) = 1, "repeat and unrelated windows preserve history")
    RecordActiveApp(state, GetPingPongTarget(state))
    Check(checks, GetPingPongTarget(state) = 2 && state.current = 1, "ping-pong swaps history")

    running := [1, 0, 0, 1, 0]
    Check(checks, GetNextRunningIndex(1, 1, running) = 4, "next skips closed apps")
    Check(checks, GetNextRunningIndex(4, 1, running) = 1, "next running wraps")
    Check(checks, GetNextRunningIndex(1, -1, running) = 4, "previous running wraps and skips closed apps")
    Check(checks, GetNextRunningIndex(0, 1, running) = 1, "next running starts at first app")
    Check(checks, GetNextRunningIndex(0, -1, running) = 4, "previous running starts at last app")
    Check(checks, GetNextRunningIndex(4, 1, [0, 0, 0, 1, 0]) = 4, "single running app wraps to itself")
    Check(checks, GetNextRunningIndex(1, 1, [0, 0]) = 0, "no apps running")
    Check(checks, GetNextRunningIndex(0, 1, []) = 0, "empty window list")
    Check(checks, GetRunningPingPongTarget({current: 1, previous: 4}, [1, 1, 0, 1, 0]) = 4,
        "running ping-pong prefers previous over next running app")
    Check(checks, GetRunningPingPongTarget({current: 1, previous: 2}, running) = 4,
        "running ping-pong skips closed previous app")
    Check(checks, GetRunningPingPongTarget({current: 1, previous: 2}, [1, 0]) = 0,
        "running ping-pong requires another running app")

    Check(checks, apps[1].appid_contains == "chatgpt.com", "ChatGPT identity config")
    renamed := TestWindow(1, "chrome.exe", "How to debug Python")
    renamedTab := TestWindow(2, "chrome.exe", "How to debug Python - Google Chrome")
    Check(checks, WindowMatches(apps[1], TestWindow(1, "chrome.exe", "ChatGPT"), 1)
        && WindowMatches(apps[1], renamed, 1) && !WindowMatches(apps[1], renamedTab, 1)
        && !WindowMatches(apps[1], renamedTab, 2), "track renamed standalone window by handle")
    renamed.appId := "Chrome.chatgpt.com_test"
    Check(checks, WindowMatches(apps[1], renamed), "match ChatGPT AppUserModelID")
    renamed.appId := ""
    renamed.relaunch := "chrome.exe --app=https://chatgpt.com"
    Check(checks, WindowMatches(apps[1], renamed), "match ChatGPT relaunch command")
    renamed.relaunch := ""
    renamed.appId := "Chrome._crx_abc"
    Check(checks, WindowMatches(apps[1], renamed, 0, renamed.appId)
        && IsGenericBrowserAppId("Chrome") && !IsGenericBrowserAppId(renamed.appId),
        "match learned app ID and distinguish generic Chrome")
    Check(checks, TestWindowIdentity(), "round-trip Win32 window app ID")

    standalone := TestWindow(1, "chrome.exe", "ChatGPT")
    browser := TestWindow(2, "chrome.exe", "ChatGPT - Google Chrome")
    Check(checks, SelectedHwnd(apps[1], [browser, standalone]) = 1, "prefer standalone ChatGPT")
    Check(checks, SelectedHwnd(apps[1], [browser]) = 2, "fall back to Chrome tab")
    Check(checks, SelectedHwnd(apps[1], [TestWindow(3, "chrome.exe", "Search")]) = 0,
        "reject unrelated Chrome title")
    Check(checks, SelectedHwnd(apps[2], [TestWindow(4, "ChatGPT.exe", "Codex")]) = 4
        && SelectedHwnd(apps[2], [TestWindow(5, "Codex.exe", "Codex")]) = 5, "match both Codex executables")
    Check(checks, SelectedHwnd(apps[1], [TestWindow(6, "chrome.exe", "")]) = 0, "reject empty title")
    Check(checks, SelectedHwnd(apps[1], [TestWindow(7, "chrome.exe", "ChatGPT", false)]) = 0,
        "reject hidden helper")
    Check(checks, SelectedHwnd(apps[1], [TestWindow(8, "chrome.exe", "ChatGPT", true, 0, 100, 100)]) = 0,
        "reject tiny non-minimized window")
    Check(checks, SelectedHwnd(apps[1], [TestWindow(9, "chrome.exe", "ChatGPT", true, -1, 10, 10)]) = 9,
        "accept tiny minimized window")
    cloaked := TestWindow(10, "chrome.exe", "ChatGPT", true, 0, 800, 600, 1)
    Check(checks, SelectedHwnd(apps[1], [cloaked, standalone]) = 1, "prefer non-cloaked window")
    Check(checks, SelectedHwnd(apps[1], [cloaked]) = 10, "accept cloaked fallback")

    for app in apps
        Check(checks, RegExMatch(app.accent, "^[0-9A-F]{6}$") && Trim(app.badge) != "",
            "valid accent and badge: " app.name)
    Check(checks, WindowMatches(apps[3], TestWindow(11, "GeminiAppLauncher.exe", "Gemini"))
        && apps[3].badge == "◆", "Gemini launcher and Unicode badge")
    Check(checks, WindowMatches(apps[6], TestWindow(12, "Qoder CN.exe", "Qoder CN")), "Qoder CN executable")
    Check(checks, WindowMatches(apps[6], TestWindow(13, "Qoder CN Launcher.exe", "Qoder CN")), "Qoder CN launcher")
    Check(checks, WindowMatches(apps[7], TestWindow(14, "Doubao.exe", "Doubao"))
        && apps[7].badge == "DB", "Doubao executable and badge")

    Check(checks, BlendHex("abcdef", "123456", 1.0) == "ABCDEF", "blend ratio 1")
    Check(checks, BlendHex("ABCDEF", "123abc", 0.0) == "123ABC", "blend ratio 0")
    mixed := BlendHex("FF0080", "000000", 0.5)
    Check(checks, RegExMatch(mixed, "^[0-9A-F]{6}$") && mixed == "800040", "blend midpoint")

    visibility := NewDockState()
    Check(checks, !visibility.expanded && !visibility.stickyOpen, "dock starts hidden")
    DockToggleSticky(visibility)
    Check(checks, visibility.expanded && visibility.stickyOpen && !visibility.blockHover,
        "sticky toggle opens the dock")
    Check(checks, !DockUpdateHover(visibility, false, 100) && visibility.expanded,
        "sticky dock stays open when mouse leaves")
    DockTriggerPeek(visibility, 200)
    Check(checks, visibility.peekUntil = 0
        && !DockUpdateHover(visibility, false, 1700) && visibility.stickyOpen && visibility.expanded,
        "sticky dock stays open beyond peek duration")
    DockToggleSticky(visibility)
    Check(checks, !visibility.stickyOpen && !visibility.expanded && visibility.blockHover
        && visibility.peekUntil = 0 && visibility.leftAt = 0, "second sticky toggle collapses cleanly")
    Check(checks, !DockUpdateHover(visibility, true, 1800) && visibility.blockHover
        && !DockUpdateHover(visibility, false, 1850) && !visibility.blockHover
        && DockUpdateHover(visibility, true, 1900), "manual collapse blocks hover until mouse leaves")
    Check(checks, !DockUpdateHover(visibility, false, 2000)
        && !DockUpdateHover(visibility, false, 2399)
        && DockUpdateHover(visibility, false, 2400) && !visibility.expanded, "hover hide delay")

    DockTriggerPeek(visibility, 3000)
    Check(checks, visibility.expanded && visibility.peekUntil = 4500
        && !visibility.stickyOpen && visibility.leftAt = 0 && !visibility.blockHover, "peek opens dock")
    Check(checks, !DockUpdateHover(visibility, false, 4499) && visibility.expanded, "peek holds outside")
    Check(checks, DockUpdateHover(visibility, false, 4500) && !visibility.expanded
        && visibility.peekUntil = 0 && visibility.leftAt = 0, "peek expires outside")
    DockTriggerPeek(visibility, 5000)
    Check(checks, !DockUpdateHover(visibility, false, 6400)
        && !DockUpdateHover(visibility, true, 6450)
        && !DockUpdateHover(visibility, true, 6500) && visibility.expanded,
        "hover keeps dock open past peek expiration")
    Check(checks, DockUpdateHover(visibility, false, 6550) && !visibility.expanded,
        "leaving after peek expiration collapses dock")
    TestDockGlass(checks, apps)
    return checks.failures ? 1 : 0
}

TestDockGlass(checks, apps) {
    Entry(name, topmost := false, visible := true, cloaked := false, w := 800, h := 600) =>
        {className: name, topmost: topmost, visible: visible, cloaked: cloaked, w: w, h: h}
    healthy := [Entry("AutoHotkeyGUI", true), Entry("NxDock", true)]
    Check(checks, !HasNonTopmostBlocker(healthy), "healthy topmost stack")
    for name in ["Chrome_WidgetWin_1", "ThunderRT5Form"] {
        Check(checks, !ShouldIgnoreZOrderBlocker(name) && HasNonTopmostBlocker([healthy[1], Entry(name)]),
            "Win+D demotion below " name)
    }
    Check(checks, !HasNonTopmostBlocker([Entry("App", false, false)]), "hidden window ignored")
    Check(checks, !HasNonTopmostBlocker([Entry("App", false, true, true)]), "cloaked window ignored")
    Check(checks, !HasNonTopmostBlocker([Entry("App", false, true, false, 0, 0),
        Entry("App", false, true, false, 1, 10), Entry("App", false, true, false, 10, 1)]), "tiny windows ignored")
    for name in ["Progman", "WorkerW", "Shell_TrayWnd", "Shell_SecondaryTrayWnd",
        "Windows.UI.Core.CoreWindow", "XamlExplorerHostIslandWindow"] {
        Check(checks, ShouldIgnoreZOrderBlocker(name) && !HasNonTopmostBlocker([Entry(name)]),
            "shell window ignored " name)
    }

    foreground := DllCall("user32\GetForegroundWindow", "Ptr")
    probes := []
    try {
        Loop 2 {
            probe := Gui("-Caption +ToolWindow +E0x80000 +E0x08000000 -DPIScale")
            probes.Push(probe)
            probe.Move(-32000, -32000, 1, 1)
        }
        probeProcess := DllCall("GetCurrentProcess", "Ptr")
        probeGdi := DllCall("GetGuiResources", "Ptr", probeProcess, "UInt", 0, "UInt")
        for reset in [false, true] {
            hwnd := probes[A_Index].Hwnd
            RaiseTopmostWindow(hwnd, reset)
            Check(checks, !DllCall("IsWindowVisible", "Ptr", hwnd)
                && (DllCall("user32\GetWindowLongPtrW", "Ptr", hwnd, "Int", -20, "Ptr") & 0x8)
                && !IsWindowBelowNonTopmost(hwnd), "probe raised above normal windows, reset=" reset)
            Check(checks, foreground = DllCall("user32\GetForegroundWindow", "Ptr"), "raise preserves focus, reset=" reset)
        }
        Loop 20 {
            RaiseTopmostWindow(probes[1].Hwnd)
            RaiseTopmostWindow(probes[2].Hwnd, false)
            IsWindowBelowNonTopmost(probes[1].Hwnd)
        }
        Check(checks, probeGdi = DllCall("GetGuiResources", "Ptr", probeProcess, "UInt", 0, "UInt"),
            "repeated Z-order checks and raises preserve GDI handles")
    } finally {
        for probe in probes
            probe.Destroy()
    }
    Check(checks, foreground = DllCall("user32\GetForegroundWindow", "Ptr"), "off-screen probes preserve focus")

    Check(checks, EvalAppleSpring(0) = 0 && EvalAppleSpring(-1) = 0, "spring starts at zero")
    Check(checks, EvalAppleSpring(1) = 1 && EvalAppleSpring(2) = 1, "spring settles at one")
    peakZero := peakDefault := peakMax := 0.0
    Loop 1001 {
        t := (A_Index - 1) / 1000.0
        peakZero := Max(peakZero, EvalAppleSpring(t, 0))
        peakDefault := Max(peakDefault, EvalAppleSpring(t, 40))
        peakMax := Max(peakMax, EvalAppleSpring(t, 100))
    }
    Check(checks, peakZero = 1.0 && EvalAppleSpring(1, 0) = 1.0, "zero bounce settles without overshoot")
    Check(checks, peakZero < peakDefault && peakDefault < peakMax && peakMax <= 1.20, "spring peaks increase with bounce")
    Check(checks, EvalDismissEase(0, 100) = 0 && EvalDismissEase(1, 100) = 1
        && EvalDismissEase(0.15, 100) < EvalDismissEase(0.15, 0), "dismiss anticipation preserves endpoints")
    spring := EvalAppleSpring(0.4)
    Check(checks, spring > 1.01 && spring < 1.08, "spring overshoots within bounds")
    Check(checks, EvalDismissEase(0) = 0 && EvalDismissEase(1) = 1, "dismiss ease endpoints")
    middle := EvalDismissEase(0.5)
    Check(checks, middle > 0 && middle < 1, "dismiss ease stays within bounds")

    for mode in ["sticky", "peek", "hover"] {
        state := NewDockState()
        switch mode {
            case "sticky": DockToggleSticky(state)
            case "peek": DockTriggerPeek(state, 100)
            case "hover": DockUpdateHover(state, true, 100)
        }
        state.leftAt := 50
        state.blockHover := true
        wasExpanded := state.expanded
        DockDismiss(state)
        Check(checks, wasExpanded && !state.expanded && !state.stickyOpen
            && state.peekUntil = 0 && state.leftAt = 0 && !state.blockHover, "dismiss " mode)
    }

    wa := {l: 0, t: 0, r: 2880, b: 1800}
    for point in [[12, 900, "left"], [2868, 900, "right"], [1440, 12, "top"], [1440, 1788, "bottom"]]
        Check(checks, PickSnapEdge(point[1], point[2], wa) = point[3], "snap " point[3])
    Check(checks, PickSnapEdge(50, 40, wa) = "left", "snap compares normalized distances")
    step := ApplyDragDamping(0, 100, 100, 30, 20)
    pulled := ApplyDragDamping(0, 100, 100, 5, 20)
    Check(checks, step > 0 && step < 100, "drag damps movement")
    Check(checks, pulled > step && pulled < 100, "drag gains gentle magnetic pull")

    expected := Map("left", [10, 627, 92, 546], "right", [2778, 627, 92, 546],
        "top", [1168, 10, 544, 92], "bottom", [1168, 1698, 544, 92])
    for edge, coords in expected {
        r := ComputeDockedRect(edge, true, wa, 1, apps.Length)
        Check(checks, r.x = coords[1] && r.y = coords[2] && r.w = coords[3] && r.h = coords[4]
            && r.vertical = (edge = "left" || edge = "right"), "center expanded " edge)
    }
    pill := ComputeDockedRect("right", false, wa, 1.5, apps.Length)
    Check(checks, pill.x = 2868 && pill.y = 807 && pill.w = 12 && pill.h = 186, "scale collapsed pill")

    StartDockGdi()
    process := DllCall("GetCurrentProcess", "Ptr")
    gdiBefore := DllCall("GetGuiResources", "Ptr", process, "UInt", 0, "UInt")
    iconFiles := 0
    for app in apps
        iconFiles += app.icon != "" && !!FileExist(app.icon)
    Check(checks, apps.Length = 7 && iconFiles = apps.Length, "all native icon files exist")

    quotaFile := A_Temp "\ai-dock-quota-" DllCall("GetCurrentProcessId", "UInt") ".tmp"
    fixture := "[Meta]`nupdated_at=10:30`n"
    for name in ["Codex", "Antigravity", "Qoder CN"]
        fixture .= "[" name "]`nok=1`nstale=1`npct=25`nshort=25%`nreset=Resets 12:30`nheader=" name
            . " · Plus`nupdated_at=10:25`nline_count=2`nline1=Primary Pack|25|25/100|Resets 12:30|45`n"
            . "line2=Backup Pack|" (name = "Codex" ? "10|10/100||60" : name = "Qoder CN" ? "100|100/100|Full|-1"
                : "100|100/100|") "`n"
    try {
        FileAppend(fixture, quotaFile, "UTF-8-RAW")
        Check(checks, ParseIniUtf8(quotaFile)["codex"]["HEADER"] = "Codex · Plus", "shared UTF-8 INI")
        quotas := LoadQuotaCache(quotaFile)
    } finally {
        if FileExist(quotaFile)
            FileDelete(quotaFile)
    }
    for name in ["codex", "antigravity", "qoder cn"] {
        q := quotas[name]
        Check(checks, q.ok && q.stale && q.pct = 25 && q.short = "25%" && q.updatedAt = "10:25"
            && q.lines.Length = 2 && q.lines[1].label = "Primary Pack" && q.lines[1].value = "25/100"
            && q.lines[1].reset = "Resets 12:30" && q.lines[1].timePct = 45
            && q.lines[2].label = "Backup Pack" && q.lines[2].reset = (name = "qoder cn" ? "Full" : "")
            && q.lines[2].timePct = (name = "codex" ? 60 : -1), "quota cache " name)
    }
    Check(checks, PaceInfo(80, 60).text = "Ahead", "pace ahead")
    Check(checks, PaceInfo(62, 60).text = "On pace", "pace balanced")
    Check(checks, PaceInfo(40, 60).text = "Fast", "pace fast")
    Check(checks, PaceInfo(80, -1) = 0, "pace unavailable")
    Check(checks, RingColor(1, 80) = 0xE838BDF8, "outer ring ice cyan")
    Check(checks, RingColor(2, 80) = 0xCCBFDBFE, "inner ring cool blue")
    Check(checks, RingColor(1, 10) = 0xF2F87171, "low quota coral")
    fullRect := {x: 100, y: 200, w: 300, h: 200}
    startPositions := Map("left", [72, 266, 120, 68], "right", [308, 266, 120, 68],
        "top", [208, 172, 84, 120], "bottom", [208, 308, 84, 120])
    for edge in ["left", "right", "top", "bottom"] {
        settled := ComputePopoverAnimatedRect(edge, fullRect, 2, 1)
        Check(checks, settled.x = fullRect.x && settled.y = fullRect.y
            && settled.w = fullRect.w && settled.h = fullRect.h, "popover settled geometry " edge)
        initial := ComputePopoverAnimatedRect(edge, fullRect, 2, 0)
        expected := startPositions[edge]
        Check(checks, initial.x = expected[1] && initial.y = expected[2]
            && initial.w = expected[3] && initial.h = expected[4], "popover initial geometry " edge)
        overshoot := ComputePopoverAnimatedRect(edge, fullRect, 2, 1.04)
        side := edge = "left" || edge = "right"
        Check(checks, overshoot.w = (side ? 307 : 309) && overshoot.h = (side ? 205 : 203), "popover overshoot geometry " edge)
        upper := edge = "right" || edge = "bottom"
        d := ComputeDockedRect(edge, true, wa, 1, apps.Length)
        d.x := d.y := upper ? -1000 : 4000
        card := DockCardRect(d.vertical, 1, 1)
        rect := ComputePopoverRect(edge, d, card, wa, 1, 2)
        Check(checks, rect.x = (upper ? 10 : wa.r - 326) && rect.y = (upper ? 10 : wa.b - 176)
            && rect.w = 316 && rect.h = 166, "quota popover clamp " edge)
        rect := ComputePopoverRect(edge, d, card, wa, 1, 0, 164, 40)
        Check(checks, rect.x = (upper ? 10 : wa.r - 174) && rect.y = (upper ? 10 : wa.b - 50)
            && rect.w = 164 && rect.h = 40, "compact popover clamp " edge)
    }
    start := 1000
    opening := {from: 0, to: 1, start: start}
    step := StepPopoverMotion(opening, start + 88)
    Check(checks, !step.done && step.t > 1, "popover opening overshoots")
    step := StepPopoverMotion(opening, start + 220)
    Check(checks, step.done && step.t = 1, "popover opening settles at 220 ms")
    closing := {from: 1, to: 0, start: start}
    step := StepPopoverMotion(closing, start + 70)
    Check(checks, !step.done && step.t = 0.125, "popover retract uses cubic ease-out")
    step := StepPopoverMotion(closing, start + 140)
    Check(checks, step.done && step.t = 0, "popover retract settles at 140 ms")
    reopening := {from: 0.4, to: 1, start: start}
    step := StepPopoverMotion(reopening, start)
    Check(checks, !step.done && step.t = 0.4, "popover reversal starts at current progress")
    step := StepPopoverMotion(reopening, start + 220)
    Check(checks, step.done && step.t = 1, "popover reversal settles at one")

    popGdiBefore := DllCall("GetGuiResources", "Ptr", process, "UInt", 0, "UInt")
    fullRect := {x: 0, y: 0, w: 316, h: 166}
    animRect := ComputePopoverAnimatedRect("left", fullRect, 1, 0.5)
    popFrame := {rect: animRect, full: fullRect, scale: 1, quota: quotas["Qoder CN"]}
    Check(checks, DrawDockDib(popFrame.rect, PaintQuotaPopover.Bind(popFrame)), "off-screen quota popover with ring legend")
    popFrame.glowMs := 800
    Check(checks, DrawDockDib(popFrame.rect, PaintQuotaPopover.Bind(popFrame)), "Quota popover border glow")
    fullRect := {x: 0, y: 0, w: 164, h: 40}
    animRect := ComputePopoverAnimatedRect("bottom", fullRect, 1, 0.5)
    for status in ["active", "running", "idle"] {
        popFrame := {rect: animRect, full: fullRect, scale: 1, name: "ChatGPT", activeStatus: status}
        Check(checks, DrawDockDib(popFrame.rect, PaintQuotaPopover.Bind(popFrame)), "off-screen compact popover " status)
    }
    popGdiAfter := DllCall("GetGuiResources", "Ptr", process, "UInt", 0, "UInt")
    Check(checks, popGdiBefore = popGdiAfter, "animated popover frames release all GDI handles before=" popGdiBefore " after=" popGdiAfter)

    TestMemoryGlass(checks, apps.Length, wa, process)
    TestContextGlass(checks, apps.Length, wa, quotas, process)
    TestIconBreath(checks)
    TestMagnificationGlass(checks, apps, wa, quotas, process)
    TestBorderGlow(checks, process)
    TestUnfoldingGlass(checks, process)
    TestIndicatorSpringAndDepth(checks, apps, wa, quotas, process)

    errLog := A_Temp "\ai-dock-errlog-" DllCall("GetCurrentProcessId") ".log"
    try {
        ret := HandleDockError(Error("silent guard"), "Return", errLog)
        Check(checks, ret = 1 && FileExist(errLog)
            && InStr(FileRead(errLog, "UTF-8"), "silent guard")
            && InStr(FileRead(errLog, "UTF-8"), "Return"),
            "OnError logs silently and suppresses modal dialogs")
    } finally {
        if FileExist(errLog)
            FileDelete(errLog)
    }
    cacheGdiBefore := DllCall("GetGuiResources", "Ptr", process, "UInt", 0, "UInt")
    bakedIcons := LoadDockIcons(apps, 60)
    bmp := 0
    surface := LayeredSurface()
    try {
        Check(checks, bakedIcons.Length = apps.Length, "baked icon count matches apps")
        for idx, bitmap in bakedIcons {
            w := h := 0
            if bitmap {
                Gp("GetImageWidth", "Ptr", bitmap, "UInt*", &w)
                Gp("GetImageHeight", "Ptr", bitmap, "UInt*", &h)
            }
            Check(checks, w = 60 && h = 60, "baked icon dimensions " idx)
        }
        bmp := RenderToCachedBitmap(60, 60, (g) => GlassImage(g, bakedIcons[1], 0, 0, 60, 60))
        surface.Ensure(60, 60)
        dc := surface.dc
        surface.Ensure(30, 40)
        Check(checks, bmp && dc && surface.dc = dc, "cached bitmap and reusable layered surface")
        surface.Ensure(30, 80)
        Check(checks, surface.dc && surface.w = 60 && surface.h = 80, "layered surface grows by axis")
    } finally {
        surface.Dispose()
        DisposeCachedBitmap(&bmp)
        DisposeDockIcons(bakedIcons)
    }
    cacheGdiAfter := DllCall("GetGuiResources", "Ptr", process, "UInt", 0, "UInt")
    Check(checks, cacheGdiBefore = cacheGdiAfter, "cached rendering releases all GDI handles")
    TestSettingsAndUi(checks, apps, wa, process)

    icons := LoadDockIcons(apps)
    try {
        loaded := 0
        for bitmap in icons
            loaded += !!bitmap
        Check(checks, icons.Length = apps.Length && loaded = apps.Length, "all native icon bitmaps load")
        windows := [1, 0, 1, 0, 0, 1, 0, 0]
        for variant in [["left", true], ["top", true], ["right", false]] {
            full := ComputeDockedRect(variant[1], true, wa, 1, apps.Length)
            rect := ComputeDockedRect(variant[1], variant[2], wa, 1, apps.Length)
            frame := {rect: rect, full: full, apps: apps, icons: icons, windows: windows, scale: 1,
                expandT: variant[2] ? 1 : 0, sticky: false, active: 3, selection: 3,
                highlight: 2.5, hover: 1, snapHint: "", dragging: false}
            Check(checks, DrawDockDib(rect, PaintDockGlass.Bind(frame)), "off-screen alpha " variant[1])
            if variant[2] {
                frame.quotas := quotas
                Check(checks, DrawDockDib(rect, PaintDockGlass.Bind(frame)), "off-screen concentric rings " variant[1])
            }
        }
        glyph := (g) => GlassText(g, "◆", 0, 0, 40, 40, 22, 1, 0xFFFFFFFF, 1)
        Check(checks, DrawDockDib({w: 40, h: 40}, glyph), "Unicode diamond draws on transparent DIB")
    } finally {
        DisposeDockIcons(icons)
    }
    remaining := 0
    for bitmap in icons
        remaining += !!bitmap
    Check(checks, remaining = 0, "native icon bitmaps are disposed")
    gdiAfter := DllCall("GetGuiResources", "Ptr", process, "UInt", 0, "UInt")
    Check(checks, gdiBefore = gdiAfter, "off-screen frames release all GDI handles before=" gdiBefore " after=" gdiAfter)
}

TestMemoryGlass(checks, count, wa, process) {
    GdiCount() => DllCall("GetGuiResources", "Ptr", process, "UInt", 0, "UInt")
    Separate(a, b) => a.x + a.w <= b.x || b.x + b.w <= a.x || a.y + a.h <= b.y || b.y + b.h <= a.y
    before := GdiCount()
    path := A_Temp "\ai-dock-memory-" DllCall("GetCurrentProcessId", "UInt") "-" A_TickCount ".ini"
    title := Chr(0x4EA4) Chr(0x63A5), nextText := Chr(0x1F680) " test"
    try {
        FileAppend("[Meta]`nok=1`nupdated_at=12:34`npending=4`nrunning=2`nfailed=1`nhandoffs=7`nprojects=9"
            . "`nlatest_title=" title "`nlatest_author=Codex`nlatest_status=open`nlatest_next=" nextText
            . "`nlatest_job_title=Build`nlatest_job_target=Codex`nlatest_job_status=running`n", path, "UTF-8-RAW")
        mem := LoadMemoryCache(path)
        Check(checks, mem.ok && mem.updatedAt = "12:34" && mem.pending = 4 && mem.running = 2 && mem.failed = 1
            && mem.handoffs = 7 && mem.projects = 9 && mem.latestTitle == title && mem.latestAuthor = "Codex"
            && mem.latestStatus = "open" && mem.latestNext == nextText && mem.latestJobTitle = "Build"
            && mem.latestJobTarget = "Codex" && mem.latestJobStatus = "running", "Memory cache UTF-8 fields")
        FileAppend("pending=invalid`nfailed=-1`nrunning=1.5`n", path, "UTF-8-RAW")
        bad := LoadMemoryCache(path)
        Check(checks, !bad.pending && !bad.failed && !bad.running && MemoryStatusState(bad).key = "idle"
            && MemoryCacheText("`n" title Chr(1) "`t  x") == title " x"
            && MemoryCacheText(nextText, "", 1) == Chr(0x1F680) "...", "Memory cache cleanup and numeric defaults")
    } finally {
        if FileExist(path)
            FileDelete(path)
    }
    empty := LoadMemoryCache(path)
    status := mem.Clone()
    for key in ["running", "failed", "pending"] {
        Check(checks, MemoryStatusState(status).key = key, "Memory priority " key)
        status.%key% := 0
    }
    Check(checks, MemoryStatusState(empty).key = "offline", "Memory missing cache offline")
    probe := {base: AIDock.Prototype, scale: 1, wa: wa, memCacheMtime: "test"}
    probe.memIcon := probe.LoadMemoryIcon()
    try {
        Check(checks, !!FileExist(A_ScriptDir "\icons\memory-hub.png") && !!probe.memIcon, "Memory PNG loaded")
        for edge in ["left", "right", "top", "bottom"] {
            dock := ComputeDockedRect(edge, true, wa, 1, count)
            for direction in [0, -1, 1] {
                if direction {
                    if dock.vertical
                        dock.y := direction < 0 ? wa.t + 10 : wa.b - 10 - dock.h
                    else
                        dock.x := direction < 0 ? wa.l + 10 : wa.r - 10 - dock.w
                }
                ctx := ComputeIslandRect(edge, dock, wa, 1)
                r := ComputeMemoryIslandRect(edge, dock, wa, 1, ctx)
                Check(checks, Separate(r, dock) && Separate(r, ctx) && Separate(ctx, dock)
                    && r.flipped = (direction >= 0) && ctx.flipped = (direction > 0)
                    && r.w = (dock.vertical ? dock.w : 96) && r.h = (dock.vertical ? 84 : dock.h)
                    && r.x >= wa.l + 10 && r.y >= wa.t + 10 && r.x + r.w <= wa.r - 10 && r.y + r.h <= wa.b - 10,
                    "Memory geometry " edge " " direction)
            }
            compact := {l: 0, t: 0, r: 790, b: 790}
            centered := ComputeDockedRect(edge, true, compact, 1, count)
            near := ComputeIslandRect(edge, centered, compact, 1)
            far := ComputeMemoryIslandRect(edge, centered, compact, 1, near)
            Check(checks, near.flipped && !far.flipped && Separate(far, near) && Separate(far, centered),
                "Memory compact work area " edge)
            if edge != "left" && edge != "top"
                continue
            probe.edge := edge, probe.memIslandRect := r
            for data in [empty, mem] {
                probe.memoryCache := data
                snap := probe.BuildPopoverSnapshot(-3)
                pop := snap.fullRect
                snap.full := snap.rect := pop, snap.glowMs := 800, snap.glowStrength := 1, snap.neonPct := 75
                Check(checks, pop.w = 316 && pop.h = (data.ok ? 196 : 174)
                    && DrawDockDib(pop, PaintQuotaPopover.Bind(snap)), "Memory popover glow " edge " " data.ok)
                frame := {rect: r, memory: data, scale: 1, hover: true, icon: data.ok ? probe.memIcon : 0, surfaceDepth: 0}
                liquid := sculpted := lit := 0
                try {
                    liquid := RenderToCachedBitmap(r.w, r.h, PaintMemoryIsland.Bind(frame))
                    frame.surfaceDepth := 1
                    sculpted := RenderToCachedBitmap(r.w, r.h, PaintMemoryIsland.Bind(frame))
                    frame.glowMs := 800, frame.pointerLocal := {x: r.w // 2, y: 1}
                    lit := RenderToCachedBitmap(r.w, r.h, PaintMemoryIsland.Bind(frame))
                    x := r.w // 2
                    Check(checks, TestPixelArgb(liquid, x, 3) != TestPixelArgb(sculpted, x, 3)
                        && TestPixelArgb(sculpted, x, 1) != TestPixelArgb(lit, x, 1), "Memory island depth and glow " edge " " data.ok)
                    pixel := TestPixelArgb(liquid, x - 17, r.h - 17)
                    if data.ok
                        Check(checks, pixel != offlinePixel, "Memory status dot " edge)
                    else
                        offlinePixel := pixel
                } finally {
                    DisposeCachedBitmap(&liquid)
                    DisposeCachedBitmap(&sculpted)
                    DisposeCachedBitmap(&lit)
                }
            }
        }
    } finally {
        probe.DisposeMemoryIcon()
    }
    delta := GdiCount() - before
    Check(checks, !probe.memIcon && delta = 0, "Memory graphics GDI delta " delta)
}

TestIconBreath(checks) {
    for ib in [EvalIconBreath(1800, 1, false, true), EvalIconBreath(-1, 1, true, true),
        EvalIconBreath(1800, 1, true, true, 0, 0)] {
        Check(checks, ib.wave = 0 && ib.scaleMul = 1 && !ib.glowAlpha && !ib.rimAlpha && !ib.dotGlowAlpha,
            "icon breath neutral case " A_Index)
    }
    bounded := true
    Loop 361 {
        sampleMs := (A_Index - 1) * 10
        for active in [false, true] {
            ib := EvalIconBreath(sampleMs, 1, true, active)
            bounded := bounded && ib.wave >= 0 && ib.wave <= 1 && ib.scaleMul >= 1 && ib.scaleMul <= 1.035
        }
    }
    peak := EvalIconBreath(1800, 1, true)
    focused := EvalIconBreath(1800, 1, true, true)
    Check(checks, bounded && EvalIconBreath(0, 1, true).wave = 0 && peak.wave = 1
        && peak.glowAlpha > 0 && peak.rimAlpha > 0, "icon breath bounded cycle and visible peak")
    Check(checks, focused.scaleMul > peak.scaleMul && focused.glowAlpha > peak.glowAlpha
        && focused.rimAlpha > peak.rimAlpha && focused.dotGlowAlpha > peak.dotGlowAlpha, "icon breath active peak")
    Check(checks, EvalIconBreath(0, 2, true).wave > EvalIconBreath(0, 1, true).wave, "icon breath phase stagger")
    damped := EvalIconBreath(1800, 1, true, false, 1)
    Check(checks, Abs((damped.scaleMul - 1) - 0.35 * (peak.scaleMul - 1)) < 0.000001, "icon breath zoom damping")
}

TestLiveIconBreath(checks, probe, process) {
    saved := probe.quotas
    probe.quotas := Map(probe.apps[1].name, {ok: true, lines: [{pct: 65, timePct: 40}]},
        probe.apps[3].name, {ok: true, lines: [{pct: 9, timePct: 20}]})
    probe.iconBreathFade := 1.0
    cached := probe.dockCacheBmp, key := probe.dockCacheKey
    label := "icon breath " probe.edge (probe.mag.active ? " magnified" : " normal")
    try {
        probe.RenderFrame(4, 900)
        frame := probe.magFrame
        before := DllCall("GetGuiResources", "Ptr", process, "UInt", 0, "UInt")
        Check(checks, frame.breathMs = 900 && frame.breathStrength = 1 && !!frame.canvas = !!probe.mag.active
            && !probe.dockSurface.lastBmp && DrawDockDib(probe.presentedRect, probe.magPainter), label)
        dib := probe.dockSurface.dib
        Loop 8
            probe.RenderFrame(4, 900 + A_Index * 16)
        after := DllCall("GetGuiResources", "Ptr", process, "UInt", 0, "UInt")
        Check(checks, before = after && frame.breathMs = 1028 && probe.dockSurface.dib = dib
            && probe.dockCacheBmp = cached && probe.dockCacheKey = key, label " cache stable, GDI delta " (after - before))
    } finally {
        probe.iconBreathFade := 0.0
        probe.quotas := saved
    }
}

TestPixelAlpha(bmp, x, y) => TestPixelArgb(bmp, x, y) >> 24

TestPixelArgb(bmp, x, y) {
    pixel := 0
    Gp("BitmapGetPixel", "Ptr", bmp, "Int", x, "Int", y, "UInt*", &pixel)
    return pixel
}

TestBorderGlow(checks, process) {
    GdiCount() => DllCall("GetGuiResources", "Ptr", process, "UInt", 0, "UInt")
    bounds := {x: 4, y: 4, w: 216, h: 76}
    before := GdiCount()
    path := CreateRoundedRectPath(4, 4, 216, 76, 18)
    bmp := 0
    try {
        radial := (g) => PaintRadialBorderStroke(g, path, 60, 4, 40, 3, 0xFFFFFFFF)
        baseline := GdiCount()
        Loop 12 {
            bmp := RenderToCachedBitmap(224, 84, radial)
            peak := TestPixelAlpha(bmp, 60, 4), far := TestPixelAlpha(bmp, 160, 4)
            DisposeCachedBitmap(&bmp)
        }
        delta := GdiCount() - baseline
        Check(checks, peak > 180 && !far && !delta, "Radial border localized peak=" peak " far=" far " GDI delta " delta)
        samples := []
        for entry in [[-1, 1, 0], [0, 0, 0], [0, 1, 0], [0, 1, {x: 60, y: 4}],
            [0, 1, {x: -500, y: 4}], [2600, 1, 0]] {
            painter := PaintGlassBorderEffects.Bind(, path, bounds, entry[1], 1, entry[2], entry[3])
            bmp := RenderToCachedBitmap(224, 84, painter)
            samples.Push(TestPixelAlpha(bmp, 60, 4))
            DisposeCachedBitmap(&bmp)
        }
        Check(checks, !samples[1] && !samples[2] && samples[3] > 0 && samples[4] > samples[3]
            && samples[5] = samples[3] && samples[6] > samples[3], "Border glow gates, breath and pointer reveal")
        for item in [["dock", 0, 0x38BDF8, 0x818CF8, 0.34], ["dock", "low", 0xFB7185, 0xF87171, 0.42],
            ["context", 0, 0x34D399, 0x2DD4BF, 0.45], ["context", 1, 0xFBBF24, 0xFB923C, 0.45],
            ["context", 2, 0xF87171, 0xFB7185, 0.45], ["quota", "low", 0xF87171, 0xFB7185, 0.44],
            ["quota", "active", 0x34D399, 0x2DD4BF, 0.42], ["quota", "normal", 0x38BDF8, 0x60A5FA, 0.42],
            ["panel", 0, 0x818CF8, 0xC084FC, 0.38]] {
            pal := SurfaceGlowPalette(item[1], item[2])
            Check(checks, pal.primary = item[3] && pal.secondary = item[4] && pal.tint = item[5],
                "Neon palette " item[1] " " item[2])
        }
        colors := []
        for neon in [-1, 0, 1, 2] {
            painter := PaintGlassBorderEffects.Bind(, path, bounds, 0, 1, 1, 0, 0xFF0000, 0.2, neon, 0x0000FF)
            bmp := RenderToCachedBitmap(224, 84, painter)
            colors.Push([TestPixelArgb(bmp, 4, 42), TestPixelArgb(bmp, 220, 42)])
            DisposeCachedBitmap(&bmp)
        }
        left := colors[3][1], right := colors[3][2]
        Check(checks, (left & 255) > ((left >> 16) & 255) && (right & 255) < ((right >> 16) & 255)
            && (left >> 24) > (colors[2][1] >> 24) && colors[1][1] = colors[2][1] && colors[4][2] = right,
            "Opposite neon glints, intensity and vividness clamps")
    } finally {
        DisposeCachedBitmap(&bmp)
        Gp("DeletePath", "Ptr", path)
    }
    delta := GdiCount() - before
    Check(checks, !delta, "Border glow GDI delta " delta)
}

TestUnfoldingGlass(checks, process) {
    GdiCount() => DllCall("GetGuiResources", "Ptr", process, "UInt", 0, "UInt")
    before := GdiCount()
    surface := LayeredSurface(), cache := LayeredSurface(), bmp := 0
    hidden := Gui("-Caption +ToolWindow +E0x80000 +E0x08000000")
    try {
        full := {x: 100, y: 100, w: 320, h: 200}
        anchor := {x: 100, y: 10, w: 300, h: 64}
        surface.Preallocate(full.w, full.h)
        paint := (g) => GlassShape(g, 140, 80, 40, 40, 0, 0xFFFFFFFF)
        cached := cache.RenderToSelf(full.w, full.h, paint)
        sourceDib := cache.dib, dib := surface.dib, baseline := GdiCount()
        bmp := RenderToCachedBitmap(full.w, full.h, paint)
        pal := SurfaceGlowPalette("panel")
        fastStable := cached = cache.image && cache.lastBmp = cached
        for rect in [full, {x: 0, y: 0, w: 160, h: 100}] {
            surface.PresentCachedGlow(cache, rect, 1, 0, 65, 65, 0, 14, pal, 1, hidden.Hwnd)
            fastStable := fastStable && TestPixelArgb(surface.image, rect.w // 2, rect.h // 2) = 0xFFFFFFFF
                && !surface.lastBmp && GdiCount() = baseline
        }
        stable := true
        for kind in ["settings", "popover"] {
            for edge in ["top", "bottom", "left", "right"] {
                for t in [0, 0.1, 0.25, 0.5, 0.75, 1, 1.08, 0.25, 0] {
                    cur := kind = "settings" ? ComputeSettingsAnimatedRect(full, 1, t, anchor, edge)
                        : ComputePopoverAnimatedRect(edge, full, 1, t)
                    glow := t > 0.06 ? 100 : 0
                    painter := PaintUnfoldingGlass.Bind(bmp, cur, full, 1, t, 0, glow, 100, 0,
                        14, 0xFF000000, 0xFF000000, 0x36FFFFFF, glow ? SurfaceGlowPalette("panel") : 0, 1)
                    surface.PresentPainted(cur, painter, hidden.Hwnd, 1, t != 1)
                    stable := stable && surface.dib = dib && GdiCount() = baseline
                    cx := cur.w // 2, cy := cur.h // 2
                    if t = 0.1 || t = 0.25 || t = 0.5 {
                        center := TestPixelArgb(surface.image, cx, cy) & 255
                        stable := stable && (t = 0.1 ? center = 0 : t = 0.25 ? center > 30 && center < 80
                            : center > 140 && (TestPixelArgb(surface.image, cx + 16, cy) & 255) = center
                                && (TestPixelArgb(surface.image, cx, cy + 16) & 255) = center)
                    }
                    surface.PresentUnfolding(cache, cur, full, 1, t, 0, glow, 100, 0, 14,
                        0xFF000000, 0xFF000000, 0x36FFFFFF, pal, 1, hidden.Hwnd)
                    center := TestPixelArgb(surface.image, cx, cy) & 255
                    expected := Round(255 * Min(1, Max(0, (t - 0.14) / 0.55)))
                    fastStable := fastStable && surface.dib = dib && cache.dib = sourceDib && cache.image = cached
                        && GdiCount() = baseline && Abs(center - expected) <= 1
                        && (t < 0.25 || ((TestPixelArgb(surface.image, cx + 16, cy) & 255) = center
                            && (TestPixelArgb(surface.image, cx, cy + 16) & 255) = center
                            && !(TestPixelArgb(surface.image, cx + 22, cy) & 255)))
                }
            }
        }
        Check(checks, fastStable, "DIB cached glow and uniform centered 1:1 reveal through 1.08")
        Check(checks, stable && surface.w = Ceil(320 * 1.12) && surface.h = Ceil(200 * 1.12)
            && !DllCall("IsWindowVisible", "Ptr", hidden.Hwnd), "Unfolding uniform reveal and stable DIB through 1.08")
    } finally {
        DisposeCachedBitmap(&bmp)
        cache.Dispose()
        surface.Dispose()
        hidden.Destroy()
    }
    delta := GdiCount() - before
    Check(checks, !delta, "Unfolding glass GDI delta " delta)
}

TestLiquidRim(checks, edge, full, count, scale) {
    vertical := full.vertical, near := edge = "left" || edge = "top"
    span := vertical ? full.w : full.h
    targets := NewMagState(count).scales
    layout := ComputeMagLayout(edge, full, count, scale, targets)
    cap := layout.capsule, items := layout.items
    sample := items[4]
    u := vertical ? sample.cy : sample.cx
    radius := Round(26 * scale)
    rest := CreateLiquidCapsulePath(0, 0, full.w, full.h, radius, edge, items, scale)
    nRest := nWave := 0
    try Gp("GetPointCount", "Ptr", rest, "Int*", &nRest)
    finally Gp("DeletePath", "Ptr", rest)
    Check(checks, nRest <= 20 && !EvalLiquidBulgeAt(u, items, vertical, scale, 15 * scale)
        && !sample.rimBulge && Abs(sample.barAxis - (near ? span - 5.8 * scale : 5.8 * scale)) < 0.0001,
        "Liquid rim rests flat " edge " scale=" scale)
    targets[4] := 1.71
    UpdateMagLayout(layout, full, scale, targets, 1.65, 0)
    canvas := ComputeDockCanvasMetrics(edge, full, scale, 1.65, 0)
    outer := near ? (vertical ? canvas.padL : canvas.padT) : (vertical ? canvas.padR : canvas.padB)
    axis := vertical ? sample.cx : sample.cy
    depth := near ? axis : span - axis
    halo := (Round(27 * scale) + Round(5.5 * scale)) * sample.scale * 1.032
    shadow := sample.rOuter * 1.032 + Round(7 * scale) + Round(3.5 * scale)
    Check(checks, outer + depth > Max(halo, shadow), "Zero lift halo and shadow bounds " edge " scale=" scale)
    targets[4] := 1.65
    UpdateMagLayout(layout, full, scale, targets, 1.65, 22)
    u := vertical ? sample.cy : sample.cx
    peak := Min(15 * scale, sample.bulge * 0.46 + 4.2 * scale)
    b := items.rimBounds
    Eval(axis) => EvalLiquidBulgeAt(axis, items, vertical, scale, 15 * scale)
    Check(checks, Abs(Eval(u) - peak) < 0.0001 && Abs(Eval(u - 58 * scale) - peak * Exp(-1)) < 0.0001
        && !Eval(b.lo) && !Eval(b.hi) && sample.rimBulge = Eval(u) && items[3].rimBulge > 0
        && Abs(sample.barAxis - (near ? span + peak - 5.8 * scale : 5.8 * scale - peak)) < 0.0001,
        "Liquid Gaussian, adjacent shelf and tangent taper " edge " scale=" scale)
    path := CreateLiquidCapsulePath(cap.x, cap.y, cap.w, cap.h, radius, edge, items, scale)
    try {
        Gp("GetPointCount", "Ptr", path, "Int*", &nWave)
        box := Buffer(16)
        Gp("GetPathWorldBounds", "Ptr", path, "Ptr", box, "Ptr", 0, "Ptr", 0)
        cross := NumGet(box, vertical ? 0 : 4, "Float")
        size := NumGet(box, vertical ? 8 : 12, "Float")
        Check(checks, nWave >= nRest + 59 && Abs(size - span - peak) < 0.2 * scale
            && Abs(near ? cross : cross + size - span) < 0.001, "Liquid path deforms only inner edge " edge " scale=" scale)
    } finally Gp("DeletePath", "Ptr", path)
}

TestMagnificationGlass(checks, apps, wa, quotas, process) {
    Check(checks, DockCardCenter(true, 1, 1).x = 49 && DockCardCenter(false, 1, 1).y = 41,
        "Legacy card centers")
    peak := ComputeMagTargetScale(0, 0, 100)
    mid := ComputeMagTargetScale(50, 0, 100)
    Check(checks, peak = 1.44 && Abs(mid - 1.22) < 0.000001 && mid = ComputeMagTargetScale(-50, 0, 100)
        && peak > ComputeMagTargetScale(25, 0, 100) && mid > ComputeMagTargetScale(75, 0, 100)
        && ComputeMagTargetScale(100, 0, 100) = 1 && ComputeMagTargetScale(101, 0, 100) = 1,
        "magnification cosine peak, symmetry and cutoff")
    for bounce in [0, 100] {
        mag := NewMagState(1), targets := [peak], maxSeen := 1.0
        Loop 180 {
            StepMagState(mag, targets, 8, bounce)
            maxSeen := Max(maxSeen, mag.scales[1])
        }
        Check(checks, bounce ? (maxSeen > peak && maxSeen <= 1.52) : maxSeen <= peak,
            "magnification overshoot at bounce " bounce)
        Check(checks, mag.scales[1] = peak && !mag.vels[1], "magnification settles at target, bounce " bounce)
        targets[1] := 1.0
        Loop 180
            StepMagState(mag, targets, 8, bounce)
        Check(checks, !mag.active && mag.scales[1] = 1.0 && !mag.vels[1], "magnification returns to rest, bounce " bounce)
    }
    mag := NewMagState(2), targets := [peak, mid]
    Loop 140
        StepMagState(mag, targets, Mod(A_Index, 3) ? 8 : 32)
    Check(checks, mag.active && mag.scales[1] = peak && mag.scales[2] = mid && !mag.vels[1], "spring reaches targets")
    targets := [1.0, 1.0]
    Loop 180
        StepMagState(mag, targets, 8)
    Check(checks, !mag.active && mag.scales[1] = 1 && mag.scales[2] = 1 && !mag.vels[1] && !mag.vels[2],
        "spring settles at rest")

    before := DllCall("GetGuiResources", "Ptr", process, "UInt", 0, "UInt")
    surface := LayeredSurface()
    testWindow := Gui("-Caption +ToolWindow +E0x80000 +E0x08000000")
    count := apps.Length, icons := LoadDockIcons(apps, 92)
    try {
        for edge in ["left", "right", "top", "bottom"] {
            identity := fits := spaced := hits := lifts := true
            for scale in [1, 1.5, 2] {
                full := ComputeDockedRect(edge, true, wa, scale, count)
                canvas := ComputeDockCanvasMetrics(edge, full, scale)
                TestLiquidRim(checks, edge, full, count, scale)
                vertical := full.vertical
                targets := NewMagState(count).scales
                layout := ComputeMagLayout(edge, full, count, scale, targets)
                cap := layout.capsule
                identity := identity && !cap.x && !cap.y && cap.w = full.w && cap.h = full.h && !layout.totalExtra
                for i, item in layout.items {
                    base := DockCardCenter(vertical, i, scale, edge)
                    identity := identity && item.cx = base.x && item.cy = base.y && !item.bulge
                }
                ; Include both end centers and the gaps between all slots.
                Loop 74 * (count - 1) + 1 {
                    axis := (vertical ? layout.items[1].base.y : layout.items[1].base.x) + (A_Index - 1) * scale
                    for i, item in layout.items
                        targets[i] := ComputeMagTargetScale(axis, vertical ? item.base.y : item.base.x, 1.65 * 74 * scale)
                    UpdateMagLayout(layout, full, scale, targets)
                    grip := layout.grip
                    hits := hits && HitTestMagLayout(layout, grip.x + grip.w / 2, grip.y + grip.h / 2) = -1
                    fits := fits && cap.x > -canvas.padL && cap.y > -canvas.padT && layout.totalExtra > 0
                        && cap.x + cap.w < full.w + canvas.padR && cap.y + cap.h < full.h + canvas.padB
                    for i, item in layout.items {
                        radius := item.rOuter + Round(4 * scale) * (1 + 0.35 * (item.scale - 1)) / 2
                        fits := fits && item.cx - radius > -canvas.padL && item.cy - radius > -canvas.padT
                            && item.cx + radius < full.w + canvas.padR && item.cy + radius < full.h + canvas.padB
                        hits := hits && HitTestMagLayout(layout, item.cx, item.cy) = i
                        if item.factor > 0.01 {
                            delta := vertical ? item.cx - item.base.x : item.cy - item.base.y
                            lifts := lifts && ((edge = "left" || edge = "top") ? delta > 0 : delta < 0)
                        }
                        if i > 1 {
                            prev := layout.items[i - 1]
                            spaced := spaced && Sqrt((item.cx - prev.cx)**2 + (item.cy - prev.cy)**2)
                                >= item.rOuter + prev.rOuter + 8 * scale
                        }
                    }
                }
            }
            Check(checks, identity && lifts && spaced && hits && fits,
                "wave " edge " identity=" identity " lift=" lifts " spacing=" spaced " hits=" hits " bounds=" fits)
            frame := {rect: full, full: full, canvas: canvas, magLayout: layout, apps: apps, icons: icons,
                iconsBaked: true, windows: [1, 0, 1, 0, 0, 1, 1, 0], scale: 2, quotas: quotas,
                expandT: 1, sticky: true, active: count, selection: count, highlight: count - 0.5,
                hover: count - 1, snapHint: "", dragging: false}
            painter := PaintDockGlass.Bind(frame)
            Check(checks, DrawDockDib(canvas, painter), "off-screen magnification " edge)
            surface.PresentPainted(canvas, painter, testWindow.Hwnd)
            dc := surface.dc, dib := surface.dib, graphics := surface.graphics
            during := DllCall("GetGuiResources", "Ptr", process, "UInt", 0, "UInt")
            Loop 8
                surface.PresentPainted(canvas, painter, testWindow.Hwnd, A_Index / 8)
            Check(checks, surface.dc = dc && surface.dib = dib && surface.graphics = graphics && !surface.lastBmp
                && during = DllCall("GetGuiResources", "Ptr", process, "UInt", 0, "UInt"),
                "PresentPainted reuses surface and GDI handles " edge)
            ; Exercise the live frame path without constructing a desktop dock or installing hotkeys.
            probe := {base: AIDock.Prototype, edge: edge, fullRect: full, winRect: full, wa: wa,
                settings: DefaultSettings(edge),
                dockState: {expanded: true, stickyOpen: true}, expandT: 1, expandMotion: 0, dragging: false, snapMotion: 0,
                apps: apps, scale: 2, icons: icons, windows: frame.windows, quotas: quotas, quotaMtime: "",
                targetApp: 0, activeApp: count, selection: count, highlightPos: count, lastFrame: "",
                mag: NewMagState(count), magLayout: ComputeMagLayout(edge, full, count, 2), lastMagAt: 0,
                magTargets: targets, magCanvas: canvas, magPainter: painter, magFrame: frame, iconBreathFade: 0.0, borderGlowFade: 0.0, stretchedRect: {},
                gui: testWindow, dockSurface: surface, dockCacheKey: "", dockCacheBmp: 0}
            try {
                probe.RenderFrame(4)
                cached := surface.lastBmp
                ; Sample along and across the two pills at 200% DPI.
                bars := probe.magLayout.items
                activeBar := bars[count], runningBar := bars[1], idleBar := bars[2]
                along := vertical ? 0 : 1, across := 1 - along
                ax := Round(activeBar.dotX), ay := Round(activeBar.dotY)
                rx := Round(runningBar.dotX), ry := Round(runningBar.dotY)
                idleAlpha := TestPixelAlpha(cached, Round(idleBar.dotX), Round(idleBar.dotY))
                Check(checks, TestPixelAlpha(cached, ax + 13 * along, ay + 13 * across) > 250
                    && TestPixelAlpha(cached, ax + 5 * across, ay + 5 * along) < 250
                    && TestPixelAlpha(cached, rx, ry) > idleAlpha
                    && TestPixelAlpha(cached, rx + 13 * along, ry + 13 * across) < 250,
                    "Active and running shelf bar pixels " edge)
                probe.expandMotion := {to: 1}, probe.expandT := 0.25, probe.borderGlowFade := 0.3125
                probe.winRect := InterpolateDockRect(ComputeDockedRect(edge, false, wa, 2, count), full, 0.25)
                probe.RenderFrame(4, 250, full.x, full.y)
                Check(checks, !surface.lastBmp && surface.lastW = probe.winRect.w && surface.lastH = probe.winRect.h
                    && probe.dockCacheBmp = cached, "Dock glow at quarter expansion " edge)
                probe.expandMotion := 0, probe.expandT := 1, probe.winRect := full
                probe.borderGlowFade := 1.0
                probe.RenderFrame(4, 500, full.x + 6, full.y + 50)
                Check(checks, !surface.lastBmp && frame.glowMs = 500 && frame.glowStrength = 0.65
                    && frame.pointerLocal.x = 6 && frame.pointerLocal.y = 50 && probe.dockCacheBmp = cached,
                    "Dock glow preserves static cache " edge)
                probe.borderGlowFade := 0.0
                if edge = "left" || edge = "top"
                    TestLiveIconBreath(checks, probe, process)
                center := DockCardCenter(vertical, 4, 2, edge)
                Loop 120
                    probe.UpdateMagnification(A_Index * 8, full.x + center.x, full.y + center.y)
                if edge = "left" || edge = "top"
                    TestLiveIconBreath(checks, probe, process)
                probe.borderGlowFade := 1.0
                probe.RenderFrame(4, 1600, full.x + center.x, full.y + center.y)
                Check(checks, frame.canvas = canvas && frame.glowMs = 1600 && frame.pointerLocal.x = center.x
                    && frame.pointerLocal.y = center.y, "Magnified glow uses full rectangle coordinates " edge)
                probe.borderGlowFade := 0.0
                probe.RenderFrame(4)
                probe.RenderFrame(4)
                pop := probe.BuildPopoverSnapshot(4).fullRect
                gap := edge = "left" ? pop.x - full.x - full.w : edge = "right" ? full.x - pop.x - pop.w
                    : edge = "top" ? pop.y - full.y - full.h : full.y - pop.y - pop.h
                Check(checks, probe.mag.active && probe.presentedRect = canvas && !surface.lastBmp
                    && gap = 20 + Round(probe.magLayout.items[4].bulge), "magnified popover clearance " edge)
                Loop 150
                    probe.UpdateMagnification(960 + A_Index * 8, full.x - 500, full.y - 500)
                probe.RenderFrame(4)
                Check(checks, !probe.mag.active && probe.presentedRect = full && cached && surface.lastBmp = cached,
                    "cached dock restored after wave " edge)
            } finally {
                probe.ReleaseDockCache()
            }
        }
    } finally {
        surface.Dispose()
        testWindow.Destroy()
        DisposeDockIcons(icons)
    }
    after := DllCall("GetGuiResources", "Ptr", process, "UInt", 0, "UInt")
    Check(checks, before = after, "magnification GDI handles before=" before " after=" after)
}

TestDockAnimationOrder(checks) {
    probe := {base: AIDock.Prototype, settings: DefaultSettings("top"), dockState: {expanded: true},
        expandT: 0.3, expandMotion: 0, highlightMotion: 0, dragging: false, activeTelemetryApp: 1,
        apps: [{name: "Codex", badge: "CX"}], contexts: Map(), emptyContext: EmptyContext(),
        quotas: Map(), contextRevision: 0, quotaMtime: "", islandDisplay: 0,
        islandT: 0, islandMotion: 0, islandRect: 0, memIslandT: 0, memIslandMotion: 0, memIslandRect: 0}
    probe.UpdateIsland(100, 0, 0)
    probe.UpdateMemoryIsland(100, 0, 0)
    Check(checks, !probe.islandT && !probe.memIslandT && !probe.islandMotion && !probe.memIslandMotion,
        "Dock order: both islands wait for main expansion")
    probe.expandT := 0.7
    probe.UpdateIsland(200, 0, 0)
    probe.UpdateMemoryIsland(200, 0, 0)
    Check(checks, probe.islandMotion && probe.islandMotion.to = 1 && probe.memIslandMotion && probe.memIslandMotion.to = 1,
        "Dock order: both islands start opening")
    probe.dockState.expanded := false
    probe.expandT := 1
    probe.islandMotion := probe.memIslandMotion := 0
    for side in ["context", "memory"] {
        probe.islandT := side = "context" ? 0.8 : 0.2
        probe.memIslandT := side = "memory" ? 0.8 : 0.2
        probe.AdvanceAnimations(300)
        Check(checks, probe.expandT = 1 && !probe.expandMotion, "Dock order: main waits for " side " island")
    }
    probe.islandT := probe.memIslandT := 0.2
    probe.AdvanceAnimations(400)
    Check(checks, probe.expandMotion && probe.expandMotion.to = 0, "Dock order: main starts closing")
    probe.AdvanceAnimations(400 + ComputeAnimDurations(probe.settings).collapseMs / 2)
    Check(checks, probe.expandT < 1 && probe.expandT > 0, "Dock order: main contracts smoothly")
}

TestTelemetryGlow(checks, wa, ctx, q, process) {
    before := DllCall("GetGuiResources", "Ptr", process, "UInt", 0, "UInt")
    full := ComputeDockedRect("top", true, wa, 1, 7)
    ; Only expose hidden handles to the painters. The probe cannot show a window.
    island := Gui("-Caption +ToolWindow +E0x80000 +E0x08000000")
    pop := Gui("-Caption +ToolWindow +E0x80000 +E0x08000000")
    memory := Gui("-Caption +ToolWindow +E0x80000 +E0x08000000")
    probe := {base: AIDock.Prototype, edge: "top", scale: 1, settings: DefaultSettings("top"), wa: wa,
        fullRect: full, dockState: {expanded: true}, expandT: 1, expandMotion: 0, dragging: false, snapMotion: 0,
        mag: {active: false}, activeTelemetryApp: 1, apps: [{name: "Codex", badge: "CX"}],
        contexts: Map("Codex", ctx), contextRevision: 0, emptyContext: EmptyContext(), quotas: Map("Codex", q),
        memIslandGui: {Hwnd: memory.Hwnd}, memIslandSurface: LayeredSurface(), memIslandT: 1, memIslandMotion: 0,
        memIslandRect: ComputeMemoryIslandRect("top", full, wa, 1), memIslandCacheKey: "", memIslandCacheBmp: 0,
        memIslandDrawKey: "", memIslandPresentedKey: "", memoryCache: EmptyMemoryCache(), memCacheMtime: "", memIcon: 0,
        quotaMtime: "", islandT: 1, islandMotion: 0, islandDisplay: 0, islandRect: ComputeIslandRect("top", full, wa, 1),
        islandSurface: LayeredSurface(), islandGui: {Hwnd: island.Hwnd}, islandDrawKey: "", islandPresentedKey: "",
        islandCacheKey: "", islandCacheBmp: 0, pillCacheBmp: 0, popT: 1, popMotion: 0, popHover: -2, popVisible: true,
        popSurface: LayeredSurface(), popGui: {Hwnd: pop.Hwnd}, popCacheBmp: 0, popCacheKey: "", popKey: ""}
    try {
        probe.popDisplay := probe.BuildPopoverSnapshot(-2)
        for percent in [0, 65, 100, 0] {
            probe.settings.borderGlow := percent
            now := A_Index * 100
            probe.UpdateIsland(now, 0, 0)
            probe.UpdateQuotaPopover(-2, now, 0, 0)
            if A_Index = 1
                islandBmp := probe.islandCacheBmp, popBmp := probe.popCacheBmp
            Check(checks, islandBmp && popBmp && islandBmp = probe.islandCacheBmp && popBmp = probe.popCacheBmp
                && probe.islandSurface.lastBmp = (percent ? 0 : islandBmp) && probe.popSurface.lastBmp = (percent ? 0 : popBmp),
                "Island and popover composite reuse at " percent "%")
        }
        probe.settings.borderGlow := 100
        for stamp in [410, 418, 450] {
            probe.UpdateIsland(stamp, 0, 0, stamp = 450)
            probe.UpdateQuotaPopover(-2, stamp, 0, 0, stamp = 450)
        }
        Check(checks, probe.lastIslandGlowAt = 410 && probe.lastPopGlowAt = 410,
            "Idle telemetry glow throttles and pauses during Settings motion")
        probe.settings.glowNeon := 80
        probe.UpdateIsland(451, 0, 0, true)
        probe.UpdateQuotaPopover(-2, 451, 0, 0, true)
        Check(checks, probe.lastIslandGlowAt = 451 && probe.lastPopGlowAt = 451,
            "Neon changes bypass idle telemetry throttle")
        probe.islandMotion := {from: 0.25, to: 1, start: 500}
        probe.popMotion := {from: 0.25, to: 1, start: 500}
        probe.UpdateIsland(500, 0, 0)
        probe.UpdateQuotaPopover(-2, 500, 0, 0)
        px := probe.popSurface.lastW // 2
        lit := TestPixelArgb(probe.popSurface.image, px, 1)
        Check(checks, probe.islandT = 0.25 && probe.popT = 0.25 && !probe.islandSurface.lastBmp
            && !probe.popSurface.lastBmp && probe.islandCacheBmp = islandBmp && probe.popCacheBmp = popBmp,
            "Island and popover glow at quarter expansion")
        probe.settings.borderGlow := 0
        probe.UpdateQuotaPopover(-2, 500, 0, 0)
        Check(checks, lit != TestPixelArgb(probe.popSurface.image, px, 1), "Popover live rim during reveal")
        probe.popHover := -3, probe.popT := 1, probe.popMotion := 0
        probe.popDisplay := probe.BuildPopoverSnapshot(-3)
        for percent in [0, 75, 0] {
            probe.settings.borderGlow := percent
            now := 600 + A_Index * 100
            r := probe.memIslandRect
            hovered := probe.UpdateMemoryIsland(now, r.x + 35, r.y + 35)
            probe.UpdateQuotaPopover(-3, now, r.x + 35, r.y + 35)
            if A_Index = 1
                memBmp := probe.memIslandCacheBmp, popBmp := probe.popCacheBmp
            Check(checks, hovered && memBmp && popBmp && memBmp = probe.memIslandCacheBmp && popBmp = probe.popCacheBmp
                && probe.memIslandSurface.lastBmp = (percent ? 0 : memBmp) && probe.popSurface.lastBmp = (percent ? 0 : popBmp)
                && !DllCall("IsWindowVisible", "Ptr", memory.Hwnd) && !DllCall("IsWindowVisible", "Ptr", pop.Hwnd),
                "Memory hover and hidden composite reuse at " percent "%")
        }
        probe.memoryCache := EmptyMemoryCache(), probe.memoryCache.running := 1
        probe.memoryCache.latestJobTitle := "Test", probe.memCacheMtime := "changed"
        probe.UpdateMemoryIsland(1100, 0, 0)
        probe.UpdateQuotaPopover(-3, 1100, 0, 0)
        Check(checks, probe.popDisplay.fullRect.h = 196 && probe.popDisplay.activeStatus = "running"
            && probe.popCache.h = 196, "Memory live dispatch resizes preview")
    } finally {
        probe.ReleaseTelemetryCaches()
        probe.ReleasePopCache()
        probe.memIslandSurface.Dispose()
        memory.Destroy()
        probe.islandSurface.Dispose()
        probe.popSurface.Dispose()
        island.Destroy()
        pop.Destroy()
    }
    delta := DllCall("GetGuiResources", "Ptr", process, "UInt", 0, "UInt") - before
    Check(checks, !delta, "Telemetry composite GDI delta " delta)
}

TestContextGlass(checks, appCount, wa, quotas, process) {
    path := A_Temp "\ai-dock-context-" DllCall("GetCurrentProcessId", "UInt") ".tmp"
    detail := "Cached 100k " Chr(183) " Out 950"
    fixture := ""
    for name in ["Codex", "Antigravity", "Qoder CN", "ChatGPT"] {
        hasTokens := name != "Qoder CN"
        fixture .= "[" name "]" Chr(10) "ok=1" Chr(10) "has_tokens=" hasTokens Chr(10)
            . "tokens=260000" Chr(10) "window=475000" Chr(10) "pct=55" Chr(10) "tier=2" Chr(10)
            . "short=260k" Chr(10) "window_short=475k" Chr(10) "model=Test=Model" Chr(10)
            . "detail=" detail Chr(10) "updated_at=10:30" Chr(10)
    }
    file := FileOpen(path, "w", "UTF-8-RAW")
    try file.Write(fixture)
    finally file.Close()
    try contexts := LoadContextCache(path)
    finally FileDelete(path)

    for name in ["codex", "antigravity", "qoder cn"] {
        ctx := contexts[name]
        Check(checks, ctx.ok && ctx.hasTokens = (name != "qoder cn") && ctx.tokens = 260000
            && ctx.window = 475000 && ctx.pct = 55 && ctx.tier = 2 && ctx.short = "260k"
            && ctx.windowShort = "475k" && ctx.model = "Test=Model" && ctx.detail == detail
            && ctx.updatedAt = "10:30", "UTF-8 context cache " name)
        Check(checks, HasTelemetryForApp(name, Map(), contexts) && HasTelemetryForApp(name, quotas, Map()),
            "context-only and quota-only telemetry " name)
    }
    Check(checks, contexts.Count = 3, "context cache reads supported apps only")
    for name in ["ChatGPT", "Claude", "Gemini", "Doubao"]
        Check(checks, !HasTelemetryForApp(name, Map(name, {ok: true}), Map(name, {ok: true})),
            "non-telemetry app " name)
    Check(checks, !HasTelemetryForApp("Codex", Map("Codex", {ok: false}), Map("Codex", {ok: false})),
        "invalid cache entries keep telemetry hidden")
    for tier, color in [0xEB34D399, 0xF2FBBF24, 0xF2F87171]
        Check(checks, ContextColor(tier - 1) = color && ContextTierLabel(tier - 1) = ["Healthy", "High", "Compact"][tier],
            "context tier " (tier - 1))

    Inset(r, edge) => edge = "left" ? r.x - wa.l : edge = "right" ? wa.r - r.x - r.w
        : edge = "top" ? r.y - wa.t : wa.b - r.y - r.h
    for edge in ["left", "right", "top", "bottom"] {
        plain := ComputeDockedRect(edge, false, wa, 1, appCount)
        pill := ComputeDockedRect(edge, false, wa, 1, appCount, true)
        Check(checks, (plain.vertical ? plain.w = 8 && plain.h = 124 : plain.w = 124 && plain.h = 8)
            && (pill.vertical ? pill.w = 13 && pill.h = 140 : pill.w = 140 && pill.h = 13)
            && Inset(plain, edge) = 0 && Inset(pill, edge) = 0, "collapsed telemetry geometry " edge)
        mid := InterpolateDockRect(plain, pill, 0.5)
        Check(checks, mid.w > plain.w && mid.w < pill.w && mid.h > plain.h && mid.h < pill.h,
            "collapsed pill morph " edge)
        dock := ComputeDockedRect(edge, true, wa, 1, appCount, true)
        island := ComputeIslandRect(edge, dock, wa, 1)
        bridge := ComputeDockBridgeRect(dock, island)
        Check(checks, !island.flipped && (dock.vertical
            ? island.x = dock.x && island.y = dock.y + dock.h + 10 && island.w = 92 && island.h = 128
            : island.y = dock.y && island.x = dock.x + dock.w + 10 && island.w = 140 && island.h = 92),
            "second island geometry " edge)
        Check(checks, dock.vertical ? bridge.y = dock.y + dock.h && bridge.h = 10 && bridge.w = dock.w
            : bridge.x = dock.x + dock.w && bridge.w = 10 && bridge.h = dock.h, "hover bridge " edge)
        first := ComputeIslandAnimatedRect(dock, island, 0)
        last := ComputeIslandAnimatedRect(dock, island, 1)
        overshoot := ComputeIslandAnimatedRect(dock, island, EvalAppleSpring(0.4))
        Check(checks, first.w < island.w && first.h < island.h
            && (dock.vertical ? first.y < last.y : first.x < last.x)
            && last.x = island.x && last.y = island.y && last.w = island.w && last.h = island.h
            && overshoot.w > last.w && overshoot.h > last.h, "island spring endpoints and overshoot " edge)
        dock.x += dock.vertical ? 0 : 1050
        dock.y += dock.vertical ? 680 : 0
        flipped := ComputeIslandRect(edge, dock, wa, 1)
        flippedBridge := ComputeDockBridgeRect(dock, flipped)
        start := ComputeIslandAnimatedRect(dock, flipped, 0)
        Check(checks, flipped.flipped && (dock.vertical
            ? flipped.y + flipped.h + 10 = dock.y && flippedBridge.h = 10 && start.y > flipped.y
            : flipped.x + flipped.w + 10 = dock.x && flippedBridge.w = 10 && start.x > flipped.x),
            "island flips toward available space " edge)
    }

    smallArea := {l: -400, t: -300, r: -100, b: 0}
    dock := {x: -460, y: -285, w: 92, h: 280, vertical: true}
    island := ComputeIslandRect("left", dock, smallArea, 1)
    Check(checks, island.flipped && island.x = -390 && island.y = -290, "island clamps to work area")
    pill := {x: 20, y: 20, w: 12, h: 136}
    Check(checks, ComputeEdgeDistance("left", wa, pill, 17, 16) = 5
        && ComputeEdgeDistance("left", wa, pill, 25, 80) = 0, "edge distance uses nearest pill point")
    for ms in [-1, 0, 260, 280, 300, 560, 820] {
        sw := EvalDoubleSweep(ms)
        Check(checks, !sw.active && sw.pos = 0 && sw.alpha = 0, "Sweep inactive at " ms " ms")
    }
    for offset in [0, 300] {
        early := EvalDoubleSweep(offset + 50), late := EvalDoubleSweep(offset + 120)
        Check(checks, early.active && late.active && early.pos > 0 && early.pos < late.pos && late.pos < 1.0
            && early.alpha > 0 && late.alpha > 0, "Sweep glide beat " A_Index)
        parked := EvalDoubleSweep(offset + 200), fading := EvalDoubleSweep(offset + 230)
        Check(checks, parked.active && fading.active && parked.pos = 1.0 && fading.pos = 1.0
            && parked.alpha > fading.alpha && fading.alpha > 0, "Sweep fades at main pill beat " A_Index)
    }
    Loop 83 {
        ms := (A_Index - 1) * 10
        sw := EvalDoubleSweep(ms)
        Check(checks, sw.pos >= 0.0 && sw.pos <= 1.0 && sw.alpha >= 0.0 && sw.alpha <= 1.0
            && EvalDoubleNudge(ms) = sw.alpha, "Sweep bounds at " ms " ms")
    }
    state := NewBreathState()
    start := StepBreathState(state, 0, 0, 0, 16, 195, 1, false)
    peak := StepBreathState(state, 0, 0, 135, 16, 195, 1, false)
    Check(checks, start.nudgeActive && start.nudgeElapsed = 0 && peak.nudgeActive
        && start.floatPx = start.baseFloatPx && peak.floatPx = peak.baseFloatPx,
        "Near-field sweep preserves normal pill motion")
    gap := StepBreathState(state, 0, 0, 820, 16, 210, 1, false)
    Check(checks, !gap.nudgeActive && state.nearZone, "near-field hysteresis holds between cycles")
    repeat := StepBreathState(state, 0, 0, 1500, 16, 195, 1, false)
    lifted := StepBreathState(state, 0, 0, 1532, 32, 195, 1, false)
    Check(checks, repeat.nudgeActive && repeat.nudgeElapsed = 0 && lifted.nudgeElapsed < 50
        && lifted.nudgeActive && lifted.floatPx = lifted.baseFloatPx, "Lingering repeats the sweep at normal pill height")
    retreat := StepBreathState(state, 0, 0, 1600, 16, 245, 1, false)
    ended := StepBreathState(state, 0, 0, 2320, 16, 245, 1, false)
    far := StepBreathState(state, 0, 0, 3000, 16, 210, 1, false)
    Check(checks, retreat.nudgeActive && !ended.nudgeActive && !far.nudgeActive && !state.nearZone
        && state.nudgeStart = -10000, "retreat finishes the trail and stops repeats")
    again := StepBreathState(state, 0, 0, 3010, 16, 160, 1, false, 0, 2)
    gap := StepBreathState(state, 0, 0, 4049, 16, 160, 1, false, 0, 2)
    vivid := StepBreathState(state, 0, 0, 4050, 1, 160, 1, false, 0, 2)
    Check(checks, again.nudgeActive && again.nudgeAmp = 14 && !gap.nudgeActive && vivid.nudgeActive
        && vivid.nudgeElapsed = 0, "re-entry starts immediately and vivid repeats at 1040 ms")
    off := StepBreathState(state, 0, 0, 4060, 16, 185, 1, false, 0, 0)
    Check(checks, off.alpha = 0.76 && !off.nudgeActive && off.floatPx = 0 && !state.nearZone && state.nudgeStart = -10000,
        "disabled breathing clears nudge")

    dark := ComputeBackdropTheme(0.1), mid := ComputeBackdropTheme(0.48), light := ComputeBackdropTheme(0.9)
    Check(checks, !dark.isLight && dark.fillTop = 0xDCE8F0FA && mid.tLight = 0.5 && mid.fillTop = 0xE1828892
        && light.isLight && light.fillTop = 0xE61C2029, "Backdrop theme interpolation")
    GdiCount() => DllCall("GetGuiResources", "Ptr", process, "UInt", 0, "UInt")
    baseline := GdiCount()
    source := LayeredSurface(), area := {l: 0, t: 0, r: 160, b: 160}
    try {
        source.Ensure(160, 160)
        for edge in ["left", "right", "top", "bottom"] {
            rect := ComputeDockedRect(edge, false, area, 1, appCount)
            Gp("GraphicsClear", "Ptr", source.graphics, "UInt", 0xFF000000)
            x := edge = "left" ? 13 : edge = "right" ? 145 : rect.x
            y := edge = "top" ? 13 : edge = "bottom" ? 145 : rect.y
            GlassShape(source.graphics, x, y, rect.vertical ? 2 : 124, rect.vertical ? 124 : 2, 0, 0xFFFF0000)
            Gp("Flush", "Ptr", source.graphics, "Int", 1)
            luma := SampleBackdropLuma(rect, edge, area, 1, source.dc)
            Check(checks, Abs(luma - 0.2126) < 0.0001, "Red backdrop strip " edge " luma=" luma)
        }
    } finally source.Dispose()
    Check(checks, GdiCount() = baseline, "Backdrop fixture GDI delta " (GdiCount() - baseline))
    for edge in ["left", "right", "top", "bottom"] {
        rect := ComputeDockedRect(edge, false, wa, 1, appCount)
        baseline := GdiCount()
        luma := SampleBackdropLuma(rect, edge, wa, 1)
        delta := GdiCount() - baseline
        ; Desktop capture can be unavailable on a headless desktop.
        Check(checks, (luma = -1 || (luma >= 0 && luma <= 1)) && delta = 0, "Backdrop " edge " luma=" luma " GDI delta " delta)
        for telemetry in [false, true] {
            rect := ComputeDockedRect(edge, false, wa, 1, appCount, telemetry)
            canvas := ComputePillTrailCanvas(edge, rect, 1)
            for luma in [0.1, 0.9] {
                for detached in [false, true] {
                    pillFrame := {rect: rect, scale: 1, sticky: false, edge: edge, backdropLuma: luma,
                        detached: detached, hasTelemetry: telemetry, context: {ok: true, pct: 60, tier: 1}, quota: 0}
                    trail := {canvas: canvas, baseRect: rect, edge: edge, scale: 1, alpha: 0.8, baseFloatPx: 0,
                        floatPx: detached ? 6 : 0, nudgeElapsed: 220, nudgeAmp: 14, alertTier: 0,
                        backdropLuma: luma, pillFrame: pillFrame}
                    baseline := GdiCount()
                    painted := DrawDockDib(rect, PaintCollapsedPill.Bind(pillFrame))
                    pillDelta := GdiCount() - baseline
                    echoed := DrawDockDib(canvas, PaintCollapsedPillTrail.Bind(trail))
                    trailDelta := GdiCount() - baseline - pillDelta
                    Check(checks, painted && echoed && !pillDelta && !trailDelta,
                        "Tab " edge " telemetry=" telemetry " luma=" luma " detached=" detached
                        . " GDI delta " pillDelta "/" trailDelta)
                }
            }
        }
    }
    Check(checks, EvalBreathLengthScale(-1, 40) = 1.0 && EvalBreathLengthScale(0, 100) = 1.0
        && EvalBreathLengthScale(8, -5) = 1.0 && EvalBreathLengthScale(8, 0) = 1.0, "Breath stretch at rest or disabled")
    prev40 := prev100 := 1.0
    for floatPx in [2, 8, 22, 100] {
        low := EvalBreathLengthScale(floatPx, 40), high := EvalBreathLengthScale(floatPx, 100)
        Check(checks, low > prev40 && high > prev100 && high > low && high < 1.8
            && EvalBreathLengthScale(floatPx, 150) = high, "Bounded increasing breath stretch " floatPx)
        prev40 := low, prev100 := high
    }
    for edge in ["left", "right", "top", "bottom"] {
        for scale in [1, 2] {
            rect := ComputeDockedRect(edge, false, wa, scale, appCount, true)
            pillFrame := {rect: rect, scale: scale, sticky: false, edge: edge, detached: true}
            for bs in [0, 40, 100] {
                label := edge " scale=" scale " stretch=" bs
                canvas := ComputePillTrailCanvas(edge, rect, scale, 14, bs)
                pos := ApplyBreathFloat(rect, edge, 22.7, scale, bs)
                Check(checks, pos.x > canvas.x && pos.y > canvas.y && pos.x + pos.w < canvas.x + canvas.w
                    && pos.y + pos.h < canvas.y + canvas.h, "Peak trail bounds " label)
                pos := ApplyBreathFloat(rect, edge, 8.7, scale, bs)
                Check(checks, pos.x >= canvas.x && pos.y >= canvas.y && pos.x + pos.w <= canvas.x + canvas.w
                    && pos.y + pos.h <= canvas.y + canvas.h, "Sweep trail bounds " label)
                for elapsed in [110, 205] {
                    trail := {canvas: canvas, baseRect: rect, edge: edge, scale: scale, alpha: 0.8, baseFloatPx: 8.7,
                        floatPx: 8.7, nudgeElapsed: elapsed, nudgeAmp: 14, alertTier: 0, breathScale: bs, pillFrame: pillFrame}
                    baseline := GdiCount()
                    painted := DrawDockDib(canvas, PaintCollapsedPillTrail.Bind(trail))
                    delta := GdiCount() - baseline
                    Check(checks, painted && delta = 0, "Vector trail " label " at " elapsed " ms GDI delta " delta)
                    baseline := GdiCount()
                    bmp := RenderToCachedBitmap(rect.w, rect.h, PaintCollapsedPill.Bind(pillFrame))
                    try {
                        trail.pillBmp := bmp
                        painted := bmp && DrawDockDib(canvas, PaintCollapsedPillTrail.Bind(trail))
                    } finally DisposeCachedBitmap(&bmp)
                    delta := GdiCount() - baseline
                    Check(checks, painted && delta = 0, "Bitmap trail " label " at " elapsed " ms GDI delta " delta)
                }
            }
        }
    }
    trailBefore := DllCall("GetGuiResources", "Ptr", process, "UInt", 0, "UInt")
    for edge in ["left", "right", "top", "bottom"] {
        rect := ComputeDockedRect(edge, false, wa, 1, appCount, true)
        canvas := ComputePillTrailCanvas(edge, rect, 1)
        for pos in [rect, ApplyBreathFloat(rect, edge, 14, 1)]
            Check(checks, pos.x >= canvas.x && pos.y >= canvas.y && pos.x + pos.w <= canvas.x + canvas.w
                && pos.y + pos.h <= canvas.y + canvas.h, "trail bounds " edge " " A_Index)
        pillFrame := {rect: rect, scale: 1, sticky: false}
        trail := {canvas: canvas, baseRect: rect, edge: edge, scale: 1, alpha: 0.8, baseFloatPx: 8.7,
            floatPx: 8.7, nudgeElapsed: 220, nudgeAmp: 14, alertTier: 0, pillFrame: pillFrame}
        Check(checks, DrawDockDib(canvas, PaintCollapsedPillTrail.Bind(trail)), "off-screen trail " edge)
        bmp := RenderToCachedBitmap(rect.w, rect.h, PaintCollapsedPill.Bind(pillFrame))
        try {
            trail.pillBmp := bmp
            trail.alertTier := 2
            Check(checks, bmp && DrawDockDib(canvas, PaintCollapsedPillTrail.Bind(trail)), "cached trail " edge)
        } finally DisposeCachedBitmap(&bmp)
    }
    trailAfter := DllCall("GetGuiResources", "Ptr", process, "UInt", 0, "UInt")
    Check(checks, trailBefore = trailAfter, "trail GDI delta " (trailAfter - trailBefore))

    idle := StepBreathState(NewBreathState(), 40, 80, 20, 16, 400, 1, false)
    breath := NewBreathState()
    near := StepBreathState(breath, 40, 80, 20, 16, 8, 1, false)
    still := StepBreathState(breath.Clone(), 40, 80, 36, 16, 8, 1, false)
    moving := StepBreathState(breath, 40, 110, 36, 16, 8, 1, false)
    Check(checks, near.energy > idle.energy && near.alpha > idle.alpha
        && moving.energy > still.energy && moving.alpha > still.alpha, "proximity and cursor velocity raise breath energy")
    breath.switchUntil := 936
    bounded := true
    Loop 400 {
        b := StepBreathState(breath, 40, 110, 36 + A_Index * 16, 16, A_Index < 200 ? 8 : 400,
            1, Mod(A_Index, 2), A_Index < 200 ? 2 : 0)
        bounded := bounded && b.alpha >= 0 && b.alpha <= 1 && b.energy >= 0 && b.energy <= 1 && b.wave >= 0 && b.wave <= 1
    }
    Check(checks, bounded && b.energy < 0.01, "breathing bounds and smooth decay")

    before := DllCall("GetGuiResources", "Ptr", process, "UInt", 0, "UInt")
    ctx := contexts["Codex"], q := quotas["Codex"]
    for edge in ["left", "top"] {
        rect := ComputeDockedRect(edge, false, wa, 1, appCount, true)
        frame := {rect: rect, scale: 1, expandT: 0, hasTelemetry: true, context: ctx, quota: q}
        Check(checks, DrawDockDib(rect, PaintDockGlass.Bind(frame)), "off-screen telemetry pill " edge)
        rect := ComputeIslandRect(edge, ComputeDockedRect(edge, true, wa, 1, appCount), wa, 1)
        frame := {rect: rect, scale: 1, context: ctx, quota: q, badge: "CX", hover: edge = "left"}
        Check(checks, DrawDockDib(rect, PaintContextIsland.Bind(frame)), "off-screen context island " edge)
        frame.glowMs := 2200, frame.pointerLocal := {x: 12, y: 3}
        Check(checks, DrawDockDib(rect, PaintContextIsland.Bind(frame)), "Island border glow " edge)
        frame.context := EmptyContext()
        Check(checks, DrawDockDib(rect, PaintContextIsland.Bind(frame)), "off-screen quota-only island " edge)
    }
    rect := ComputeDockedRect("right", false, wa, 1, appCount)
    frame := {rect: rect, scale: 1, expandT: 0, sticky: false}
    Check(checks, DrawDockDib(rect, PaintDockGlass.Bind(frame)), "off-screen unfocused pill")
    pop := {x: 0, y: 0, w: 316, h: 248}
    frame := {rect: pop, full: pop, scale: 1, name: "Codex", contextDetail: ctx, quota: q}
    Check(checks, DrawDockDib(pop, PaintQuotaPopover.Bind(frame)), "off-screen context popover")
    frame.glowMs := 2000, frame.pointerLocal := {x: 20, y: 4}
    Check(checks, DrawDockDib(pop, PaintQuotaPopover.Bind(frame)), "Context popover border glow")
    TestTelemetryGlow(checks, wa, ctx, q, process)

    surface := LayeredSurface()
    testWindow := Gui("-Caption +ToolWindow +E0x80000 +E0x08000000")
    bmp := 0
    try {
        pillFrame := {rect: rect, scale: 1, sticky: false}
        bmp := RenderToCachedBitmap(rect.w, rect.h, PaintCollapsedPill.Bind(pillFrame))
        surface.Ensure(rect.w + 30, rect.h + 30)
        surface.PresentBitmap(bmp, rect, testWindow.Hwnd)
        dc := surface.dc, dib := surface.dib, graphics := surface.graphics
        during := DllCall("GetGuiResources", "Ptr", process, "UInt", 0, "UInt")
        reused := true
        Loop 32
            reused := surface.SetAlpha(rect, testWindow.Hwnd, A_Index / 32) && reused
        afterAlpha := DllCall("GetGuiResources", "Ptr", process, "UInt", 0, "UInt")
        Check(checks, reused && surface.lastBmp = bmp && surface.dc = dc && surface.dib = dib
            && surface.graphics = graphics && during = afterAlpha, "SetAlpha reuses loaded pixels and GDI handles")
        Check(checks, !surface.SetAlpha({w: rect.w + 1, h: rect.h}, testWindow.Hwnd, 0.5)
            && !surface.SetAlpha({w: rect.w, h: rect.h - 1}, testWindow.Hwnd, 0.5), "SetAlpha rejects changed visible dimensions")
    } finally {
        testWindow.Destroy()
        surface.Dispose()
        DisposeCachedBitmap(&bmp)
    }
    Check(checks, !surface.lastBmp && !surface.lastW && !surface.lastH && !surface.dc,
        "layered disposal clears presentation state")
    after := DllCall("GetGuiResources", "Ptr", process, "UInt", 0, "UInt")
    Check(checks, before = after, "context rendering releases every GDI handle")
}

TestIndicatorSpringAndDepth(checks, apps, wa, quotas, process) {
    GdiCount() => DllCall("GetGuiResources", "Ptr", process, "UInt", 0, "UInt")
    ind := NewIndicatorState(3)
    wins := [1, 1, 0]
    SyncIndicatorState(ind, 1, wins)
    Check(checks, ind.initialized && !ind.active && ind.vis[1] = 1 && ind.focus[1] = 1
        && ind.vis[2] = 1 && ind.focus[2] = 0 && ind.vis[3] = 0 && ind.focus[3] = 0,
        "Indicator state syncs initial running and focus slots")

    maxFocus2 := -9.0, minFocus1 := 9.0
    Loop 120 {
        StepIndicatorState(ind, 2, wins, 8, 40)
        maxFocus2 := Max(maxFocus2, ind.focus[2])
        minFocus1 := Min(minFocus1, ind.focus[1])
    }
    Check(checks, maxFocus2 > 1.08 && minFocus1 < -0.05 && !ind.active
        && ind.focus[2] = 1 && ind.focus[1] = 0 && !ind.focusVel[1] && !ind.focusVel[2],
        "Indicator focus transition overshoots, undershoots and settles")

    wins[3] := 1
    maxVis3 := 0.0
    Loop 120 {
        StepIndicatorState(ind, 2, wins, 8, 40)
        maxVis3 := Max(maxVis3, ind.vis[3])
    }
    Check(checks, maxVis3 > 1.08 && !ind.active && ind.vis[3] = 1, "Indicator open overshoots and settles")
    wins[3] := 0
    Loop 120
        StepIndicatorState(ind, 2, wins, 8, 40)
    Check(checks, !ind.active && ind.vis[3] = 0 && !ind.visVel[3], "Indicator close settles at zero")

    peaks := []
    for bounce in [0, 40, 100] {
        probe := NewIndicatorState(1)
        SyncIndicatorState(probe, 0, [1])
        pk := 0.0
        Loop 80 {
            StepIndicatorState(probe, 1, [1], 8, bounce)
            pk := Max(pk, probe.focus[1])
        }
        peaks.Push(pk)
    }
    Check(checks, peaks[1] > 1.04 && peaks[2] > peaks[1] && peaks[3] > peaks[2],
        "Indicator spring guarantees rebound even at 0% and scales with bounce")

    before := GdiCount()
    ctx := {ok: true, hasTokens: true, tokens: 260000, window: 475000, pct: 55, tier: 2,
        short: "260k", windowShort: "475k", model: "TestModel", detail: "Cached 100k", updatedAt: "10:30"}
    q := quotas["Codex"]
    icons := LoadDockIcons(apps, 60)
    try {
        full := ComputeDockedRect("top", true, wa, 2, apps.Length)
        dock0 := {edge: "top", rect: full, full: full, apps: apps, icons: icons, iconsBaked: true,
            windows: [1, 0, 1, 0, 0, 1, 0, 0], scale: 2, quotas: quotas, glassOpacity: 88,
            surfaceDepth: 0, expandT: 1.0, sticky: true, active: 1, selection: 1, highlight: 1, hover: 0, snapHint: "", dragging: false}
        dock1 := dock0.Clone(), dock1.surfaceDepth := 1
        b0 := RenderToCachedBitmap(full.w, full.h, PaintDockGlass.Bind(dock0))
        b1 := RenderToCachedBitmap(full.w, full.h, PaintDockGlass.Bind(dock1))
        try Check(checks, TestPixelArgb(b0, full.w // 2, 4) != TestPixelArgb(b1, full.w // 2, 4)
            && TestPixelArgb(b0, full.w // 2, full.h - 4) != TestPixelArgb(b1, full.w // 2, full.h - 4),
            "Dock Liquid vs Sculpted depth rendering differs")
        finally {
            DisposeCachedBitmap(&b0)
            DisposeCachedBitmap(&b1)
        }

        pillRect := ComputeDockedRect("top", false, wa, 2, apps.Length, true)
        p0 := {rect: pillRect, scale: 2, sticky: false, edge: "top", hasTelemetry: true,
            surfaceDepth: 0, context: ctx, quota: q}
        p1 := p0.Clone(), p1.surfaceDepth := 1
        b0 := RenderToCachedBitmap(pillRect.w, pillRect.h, PaintCollapsedPill.Bind(p0))
        b1 := RenderToCachedBitmap(pillRect.w, pillRect.h, PaintCollapsedPill.Bind(p1))
        try Check(checks, TestPixelArgb(b0, pillRect.w // 2, 3) != TestPixelArgb(b1, pillRect.w // 2, 3),
            "Collapsed pill Liquid vs Sculpted depth rendering differs")
        finally {
            DisposeCachedBitmap(&b0)
            DisposeCachedBitmap(&b1)
        }

        islRect := ComputeIslandRect("top", ComputeDockedRect("top", true, wa, 1, apps.Length), wa, 1)
        i0 := {rect: islRect, scale: 1, context: ctx, quota: q, badge: "CX", hover: false, surfaceDepth: 0}
        i1 := i0.Clone(), i1.surfaceDepth := 1
        b0 := RenderToCachedBitmap(islRect.w, islRect.h, PaintContextIsland.Bind(i0))
        b1 := RenderToCachedBitmap(islRect.w, islRect.h, PaintContextIsland.Bind(i1))
        try Check(checks, TestPixelArgb(b0, islRect.w // 2, 3) != TestPixelArgb(b1, islRect.w // 2, 3),
            "Context island Liquid vs Sculpted depth rendering differs")
        finally {
            DisposeCachedBitmap(&b0)
            DisposeCachedBitmap(&b1)
        }

        popRect := {x: 0, y: 0, w: 316, h: 248}
        qp0 := {rect: popRect, full: popRect, scale: 1, name: "Codex", contextDetail: ctx, quota: q, surfaceDepth: 0}
        qp1 := qp0.Clone(), qp1.surfaceDepth := 1
        b0 := RenderToCachedBitmap(popRect.w, popRect.h, PaintQuotaPopover.Bind(qp0))
        b1 := RenderToCachedBitmap(popRect.w, popRect.h, PaintQuotaPopover.Bind(qp1))
        try Check(checks, TestPixelArgb(b0, popRect.w // 2, 3) != TestPixelArgb(b1, popRect.w // 2, 3),
            "Context popover Liquid vs Sculpted depth rendering differs")
        finally {
            DisposeCachedBitmap(&b0)
            DisposeCachedBitmap(&b1)
        }

        qpOnly0 := {rect: {x: 0, y: 0, w: 316, h: 166}, full: {x: 0, y: 0, w: 316, h: 166},
            scale: 1, quota: q, surfaceDepth: 0}
        qpOnly1 := qpOnly0.Clone(), qpOnly1.surfaceDepth := 1
        b0 := RenderToCachedBitmap(316, 166, PaintQuotaPopover.Bind(qpOnly0))
        b1 := RenderToCachedBitmap(316, 166, PaintQuotaPopover.Bind(qpOnly1))
        try Check(checks, TestPixelArgb(b0, 158, 3) != TestPixelArgb(b1, 158, 3),
            "Quota popover Liquid vs Sculpted depth rendering differs")
        finally {
            DisposeCachedBitmap(&b0)
            DisposeCachedBitmap(&b1)
        }
    } finally DisposeDockIcons(icons)
    delta := GdiCount() - before
    Check(checks, delta = 0, "Indicator spring and depth rendering GDI delta " delta)
}


TestWindow(hwnd, exe, title, visible := true, minmax := 0, w := 800, h := 600, cloaked := 0,
    appId := "", relaunch := "") {
    return {hwnd: hwnd, exe: exe, title: title, visible: visible, minmax: minmax,
        w: w, h: h, cloaked: cloaked, appId: appId, relaunch: relaunch}
}

TestWindowIdentity() {
    testGui := Gui()
    storePtr := 0
    propVar := Buffer(24, 0)
    appId := "Chrome.chatgpt.com_selftest"
    try {
        if OpenWindowPropertyStore(testGui.Hwnd, &storePtr) < 0 || !storePtr
            return false
        valuePtr := 0
        if DllCall("shlwapi\SHStrDupW", "WStr", appId, "Ptr*", &valuePtr, "Int") < 0
            return false
        NumPut("UShort", 31, propVar, 0)
        NumPut("Ptr", valuePtr, propVar, 8)
        key := AppUserModelKey(5)
        return ComCall(6, storePtr, "Ptr", key, "Ptr", propVar, "Int") >= 0
            && ComCall(7, storePtr, "Int") >= 0
            && GetWindowIdentity(testGui.Hwnd).appId == appId
    } finally {
        DllCall("ole32\PropVariantClear", "Ptr", propVar, "Int")
        if storePtr
            ObjRelease(storePtr)
        testGui.Destroy()
    }
}

SelectedHwnd(app, candidates) {
    candidate := PickBestWindowCandidate(app, candidates)
    return candidate ? candidate.hwnd : 0
}

Check(checks, passed, label) {
    FileAppend((passed ? "PASS " : "FAIL ") label " `n", "*")
    if !passed
        checks.failures += 1
}
