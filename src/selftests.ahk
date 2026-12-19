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
    appsPath := FileExist(A_ScriptDir "\data\apps.ini") ? A_ScriptDir "\data\apps.ini" : A_ScriptDir "\config\apps.example.ini"
    apps := LoadApps(appsPath)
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
    TestDeckMotionTrace(checks)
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
        Check(checks, rect.x = (upper ? 10 : wa.r - 326) && rect.y = (upper ? 10 : wa.b - 76)
            && rect.w = 316 && rect.h = 66, "quota popover clamp " edge)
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
    Check(checks, popGdiAfter <= popGdiBefore, "animated popover frames release all GDI handles before=" popGdiBefore " after=" popGdiAfter)

    TestMemoryGlass(checks, apps.Length, wa, process)
    TestContextGlass(checks, apps.Length, wa, quotas, process)
    TestIconBreath(checks)
    TestQuotaDeck(checks, process)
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
    TestRoutePanel(checks)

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
                Check(checks, DrawDockDib(rect, PaintDockGlass.Bind(frame)), "off-screen neutral telemetry icons " variant[1])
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
    Check(checks, gdiAfter <= gdiBefore, "off-screen frames release all GDI handles before=" gdiBefore " after=" gdiAfter)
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
        Check(checks, mem.HasOwnProp("coach") && !mem.coach.ok && mem.coach.status = "offline"
            && mem.coach.stageTotal = 4 && mem.coach.maxChars = 4500 && mem.coach.l0Rate = 100,
            "Coach missing section defaults")
        FileAppend("pending=invalid`nfailed=-1`nrunning=1.5`n", path, "UTF-8-RAW")
        bad := LoadMemoryCache(path)
        Check(checks, !bad.pending && !bad.failed && !bad.running && MemoryStatusState(bad).key = "idle"
            && MemoryCacheText("`n" title Chr(1) "`t  x") == title " x"
            && MemoryCacheText(nextText, "", 1) == Chr(0x1F680) "...", "Memory cache cleanup and numeric defaults")
        FileAppend("[Coach]`nok=1`nstatus=OK`nversion=1.0.0`nstage=3`nstage_total=4`nchars=3210`nmax_chars=4500"
            . "`nstaging=2`nexemplars=6`nsessions_studied=8`nnew_sessions=3`nsynced=4`ntotal_agents=4"
            . "`nl0_rate=97`nl0_runs=12`nagents_line=AGY:ok | CDX:ok | QDR:ok | CLD:ok`nnote=2 drafts pending review`n",
            path, "UTF-8-RAW")
        coached := LoadMemoryCache(path)
        Check(checks, coached.coach.ok && coached.coach.status = "ok" && coached.coach.version = "1.0.0"
            && coached.coach.stage = 3 && coached.coach.stageTotal = 4 && coached.coach.chars = 3210
            && coached.coach.maxChars = 4500 && coached.coach.staging = 2 && coached.coach.exemplars = 6
            && coached.coach.sessionsStudied = 8 && coached.coach.newSessions = 3 && coached.coach.synced = 4
            && coached.coach.totalAgents = 4 && coached.coach.l0Rate = 97 && coached.coach.l0Runs = 12
            && coached.coach.agentsLine = "AGY:ok | CDX:ok | QDR:ok | CLD:ok"
            && coached.coach.note = "2 drafts pending review", "Coach cache INI fields")
        FileAppend("[Coach]`nok=0`nstatus=STUDYING`nstage=invalid`nstage_total=0`nchars=-1`nmax_chars=0`nl0_rate=1.5`n",
            path, "UTF-8-RAW")
        fallback := LoadMemoryCache(path)
        Check(checks, !fallback.coach.ok && fallback.coach.status = "studying" && fallback.coach.stage = 0
            && fallback.coach.stageTotal = 4 && fallback.coach.chars = 0 && fallback.coach.maxChars = 4500
            && fallback.coach.l0Rate = 100, "Coach invalid numerics and fallbacks")
    } finally {
        if FileExist(path)
            FileDelete(path)
    }
    empty := LoadMemoryCache(path)
    Check(checks, empty.HasOwnProp("coach") && !empty.coach.ok && empty.coach.status = "offline"
        && empty.coach.stageTotal = 4 && empty.coach.maxChars = 4500, "Coach missing file defaults")
    coachedMem := mem.Clone(), coachedMem.coach := coached.coach.Clone()
    attentionMem := coachedMem.Clone(), attentionMem.coach := coachedMem.coach.Clone()
    attentionMem.coach.status := "attention", attentionMem.coach.staging := 1
    attentionMem.coach.note := "1 draft pending review"
    for item in [["studying", "studying", "Studying", 0xFF38BDF8], ["attention", "attention", "Attention", 0xFFFBBF24],
        ["ok", "ok", "Synced", 0xFF34D399], ["unknown", "offline", "Offline", 0xFF94A3B8]] {
        mapped := CoachStatusState({status: item[1]})
        Check(checks, mapped.key = item[2] && mapped.label == item[3] && mapped.color = item[4],
            "Coach status mapping " item[1])
    }
    status := mem.Clone()
    for key in ["running", "failed", "pending"] {
        Check(checks, MemoryStatusState(status).key = key, "Memory priority " key)
        status.%key% := 0
    }
    Check(checks, MemoryStatusState(empty).key = "offline", "Memory missing cache offline")
    probe := {base: AIDock.Prototype, scale: 1, wa: wa, memCacheMtime: "test"}
    probe.memIcon := probe.LoadMemoryIcon()
    plainCoachDot := 0
    try {
        Check(checks, !!FileExist(A_ScriptDir "\assets\icons\memory-hub.png") && !!probe.memIcon, "Memory PNG loaded")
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
            for data in [empty, mem, coachedMem, attentionMem] {
                probe.memoryCache := data
                snap := probe.BuildPopoverSnapshot(-3)
                pop := snap.fullRect
                snap.full := snap.rect := pop, snap.glowMs := 800, snap.glowStrength := 1, snap.neonPct := 75
                expectedHeight := (MemoryHasDispatch(data) ? 196 : 174) + (data.coach.ok ? 116 : 0)
                Check(checks, pop.w = 316 && pop.h = expectedHeight
                    && DrawDockDib(pop, PaintQuotaPopover.Bind(snap)),
                    "Memory popover glow " edge " " data.ok " " CoachStatusState(data.coach).key)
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
                    memDotX := data.coach.ok ? x - 22 : x - 17
                    pixel := TestPixelArgb(liquid, memDotX, r.h - 17)
                    if data.ok
                        Check(checks, pixel != offlinePixel, "Memory status dot " edge)
                    else
                        offlinePixel := pixel
                    coachPixel := TestPixelArgb(liquid, x + 22, r.h - 17)
                    if data.ok && !data.coach.ok
                        plainCoachDot := coachPixel
                    else if data.coach.ok
                        Check(checks, coachPixel != plainCoachDot,
                            "Coach island status dot " edge " " CoachStatusState(data.coach).key)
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

TestRoutePanel(checks) {
    dot := Chr(0xB7)
    q := {ok: true, stale: false, header: "Codex " dot " ChatGPT Plus", updatedAt: "10:30", lines: [
        {label: "5h Window", pct: 100, value: "100%", reset: "Resets 12/17 03:43", timePct: 100},
        {label: "7d Window", pct: 100, value: "100%", reset: "Resets 12/23 22:43", timePct: 100}]}
    Check(checks, QuotaHeaderText({name: "Codex", route: "openai"}, q) = "Codex " dot " OpenAI - ChatGPT Plus"
        && QuotaHeaderText({name: "Codex", route: "tangmao"}, q) = "Codex " dot " TANGMAO"
        && QuotaHeaderText({name: "Codex", route: "TANGMAO"}, q) = "Codex " dot " TANGMAO"
        && QuotaHeaderText({name: "Codex", route: "openai"}, {header: "Codex"}) = "Codex " dot " OpenAI"
        && QuotaHeaderText({name: "Codex"}, q) = "Codex " dot " ChatGPT Plus"
        && QuotaHeaderText({name: "Antigravity", route: "tangmao"}, {header: "Antigravity " dot " Google AI"})
            = "Antigravity " dot " Google AI",
        "Codex deck title names the active channel")
    wallet := {ok: true, stale: false, balance: 281.99982021, unit: "USD", updatedAt: "10:30"}
    empty := {ok: false, stale: false, balance: "", unit: "USD", updatedAt: ""}
    Check(checks, TangmaoBalanceText(wallet) = "$282.00" && TangmaoBalanceRmbText(wallet) = Chr(0xA5) "28.20"
        && TangmaoBalanceText(empty) = Chr(0x2014) && TangmaoBalanceRmbText(empty) = ""
        && TangmaoBalanceText(0) = Chr(0x2014) && TangmaoSignature(wallet) != TangmaoSignature(empty),
        "TANGMAO balance text and signature")
    path := A_Temp "\ai-dock-tangmao-" DllCall("GetCurrentProcessId", "UInt") ".tmp"
    file := FileOpen(path, "w", "UTF-8-RAW")
    try file.Write("[Tangmao]`nok=1`nstale=0`nbalance=12.5`nunit=USD`nupdated_at=10:30`n")
    finally file.Close()
    try {
        loaded := LoadTangmaoCache(path)
        Check(checks, loaded.ok && !loaded.stale && loaded.balance = 12.5 && loaded.unit = "USD"
            && loaded.updatedAt = "10:30" && !LoadTangmaoCache(path ".missing").ok,
            "TANGMAO balance cache loads from quota-cache.ini")
    } finally FileDelete(path)
    extraTop := RouteExtraTop(q.lines.Length)
    rect := {x: 0, y: 0, w: 440, h: 38 + 28 + QuotaDeckHeight(1) + extraTop + ROUTE_ROW_PX}
    base := {rect: rect, full: rect, scale: 1, quota: q, name: "Codex", activeStatus: "active",
        surfaceDepth: 1, showPaceTicks: true, route: "openai", routeUi: true, extraTop: extraTop,
        extraBottom: ROUTE_ROW_PX, tangmao: wallet, nowMs: 1800, routeMix: 0.0,
        routeBtn: {sel: [1.0, 0.0], press: [0.0, 0.0], hot: [0.0, 0.0]}}
    buttons := RouteButtonRects(base)
    track := RouteTrackRect(base)
    pools := ActivePoolRects(base)
    Check(checks, buttons.Length = 2 && buttons[1].y = buttons[2].y && buttons[1].h = buttons[2].h
        && buttons[1].w = buttons[2].w && buttons[2].x >= buttons[1].x + buttons[1].w
        && buttons[1].y >= track.y && buttons[1].y + buttons[1].h <= track.y + track.h
        && track.y + track.h <= rect.h - 26
        && RouteButtonHitTest(base, buttons[1].x + 5, buttons[1].y + 5) = 1
        && RouteButtonHitTest(base, buttons[2].x + 5, buttons[2].y + 5) = 2
        && RouteButtonHitTest(base, buttons[1].x - 3, buttons[1].y - 3) = 0
        && !RouteButtonHitTest({rect: rect, full: rect, scale: 1, quota: q}, buttons[1].x + 5, buttons[1].y + 5),
        "Route buttons share one even track and hit-test")
    Check(checks, pools.openai.y + pools.openai.h + GLOW_BLEED_PX <= BalanceRowTop(q.lines.Length)
        && pools.tangmao.y + pools.tangmao.h + GLOW_BLEED_PX <= QuotaDeckArea(base).y - 2,
        "Pool glow bleeds stay clear of the balance row and the deck divider")
    DiffCount(a, b, x0, y0, x1, y1, stepX, stepY) {
        count := 0
        x := x0
        while x <= x1 {
            y := y0
            while y <= y1 {
                if TestPixelArgb(a, x, y) != TestPixelArgb(b, x, y)
                    count++
                y += stepY
            }
            x += stepX
        }
        return count
    }
    openai := tangmao := plainA := plainB := 0
    try {
        openai := RenderToCachedBitmap(rect.w, rect.h, PaintQuotaPopover.Bind(base))
        routed := base.Clone(), routed.route := "tangmao", routed.routeMix := 1.0
        routed.routeBtn := {sel: [0.0, 1.0], press: [0.0, 0.0], hot: [0.0, 0.0]}
        tangmao := RenderToCachedBitmap(rect.w, rect.h, PaintQuotaPopover.Bind(routed))
        plain := base.Clone(), plain.routeUi := false, plain.tangmao := 0, plain.extraTop := 0, plain.extraBottom := 0
        plainA := RenderToCachedBitmap(rect.w, rect.h, PaintQuotaPopover.Bind(plain))
        plain.route := "tangmao"
        plainB := RenderToCachedBitmap(rect.w, rect.h, PaintQuotaPopover.Bind(plain))
        titleDiff := DiffCount(openai, tangmao, 14, 8, 300, 30, 2, 2)
        rowsDiff := DiffCount(openai, tangmao, 14, 40, 426, 136, 6, 4)
        balanceDiff := DiffCount(openai, tangmao, 14, pools.tangmao.y, 426, pools.tangmao.y + pools.tangmao.h, 6, 4)
        buttonsDiff := DiffCount(openai, tangmao, 14, track.y - 2, 426, track.y + track.h + 2, 4, 4)
        plainBody := DiffCount(plainA, plainB, 14, 40, 426, rect.h - 30, 6, 4)
        Check(checks, titleDiff >= 40 && buttonsDiff >= 20 && !plainBody,
            "Route panel title and buttons move with the route (title " titleDiff
            " buttons " buttonsDiff " plain " plainBody ")")
    } finally {
        DisposeCachedBitmap(&openai)
        DisposeCachedBitmap(&tangmao)
        DisposeCachedBitmap(&plainA)
        DisposeCachedBitmap(&plainB)
    }
}

TestQuotaDeck(checks, process) {
    Row(label, pct, source, group, window, timePct := 50) => {label: label, pct: pct,
        value: pct "%", reset: "Resets 12:30", timePct: timePct, source: source, group: group, window: window}
    Quota(lines) => {ok: true, stale: false, pct: lines[1].pct, short: lines[1].pct "%", reset: lines[1].reset,
        header: "Quota", updatedAt: "10:30", lines: lines}
    qCodex := Quota([Row("5h Window", 100, "codex", "core", "5h"),
        Row("7d Window", 100, "codex", "core", "weekly")])
    qAg := Quota([Row("Gemini 5h", 82, "antigravity", "gemini", "5h"),
        Row("Gemini Weekly", 47, "antigravity", "gemini", "weekly"),
        Row("Claude/GPT 5h", 100, "antigravity", "claude-gpt", "5h"),
        Row("Claude/GPT Weekly", 100, "antigravity", "claude-gpt", "weekly")])
    qQoder := Quota([Row("Primary", 95, "qoder.primary", "primary", "single"),
        Row("Org Shared", 95, "qoder.org", "org", "single"),
        Row("Qoder Bot", 100, "qoder.dedicated.bot", "dedicated.bot", "single", -1)])
    codexLayers := QuotaLayerDefinitions("Codex", qCodex)
    agLayers := QuotaLayerDefinitions("Antigravity", qAg)
    qLayers := QuotaLayerDefinitions("Qoder CN", qQoder)
    Check(checks, codexLayers.Length = 1 && codexLayers[1].kind = "pair" && codexLayers[1].rows.Length = 2
        && qCodex.lines.Length = 2 && qCodex.lines[1].window = "5h" && qCodex.lines[2].window = "weekly",
        "Codex derives one dual-arc layer without reordering source rows")
    Check(checks, agLayers.Length = 2 && agLayers[1].kind = "pair" && agLayers[2].kind = "pair"
        && agLayers[1].id = "antigravity.gemini" && agLayers[2].id = "antigravity.claude-gpt",
        "Antigravity derives separate Gemini and Claude/GPT dual-arc layers")
    Check(checks, qLayers.Length = 1 && qLayers[1].kind = "pair" && qLayers[1].rows.Length = 2,
        "Qoder pairs primary and org into one ring and keeps the bot out of the deck")

    cachePath := A_Temp "\ai-dock-future-quota-" DllCall("GetCurrentProcessId", "UInt") ".ini"
    try {
        FileAppend("[Future AI]`nok=1`nstale=0`npct=75`nshort=75%`nreset=Resets 12:30`nheader=Future AI"
            . "`nupdated_at=10:30`nline_count=2`nline1=5h Window|80|80%|Resets 11:30|60|future|core|5h"
            . "`nline2=Weekly|70|70%|Resets 12:30|40|future|core|weekly`n", cachePath, "UTF-8-RAW")
        future := LoadQuotaCache(cachePath)
        futureLayers := QuotaLayerDefinitions("Future AI", future["Future AI"])
        Check(checks, future.Has("Future AI") && future["Future AI"].lines[1].source = "future"
            && future["Future AI"].lines[2].group = "core" && futureLayers.Length = 1
            && futureLayers[1].kind = "pair" && futureLayers[1].rows.Length = 2,
            "Future AI cache metadata derives layers without a fixed app list")
    } finally {
        if FileExist(cachePath)
            FileDelete(cachePath)
    }

    path := A_Temp "\ai-dock-quota-order-" DllCall("GetCurrentProcessId", "UInt") ".ini"
    state := {orders: Map(), maxSeq: 0}
    state.orders.CaseSense := "Off"
    try {
        OrderQuotaLayers("Antigravity", agLayers, state, "20261216000000", path)
        Check(checks, agLayers[1].id = "antigravity.gemini" && agLayers[2].id = "antigravity.claude-gpt"
            && agLayers[1].order < agLayers[2].order, "Antigravity first-seen order keeps Gemini inside")
        OrderQuotaLayers("Codex", codexLayers, state, "20261216000001", path)
        OrderQuotaLayers("Qoder CN", qLayers, state, "20261216000002", path)
        originalFirstSeen := qLayers[1].firstSeen, originalOrder := qLayers[1].order
        qQoder.lines[3].reset := "Exp 01/01"
        reordered := QuotaLayerDefinitions("Qoder CN", {ok: true, lines: [qQoder.lines[2], qQoder.lines[1], qQoder.lines[3]]})
        OrderQuotaLayers("Qoder CN", reordered, state, "20261217000000", path)
        Check(checks, reordered.Length = 1 && reordered[1].id = "qoder.org.org"
            && reordered[1].order > 0 && reordered[1].firstSeen != "",
            "Reset and refresh preserve persisted source order")
        qQoder.lines.Push(Row("New Pack", 100, "qoder.dedicated.new", "dedicated.new", "single", -1))
        appended := OrderQuotaLayers("Qoder CN", QuotaLayerDefinitions("Qoder CN", qQoder), state, "20261217000001", path)
        Check(checks, appended.Length = 1 && appended[1].id = "qoder.primary.primary"
            && appended[1].firstSeen = originalFirstSeen,
            "A newly discovered bot source stays out of the deck")
        reloaded := ReadQuotaSourceOrders(path)
        restarted := OrderQuotaLayers("Qoder CN", QuotaLayerDefinitions("Qoder CN",
            {ok: true, lines: [qQoder.lines[1], qQoder.lines[2], qQoder.lines[4], qQoder.lines[3]]}),
            reloaded, "20261218000000", path)
        Check(checks, restarted.Length = 1 && restarted[1].order > 0 && restarted[1].firstSeen != "",
            "Restart restores source order and first-seen timestamps")
    } finally {
        if FileExist(path)
            FileDelete(path)
    }

    agRect := {x: 0, y: 0, w: 440, h: 38 + 28 + QuotaDeckHeight(2)}
    restFrame := {rect: agRect, full: agRect, scale: 1, quota: qAg,
        deck: {layers: agLayers, values: [0.0, 0.0], tiltT: 0, reveal: 1.0, hover: 0}, showPaceTicks: true, badge: "AG"}
    layout := ComputeQuotaDeckLayout(restFrame)
    Flat(xf) => xf.m11 = 1 && xf.m12 = 0 && xf.m21 = 0 && xf.m22 = 1
    first := layout.items[1], second := layout.items[2]
    aligned := layout.items.Length = agLayers.Length
    for i, item in layout.items
        aligned := aligned && item.index = i && item.layer = agLayers[i] && item.hasIcon = (i = 1)
            && item.rRest = 54 && Abs(item.coreR - item.rRest * (1.0 - Min(0.12, (i - 1) * 0.032))) < 0.000001
            && Flat(item.xf) && item.cx = first.cx + 24 * (i - 1)
            && item.cy = layout.area.y + 108 && item.restCy = layout.baseY
    Check(checks, layout.area.h = 252 && layout.baseY = layout.area.y + 108
        && Abs((first.cx + second.cx) / 2 - (layout.area.x + layout.area.w / 2)) <= 1 && second.r < first.r,
        "Resting stack is horizontally centered with front-to-back depth scaling")
    Check(checks, aligned, "One flat disc per source shares the horizontal centerline with the icon inside the first ring")
    Check(checks, first.pill.y = layout.area.y + layout.area.h - 21 && first.pill.h = 16 && first.pill.w = 88
        && first.pill.x + first.pill.w < second.pill.x && second.pill.x + second.pill.w <= layout.area.x + layout.area.w
        && QuotaDeckHitTest(restFrame, second.pill.x + 4, second.pill.y + 9) = 2,
        "Bottom source pills fit the stage and select their own layer")
    selectedFrame := restFrame.Clone()
    selectedFrame.deck := {layers: agLayers, values: [1.0, 0.0], tiltT: 1, reveal: 1.0, hover: 1}
    selectedLayout := ComputeQuotaDeckLayout(selectedFrame), selected := selectedLayout.items[1]
    Check(checks, selectedLayout.maxT = 1 && selected.restCx = selectedLayout.splitBaseX && selected.restCx < first.cx
        && selected.restCy = selectedLayout.baseY && selected.cx = selectedLayout.targetCx
        && selected.cy = selectedLayout.baseY && selectedLayout.targetCy = selectedLayout.baseY
        && selectedLayout.items[2].cx = selected.restCx + 32 + 9 && selectedLayout.items[2].cy = selectedLayout.baseY,
        "Extraction splits the centered stack left and glides the active disc right on one centerline")
    Check(checks, Abs(selected.r - 79 - DeckOuterBand(1, 1)) < 0.000001 && Flat(selected.xf) && selectedLayout.items[2].xf.m12 != 0
        && Abs(selectedLayout.items[2].yaw - 26) < 0.000001 && Abs(selectedLayout.items[2].pitch - 15) < 0.000001
        && QuotaDeckHitTest(selectedFrame, selected.cx, selected.cy) = 1
        && QuotaDeckHitTest(selectedFrame, selected.cx - 90, selected.restCy) = 1
        && QuotaDeckHitTest(selectedFrame, selected.cx - 120, selected.restCy + selected.rRest * 0.9 + 1) = 0
        && QuotaDeckHitTest(selectedFrame, first.cx, first.cy) = 1
        && QuotaDeckHitTest(selectedFrame, selectedLayout.splitBaseX, selectedLayout.baseY) = 1
        && QuotaDeckHitTest(selectedFrame, selectedLayout.splitBaseX + selectedLayout.splitStepX, selectedLayout.baseY) = 1
        && QuotaDeckHitTest(selectedFrame, selectedLayout.splitBaseX + first.r + 4, selectedLayout.baseY) = 2
        && QuotaDeckHitTest(selectedFrame, selectedLayout.items[2].restCx + 30, second.cy) = 2,
        "Extracted core faces forward while invariant split slots and the glide corridor stay selectable")
    parkedX := first.restCx + 23, parkedY := first.restCy
    locked := true
    Loop 101 {
        selectedFrame.deck.tiltT := selectedFrame.deck.values[1] := (A_Index - 1) / 100.0
        locked := locked && QuotaDeckHitTest(selectedFrame, parkedX, parkedY) = 1
    }
    Check(checks, locked && QuotaDeckHitTest(restFrame, first.restCx + first.r + 6, second.restCy) = 2,
        "Exposed resting hit targets remain locked through extraction")

    qSweepQuota := qAg
    qRect := agRect
    qFrame := {rect: qRect, full: qRect, scale: 1, quota: qSweepQuota,
        deck: {layers: agLayers, values: [0.0, 0.0], tiltT: 1, reveal: 1.0, hover: 0}, badge: "AG"}
    qLayout := ComputeQuotaDeckLayout(qFrame)
    sweepStart := qLayout.splitBaseX - 45, sweepEnd := qLayout.splitBaseX + 2 * qLayout.splitStepX + 50
    sweepCommitted := false, sweepX := sweepStart
    while sweepX <= sweepEnd {
        sweepProbe := {base: AIDock.Prototype, popT: 1, popMotion: 0}
        sweepDisp := {hover: 1, contentKey: "quota|sweep", layers: agLayers, quota: qSweepQuota,
            fullRect: qRect, scale: 1}
        sweepProbe.UpdateQuotaDeckState(sweepDisp, 1000, -1, -1)
        sweepProbe.UpdateQuotaDeckState(sweepDisp, 2200, qLayout.targetCx, qLayout.targetCy)
        Loop 100
            sweepProbe.UpdateQuotaDeckState(sweepDisp, 2200 + A_Index * 24, qLayout.targetCx, qLayout.targetCy)
        sweepProbe.UpdateQuotaDeckState(sweepDisp, 5000, sweepX, qLayout.baseY)
        sweepProbe.UpdateQuotaDeckState(sweepDisp, 5135, sweepX, qLayout.baseY)
        committed := sweepProbe.deckHoverLayer
        sweepCommitted := sweepCommitted || committed > 0
        stable := true
        Loop 25 {
            sweepProbe.UpdateQuotaDeckState(sweepDisp, 5135 + A_Index * 24, sweepX, qLayout.baseY)
            stable := stable && sweepProbe.deckHoverLayer = committed
        }
        Check(checks, stable, "Three-layer stationary pointer sweep stays on layer " committed " at x=" sweepX)
        sweepX += 5
    }
    Check(checks, sweepCommitted, "Three-layer sweep exercises committed layer hover")

    switchProbe := {base: AIDock.Prototype, popT: 1, popMotion: 0}
    switchDisp := {hover: 1, contentKey: "quota|switch", layers: agLayers, quota: qSweepQuota, fullRect: qRect, scale: 1}
    firstPill := qLayout.items[1].pill, secondPill := qLayout.items[2].pill
    firstX := firstPill.x + 4, firstY := firstPill.y + 9, secondX := secondPill.x + 4, secondY := secondPill.y + 9
    switchProbe.UpdateQuotaDeckState(switchDisp, 1000, firstX, firstY)
    switchProbe.UpdateQuotaDeckState(switchDisp, 1134, firstX, firstY)
    switchProbe.UpdateQuotaDeckState(switchDisp, 1135, firstX, firstY)
    Check(checks, switchProbe.deckHoverLayer = 1 && switchProbe.deckCommitX = firstX
        && switchProbe.deckCommitY = firstY && Abs(secondX - firstX) > 5,
        "Three-layer hover records its stationary commit point")
    switchProbe.UpdateQuotaDeckState(switchDisp, 1200, secondX, secondY)
    switchProbe.UpdateQuotaDeckState(switchDisp, 1309, secondX, secondY)
    Check(checks, switchProbe.deckHoverLayer = 1, "Three-layer pointer movement holds the prior layer through 109 ms")
    switchProbe.UpdateQuotaDeckState(switchDisp, 1310, secondX, secondY)
    Check(checks, switchProbe.deckHoverLayer = 2 && switchProbe.deckCommitX = secondX
        && switchProbe.deckCommitY = secondY, "Three-layer pill switch commits after 110 ms")

    Check(checks, QuotaDeckTickReveal(1, -1) = 0 && QuotaDeckTickReveal(0, 50) = 0
        && QuotaDeckTickReveal(1, 50) = 1, "Pace ticks reveal in sync and stay absent without timing data")

    probe := {base: AIDock.Prototype, popT: 0.77, popMotion: 0}
    disp := {hover: 1, contentKey: "quota|test", layers: agLayers, quota: qAg, fullRect: agRect, scale: 1}
    probe.UpdateQuotaDeckState(disp, 1000, 0, 0)
    probe.UpdateQuotaDeckState(disp, 1099, 0, 0)
    waiting := !probe.deckEntranceStarted && probe.deckActive && !QuotaDeckLayerAppear(disp.deck, 1)
    probe.popT := 0.78
    probe.UpdateQuotaDeckState(disp, 1100, 0, 0)
    Check(checks, waiting && probe.deckEntranceStarted && probe.deckRevealAt = 1100 && !disp.deck.elapsedMs,
        "Entrance clock starts at 78 percent popover expansion")
    probe.popT := 1
    probe.UpdateQuotaDeckState(disp, 1170, 0, 0)
    staggered := QuotaDeckLayerAppear(disp.deck, 1) > QuotaDeckLayerAppear(disp.deck, 2)
        && !QuotaDeckLayerAppear(disp.deck, 2) && !QuotaDeckArcReveal(disp.deck, 1)
    probe.UpdateQuotaDeckState(disp, 1460, 0, 0)
    arc := QuotaDeckArcReveal(disp.deck, 1)
    Check(checks, staggered && disp.deck.elapsedMs = 360 && arc > QuotaDeckArcReveal(disp.deck, 2)
        && QuotaDeckArcReveal(disp.deck, 2) > 0 && arc < 1 && Abs(arc - (1 - (2 / 3) ** 2.4)) < 0.000001,
        "Sequential discs precede staggered 750 ms arc sweeps")
    probe.UpdateQuotaDeckState(disp, 2075, 0, 0)
    Check(checks, QuotaDeckArcReveal(disp.deck, 2) = 1 && !probe.deckActive, "Final arc settles at 975 ms")
    probe.UpdateQuotaDeckState(disp, 2083, layout.targetCx, layout.targetCy)
    probe.UpdateQuotaDeckState(disp, 2089, layout.targetCx, layout.targetCy)
    tilted := restFrame.Clone(), tilted.deck := disp.deck
    Check(checks, !probe.deckHoverLayer && probe.tiltAnim.to > 0 && ComputeQuotaDeckLayout(tilted).items[1].xf.m12 != 0,
        "Hovering the empty stage tilts the stack independently")
    for tick in [2090, 2170] {
        probe.UpdateQuotaDeckState(disp, tick, parkedX, parkedY)
        Check(checks, !probe.deckHoverLayer && !disp.deck.hover && !probe.deckValues[1]
            && probe.deckPendingLayer = 1 && probe.deckActive, "Brief hover stays pending at " tick " ms")
    }
    probe.UpdateQuotaDeckState(disp, 2180, layout.targetCx, layout.targetCy)
    Check(checks, !probe.deckHoverLayer && !probe.deckValues[1] && !probe.deckPendingLayer
        && !probe.deckPendingSince, "Empty stage cancels a brief hover")
    probe.UpdateQuotaDeckState(disp, 2200, parkedX, parkedY)
    probe.UpdateQuotaDeckState(disp, 2334, parkedX, parkedY)
    Check(checks, !probe.deckHoverLayer && !probe.deckValues[1], "Fresh dwell waits through 134 ms")
    probe.UpdateQuotaDeckState(disp, 2335, parkedX, parkedY)
    Check(checks, probe.deckHoverLayer = 1 && disp.deck.hover = 1
        && probe.deckCommitX = parkedX && probe.deckCommitY = parkedY, "Hover commits at 135 ms")
    probe.UpdateQuotaDeckState(disp, 2343, parkedX, parkedY)
    Check(checks, probe.deckValues[1] > 0 && probe.deckActive, "Hover eases a source off its rest")
    p := second.pill
    probe.UpdateQuotaDeckState(disp, 2350, p.x + 4, p.y + 9)
    probe.UpdateQuotaDeckState(disp, 2452, p.x + 4, p.y + 9)
    Check(checks, probe.deckHoverLayer = 1 && disp.deck.hover = 1 && !probe.deckValues[2],
        "Layer switch holds the first source through 102 ms")
    val := probe.deckValues[1]
    probe.UpdateQuotaDeckState(disp, 2460, p.x + 4, p.y + 9)
    Check(checks, probe.deckHoverLayer = 2 && probe.deckTargets[1] = 0 && probe.deckTargets[2] = 1
        && probe.deckCommitX = p.x + 4 && probe.deckCommitY = p.y + 9
        && probe.deckAnim[1].from = val && probe.deckAnim[1].to = 0 && probe.deckAnim[2].to = 1,
        "Rapid switch restarts the easing from the current value")
    Loop 100
        probe.UpdateQuotaDeckState(disp, 2460 + A_Index * 16, p.x + 4, p.y + 9)
    Check(checks, probe.deckValues[1] = 0 && probe.deckValues[2] = 1 && !probe.deckActive,
        "Both easings settle exactly after switching")
    probe.UpdateQuotaDeckState(disp, 4070, layout.area.x + 5, layout.area.y + 5)
    probe.UpdateQuotaDeckState(disp, 4159, layout.area.x + 5, layout.area.y + 5)
    Check(checks, probe.deckHoverLayer = 2 && probe.deckActive && probe.deckValues[2] = 1,
        "Empty stage keeps the settled source active through 89 ms")
    probe.UpdateQuotaDeckState(disp, 4160, layout.area.x + 5, layout.area.y + 5)
    Check(checks, !probe.deckHoverLayer && probe.deckAnim[2].to = 0, "Empty stage releases at 90 ms")
    probe.UpdateQuotaDeckState(disp, 4170, p.x + 4, p.y + 9)
    probe.UpdateQuotaDeckState(disp, 4305, p.x + 4, p.y + 9)
    Check(checks, probe.deckHoverLayer = 2, "Source reactivates before popover exit")
    probe.UpdateQuotaDeckState(disp, 4306, -1, -1)
    Check(checks, !probe.deckHoverLayer && !disp.deck.hover && !probe.deckPendingLayer
        && !probe.deckPendingSince && probe.deckCommitX = -9999 && probe.deckCommitY = -9999,
        "Leaving the popover clears hover immediately")

    before := DllCall("GetGuiResources", "Ptr", process, "UInt", 0, "UInt")
    bRest := bEntrance := bExtract := bPop := bPair := bPairTick := bSingle := bSingleTick := bNoTime := 0
    CheckHero(frame, bmp) {
        idle := frame.Clone(), idle.deck := frame.deck.Clone()
        idle.deck.values := [0.0], idle.deck.hover := 0, idle.deck.tiltT := 1
        heroLayout := ComputeQuotaDeckLayout(idle), area := heroLayout.area
        hero := heroLayout.items[1], lifted := ComputeQuotaDeckLayout(frame).items[1]
        Check(checks, area.h = 240 && Abs(hero.cx - (area.x + area.w / 2)) <= 1 && hero.cy = area.y + 118
            && hero.rRest = 60 && Abs(hero.r - 60 - DeckOuterBand(0, 1)) < 0.000001 && !hero.pill && !heroLayout.tiltT && Flat(hero.xf)
            && lifted.cx = hero.cx && lifted.cy = hero.cy - 2 && Abs(lifted.r - 86 - DeckOuterBand(1, 1)) < 0.000001
            && !lifted.pill && Flat(lifted.xf),
            frame.badge " single source lifts vertically in place and stays flat")
        fy := lifted.cy + lifted.r + 6
        Check(checks, fy + 7 < area.y + area.h && TestPixelAlpha(bmp, lifted.cx, fy) > 180
            && TestPixelAlpha(bmp, lifted.cx, fy + 4) > 0 && !TestPixelAlpha(bmp, lifted.cx, fy + 7),
            frame.badge " ground shadow fades fully inside the stage")
        state := {base: AIDock.Prototype, popT: 1, popMotion: 0}
        display := {hover: 1, contentKey: frame.badge, layers: frame.deck.layers, quota: frame.quota, fullRect: frame.rect, scale: 1}
        state.UpdateQuotaDeckState(display, 1000, area.x + 5, area.y + 5)
        flatStage := !state.deckHoverLayer && !state.tiltAnim.val
        state.UpdateQuotaDeckState(display, 1016, hero.cx + hero.rRest - 2, hero.cy)
        state.UpdateQuotaDeckState(display, 1150, hero.cx + hero.rRest - 2, hero.cy)
        Check(checks, !state.deckHoverLayer && !state.deckValues[1] && !display.deck.tiltT,
            frame.badge " single source waits through 134 ms")
        state.UpdateQuotaDeckState(display, 1151, hero.cx + hero.rRest - 2, hero.cy)
        Check(checks, flatStage && state.deckHoverLayer = 1 && !display.deck.tiltT && state.deckAnim[1].to = 1,
            frame.badge " stage and entrance hover keep the single source level")
    }
    ArcPixel(bmp, item, angle) {
        rad := angle * 0.017453292519943295, radius := item.coreR - Round(8.5)
        return TestPixelArgb(bmp, Round(item.cx + radius * Cos(rad)), Round(item.cy + radius * Sin(rad))) & 0xFFFFFF
    }
    ArcPixelAt(bmp, item, angle, rr) {
        rad := angle * 0.017453292519943295, radius := rr > 0 ? rr : item.coreR - Round(8.5)
        return TestPixelArgb(bmp, Round(item.cx + radius * Cos(rad)), Round(item.cy + radius * Sin(rad))) & 0xFFFFFF
    }
    try {
        bRest := RenderToCachedBitmap(agRect.w, agRect.h, PaintQuotaDeck.Bind(restFrame))
        clean := true
        Loop 180 {
            y := layout.targetCy - 90 + A_Index - 1
            Loop 90 {
                if TestPixelAlpha(bRest, layout.targetCx + A_Index - 1, y) {
                    clean := false
                    break
                }
            }
            if !clean
                break
        }
        Check(checks, clean && TestPixelAlpha(bRest, first.cx, first.cy), "Right edge of the idle showcase stays fully transparent")
        entrance := restFrame.Clone(), entrance.deck := restFrame.deck.Clone()
        entrance.deck.elapsedMs := 360
        bEntrance := RenderToCachedBitmap(agRect.w, agRect.h, PaintQuotaDeck.Bind(entrance))
        Check(checks, ArcPixel(bEntrance, first, -180) = 0xC084FC && ArcPixel(bEntrance, first, -270) != 0xC084FC
            && ArcPixel(bRest, first, -180) = 0xC084FC, "Core arc visibly advances after 360 ms")
        bExtract := RenderToCachedBitmap(agRect.w, agRect.h, PaintQuotaDeck.Bind(selectedFrame))
        floorY := selected.cy + selected.r + 6
        floorPixel := TestPixelArgb(bExtract, selected.cx, floorY)
        Check(checks, (floorPixel >> 24) > 180 && (floorPixel & 255) < 110
            && TestPixelAlpha(bExtract, selected.cx + 45, floorY) < (floorPixel >> 24)
            && !TestPixelAlpha(bExtract, selected.cx, floorY + 15), "Dark contact shadow fades below the rim")
        bPop := RenderToCachedBitmap(agRect.w, agRect.h, PaintQuotaPopover.Bind(selectedFrame))
        Check(checks, bRest && bPop && !TestPixelAlpha(bRest, 20, 30) && TestPixelAlpha(bPop, 20, 30) > 200,
            "Dynamic deck is transparent outside the tray and the complete popover includes its header")

        for entry in qCodex.lines
            entry.pct := entry.timePct := 50, entry.value := "50%"
        codexRect := {x: 0, y: 0, w: 440, h: 38 + 28 + QuotaDeckHeight(1)}
        pairFrame := {rect: codexRect, full: codexRect, scale: 1, quota: qCodex,
            deck: {layers: codexLayers, values: [1.0], reveal: 1.0, hover: 1}, showPaceTicks: false, badge: "CX"}
        pairItem := ComputeQuotaDeckLayout(pairFrame).items[1]
        bPair := RenderToCachedBitmap(codexRect.w, codexRect.h, PaintQuotaDeck.Bind(pairFrame))
        CheckHero(pairFrame, bPair)
        tickFrame := pairFrame.Clone(), tickFrame.showPaceTicks := true
        bPairTick := RenderToCachedBitmap(codexRect.w, codexRect.h, PaintQuotaDeck.Bind(tickFrame))
        HasArcColor(bmp, item, angle, rr, rgb) {
            rad := angle * 0.017453292519943295, base := rr > 0 ? rr : item.coreR - Round(8.5)
            Loop 7 {
                r := base - 3 + A_Index - 1
                if (TestPixelArgb(bmp, Round(item.cx + r * Cos(rad)), Round(item.cy + r * Sin(rad))) & 0xFFFFFF) = rgb
                    return true
            }
            return false
        }
        Check(checks, HasArcColor(bPair, pairItem, 150, 0, 0xC084FC) && !HasArcColor(bPair, pairItem, 80, 0, 0xC084FC)
            && ArcPixelAt(bPairTick, pairItem, 120, 0) != ArcPixelAt(bPair, pairItem, 120, 0),
            "Half-filled weekly band and pace tick coincide at 120 degrees")
        Check(checks, HasArcColor(bPair, pairItem, 285, 0, 0x38BDF8)
            && !HasArcColor(bPair, pairItem, 315, 0, 0x38BDF8)
            && ArcPixelAt(bPairTick, pairItem, 300, 0) != ArcPixelAt(bPair, pairItem, 300, 0),
            "Half-filled 5h band and pace tick coincide at 300 degrees")

        qSingle := Quota([Row("Primary", 25, "qoder.primary", "primary", "single", 25)])
        singleLayers := QuotaLayerDefinitions("Qoder CN", qSingle)
        singleLayers[1].order := qLayers[1].order
        singleRect := {x: 0, y: 0, w: 440, h: 38 + 28 + QuotaDeckHeight(1)}
        singleFrame := {rect: singleRect, full: singleRect, scale: 1, quota: qSingle,
            deck: {layers: singleLayers, values: [1.0], reveal: 1.0, hover: 1}, showPaceTicks: false, badge: "QD"}
        singleItem := ComputeQuotaDeckLayout(singleFrame).items[1]
        bSingle := RenderToCachedBitmap(singleRect.w, singleRect.h, PaintQuotaDeck.Bind(singleFrame))
        CheckHero(singleFrame, bSingle)
        singleFrame.showPaceTicks := true
        bSingleTick := RenderToCachedBitmap(singleRect.w, singleRect.h, PaintQuotaDeck.Bind(singleFrame))
        qSingle.lines[1].timePct := -1
        bNoTime := RenderToCachedBitmap(singleRect.w, singleRect.h, PaintQuotaDeck.Bind(singleFrame))
        rgb := QuotaDeckLayerColor(singleLayers[1], 1) & 0xFFFFFF
        Check(checks, ArcPixel(bSingle, singleItem, -90) = rgb && ArcPixel(bSingle, singleItem, -135) = rgb
            && ArcPixel(bSingle, singleItem, -170) = rgb && ArcPixel(bSingle, singleItem, -70) != rgb
            && ArcPixel(bSingle, singleItem, 20) != rgb, "Single ring drains clockwise from noon to three")
        Check(checks, ArcPixel(bSingleTick, singleItem, -180) = 0xFFFFFF && ArcPixel(bNoTime, singleItem, -180) = rgb,
            "Single ring shows a pace tick only with timing data and ticks enabled")
        TestQuotaDeckCache(checks, qAg, agLayers, layout)
    } finally {
        for bmp in [bRest, bEntrance, bExtract, bPop, bPair, bPairTick, bSingle, bSingleTick, bNoTime]
            if bmp {
                temp := bmp
                DisposeCachedBitmap(&temp)
            }
    }
    after := DllCall("GetGuiResources", "Ptr", process, "UInt", 0, "UInt")
    Check(checks, before = after, "Quota deck rendering GDI delta " (after - before))
}

TestQuotaDeckCache(checks, q, layers, layout) {
    CountRender(surface, w, h, painter) {
        surface.renders += 1
        return LayeredSurface.Prototype.RenderToSelf.Call(surface, w, h, painter)
    }
    wa := {l: 0, t: 0, r: 1920, b: 1080}, full := ComputeDockedRect("top", true, wa, 1, 7)
    hidden := Gui("-Caption +ToolWindow +E0x80000 +E0x08000000")
    cache := LayeredSurface(), surface := LayeredSurface()
    cache.renders := 0
    cache.DefineProp("RenderToSelf", {Call: CountRender})
    q.layers := layers
    probe := {base: AIDock.Prototype, edge: "top", scale: 1, settings: DefaultSettings("top"), wa: wa,
        fullRect: full, winRect: full, dockState: {expanded: true}, expandT: 1, dragging: false, mag: {active: false},
        apps: [{name: "Antigravity", badge: "AG"}], activeApp: 1, targetApp: 0, windows: [1], allIcons: Map(),
        quotas: Map("Antigravity", q), quotaMtime: "fixture", popT: 1, popMotion: 0, popHover: 1, popVisible: true,
        popSurface: surface, popGui: {Hwnd: hidden.Hwnd}, popCache: cache, popCacheBmp: 0, popCacheKey: "", popKey: ""}
    try {
        probe.popDisplay := probe.BuildPopoverSnapshot(1)
        probe.settings.borderGlow := 0
        probe.UpdateQuotaPopover(1, 1000, 0, 0)
        snapshot := probe.popDisplay, rect := snapshot.fullRect, key := probe.popCacheKey
        stableSnapshotKey := probe.PopoverSnapshotKey(1)
        probe.quotaMtime := "mtime-only"
        Check(checks, probe.PopoverSnapshotKey(1) = stableSnapshotKey,
            "Quota timestamp changes leave an unchanged content snapshot key identical")
        probe.UpdateQuotaPopover(1, 1300, 0, 0)
        icon := layout.items[1], p := layout.items[2].pill
        probe.UpdateQuotaPopover(1, 1332, rect.x + p.x + 5, rect.y + p.y + 9)
        staticPixel := TestPixelArgb(cache.image, icon.cx, icon.cy)
        for glow in [0, 65, 0] {
            probe.settings.borderGlow := glow
            probe.UpdateQuotaPopover(1, 1440 + 32 * A_Index, rect.x + p.x + 5, rect.y + p.y + 9)
            live := ComputeQuotaDeckLayout({rect: {x: 0, y: 0, w: rect.w, h: rect.h}, full: {x: 0, y: 0, w: rect.w, h: rect.h},
                scale: 1, deck: snapshot.deck, quota: q}).items[1]
            px := Round(live.cx - (live.coreR - 9) * live.xf.m21), py := Round(live.cy - (live.coreR - 9) * live.xf.m22)
            Check(checks, cache.renders = 1 && probe.popCacheKey = key && probe.popDisplay = snapshot
                && probe.deckActive && !surface.lastBmp && TestPixelArgb(cache.image, icon.cx, icon.cy) = staticPixel
                && TestPixelArgb(surface.image, px, py) != TestPixelArgb(cache.image, px, py),
                "Moving deck reuses one static render and snapshot at glow " glow "%")
        }
        probe.UpdateQuotaPopover(1, 1544, rect.x + p.x + 5, rect.y + p.y + 9)
        Check(checks, probe.lastDeckPaintAt = 1536, "Deck skips an intermediate paint within 14 ms")
        Loop 80
            probe.UpdateQuotaPopover(1, 1544 + A_Index * 18, rect.x + p.x + 5, rect.y + p.y + 9)
        Check(checks, !probe.deckActive && probe.deckValues[2] = 1 && probe.lastDeckPaintAt < 2984
            && cache.renders = 1 && !DllCall("IsWindowVisible", "Ptr", hidden.Hwnd),
            "Settled deck skips idle paints on a hidden surface")
        previousDisplay := probe.popDisplay, previousSnapshotKey := previousDisplay.snapshotKey
        previousStructKey := previousDisplay.deckStructKey, previousDeckKey := probe.deckKey
        previousHover := probe.deckHoverLayer, previousValues := probe.deckValues
        previousTilt := probe.tiltAnim.val, previousEntrance := probe.deckEntranceStarted
        previousPaint := probe.lastDeckPaintAt
        updated := q.Clone()
        updated.lines := []
        for row in q.lines
            updated.lines.Push(row.Clone())
        updated.pct := 64, updated.short := "64%"
        updated.lines[1].pct := 64, updated.lines[1].value := "64%"
        updatedLayers := QuotaLayerDefinitions("Antigravity", updated)
        for i, layer in updatedLayers {
            layer.order := layers[i].order
            layer.firstSeen := layers[i].firstSeen
        }
        updated.layers := updatedLayers
        probe.quotas["Antigravity"] := updated, probe.quotaMtime := "updated-percent"
        probe.UpdateQuotaPopover(1, 3002, rect.x + p.x + 5, rect.y + p.y + 9)
        Check(checks, probe.popDisplay != previousDisplay && probe.popDisplay.snapshotKey != previousSnapshotKey
            && probe.popDisplay.deckStructKey = previousStructKey && probe.deckKey = previousDeckKey
            && previousHover = 2 && probe.deckHoverLayer = previousHover && probe.deckValues = previousValues
            && probe.deckValues[1] = 0 && probe.deckValues[2] = 1 && probe.tiltAnim.val = previousTilt
            && previousEntrance && probe.deckEntranceStarted && probe.popDisplay.deck.layers = updatedLayers
            && probe.popDisplay.deck.layers[1].rows[1].pct = 64 && cache.renders = 2
            && previousPaint < 3002 && probe.lastDeckPaintAt = 3002,
            "Quota percentage reload repaints in place without resetting active deck motion")
        cur := ComputePopoverAnimatedRect("top", rect, 1, 0.75)
        marker := (g) => GlassShape(g, rect.w / 2 - 4, rect.h / 2 - 4, 8, 8, 0, 0xFFFF00CC)
        surface.PresentUnfolding(cache, cur, rect, 1, 0.75, 3000, 0, 0, 0, 13,
            0xFA17191F, 0xFC101217, 0x36FFFFFF, SurfaceGlowPalette("quota"), 1.5, hidden.Hwnd, 1, 0, marker)
        Check(checks, TestPixelArgb(surface.image, cur.w // 2, cur.h // 2) = 0xFFFF00CC,
            "Unfolding translates the overlay into the centered source crop")
        for direction in [1, 0] {
            probe.popMotion := {from: 0.75, to: direction, start: 3100}
            probe.popHover := direction
            probe.UpdateQuotaPopover(direction, 3100, 0, 0)
            dx := cur.w // 2 - rect.w // 2, dy := cur.h // 2 - rect.h // 2
            Check(checks, cache.renders = 2 && surface.lastW = cur.w && surface.lastH = cur.h
                && TestPixelArgb(surface.image, icon.cx + dx, icon.cy + dy) != staticPixel
                && !TestPixelAlpha(surface.image, 0, 0) && !TestPixelAlpha(surface.image, 0, icon.cy + dy),
                "Deck respects the rounded shell during " (direction ? "opening" : "closing"))
        }
        probe.popMotion := 0, probe.popT := 1, probe.popHover := 1
        probe.activeApp := 0
        probe.UpdateQuotaPopover(1, 3200, 0, 0)
        Check(checks, probe.popDisplay != snapshot && probe.popDisplay.activeStatus = "running"
            && cache.renders = 2, "Status refreshes the snapshot while preserving static quota pixels")
        plain := q.Clone(), plain.layers := []
        probe.quotas["Antigravity"] := plain, probe.quotaMtime := "updated"
        probe.UpdateQuotaPopover(1, 3300, 0, 0)
        compact := probe.popDisplay.fullRect
        probe.quotas.Clear()
        probe.UpdateQuotaPopover(1, 3400, 0, 0)
        status := probe.popDisplay.fullRect
        Check(checks, rect.w = 440 && rect.h = 322 && compact.w = 316 && compact.h = 66
            && status.w = 164 && status.h = 40, "Deck, plain quota and status snapshots size independently")
        probe.settingsWin := {visible: true, closing: false, curRect: {x: 100, y: 100, w: 620, h: 476}}
        probe.UpdateQuotaPopover(1, 3500, 200, 200)
        Check(checks, probe.popHover = 0 && probe.popMotion && probe.popMotion.to = 0,
            "Settings pointer ownership dismisses an overlapping popover")
    } finally {
        cache.Dispose()
        surface.Dispose()
        hidden.Destroy()
    }
}

TestIconBreath(checks) {
    for ib in [EvalIconBreath(1800, 1, false, true), EvalIconBreath(-1, 1, true, true),
        EvalIconBreath(1800, 1, true, true, 0, 0)] {
        Check(checks, ib.wave = 0 && ib.scaleMul = 1 && !ib.glowAlpha && !ib.rimAlpha && !ib.dotGlowAlpha
            && !ib.underGlowAlpha, "icon breath neutral case " A_Index)
    }
    bounded := true
    Loop 361 {
        sampleMs := (A_Index - 1) * 10
        for active in [false, true] {
            ib := EvalIconBreath(sampleMs, 1, true, active)
            bounded := bounded && ib.wave >= 0 && ib.wave <= 1 && ib.scaleMul >= 1 && ib.scaleMul <= 1.05
        }
    }
    peak := EvalIconBreath(2600, 1, true)
    focused := EvalIconBreath(1300, 1, true, true)
    Check(checks, bounded && EvalIconBreath(0, 1, true).wave = 0 && peak.wave = 1
        && peak.glowAlpha > 0 && peak.rimAlpha > 0 && peak.underGlowAlpha > 0, "icon breath bounded cycle and visible peak")
    Check(checks, focused.scaleMul > peak.scaleMul && focused.glowAlpha > peak.glowAlpha
        && focused.rimAlpha > peak.rimAlpha && focused.dotGlowAlpha > peak.dotGlowAlpha
        && focused.underGlowAlpha > peak.underGlowAlpha, "icon breath active peak")
    Check(checks, EvalIconBreath(0, 2, true).wave > EvalIconBreath(0, 1, true).wave, "icon breath phase stagger")
    damped := EvalIconBreath(2600, 1, true, false, 1)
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
                apps: apps, scale: 2, icons: icons, windows: frame.windows, quotas: quotas, quotaMtime: "", allIcons: Map(),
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

TestDeckMotionTrace(checks) {
    rows := [{label: "5h Window", value: "100%", reset: "Resets 01:00", pct: 100, timePct: 50},
        {label: "7d Window", value: "81%", reset: "Resets 12/23", pct: 81, timePct: 30}]
    layer := {kind: "pair", rows: rows, order: 1, firstSeen: 0}
    quota := {lines: [rows[1], rows[2]]}
    rect := {x: 0, y: 0, w: 420, h: 320}
    probe := {base: AIDock.Prototype, popT: 1, popMotion: 0}
    disp := {hover: 1, contentKey: "quota|trace", layers: [layer], quota: quota, fullRect: rect, scale: 1}
    probe.UpdateQuotaDeckState(disp, 1000, -1, -1)
    probe.UpdateQuotaDeckState(disp, 3000, -1, -1)
    layout := ComputeQuotaDeckLayout({rect: rect, full: rect, scale: 1, quota: quota, deck: disp.deck})
    item := layout.items[1], arcR := item.coreR - 8.5
    rad := 300 * 0.017453292519943295
    hitX := item.cx + arcR * Cos(rad), hitY := item.cy + arcR * Sin(rad)
    now := 3000
    Loop 80 {
        now += 16
        probe.UpdateQuotaDeckState(disp, now, hitX, hitY)
    }
    risen := probe.petalLifts.Has("1|1") ? probe.petalLifts["1|1"].val : 0.0
    Check(checks, probe.deckHoverLayer = 1 && probe.deckPetal = 1 && risen > 0.9,
        "Hovered petal rises to its full lift")
    frames := 0, last := risen, peak := risen, maxStep := 0.0
    Loop 80 {
        now += 16
        probe.UpdateQuotaDeckState(disp, now, item.cx, item.cy)
        cur := probe.petalLifts.Has("1|1") ? probe.petalLifts["1|1"].val : 0.0
        peak := Max(peak, cur)
        maxStep := Max(maxStep, Abs(last - cur))
        if cur <= 0.0 && frames = 0
            frames := A_Index
        last := cur
    }
    Check(checks, frames >= 12 && peak < risen + 0.08 && maxStep < 0.35,
        "Leaving the petal retracts it over " frames " frames instead of snapping back")
    Check(checks, !probe.petalLifts.Has("1|1"), "A settled petal releases its animation state")

    twoLayers := [layer, {kind: "pair", rows: rows, order: 2, firstSeen: 0}]
    probe2 := {base: AIDock.Prototype, popT: 1, popMotion: 0}
    disp2 := {hover: 1, contentKey: "quota|trace2", layers: twoLayers, quota: quota, fullRect: rect, scale: 1}
    probe2.UpdateQuotaDeckState(disp2, 1000, -1, -1)
    probe2.UpdateQuotaDeckState(disp2, 3000, -1, -1)
    layout2 := ComputeQuotaDeckLayout({rect: rect, full: rect, scale: 1, quota: quota, deck: disp2.deck})
    pill1 := layout2.items[1].pill, pill2 := layout2.items[2].pill
    now := 3000
    Loop 11 {
        now += 16
        probe2.UpdateQuotaDeckState(disp2, now, pill1.x + 4, pill1.y + 9)
    }
    moveAt := now + 16
    probe2.UpdateQuotaDeckState(disp2, moveAt, pill2.x + 4, pill2.y + 9)
    probe2.UpdateQuotaDeckState(disp2, moveAt + 78, pill2.x + 4, pill2.y + 9)
    p0 := probe2.deckValues[1]
    probe2.UpdateQuotaDeckState(disp2, moveAt + 94, pill2.x + 4, pill2.y + 9)
    p1 := probe2.deckValues[1]
    probe2.UpdateQuotaDeckState(disp2, moveAt + 110, pill2.x + 4, pill2.y + 9)
    p2 := probe2.deckValues[1]
    probe2.UpdateQuotaDeckState(disp2, moveAt + 126, pill2.x + 4, pill2.y + 9)
    p3 := probe2.deckValues[1]
    Check(checks, probe2.deckHoverLayer = 2 && p1 - p0 > 0 && p3 - p2 > 0,
        "A reversed layer keeps its momentum instead of restarting from rest")

    ; A pointer parked on the ring keeps its layer once the ring glides away underneath it.
    probe3 := {base: AIDock.Prototype, popT: 1, popMotion: 0}
    disp3 := {hover: 1, contentKey: "quota|trace3", layers: twoLayers, quota: quota, fullRect: rect, scale: 1}
    probe3.UpdateQuotaDeckState(disp3, 1000, -1, -1)
    probe3.UpdateQuotaDeckState(disp3, 3000, -1, -1)
    layout3 := ComputeQuotaDeckLayout({rect: rect, full: rect, scale: 1, quota: quota, deck: disp3.deck})
    arcX := layout3.items[1].restCx, arcY := layout3.items[1].restCy - (layout3.items[1].rRest - 8.5)
    now := 3000
    Loop 30 {
        now += 16
        probe3.UpdateQuotaDeckState(disp3, now, arcX, arcY)
    }
    committed := probe3.deckHoverLayer = 1 && probe3.deckValues[1] > 0.5
    held := committed
    Loop 40 {
        now += 16
        probe3.UpdateQuotaDeckState(disp3, now, arcX, arcY)
        held := held && probe3.deckHoverLayer = 1
    }
    Check(checks, committed && held && probe3.deckValues[1] > 0.99,
        "An extracted layer keeps its hover while the pointer stays where the ring was")

    ; Touching a petal while the layer is still small has to grow the layer first, then lift the petal.
    probe4 := {base: AIDock.Prototype, popT: 1, popMotion: 0}
    disp4 := {hover: 1, contentKey: "quota|trace4", layers: [layer], quota: quota, fullRect: rect, scale: 1}
    probe4.UpdateQuotaDeckState(disp4, 1000, -1, -1)
    probe4.UpdateQuotaDeckState(disp4, 3000, -1, -1)
    layout4 := ComputeQuotaDeckLayout({rect: rect, full: rect, scale: 1, quota: quota, deck: disp4.deck})
    item4 := layout4.items[1], arcR4 := item4.coreR - 8.5
    rad4 := 300 * 0.017453292519943295
    hitX4 := item4.cx + arcR4 * Cos(rad4), hitY4 := item4.cy + arcR4 * Sin(rad4)
    now := 3000
    liftStart := 0, layerAtLiftStart := 0.0
    Loop 80 {
        now += 16
        probe4.UpdateQuotaDeckState(disp4, now, hitX4, hitY4)
        cur := probe4.petalLifts.Has("1|1") ? probe4.petalLifts["1|1"].val : 0.0
        if liftStart = 0 && cur > 0.02 {
            liftStart := A_Index
            layerAtLiftStart := probe4.deckValues[1]
        }
    }
    Check(checks, liftStart > 0 && layerAtLiftStart >= 0.98,
        "The petal waits for its layer to grow first (layer at " Round(layerAtLiftStart * 100) " percent)")

    ; Once the layer is grown, moving to another petal must answer at once, without waiting again.
    layoutAfter := ComputeQuotaDeckLayout({rect: rect, full: rect, scale: 1, quota: quota, deck: disp4.deck})
    itemAfter := layoutAfter.items[1], arcRAfter := itemAfter.coreR - 8.5
    radB := 30 * 0.017453292519943295
    hitBX := itemAfter.cx + arcRAfter * Cos(radB), hitBY := itemAfter.cy + arcRAfter * Sin(radB)
    now += 16
    probe4.UpdateQuotaDeckState(disp4, now, hitBX, hitBY)
    quick := 0, started := 0
    if probe4.petalLifts.Has("1|2") {
        if probe4.petalLifts["1|2"].val > 0.02
            started := 1
        if probe4.petalLifts["1|2"].val > 0.5
            quick := 1
    }
    Loop 20 {
        now += 16
        probe4.UpdateQuotaDeckState(disp4, now, hitBX, hitBY)
        if probe4.petalLifts.Has("1|2") {
            if started = 0 && probe4.petalLifts["1|2"].val > 0.02
                started := A_Index + 1
            if quick = 0 && probe4.petalLifts["1|2"].val > 0.5
                quick := A_Index + 1
        }
    }
    Check(checks, started > 0 && started <= 2 && quick > 0 && quick <= 8,
        "A petal on a grown layer starts within " started " frames and reaches half lift in " quick)

    ; Moving the pointer away has to let go, otherwise the petal would stick to a pointer that left.
    now += 16
    probe4.UpdateQuotaDeckState(disp4, now, itemAfter.cx, itemAfter.cy)
    released := probe4.deckPetal = 0
    Loop 40 {
        now += 16
        probe4.UpdateQuotaDeckState(disp4, now, itemAfter.cx, itemAfter.cy)
        released := released && probe4.deckPetal = 0
    }
    Check(checks, released && !probe4.petalLifts.Has("1|2"),
        "A petal lets go once the pointer leaves the ring")
}

Check(checks, passed, label) {
    FileAppend((passed ? "PASS " : "FAIL ") label " `n", "*")
    if !passed
        checks.failures += 1
}
