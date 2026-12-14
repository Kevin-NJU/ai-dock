#Requires AutoHotkey v2.0
#SingleInstance Off
; UI copy rule: English-only for all user-facing strings.
#NoTrayIcon
#Include settings-ui.ahk

MAG_SPREAD_PX := 52.0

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
    MsgBox("AI Dock could not start.", "AI Dock", "Iconx")
    ExitApp(1)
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
    s := 0.90 + 0.10 * t
    w := Max(2, Round(fullRect.w * s)), h := Max(2, Round(fullRect.h * s))
    offset := Round(10 * scale * (1 - t))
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

QuotaMeter(g, x, y, w, h, pct, track, fill, timePct := -1) {
    GlassShape(g, x, y, w, h, h / 2, track)
    fillW := Round(w * Min(1, Max(0, pct / 100)))
    if fillW > 0
        GlassShape(g, x, y, fillW, h, Min(h, fillW) / 2, fill)
    if timePct >= 0 {
        tx := x + Round(w * Min(1, Max(0, timePct / 100)))
        casingW := Max(4, Round(h * 1.35)), casingH := Round(h * 2.5)
        coreW := Max(2.2, Round(h * 0.75)), coreH := Round(h * 1.9)
        GlassShape(g, tx - casingW / 2, y + (h - casingH) / 2, casingW, casingH, casingW / 2, 0xE00E1015)
        GlassShape(g, tx - coreW / 2, y + (h - coreH) / 2, coreW, coreH, coreW / 2, 0xFFFFFFFF)
    }
}

PaintQuotaPopover(frame, g) {
    S(px) => Round(px * frame.scale)
    full := frame.HasOwnProp("full") ? frame.full : frame.rect
    r := frame.rect, q := frame.HasOwnProp("quota") ? frame.quota : 0
    contextDetail := frame.HasOwnProp("contextDetail") && frame.contextDetail
    radius := S(q || contextDetail ? 14 : 12)
    if r.w != full.w || r.h != full.h
        Gp("ScaleWorldTransform", "Ptr", g, "Float", r.w / full.w, "Float", r.h / full.h, "Int", 0)
    GlassShape(g, 0.75, 0.75, full.w - 1.5, full.h - 1.5, radius, 0xFA17191F, 0x90000000, 1, 0xFC101217)
    GlassShape(g, 1.75, 1.75, full.w - 3.5, full.h - 3.5, radius - 1, 0, 0x36FFFFFF)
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
        GlassShape(g, S(96), (full.h - dot) / 2, dot, dot, dot / 2, color)
        GlassText(g, label, S(106), 0, S(46), full.h, S(11.5), 0, 0xE8E2E8F0, 2)
        return
    }
    GlassText(g, TelemetryUiText(q.header, "Quota"), S(14), S(7), S(q.stale ? 228 : 288), S(24), S(13), 1, 0xFFFFFFFF)
    if q.stale
        GlassText(g, "Cached", S(246), S(7), S(56), S(24), S(11), 1, 0xFFFBBF24, 2)
    GlassShape(g, S(14), S(34), S(288), Max(1, S(1)), 0, 0x1AFFFFFF)
    for idx, row in q.lines {
        y := S(41 + (idx - 1) * 50)
        color := RingColor(Min(idx, 2), row.pct)
        if idx <= 2 {
            dot := S(6.5)
            GlassShape(g, S(14), y + (S(20) - dot) / 2, dot, dot, dot / 2, color)
        }
        labelX := idx <= 2 ? S(26) : S(14)
        labelW := idx <= 2 ? S(186) : S(198)
        GlassText(g, TelemetryUiText(row.label), labelX, y, labelW, S(20), S(12), 1, 0xFFF1F5F9)
        GlassText(g, TelemetryUiText(row.value), S(214), y, S(88), S(20), S(12.5), 1, 0xFFFFFFFF, 2)
        QuotaMeter(g, S(14), y + S(23), S(288), S(4), row.pct, 0x28FFFFFF, color, ShowPaceTicks(frame) ? row.timePct : -1)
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
    GlassShape(g, S(14), full.h - S(26), S(288), Max(1, S(1)), 0, 0x1AFFFFFF)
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

DockCardCenter(vertical, pos, scale) {
    card := DockCardRect(vertical, pos, scale)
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

ComputeDockCanvasMetrics(edge, capsuleRect, scale, maxScale := 1.44, liftPx := 13.0) {
    S(px) => Round(px * scale)
    padEnds := S(40), padIn := S(46), padOut := S(6)
    if maxScale > 1.44 || liftPx > 13 {
        extraZoom := Max(0.0, maxScale - 1.44)
        padIn := S(Max(46, Ceil(46 + (liftPx - 13.0) + extraZoom * 40)))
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
        layout.items.Push({base: DockCardCenter(vertical, A_Index, scale), cardRect: {}})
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
        span := vertical ? fullRect.w : fullRect.h
        near := edge = "left" || edge = "top"
        depth := near ? axis : span - axis
        item.bulge := Max(0.0, depth + extent - span)
        maxBulge := Max(maxBulge, item.bulge)
        inset := Max(S(5), Min(S(11), depth - extent - S(4.5)))
        dotAxis := near ? inset : span - inset
        item.dotX := vertical ? dotAxis : cx
        item.dotY := vertical ? cy : dotAxis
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
    try Gp("Startup", "Ptr*", &token, "Ptr", input, "Ptr", 0)
    catch as err {
        DllCall("FreeLibrary", "Ptr", module)
        throw err
    }
    OnExit(StopDockGdi.Bind(token, module))
}

StopDockGdi(token, module, *) {
    try DllCall("gdiplus\GdiplusShutdown", "Ptr", token)
    finally DllCall("FreeLibrary", "Ptr", module)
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

    PresentPainted(rect, painter, hwnd, windowAlpha := 1.0) {
        this.Ensure(rect.w, rect.h)
        g := this.graphics
        this.lastBmp := 0
        Gp("SetClipRectI", "Ptr", g, "Int", 0, "Int", 0, "Int", rect.w, "Int", rect.h, "Int", 0)
        try Gp("GraphicsClear", "Ptr", g, "UInt", 0)
        finally Gp("ResetClip", "Ptr", g)
        Gp("SetSmoothingMode", "Ptr", g, "Int", 4)
        Gp("SetTextRenderingHint", "Ptr", g, "Int", 3)
        Gp("SetPixelOffsetMode", "Ptr", g, "Int", 4)
        try {
            painter.Call(g)
            Gp("Flush", "Ptr", g, "Int", 1)
        } finally {
            Gp("ResetWorldTransform", "Ptr", g)
        }
        this.lastW := rect.w, this.lastH := rect.h
        return this.SetAlpha(rect, hwnd, windowAlpha)
    }

    PresentBitmap(bmp, rect, hwnd, windowAlpha := 1.0) {
        this.Ensure(rect.w, rect.h)
        g := this.graphics
        Gp("SetClipRectI", "Ptr", g, "Int", 0, "Int", 0, "Int", rect.w, "Int", rect.h, "Int", 0)
        try Gp("GraphicsClear", "Ptr", g, "UInt", 0)
        finally Gp("ResetClip", "Ptr", g)
        Gp("SetInterpolationMode", "Ptr", g, "Int", 3)
        Gp("DrawImageRectI", "Ptr", g, "Ptr", bmp, "Int", 0, "Int", 0, "Int", rect.w, "Int", rect.h)
        Gp("Flush", "Ptr", g, "Int", 1)
        this.lastW := rect.w, this.lastH := rect.h, this.lastBmp := bmp
        this.SetAlpha(rect, hwnd, windowAlpha)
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

GlassShape(graphics, x, y, w, h, radius, fill, rim := 0, width := 1.0, bottom := unset) {
    if w <= 0 || h <= 0
        return
    path := brush := pen := 0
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
            Gp("AddPathArc", "Ptr", path, "Float", x, "Float", y,
                "Float", diameter, "Float", diameter, "Float", 180, "Float", 90)
            Gp("AddPathArc", "Ptr", path, "Float", x + w - diameter, "Float", y,
                "Float", diameter, "Float", diameter, "Float", 270, "Float", 90)
            Gp("AddPathArc", "Ptr", path, "Float", x + w - diameter, "Float", y + h - diameter,
                "Float", diameter, "Float", diameter, "Float", 0, "Float", 90)
            Gp("AddPathArc", "Ptr", path, "Float", x, "Float", y + h - diameter,
                "Float", diameter, "Float", diameter, "Float", 90, "Float", 90)
            Gp("ClosePathFigure", "Ptr", path)
        }
        if IsSet(bottom) {
            box := Buffer(16)
            NumPut("Float", x, "Float", y, "Float", w, "Float", h, box)
            Gp("CreateLineBrushFromRect", "Ptr", box, "UInt", fill, "UInt", bottom,
                "Int", 1, "Int", 0, "Ptr*", &brush)
        } else if fill {
            Gp("CreateSolidFill", "UInt", fill, "Ptr*", &brush)
        }
        if brush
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
        if path
            releaseStatus |= DllCall("gdiplus\GdipDeletePath", "Ptr", path)
        if releaseStatus
            throw Error("GDI+ shape cleanup failed",, releaseStatus)
    }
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

GlassImage(g, bitmap, x, y, w, h, alpha := 1.0) {
    srcW := srcH := attr := 0
    Gp("GetImageWidth", "Ptr", bitmap, "UInt*", &srcW)
    Gp("GetImageHeight", "Ptr", bitmap, "UInt*", &srcH)
    exact := Abs(w - srcW) < 0.01 && Abs(h - srcH) < 0.01
    Gp("SetInterpolationMode", "Ptr", g, "Int", exact ? 3 : 7)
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
        ctx.ok ? Max(8, ctx.pct) : 0, ContextColor(ctx.tier))
    PaintPillMeter(g, r.vertical, pad + first + gap, crossStart, span - first, thickness,
        q && q.ok ? Max(8, q.pct) : 0, RingColor(1, q && q.ok ? q.pct : 0), ShowPaceTicks(frame) ? QuotaTimePct(q) : -1)
}

PaintPillMeter(g, vertical, start, cross, length, thickness, pct, color, timePct := -1) {
    Bar(offset, span, fill) => GlassShape(g, vertical ? cross : start + offset, vertical ? start + offset : cross,
        vertical ? thickness : span, vertical ? span : thickness, Min(thickness, span) / 2, fill)
    Bar(0, length, 0x28FFFFFF)
    if pct > 0
        Bar(0, length * Min(100, pct) / 100, color)
    if timePct >= 0 {
        pip := Min(thickness / 2, length)
        Bar((length - pip) * Min(100, timePct) / 100, pip, 0xC0FFFFFF)
    }
}

PaintContextIsland(frame, g) {
    S(px) => Round(px * frame.scale)
    r := frame.rect, ctx := frame.context, q := frame.quota
    tier := ctx.ok ? ctx.tier : 0
    color := ContextColor(tier)
    pct := ctx.ok ? ctx.pct "%" : "--"
    model := ctx.ok ? (ctx.hasTokens ? TelemetryUiText(ctx.short) (r.vertical ? " / " : "/") TelemetryUiText(ctx.windowShort) : TelemetryUiText(ctx.model, "Active Session")) : "No session"
    quota := q && q.ok ? TelemetryUiText(q.short) : "--"
    radius := S(24)
    GlassShape(g, 0.75, 0.75, r.w - 1.5, r.h - 1.5, radius, 0xDF16171B, 0x5A000000, 1, 0xEA101114)
    GlassShape(g, 1.75, 1.75, r.w - 3.5, r.h - 3.5, radius - 1, 0, frame.hover ? 0x46FFFFFF : 0x28FFFFFF)
    if r.vertical {
        GlassShape(g, S(12), S(15), S(6), S(6), S(3), color)
        GlassText(g, "CTX", S(22), S(10), S(31), S(16), S(9.5), 1, 0xFF94A3B8)
        GlassText(g, frame.badge, S(54), S(10), S(26), S(16), S(9.5), 1, 0xFFCBD5E1, 2)
        GlassText(g, pct, S(8), S(26), S(76), S(24), S(18.5), 1, tier >= 1 ? color : 0xFFFFFFFF, 1)
        GlassText(g, model, S(7), S(50), S(78), S(15), S(9.5), 0, 0xFFCBD5E1, 1)
        GlassShape(g, S(14), S(81), S(64), Max(1, S(1)), 0, 0x1AFFFFFF)
        meterW := S(68), ctxY := S(68), ctxH := S(5), quotaY := S(105), rowY := S(87)
    } else {
        GlassShape(g, S(12), S(13), S(6), S(6), S(3), color)
        GlassText(g, "CTX " Chr(183) " " frame.badge, S(22), S(8), S(53), S(16), S(9.5), 1, 0xFF94A3B8)
        GlassText(g, model, S(75), S(8), S(53), S(16), S(9.5), 0, 0xFFCBD5E1, 2)
        GlassText(g, pct, S(12), S(27), S(55), S(21), S(17), 1, tier >= 1 ? color : 0xFFFFFFFF)
        GlassText(g, ctx.ok ? ContextTierLabel(tier) : "--", S(67), S(27), S(61), S(21), S(9.5), 1, color, 2)
        meterW := S(116), ctxY := S(50), ctxH := S(4.5), quotaY := S(75), rowY := S(60)
    }
    GlassText(g, "Quota", S(12), rowY, meterW / 2, S(15), S(9.5), 0, 0xFF94A3B8)
    GlassText(g, quota, S(12) + meterW / 2, rowY, meterW / 2, S(15), S(9.5), 1, 0xFFFFFFFF, 2)
    QuotaMeter(g, S(12), ctxY, meterW, ctxH, ctx.ok ? ctx.pct : 0, 0x28FFFFFF, color)
    quotaPct := q && q.ok ? q.pct : 0
    linePct := q && q.ok && q.lines.Length ? q.lines[1].pct : quotaPct
    QuotaMeter(g, S(12), quotaY, meterW, S(r.vertical ? 4 : 3.5), linePct,
        0x28FFFFFF, RingColor(1, quotaPct), ShowPaceTicks(frame) ? QuotaTimePct(q) : -1)
}

PaintContextPopover(frame, g) {
    S(px) => Round(px * frame.scale)
    ctx := frame.contextDetail, q := frame.quota, full := frame.full
    color := ContextColor(ctx.tier)
    tier := ctx.ok ? (ctx.tier >= 2 ? "Run /compact" : ContextTierLabel(ctx.tier)) : "--"
    GlassText(g, frame.name " " Chr(183) " Context", S(14), S(7), S(178), S(24), S(13), 1, 0xFFFFFFFF)
    GlassText(g, tier, S(193), S(7), S(109), S(24), S(11), 1, color, 2)
    GlassShape(g, S(14), S(34), S(288), Max(1, S(1)), 0, 0x1AFFFFFF)
    model := ctx.ok ? (TelemetryUiText(ctx.model, "Active Session")) : "No session"
    value := ctx.ok ? (ctx.hasTokens ? TelemetryUiText(ctx.short) " / " TelemetryUiText(ctx.windowShort) " " Chr(183) " " : "") ctx.pct "%" : "--"
    GlassText(g, model, S(14), S(41), S(144), S(20), S(11.5), 0, 0xFFCBD5E1)
    GlassText(g, value, S(158), S(41), S(144), S(20), S(12), 1, 0xFFFFFFFF, 2)
    QuotaMeter(g, S(14), S(67), S(288), S(5), ctx.ok ? ctx.pct : 0, 0x28FFFFFF, color)
    for threshold in frame.HasOwnProp("warnPct") ? [frame.warnPct / 100, frame.critPct / 100] : [0.5, 0.75]
        GlassShape(g, S(14 + 288 * threshold), S(65), Max(1, S(1)), S(9), 0, 0x60FFFFFF)
    alert := ctx.ok && ctx.tier >= 1
    GlassText(g, ctx.ok ? TelemetryUiText(ctx.detail) : "Context telemetry unavailable", S(14), S(80), S(alert ? 192 : 288),
        S(27), S(10.5), 0, 0xFFCBD5E1)
    if alert
        GlassText(g, "Run /compact", S(206), S(80), S(96), S(27), S(10.5), 1, color, 2)
    GlassShape(g, S(14), S(114), S(288), Max(1, S(1)), 0, 0x1AFFFFFF)
    hasTime := false
    if q && q.ok {
        for idx, row in q.lines {
            if idx > 2
                break
            y := S(119 + (idx - 1) * 50)
            GlassText(g, TelemetryUiText(row.label), S(14), y, S(186), S(18), S(11.5), 1, 0xFFF1F5F9)
            GlassText(g, TelemetryUiText(row.value), S(202), y, S(100), S(18), S(11.5), 1, 0xFFFFFFFF, 2)
            QuotaMeter(g, S(14), y + S(20), S(288), S(4), row.pct, 0x28FFFFFF, RingColor(idx, row.pct), ShowPaceTicks(frame) ? row.timePct : -1)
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
        GlassShape(g, S(14), y - S(2), S(288), Max(1, S(1)), 0, 0x1AFFFFFF)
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

PaintDockGlass(frame, g) {
    S(px) => Round(px * frame.scale)
    opacity := Min(1, Max(0, frame.expandT))
    Fade(color) => (Round((color >> 24) * opacity) << 24) | (color & 0xFFFFFF)
    r := frame.rect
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
    items := layout.items, cap := layout.capsule, grip := layout.grip
    if capX || capY
        Gp("TranslateWorldTransform", "Ptr", g, "Float", capX, "Float", capY, "Int", 0)
    if !hasCanvas && (r.w != frame.full.w || r.h != frame.full.h)
        Gp("ScaleWorldTransform", "Ptr", g, "Float", r.w / frame.full.w, "Float", r.h / frame.full.h, "Int", 0)
    radius := S(26)
    glass := frame.HasOwnProp("glassOpacity") ? frame.glassOpacity : 88
    topA := Min(255, Max(64, Round(0xDF * glass / 88)))
    botA := Min(255, Max(72, Round(0xEA * glass / 88)))
    GlassShape(g, cap.x + 0.75, cap.y + 0.75, cap.w - 1.5, cap.h - 1.5, radius,
        Fade((topA << 24) | 0x16171B), 0x5A000000, 1, Fade((botA << 24) | 0x101114))
    GlassShape(g, cap.x + 1.75, cap.y + 1.75, cap.w - 3.5, cap.h - 3.5, radius - 1, 0, 0x26FFFFFF)
    gripColor := frame.dragging ? 0xCC60A5FA : frame.hover = -1 ? 0x78FFFFFF : 0x38FFFFFF
    dot := S(4.5)
    if r.vertical {
        gripX := grip.x + (grip.w - S(32)) / 2
        gripY := grip.y + (grip.h - S(4)) / 2
        GlassShape(g, gripX, gripY, S(32), S(4), S(2), Fade(gripColor))
        indicatorX := gripX + S(32) + S(6)
        indicatorY := grip.y + (grip.h - dot) / 2
    } else {
        gripX := grip.x + (grip.w - S(4)) / 2
        gripY := grip.y + (grip.h - S(32)) / 2
        GlassShape(g, gripX, gripY, S(4), S(32), S(2), Fade(gripColor))
        indicatorX := grip.x + (grip.w - dot) / 2
        indicatorY := gripY + S(32) + S(6)
    }
    if frame.snapHint != ""
        GlassText(g, frame.snapHint, indicatorX + (dot - S(14)) / 2, indicatorY + (dot - S(16)) / 2,
            S(14), S(16), S(9.5), 0, Fade(0xD093C5FD), 1)
    else if frame.sticky
        GlassShape(g, indicatorX, indicatorY, dot, dot, dot / 2, Fade(0xD060A5FA))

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
            Fade(0x1CFFFFFF), Fade(0x28FFFFFF), 1)
    }

    edge := layout.edge
    shadowX := edge = "left" ? -1 : edge = "right" ? 1 : 0
    shadowY := r.vertical ? 0.35 : edge = "top" ? -0.5 : 0.8
    for idx in layout.order {
        app := frame.apps[idx], item := items[idx]
        active := idx = frame.active
        running := !!frame.windows[idx]
        ib := EvalIconBreath(breathMs, idx, running, active, item.factor, breathStrength)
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
        if f > 0.02 {
            offset := f * S(3.5), strength := opacity * f
            dx := cx + shadowX * offset, dy := cy + shadowY * offset
            GlassDisc(g, dx, dy, rOuter + S(7) * f, Round(strength * 0x10) << 24)
            GlassDisc(g, dx, dy, rOuter + S(4.5) * f, Round(strength * 0x1A) << 24)
            GlassDisc(g, dx, dy, rOuter + S(2) * f, Round(strength * 0x24) << 24)
            GlassDisc(g, cx, cy, rOuter + offset, Argb(Round(strength * 0x16), "FFFFFF"))
            GlassRing(g, cx, cy, rOuter + outerStroke * 0.52, S(1), 0, Argb(Round(strength * 0x38), "FFFFFF"), 0)
        }
        if q && q.ok && q.lines.Length {
            outerPct := q.lines[1].pct
            GlassRing(g, cx, cy, rOuter, outerStroke, outerPct, Fade(0x1CFFFFFF), Fade(RingColor(1, outerPct)))
            if ShowPaceTicks(frame)
                GlassRingPaceTick(g, cx, cy, rOuter, outerStroke, q.lines[1].timePct, Fade(0xD80E1015), Fade(0xFFFFFFFF))
            if q.lines.Length >= 2 {
                innerPct := q.lines[2].pct
                GlassRing(g, cx, cy, rInner, innerStroke, innerPct, Fade(0x18FFFFFF), Fade(RingColor(2, innerPct)))
                if ShowPaceTicks(frame)
                    GlassRingPaceTick(g, cx, cy, rInner, innerStroke, q.lines[2].timePct, Fade(0xD80E1015), Fade(0xFFFFFFFF))
            }
        } else {
            GlassRing(g, cx, cy, rOuter, S(1.8) * (1 + 0.2 * (zoom - 1)), 0, Fade(active ? 0x36FFFFFF : 0x1EFFFFFF), 0)
        }

        bx := cx - iconSize / 2, by := cy - iconSize / 2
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

        if active || running {
            if running && ib.dotGlowAlpha > 0.5
                GlassDisc(g, item.dotX, item.dotY, (dot / 2) * (1.8 + 0.55 * ib.wave),
                    Argb(Round(opacity * ib.dotGlowAlpha), active ? "BAE6FD" : "FFFFFF"))
            dotRadius := (dot / 2) * (1.0 + 0.14 * ib.wave)
            dotAlpha := ib.wave > 0 ? (active ? Round(0xD8 + 0x27 * ib.wave) : Round(0x64 + 0x3C * ib.wave))
                : (active ? 0xF2 : 0x80)
            GlassDisc(g, item.dotX, item.dotY, dotRadius, Fade((dotAlpha << 24) | 0xFFFFFF))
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
        this.scale := A_ScreenDPI / 96.0
        this.lastScan := this.lastQuotaPoll := this.lastQuotaRefresh := this.lastDragMs := 0
        this.drawnW := this.drawnH := 0
        this.drawnAlpha := -1
        this.hiResTimer := false
        this.dockSurface := LayeredSurface()
        this.popSurface := LayeredSurface()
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
        this.wa := DockMonitorArea(MonitorGetPrimary())
        this.settingsPath := A_ScriptDir "\settings.ini"
        this.settings := LoadSettings(this.settingsPath, this.edge)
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
        this.ApplySettings(false, true)
        this.baseCollapsedRect := this.winRect
        this.presentedRect := this.winRect
        this.RenderFrame()
        this.gui.Show("NA x" this.winRect.x " y" this.winRect.y " w" this.winRect.w " h" this.winRect.h)
        this.SetupTray()
        Hotkey("<^<!PgUp", ObjBindMethod(this, "Navigate", -1))
        Hotkey("<^<!PgDn", ObjBindMethod(this, "Navigate", 1))
        Hotkey("<^<!Home", ObjBindMethod(this, "ToggleDock"))
        Hotkey("<^<!End", ObjBindMethod(this, "PingPong"))
        Hotkey("~*LButton", ObjBindMethod(this, "OnGlobalClick"))
        Hotkey("~*RButton", ObjBindMethod(this, "OnGlobalClick"))
        OnMessage(0x0201, ObjBindMethod(this, "OnDockClick"))
        OnMessage(0x0205, ObjBindMethod(this, "OnDockRightClick"))
        this.SetFrameRate(32)
        SetTimer(ObjBindMethod(this, "RefreshQuota"), -1500)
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
        this.state := {current: 0, previous: 0}
        this.pendingLaunch := this.highlightMotion := this.activeTelemetryApp := this.focusedTelemetry := 0
        this.selection := this.highlightTarget := this.highlightPos := this.activeApp := this.targetApp := 0
        this.RefreshWindows(true)
    }

    ResetLayout() {
        s := this.settings
        ResetMagState(this.mag)
        this.lastMagAt := 0
        this.visualCapsuleRect := this.fullRect
        this.magLayout := ComputeMagLayout(this.edge, this.fullRect, this.apps.Length, this.scale, 0, s.magMaxScale, s.magLift)
        this.magCanvas := ComputeDockCanvasMetrics(this.edge, this.fullRect, this.scale, s.magMaxScale, s.magLift)
    }

    ApplySettings(save := true, rebuildApps := false) {
        Critical()
        s := ClampSettings(this.settings)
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
        this.fullRect := this.DockRect(true)
        this.winRect := InterpolateDockRect(this.DockRect(false), this.fullRect, this.expandT)
        this.ResetLayout()
        this.magFrame.glassOpacity := s.glassOpacity
        this.magFrame.showPaceTicks := s.showPaceTicks
        this.ReleaseDockCache()
        this.ReleaseTelemetryCaches()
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
        this.ReleaseTelemetryCaches()
    }

    ReleaseTelemetryCaches() {
        bmp := this.pillCacheBmp
        this.pillCacheBmp := 0
        DisposeCachedBitmap(&bmp)
        bmp := this.islandCacheBmp
        this.islandCacheBmp := 0
        DisposeCachedBitmap(&bmp)
    }

    ReleaseDockCache() {
        bmp := this.dockCacheBmp
        this.dockCacheBmp := 0
        this.dockCacheKey := ""
        DisposeCachedBitmap(&bmp)
    }

    ReleasePopCache() {
        bmp := this.popCacheBmp
        this.popCacheBmp := 0
        this.popCacheKey := ""
        DisposeCachedBitmap(&bmp)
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
            if this.popVisible
                RaiseTopmostWindow(this.popGui.Hwnd, recovered)
            if this.contextMenu && this.contextMenu.IsVisible()
                RaiseTopmostWindow(this.contextMenu.gui.Hwnd, recovered)
            if this.settingsWin && (this.settingsWin.visible || this.settingsWin.closing)
                RaiseTopmostWindow(this.settingsWin.gui.Hwnd, recovered)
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

    HideIsland() {
        if this.islandRect
            this.islandGui.Hide()
        this.islandRect := this.islandDisplay := 0
        this.islandDrawKey := ""
    }

    UpdateIsland(now, mx, my) {
        if !this.settings.showSecondIsland {
            this.islandT := this.islandMotion := 0
            this.HideIsland()
            return false
        }
        idx := this.activeTelemetryApp
        target := this.dockState.expanded && idx > 0 && !this.dragging ? 1 : 0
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
        r := ComputeIslandAnimatedRect(dockAnchor, full, this.islandT)
        hover := !!target && DockContains(r, mx, my)
        frame := this.islandDisplay
        frame.rect := full, frame.scale := this.scale, frame.hover := hover
        key := frame.key "|" full.w "|" full.h "|" full.vertical "|" hover
        if key != this.islandCacheKey || !this.islandCacheBmp {
            bmp := this.islandCacheBmp
            this.islandCacheBmp := 0
            DisposeCachedBitmap(&bmp)
            this.islandCacheBmp := RenderToCachedBitmap(full.w, full.h, PaintContextIsland.Bind(frame))
            this.islandCacheKey := key
        }
        alphaByte := Round(255 * Min(1, this.islandT))
        drawKey := key "|" r.x "|" r.y "|" r.w "|" r.h "|" alphaByte
        if drawKey != this.islandDrawKey {
            if key != this.islandPresentedKey || !this.islandSurface.SetAlpha(r, this.islandGui.Hwnd, alphaByte / 255)
                this.islandSurface.PresentBitmap(this.islandCacheBmp, r, this.islandGui.Hwnd, alphaByte / 255)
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

    UpdateFocusedTelemetry(now) {
        focused := this.activeApp
        idx := this.dockState.expanded && this.targetApp ? this.targetApp : focused
        this.activeTelemetryApp := idx && HasTelemetryForApp(this.apps[idx].name, this.quotas, this.contexts) ? idx : 0
        this.focusedTelemetry := this.settings.showTelemetryPill && !!this.activeTelemetryApp
        if this.activeTelemetryApp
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

    UpdateQuotaPopover(hover, now) {
        effectiveHover := ((hover <= 0 && hover != -2) || this.dragging || !this.dockState.expanded || this.expandT < 0.85) ? 0 : hover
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
            hasQuota := effectiveHover = -2 || this.quotas.Has(this.apps[effectiveHover].name)
            if this.popDisplay && this.popDisplay.hover = effectiveHover && this.popVisible {
                this.popDisplay := this.BuildPopoverSnapshot(effectiveHover)
                if (!this.popMotion && this.popT < 1) || (this.popMotion && this.popMotion.to = 0)
                    this.popMotion := {from: this.popT, to: 1, start: now}
            } else if now - this.popSince >= this.settings.popoverDelayMs || (this.popVisible && hasQuota) {
                if hasQuota
                    this.MaybeRefreshQuotaOnDemand(now)
                this.popDisplay := this.BuildPopoverSnapshot(effectiveHover)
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
        alphaByte := Round(255 * Min(1, Max(0, this.popT)))
        cacheKey := disp.hover "|" disp.contentKey "|" disp.scale "|" disp.fullRect.w "|" disp.fullRect.h
        if cacheKey != this.popCacheKey || !this.popCacheBmp {
            this.ReleasePopCache()
            frame := {rect: disp.fullRect, full: disp.fullRect, scale: disp.scale,
                showPaceTicks: this.settings.showPaceTicks, warnTokensK: this.settings.warnTokensK,
                critTokensK: this.settings.critTokensK, warnPct: this.settings.warnPct, critPct: this.settings.critPct,
                quota: disp.quota, name: disp.name, activeStatus: disp.activeStatus}
            if disp.HasOwnProp("contextDetail")
                frame.contextDetail := disp.contextDetail
            this.popCacheBmp := RenderToCachedBitmap(disp.fullRect.w, disp.fullRect.h, PaintQuotaPopover.Bind(frame))
            this.popCacheKey := cacheKey
        }
        key := cacheKey "|" animRect.x "|" animRect.y "|" animRect.w "|" animRect.h "|" alphaByte
        if key = this.popKey
            return
        this.popSurface.PresentBitmap(this.popCacheBmp, animRect, this.popGui.Hwnd, alphaByte / 255.0)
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
        if this.contextMenu && this.contextMenu.IsVisible()
            this.contextMenu.Step(now)
        this.contextMenuOpen := !!(this.contextMenu && this.contextMenu.IsOpen())
        if !this.lastTopmostCheck || now - this.lastTopmostCheck >= 400 {
            this.lastTopmostCheck := now
            this.EnsureTopmost(false, now)
        }
        if !this.dragging && now - this.lastQuotaPoll >= 1000 {
            this.lastQuotaPoll := now
            mtime := ""
            if FileExist(this.quotaPath)
                try mtime := FileGetTime(this.quotaPath)
            if mtime != this.quotaMtime {
                this.quotas := this.LoadCurrentQuota(mtime)
                this.popKey := ""
            }
        }
        if now - this.lastContextPoll >= 1000 {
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
        this.UpdateFocusedTelemetry(now)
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
        islandHover := this.UpdateIsland(now, mx, my)
        hover := islandHover ? -2 : this.dragging ? -1
            : canMag ? HitTestMagLayout(this.magLayout, mx - this.fullRect.x, my - this.fullRect.y)
            : this.HitTest(mx - this.winRect.x, my - this.winRect.y)
        if !this.contextMenuOpen
            this.UpdateQuotaPopover(hover, now)
        hasRunning := this.HasRunningWindow()
        canBreatheIcons := this.dockState.expanded && this.expandT >= 0.99 && !this.expandMotion && !this.dragging && !this.snapMotion && hasRunning
        this.iconBreathFade := canBreatheIcons ? Min(1.0, this.iconBreathFade + breathDt / 260.0) : 0.0
        this.RenderFrame(hover, now)
        moving := this.dragging || this.expandMotion || this.highlightMotion || this.snapMotion
            || this.popMotion || this.islandMotion || this.pillMotion
            || (this.contextMenu && this.contextMenu.IsAnimating())
            || (this.settingsWin && this.settingsWin.animMotion)
        fast := moving || this.mag.active || (!this.dockState.expanded && (this.breath.energy > 0.06 || this.breath.nudgeActive))
        this.SetFrameRate(fast ? 8 : canBreatheIcons ? 16 : 32)
    }

    AdvanceAnimations(now) {
        bounce := this.settings.jellyBounce
        target := this.dockState.expanded ? 1 : 0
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

    RenderFrame(hover := 0, now := 0) {
        if !now
            now := NowMs()
        static hints := Map("left", "←", "right", "→", "top", "↑", "bottom", "↓")
        hint := this.dragging ? hints.Get(this.dragEdge, "") : ""
        active := this.targetApp ? this.targetApp : this.activeApp
        r := this.winRect
        full := this.fullRect
        sticky := this.dockState.stickyOpen
        collapsed := this.expandT <= 0.04
        alphaByte := Round(255 * (collapsed ? this.breathAlpha : Min(1.0, Max(0.25, this.expandT))))
        this.presentedRect := r
        if collapsed {
            lumaBucket := Round(this.backdropLuma * 24), detached := this.breathFloat >= 1.4
            contentKey := "pill|" r.w "|" r.h "|" r.vertical "|" sticky "|" this.activeTelemetryApp
                . "|" this.edge "|" lumaBucket "|" detached
            if this.focusedTelemetry
                contentKey .= "|" this.contextRevision "|" this.quotaMtime
            if contentKey != this.pillCacheKey || !this.pillCacheBmp {
                telemetry := this.focusedTelemetry ? this.TelemetryFrame(this.activeTelemetryApp) : 0
                bmp := this.pillCacheBmp
                this.pillCacheBmp := 0
                DisposeCachedBitmap(&bmp)
                frame := {rect: r, scale: this.scale, sticky: sticky, hasTelemetry: !!telemetry, showPaceTicks: this.settings.showPaceTicks,
                    edge: this.edge, backdropLuma: lumaBucket / 24.0, detached: detached,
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
            hasRunning := this.HasRunningWindow()
            breathActive := this.expandT >= 0.99 && !this.expandMotion && !this.dragging && !this.snapMotion && hasRunning && this.iconBreathFade > 0.001
            if this.CanMagnify() && this.mag.active {
                canvas := this.magCanvas
                canvas.x := full.x - canvas.capX, canvas.y := full.y - canvas.capY
                this.presentedRect := canvas
                magKey := "mag|" contentKey (breathActive ? "|" Round(now / 16) "|" Round(this.iconBreathFade * 100) : "")
                for zoom in this.mag.scales
                    magKey .= "|" Round(zoom * 1000)
                if magKey = this.lastFrame && canvas.x = this.drawnX && canvas.y = this.drawnY
                    && canvas.w = this.drawnW && canvas.h = this.drawnH && alphaByte = this.drawnAlpha
                    return
                frame := this.magFrame
                frame.edge := this.edge, frame.snapHint := hint, frame.dragging := false
                frame.breathMs := breathActive ? now : -1
                frame.breathStrength := breathActive ? this.iconBreathFade : 0.0
                frame.rect := frame.full := full
                frame.canvas := canvas, frame.magLayout := this.magLayout
                frame.windows := this.windows, frame.quotas := this.quotas
                frame.sticky := sticky, frame.active := active, frame.selection := this.selection
                frame.highlight := this.highlightPos, frame.hover := hover
                this.dockSurface.PresentPainted(canvas, this.magPainter, this.gui.Hwnd, alphaByte / 255.0)
                this.lastFrame := magKey
                this.drawnX := canvas.x, this.drawnY := canvas.y
                this.drawnW := canvas.w, this.drawnH := canvas.h, this.drawnAlpha := alphaByte
                return
            } else if breathActive {
                this.presentedRect := full
                breathKey := "breath|" contentKey "|" Round(now / 16) "|" Round(this.iconBreathFade * 100)
                if breathKey = this.lastFrame && full.x = this.drawnX && full.y = this.drawnY
                    && full.w = this.drawnW && full.h = this.drawnH && alphaByte = this.drawnAlpha
                    return
                frame := this.magFrame
                frame.edge := this.edge, frame.rect := frame.full := full
                frame.canvas := 0
                frame.magLayout := (this.magLayout && this.magLayout.edge = this.edge
                    && this.magLayout.items.Length = this.apps.Length) ? this.magLayout : 0
                frame.windows := this.windows, frame.quotas := this.quotas
                frame.sticky := sticky, frame.active := active, frame.selection := this.selection
                frame.highlight := this.highlightPos, frame.hover := hover
                frame.snapHint := hint, frame.dragging := false
                frame.breathMs := now, frame.breathStrength := this.iconBreathFade
                this.dockSurface.PresentPainted(full, this.magPainter, this.gui.Hwnd, alphaByte / 255.0)
                this.lastFrame := breathKey
                this.drawnX := full.x, this.drawnY := full.y
                this.drawnW := full.w, this.drawnH := full.h, this.drawnAlpha := alphaByte
                return
            }
            if contentKey != this.dockCacheKey || !this.dockCacheBmp {
                this.ReleaseDockCache()
                frame := {edge: this.edge, rect: full, full: full, apps: this.apps, icons: this.icons, iconsBaked: true,
                    windows: this.windows, scale: this.scale, quotas: this.quotas,
                    glassOpacity: this.settings.glassOpacity, showPaceTicks: this.settings.showPaceTicks,
                    expandT: 1.0, sticky: sticky, active: active, selection: this.selection,
                    highlight: this.highlightPos, hover: hover, snapHint: hint, dragging: this.dragging}
                this.dockCacheBmp := RenderToCachedBitmap(full.w, full.h, PaintDockGlass.Bind(frame))
                this.dockCacheKey := contentKey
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
            this.dockSurface.PresentBitmap(bmp, r, this.gui.Hwnd, alphaByte / 255.0)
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
            || (hwnd != this.gui.Hwnd && hwnd != this.islandGui.Hwnd)
            return
        CoordMode("Mouse", "Screen")
        MouseGetPos(&mx, &my)
        inside := hwnd = this.gui.Hwnd
            ? (this.CanMagnify() ? DockVisualContains(this.magLayout, this.fullRect, mx, my) : DockContains(this.winRect, mx, my))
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
    Check(checks, apps.Length = expected.Length, "load exactly seven apps")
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
    Check(checks, apps.Length = 7 && iconFiles = 7, "all seven native icon files exist")

    quotaFile := A_Temp "\ai-dock-quota-" DllCall("GetCurrentProcessId", "UInt") ".ini"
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
    startPositions := Map("left", [80, 210], "right", [150, 210], "top", [115, 180], "bottom", [115, 240])
    for edge in ["left", "right", "top", "bottom"] {
        settled := ComputePopoverAnimatedRect(edge, fullRect, 2, 1)
        Check(checks, settled.x = fullRect.x && settled.y = fullRect.y
            && settled.w = fullRect.w && settled.h = fullRect.h, "popover settled geometry " edge)
        initial := ComputePopoverAnimatedRect(edge, fullRect, 2, 0)
        expected := startPositions[edge]
        Check(checks, initial.x = expected[1] && initial.y = expected[2]
            && initial.w = 270 && initial.h = 180, "popover initial geometry " edge)
        overshoot := ComputePopoverAnimatedRect(edge, fullRect, 2, 1.04)
        Check(checks, overshoot.w = 301 && overshoot.h = 201, "popover overshoot geometry " edge)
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
    fullRect := {x: 0, y: 0, w: 164, h: 40}
    animRect := ComputePopoverAnimatedRect("bottom", fullRect, 1, 0.5)
    for status in ["active", "running", "idle"] {
        popFrame := {rect: animRect, full: fullRect, scale: 1, name: "ChatGPT", activeStatus: status}
        Check(checks, DrawDockDib(popFrame.rect, PaintQuotaPopover.Bind(popFrame)), "off-screen compact popover " status)
    }
    popGdiAfter := DllCall("GetGuiResources", "Ptr", process, "UInt", 0, "UInt")
    Check(checks, popGdiBefore = popGdiAfter, "animated popover frames release all GDI handles before=" popGdiBefore " after=" popGdiAfter)

    TestContextGlass(checks, apps.Length, wa, quotas, process)
    TestIconBreath(checks)
    TestMagnificationGlass(checks, apps, wa, quotas, process)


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
        Check(checks, icons.Length = 7 && loaded = 7, "all seven native icon bitmaps load")
        windows := [1, 0, 1, 0, 0, 1, 0]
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
    Check(checks, gdiBefore = gdiAfter, "off-screen frames release all GDI handles")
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

TestMagnificationGlass(checks, apps, wa, quotas, process) {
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
                vertical := full.vertical
                targets := NewMagState(count).scales
                layout := ComputeMagLayout(edge, full, count, scale, targets)
                cap := layout.capsule
                identity := identity && !cap.x && !cap.y && cap.w = full.w && cap.h = full.h && !layout.totalExtra
                for i, item in layout.items {
                    base := DockCardCenter(vertical, i, scale)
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
                iconsBaked: true, windows: [1, 0, 1, 0, 0, 1, 1], scale: 2, quotas: quotas,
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
                magTargets: targets, magCanvas: canvas, magPainter: painter, magFrame: frame, iconBreathFade: 0.0, stretchedRect: {},
                gui: testWindow, dockSurface: surface, dockCacheKey: "", dockCacheBmp: 0}
            try {
                probe.RenderFrame(4)
                cached := surface.lastBmp
                if edge = "left" || edge = "top"
                    TestLiveIconBreath(checks, probe, process)
                center := DockCardCenter(vertical, 4, 2)
                Loop 120
                    probe.UpdateMagnification(A_Index * 8, full.x + center.x, full.y + center.y)
                if edge = "left" || edge = "top"
                    TestLiveIconBreath(checks, probe, process)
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

TestContextGlass(checks, appCount, wa, quotas, process) {
    path := A_Temp "\ai-dock-context-" DllCall("GetCurrentProcessId", "UInt") ".ini"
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
        frame.context := EmptyContext()
        Check(checks, DrawDockDib(rect, PaintContextIsland.Bind(frame)), "off-screen quota-only island " edge)
    }
    rect := ComputeDockedRect("right", false, wa, 1, appCount)
    frame := {rect: rect, scale: 1, expandT: 0, sticky: false}
    Check(checks, DrawDockDib(rect, PaintDockGlass.Bind(frame)), "off-screen unfocused pill")
    pop := {x: 0, y: 0, w: 316, h: 248}
    frame := {rect: pop, full: pop, scale: 1, name: "Codex", contextDetail: ctx, quota: q}
    Check(checks, DrawDockDib(pop, PaintQuotaPopover.Bind(frame)), "off-screen context popover")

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
