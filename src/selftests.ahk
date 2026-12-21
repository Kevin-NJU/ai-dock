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
    RunQuotaExtrasChecks(checks)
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
    ; The first blend of a tube bitmap through GDI sets up GDI resources that stay for the life
    ; of the process, so it runs before the handle baseline of the checks below is taken.
    TestTubePlainDraw(checks)
    TestFrameWait(checks)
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
        Check(checks, rect.x = (upper ? 10 : wa.r - 326) && rect.y = (upper ? 10 : wa.b - 54)
            && rect.w = 316 && rect.h = 44, "quota popover clamp " edge)
        rect := ComputePopoverRect(edge, d, card, wa, 1, 0, 164, 40)
        Check(checks, rect.x = (upper ? 10 : wa.r - 174) && rect.y = (upper ? 10 : wa.b - 50)
            && rect.w = 164 && rect.h = 40, "compact popover clamp " edge)
    }
    dock2 := ComputeDockedRect("top", true, wa, 1, apps.Length)
    card2 := DockCardRect(dock2.vertical, 1, 1)
    free := ComputePopoverRect("top", dock2, card2, wa, 1, 2, 316, 44)
    avoid := {x: free.x - 20, y: free.y - 10, w: free.w + 40, h: free.h + 20}
    moved := ComputePopoverRect("top", dock2, card2, wa, 1, 2, 316, 66, avoid)
    Check(checks, (moved.x >= avoid.x + avoid.w || moved.x + moved.w <= avoid.x
            || moved.y >= avoid.y + avoid.h || moved.y + moved.h <= avoid.y)
        && moved.w = 316 && moved.h = 66, "popover steps aside for an open window")
    tight := {l: 0, t: 0, r: 700, b: 500}
    dock3 := ComputeDockedRect("top", true, tight, 1, apps.Length)
    card3 := DockCardRect(dock3.vertical, 1, 1)
    huge := {x: 0, y: 0, w: 700, h: 500}
    crammed := ComputePopoverRect("top", dock3, card3, tight, 1, 2, 316, 66, huge)
    plain := ComputePopoverRect("top", dock3, card3, tight, 1, 2, 316, 66)
    Cover(r) => Max(0, Min(r.x + r.w, huge.x + huge.w) - Max(r.x, huge.x))
        * Max(0, Min(r.y + r.h, huge.y + huge.h) - Max(r.y, huge.y))
    Check(checks, crammed.x >= tight.l && crammed.x + crammed.w <= tight.r
        && crammed.y >= tight.t && crammed.y + crammed.h <= tight.b
        && Cover(crammed) <= Cover(plain), "popover covers the least of a window that leaves no free side")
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
    TestQuotaDeck(checks)
    TestPopoverUnfoldContinuity(checks)
    TestMagnificationGlass(checks, apps, wa, quotas, process)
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
    TestBackdrop(checks, process)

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
    ; The tube cache keeps one DIB per bitmap size for the life of the process.
    DeckTubeBitmaps.ReleaseAll()
    gdiAfter := DllCall("GetGuiResources", "Ptr", process, "UInt", 0, "UInt")
    ; GDI keeps one object from the first blend of a tube bitmap into a presented surface; it is
    ; set up once and does not grow with the number of frames.
    Check(checks, gdiAfter <= gdiBefore + 1, "off-screen frames release all GDI handles before=" gdiBefore " after=" gdiAfter)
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
        ["ok", "ok", "In sync", 0xFF34D399], ["unknown", "offline", "Offline", 0xFFCDD6E0]] {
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
                snap.full := snap.rect := pop, snap.glowMs := 800, snap.glowStrength := 1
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
                    Check(checks, TestPixelArgb(liquid, Round(r.w * 0.25), Round(r.h / 2)) != TestPixelArgb(sculpted, Round(r.w * 0.25), Round(r.h / 2))
                        && TestPixelArgb(sculpted, x, 1) = TestPixelArgb(lit, x, 1), "Memory island depth without glow " edge " " data.ok)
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
        {label: "5h Window", pct: 100, value: "100%", reset: "Resets 12/17 03:43", timePct: 100, window: "5h", source: "codex"},
        {label: "7d Window", pct: 100, value: "100%", reset: "Resets 12/23 22:43", timePct: 100, window: "weekly", source: "codex"}]}
    wallet := {ok: true, stale: false, balance: 281.99982021, unit: "USD", updatedAt: "10:30"}
    empty := {ok: false, stale: false, balance: "", unit: "USD", updatedAt: ""}
    Check(checks, TangmaoSignature(wallet) != TangmaoSignature(empty), "TANGMAO balance signature")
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
    rect := {x: 0, y: 0, w: QuotaDeckWidth(1, true), h: QuotaDeckHeight(1) + 2 * QuotaDeckPadPx()}
    base := {rect: rect, full: rect, scale: 1, quota: q, name: "Codex", activeStatus: "active",
        surfaceDepth: 1, route: "openai", routeUi: true,
        tangmao: wallet, nowMs: 1800, routeMix: 0.0,
        routeBtn: {sel: [1.0, 0.0], press: [0.0, 0.0], hot: [0.0, 0.0]}}
    layers := OrderQuotaLayers("Codex", QuotaLayerDefinitions("Codex", q), {orders: Map(), maxSeq: 0}, A_Now)
    base.deck := {layers: layers, values: [1.0], reveal: 1.0, hover: 1, petal: 1, petalT: 1.0,
        lifts: Map("1|1", 1.0), calloutKey: "1|1"}
    layout := ComputeQuotaDeckLayout(base), item := layout.items[1]
    box := QuotaCalloutBox(0, base, layout, item, 1)
    Check(checks, IsObject(box) && box.toggleH > 0 && box.h > box.labelH + box.valueH + box.resetH
        && !RouteTrackRect(base, layout) && !RouteButtonRects(base).Length,
        "Codex petal callout leaves room for the route switch")
    layout.calloutBox := box
    buttons := RouteButtonRects(base, layout)
    track := RouteTrackRect(base, layout)
    Check(checks, buttons.Length = 2 && buttons[1].y = buttons[2].y && buttons[1].h = buttons[2].h
        && buttons[1].w = buttons[2].w && buttons[2].x >= buttons[1].x + buttons[1].w
        && buttons[1].y >= track.y && buttons[1].y + buttons[1].h <= track.y + track.h
        && track.y >= box.y + box.labelH + box.valueH + box.resetH && track.y + track.h <= box.y + box.h
        && track.x >= box.x && track.x + track.w <= box.x + box.w
        && RouteButtonHitTest(base, buttons[1].x + 5, buttons[1].y + 5, layout) = 1
        && RouteButtonHitTest(base, buttons[2].x + 5, buttons[2].y + 5, layout) = 2
        && RouteButtonHitTest(base, buttons[1].x - 3, buttons[1].y - 3, layout) = 0
        && !RouteButtonHitTest({rect: rect, full: rect, scale: 1, quota: q}, buttons[1].x + 5, buttons[1].y + 5, layout),
        "Route buttons share one even track inside the callout and hit-test")
    uiProbe := {base: AIDock.Prototype, settings: DefaultSettings("top")}
    uiDisp := {rect: rect, fullRect: rect, edge: "top", scale: 1, quota: q, routeUi: true, deck: base.deck}
    uiFrame := uiProbe.RouteUiFrame(uiDisp)
    uiLayout := uiProbe.RouteUiLayout(uiFrame)
    Check(checks, uiLayout.HasOwnProp("calloutBox") && uiLayout.calloutBox.h = box.h
        && RouteButtonRects(uiFrame, uiLayout).Length = 2, "Route switch layout follows the lifted callout")
    reach := item.coreR - Round(8.5 * base.scale)
    hit := QuotaDeckHitDetail(uiFrame, item.cx + reach / 2, item.cy - reach * Sqrt(3) / 2)
    Check(checks, hit.index = 1 && hit.petal = 1, "Routed petal hover uses the painted left-column ring center")
    uiDisp.deck := base.deck.Clone(), uiDisp.deck.lifts := Map("1|1", 0.4)
    Check(checks, !uiProbe.RouteUiLayout(uiProbe.RouteUiFrame(uiDisp)).HasOwnProp("calloutBox"),
        "Route switch waits until the callout is readable")
    uiPoint := uiProbe.RouteUiPoint(uiDisp, rect, rect.x + 120, rect.y + 60)
    Check(checks, uiPoint.x = 120 && uiPoint.y = 60, "Route switch point is card-local at rest")
    uiAnim := ComputePopoverAnimatedRect("top", rect, 1, 0.996)
    uiPoint := uiProbe.RouteUiPoint(uiDisp, uiAnim, uiAnim.x + uiAnim.w / 2, uiAnim.y + uiAnim.h / 2)
    Check(checks, Abs(uiPoint.x - rect.w / 2) < 0.01 && Abs(uiPoint.y - rect.h / 2) < 0.01,
        "Route switch point follows the unfolding transform")
    uiDisp.deck.lifts := Map("1|1", 1.0)
    uiButtons := RouteButtonRects(uiProbe.RouteUiFrame(uiDisp), uiProbe.RouteUiLayout(uiProbe.RouteUiFrame(uiDisp)))
    Check(checks, RouteButtonHitTest(uiFrame, uiButtons[1].x + 5, uiButtons[1].y + 5,
        uiProbe.RouteUiLayout(uiProbe.RouteUiFrame(uiDisp))) = 1, "Route switch hit-tests once the callout is readable")
    uiProbe.popGui := {Hwnd: 1}, uiProbe.popVisible := true, uiProbe.popDisplay := uiDisp, uiProbe.popMotion := 0, uiProbe.popT := 1
    uiProbe.DefineProp("SetCodexRoute", {Call: (self, route) => self.clickedRoute := route})
    uiDisp.edge := "top"
    canvas := PopoverWindowRect(uiDisp.edge, uiDisp.fullRect, uiDisp.scale)
    ClickRoute(x, y) => uiProbe.OnDockClick(0,
        Round(y + rect.y - canvas.y) << 16 | Round(x + rect.x - canvas.x), 0x201, 1)
    routeLayout := uiProbe.RouteUiLayout(uiProbe.RouteUiFrame(uiDisp))
    routeInk := RenderToCachedBitmap(rect.w, rect.h, PaintRouteButtons.Bind(base, , routeLayout))
    try {
        left := uiButtons[1], right := uiButtons[2], gapX := Ceil(left.x + left.w)
        y := Round(left.y + 3), dx := 6
        ClickRoute(left.x + dx, y)
        firstRoute := uiProbe.clickedRoute
        ClickRoute(gapX, y)
        gapRoute := uiProbe.clickedRoute
        ClickRoute(right.x + dx, y)
        Check(checks, firstRoute = "openai" && gapRoute = firstRoute && uiProbe.clickedRoute = "tangmao"
            && RouteButtonHitTest(uiFrame, gapX, y, routeLayout) = 0
            && TestPixelAlpha(routeInk, left.x + dx, y) > TestPixelAlpha(routeInk, gapX, y)
            && TestPixelAlpha(routeInk, right.x + dx, y) = TestPixelAlpha(routeInk, gapX, y)
            && GlassTextWidth(0, CodexRouteLabel("tangmao"), 10, 1) <= right.w,
            "Painted route segments select OpenAI and TANGMAO; the track gap has no action")
    } finally DisposeCachedBitmap(&routeInk)

    ; A stacked card has no three-line slot. The centre already reads "5H 88%".
    pair5h := q.lines[1].Clone(), pair5h.pct := 88, pair5h.value := "88%"
    cardOk := true, cardMiss := ""
    for cardCount in [1, 2, 3] {
        cardLayers := []
        Loop cardCount
            cardLayers.Push({kind: "pair", label: "Layer" A_Index, order: A_Index, rows: [pair5h, q.lines[2]]})
        for cardRoute in (cardCount = 1 ? [false, true] : [false]) {
            for cardScale in [1, 1.5] {
                cardRect := {x: 0, y: 0, w: Round(QuotaDeckWidth(cardCount, cardRoute) * cardScale),
                    h: Round((QuotaDeckHeight(cardCount) + 2 * QuotaDeckPadPx()) * cardScale)}
                for cardExtract in [0.0, 1.0] {
                    cardValues := []
                    Loop cardCount
                        cardValues.Push(A_Index = 1 ? cardExtract : 0.0)
                    cardDeck := {layers: cardLayers, values: cardValues, reveal: 1.0, hover: 1, petal: 1,
                        petalT: 1.0, lifts: Map("1|1", 1.0, "1|2", 1.0), calloutKey: "1|1"}
                    cardFrame := {rect: cardRect, full: cardRect, scale: cardScale, quota: q, deck: cardDeck,
                        route: "openai", routeUi: cardRoute}
                    cardLayout := ComputeQuotaDeckLayout(cardFrame)
                    if cardCount = 1 {
                        ring := cardLayout.items[1]
                        column := cardLayout.routeColumn
                        if column {
                            leftInset := 2 * ring.cx - column.x + Round(QuotaRouteGap() * cardScale)
                            rightInset := cardRect.w - column.x - column.w
                            symmetric := leftInset = rightInset && leftInset = Round(QuotaRouteInset() * cardScale)
                                && ring.cx + ring.r < column.x
                        } else
                            symmetric := ring.cx * 2 = cardRect.w
                        Check(checks, symmetric, "Single ring symmetric insets " (cardRoute ? "route" : "plain")
                            " @" cardScale "x, extraction " cardExtract)
                    }
                    for cardPetal in [1, 2] {
                        cardBox := QuotaCalloutBox(0, cardFrame, cardLayout, cardLayout.items[1], cardPetal)
                        cardTag := cardCount "L" (cardRoute ? "R" : "") "@" cardScale "x" (cardExtract ? "+" : "-") "p" cardPetal " "
                        if cardCount > 1 {
                            if IsObject(cardBox)
                                cardOk := false, cardMiss .= cardTag "(duplicate) "
                        } else if !IsObject(cardBox) || cardBox.compact
                            cardOk := false, cardMiss .= cardTag
                        else if cardRoute && (!cardBox.toggleH || cardBox.x != column.x || cardBox.w != column.w)
                            cardOk := false, cardMiss .= cardTag "(route column mismatch) "
                    }
                }
            }
        }
    }
    Check(checks, cardOk, "Full details fit a single card and stacked rings omit duplicate 5H 88% callouts " cardMiss)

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
    openai := tangmao := restA := restB := staleA := staleB := 0
    try {
        openai := RenderToCachedBitmap(rect.w, rect.h, PaintQuotaPopover.Bind(base))
        routed := base.Clone(), routed.route := "tangmao", routed.routeMix := 1.0
        routed.routeBtn := {sel: [0.0, 1.0], press: [0.0, 0.0], hot: [0.0, 0.0]}
        tangmao := RenderToCachedBitmap(rect.w, rect.h, PaintQuotaPopover.Bind(routed))
        balance := TangmaoBalanceRect(routed, layout)
        Check(checks, balance && !TangmaoBalanceRect(base, layout) && balance.x = box.x
            && balance.y = box.y + box.h + 8 && balance.x + balance.w <= layout.area.x + layout.area.w,
            "TANGMAO balance aligns under Updated and OpenAI has no balance row")
        buttonsDiff := DiffCount(openai, tangmao, box.x, track.y - 2, box.x + box.w, track.y + track.h + 2, 2, 2)
        ; The popover has no title: the band above the stage is plain glass, so a row of it is
        ; one colour across its width apart from the rounded corners.
        headerInk := 0, yHeader := 8
        rowColour := TestPixelArgb(openai, rect.w // 2, yHeader)
        x := 40
        while x < rect.w - 40 {
            headerInk += (TestPixelArgb(openai, x, yHeader) != rowColour) ? 1 : 0
            x += 1
        }
        ; The balance stays in the right column when the petal callout is closed.
        rest := base.Clone(), rest.badge := "CX"
        rest.deck := {layers: layers, values: [0.0], reveal: 1.0, hover: 0, lifts: Map(), calloutKey: ""}
        restA := RenderToCachedBitmap(rect.w, rect.h, PaintQuotaPopover.Bind(rest))
        rest.route := "tangmao", rest.routeMix := 1.0
        rest.routeBtn := {sel: [0.0, 1.0], press: [0.0, 0.0], hot: [0.0, 0.0]}
        restB := RenderToCachedBitmap(rect.w, rect.h, PaintQuotaPopover.Bind(rest))
        restItem := ComputeQuotaDeckLayout(rest).items[1], icon := QuotaDeckIconGeometry(rest, restItem)
        centreDiff := DiffCount(restA, restB, Round(icon.cx - 32), Round(icon.cy + icon.size / 2),
            Round(icon.cx + 32), Round(icon.cy + icon.size / 2) + 12, 1, 1)
        balanceDiff := DiffCount(restA, restB, balance.x, balance.y, balance.x + balance.w - 1,
            balance.y + balance.h - 1, 1, 1)
        ; A stale sample dims the ring and marks it with a dot instead of a text label.
        stale := rest.Clone(), stale.quota := q.Clone(), stale.quota.stale := true
        staleA := RenderToCachedBitmap(rect.w, rect.h, PaintQuotaPopover.Bind(stale))
        staleB := RenderToCachedBitmap(rect.w, rect.h, PaintQuotaPopover.Bind(rest))
        dotOffset := Round((restItem.r + 5) * 0.7071), dotX := Round(restItem.cx) + dotOffset, dotY := Round(restItem.cy) - dotOffset
        dotDiff := (TestPixelArgb(staleA, dotX, dotY) != TestPixelArgb(staleB, dotX, dotY)) ? 1 : 0
        ringDiff := DiffCount(staleA, staleB, Round(restItem.cx - restItem.r), Round(restItem.cy - 4),
            Round(restItem.cx + restItem.r), Round(restItem.cy + 4), 4, 1)
        Check(checks, buttonsDiff >= 20 && headerInk = 0 && centreDiff = 0 && balanceDiff > 20 && dotDiff && ringDiff > 10,
            "Route switch follows the hovered petal, balance stays off the ring (buttons " buttonsDiff
            " header " headerInk " centre " centreDiff " balance " balanceDiff " dot " dotDiff " ring " ringDiff ")")
    } finally {
        DisposeCachedBitmap(&openai)
        DisposeCachedBitmap(&tangmao)
        DisposeCachedBitmap(&restA)
        DisposeCachedBitmap(&restB)
        DisposeCachedBitmap(&staleA)
        DisposeCachedBitmap(&staleB)
    }
}

TestQuotaDeck(checks) {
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

    agRect := {x: 0, y: 0, w: 440, h: QuotaDeckHeight(2) + 2 * QuotaDeckPadPx()}
    restFrame := {rect: agRect, full: agRect, scale: 1, quota: qAg,
        deck: {layers: agLayers, values: [0.0, 0.0], reveal: 1.0, hover: 0}, badge: "AG"}
    layout := ComputeQuotaDeckLayout(restFrame)
    Flat(xf) => xf.m11 = 1 && xf.m12 = 0 && xf.m21 = 0 && xf.m22 = 1
    first := layout.items[1], second := layout.items[2]
    aligned := layout.items.Length = agLayers.Length
    for i, item in layout.items
        aligned := aligned && item.index = i && item.layer = agLayers[i] && item.hasIcon = (i = 1)
            && item.rRest = 54 && Abs(item.coreR - item.rRest * (1.0 - Min(0.12, (i - 1) * 0.032))) < 0.000001
            && Flat(item.xf) && item.cx = first.cx + layout.splitStepX * (i - 1)
            && item.cy = layout.area.y + 112 && item.restCy = layout.baseY
    Check(checks, layout.area.h = 256 && layout.baseY = layout.area.y + 112
        && Abs((first.cx + second.cx) / 2 - (layout.area.x + layout.area.w / 2)) <= 1 && second.r < first.r,
        "Resting stack is horizontally centered with front-to-back depth scaling")
    Check(checks, aligned, "One flat disc per source shares the horizontal centerline with the icon inside the first ring")
    iconInner := 60 - Round(8.5) - DeckTubeWidth(DeckStroke(0, 1), 1) / 2 - 0.45
    iconMark := QuotaDeckIconGeometry(restFrame, first)
    Check(checks, iconMark && Abs(iconMark.size - 0.59 * iconInner * Sqrt(2.0)) < 0.001,
        "Multi-layer centre icon fills the flat ring it sits in")
    Check(checks, layout.track.h = 24 && layout.track.y - (layout.area.y + layout.stageH) = 8
        && first.pill.y = layout.track.y + 2 && first.pill.h = 20 && first.pill.w = 101
        && first.pill.x + first.pill.w < second.pill.x && second.pill.x + second.pill.w <= layout.area.x + layout.area.w
        && QuotaDeckHitDetail(restFrame, second.pill.x + 4, second.pill.y + 9).tab = 2
        && !QuotaDeckHitTest(restFrame, first.pill.x + first.pill.w, first.pill.y + 9),
        "Bottom source segments share the painted track, with no hit in the gap")
    selectedFrame := restFrame.Clone()
    selectedFrame.deck := {layers: agLayers, values: [1.0, 0.0], reveal: 1.0, hover: 1}
    selectedLayout := ComputeQuotaDeckLayout(selectedFrame), selected := selectedLayout.items[1]
    Check(checks, selectedLayout.maxT = 1 && selected.restCx = selectedLayout.splitBaseX
        && selected.restCy = selectedLayout.baseY && selected.cx = selectedLayout.targetCx
        && selected.cy = selectedLayout.baseY && selectedLayout.targetCy = selectedLayout.baseY
        && selectedLayout.items[2].cx = selected.restCx + selectedLayout.splitStepX
        && selectedLayout.items[2].cy = selectedLayout.baseY,
        "Selecting a source grows it in place and leaves the other one where it was")
    Check(checks, Abs(selected.r - 79 - DeckOuterBand(1, 1)) < 0.000001 && Flat(selected.xf)
        && Flat(selectedLayout.items[2].xf) && !selectedLayout.items[2].HasOwnProp("yaw")
        && !selectedLayout.items[2].HasOwnProp("pitch") && !selectedLayout.HasOwnProp("tiltT")
        && QuotaDeckHitTest(selectedFrame, selected.cx, selected.cy) = 1
        && QuotaDeckHitTest(selectedFrame, first.cx, first.cy) = 1
        && QuotaDeckHitTest(selectedFrame, selectedLayout.items[2].cx, selectedLayout.items[2].cy) = 2
        && QuotaDeckHitTest(selectedFrame, selectedLayout.items[2].cx + 30, second.cy) = 2
        && QuotaDeckHitTest(selectedFrame, layout.area.x + 4, selectedLayout.baseY) = 0,
        "The grown source stays selectable in place and the stage edge stays empty")
    parkedX := first.restCx + 23, parkedY := first.restCy
    locked := true
    Loop 101 {
        selectedFrame.deck.values[1] := (A_Index - 1) / 100.0
        locked := locked && QuotaDeckHitTest(selectedFrame, parkedX, parkedY) = 1
    }
    Check(checks, locked && QuotaDeckHitTest(restFrame, second.restCx, second.restCy) = 2
        && QuotaDeckHitTest(restFrame, first.restCx + first.r + 6, second.restCy) = 0,
        "Exposed resting hit targets remain locked through extraction")

    qSweepQuota := qAg
    qRect := agRect
    qFrame := {rect: qRect, full: qRect, scale: 1, quota: qSweepQuota,
        deck: {layers: agLayers, values: [0.0, 0.0], reveal: 1.0, hover: 0}, badge: "AG"}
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
    switchProbe.UpdateQuotaDeckState(switchDisp, 1000, -1, -1)
    switchProbe.UpdateQuotaDeckState(switchDisp, 1400, firstX, firstY)
    switchProbe.UpdateQuotaDeckState(switchDisp, 1534, firstX, firstY)
    switchProbe.UpdateQuotaDeckState(switchDisp, 1535, firstX, firstY)
    Check(checks, switchProbe.deckHoverLayer = 1 && switchProbe.deckCommitX = firstX
        && switchProbe.deckCommitY = firstY && Abs(secondX - firstX) > 5,
        "Three-layer hover records its stationary commit point")
    switchProbe.UpdateQuotaDeckState(switchDisp, 1600, secondX, secondY)
    switchProbe.UpdateQuotaDeckState(switchDisp, 1709, secondX, secondY)
    Check(checks, switchProbe.deckHoverLayer = 1, "Three-layer pointer movement holds the prior layer through 109 ms")
    switchProbe.UpdateQuotaDeckState(switchDisp, 1710, secondX, secondY)
    Check(checks, switchProbe.deckHoverLayer = 2 && switchProbe.deckCommitX = secondX
        && switchProbe.deckCommitY = secondY, "Three-layer pill switch commits after 110 ms")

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
    emptyX := layout.area.x + 4, emptyY := layout.baseY
    probe.UpdateQuotaDeckState(disp, 2083, emptyX, emptyY)
    probe.UpdateQuotaDeckState(disp, 2089, emptyX, emptyY)
    hovered := restFrame.Clone(), hovered.deck := disp.deck
    Check(checks, !probe.deckHoverLayer && !disp.deck.HasOwnProp("tiltT")
        && Flat(ComputeQuotaDeckLayout(hovered).items[1].xf),
        "Hovering the empty stage leaves the stack flat")
    for tick in [2090, 2170] {
        probe.UpdateQuotaDeckState(disp, tick, parkedX, parkedY)
        Check(checks, !probe.deckHoverLayer && !disp.deck.hover && !probe.deckValues[1]
            && probe.deckPendingLayer = 1 && probe.deckActive, "Brief hover stays pending at " tick " ms")
    }
    probe.UpdateQuotaDeckState(disp, 2180, emptyX, emptyY)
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

    TestQuotaDeckCache(checks, qAg, agLayers, layout)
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
        probe.UpdateQuotaPopover(1, 1472, rect.x + p.x + 5, rect.y + p.y + 9)
        live := ComputeQuotaDeckLayout({rect: {x: 0, y: 0, w: rect.w, h: rect.h}, full: {x: 0, y: 0, w: rect.w, h: rect.h},
            scale: 1, deck: snapshot.deck, quota: q}).items[1]
        angle := 285 * 0.017453292519943295, arcR := live.coreR - Round(8.5)
        px := Round(live.cx + arcR * Cos(angle)), py := Round(live.cy + arcR * Sin(angle))
        canvas := PopoverWindowRect("top", rect, 1)
        Check(checks, cache.renders = 1 && probe.popCacheKey = key && probe.popDisplay = snapshot
            && probe.deckActive && !surface.lastBmp && TestPixelArgb(cache.image, icon.cx, icon.cy) = staticPixel
            && TestPixelArgb(surface.image, rect.x - canvas.x + px, rect.y - canvas.y + py) != TestPixelArgb(cache.image, px, py),
            "Moving deck reuses one static render and snapshot")
        probe.UpdateQuotaPopover(1, 1544, rect.x + p.x + 5, rect.y + p.y + 9)
        Check(checks, probe.lastDeckPaintAt = 1544, "Deck paints every frame instead of gating on 14 ms")
        Loop 80
            probe.UpdateQuotaPopover(1, 1544 + A_Index * 18, rect.x + p.x + 5, rect.y + p.y + 9)
        Check(checks, !probe.deckActive && probe.deckValues[2] = 1 && probe.lastDeckPaintAt < 2984
            && cache.renders = 1 && !DllCall("IsWindowVisible", "Ptr", hidden.Hwnd),
            "Settled deck skips idle paints on a hidden surface (active " probe.deckActive " v2 " probe.deckValues[2]
            " paintAt " probe.lastDeckPaintAt " renders " cache.renders " vis " DllCall("IsWindowVisible", "Ptr", hidden.Hwnd) ")")
        previousDisplay := probe.popDisplay, previousSnapshotKey := previousDisplay.snapshotKey
        previousStructKey := previousDisplay.deckStructKey, previousDeckKey := probe.deckKey
        previousHover := probe.deckHoverLayer, previousValues := probe.deckValues
        previousEntrance := probe.deckEntranceStarted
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
            && probe.deckValues[1] = 0 && probe.deckValues[2] = 1
            && previousEntrance && probe.deckEntranceStarted && probe.popDisplay.deck.layers = updatedLayers
            && probe.popDisplay.deck.layers[1].rows[1].pct = 64 && cache.renders = 2
            && previousPaint < 3002 && probe.lastDeckPaintAt = 3002,
            "Quota percentage reload repaints in place without resetting active deck motion")
        cur := ComputePopoverAnimatedRect("top", rect, 1, 0.75)
        marker := (g) => GlassShape(g, rect.w / 2 - 4, rect.h / 2 - 4, 8, 8, 0, 0xFFFF00CC)
        surface.PresentUnfolding(cache, cur, rect, 1, 0.75, 13, 1.5, hidden.Hwnd, 1, marker)
        Check(checks, TestPixelArgb(surface.image, cur.w // 2, cur.h // 2) = 0xFFFF00CC,
            "Unfolding scales and centres the overlay with the frame")
        ; The settled card sits below the top edge of its fixed window rectangle, so the overlay
        ; has to move with it.
        canvas := PopoverWindowRect("top", rect, 1)
        fullLocal := {x: rect.x - canvas.x, y: rect.y - canvas.y, w: rect.w, h: rect.h}
        surface.PresentUnfolding(cache, fullLocal, fullLocal, 1, 1, 13, 1.5, hidden.Hwnd, 1, marker, canvas)
        Check(checks, fullLocal.y > 0
            && TestPixelArgb(surface.image, Round(fullLocal.x + rect.w / 2), Round(fullLocal.y + rect.h / 2)) = 0xFFFF00CC
            && TestPixelArgb(surface.image, rect.w // 2, rect.h // 2) != 0xFFFF00CC,
            "The settled overlay follows the card inside the fixed window rectangle")
        for direction in [1, 0] {
            probe.popMotion := {from: 0.75, to: direction, start: 3100}
            probe.popHover := direction
            probe.UpdateQuotaPopover(direction, 3100, 0, 0)
            ; The popover window keeps one rectangle for the whole motion; the frame is drawn inside it.
            canvas := PopoverWindowRect("top", rect, 1)
            xf := UnfoldContentTransform(cur, rect)
            px := cur.x - canvas.x + Round(xf.dx + icon.cx * xf.cs)
            py := cur.y - canvas.y + Round(xf.dy + icon.cy * xf.cs)
            Check(checks, cache.renders = 2 && surface.lastW = canvas.w && surface.lastH = canvas.h
                && TestPixelAlpha(surface.image, px, py) > 0 && TestPixelArgb(surface.image, px, py) != staticPixel
                && !TestPixelAlpha(surface.image, 0, 0) && !TestPixelAlpha(surface.image, 0, py),
                "Deck respects the rounded shell during " (direction ? "opening" : "closing"))
        }
        ; Another point of the motion, to make sure the content follows the frame inside the window.
        probe.popMotion := {from: 0.3, to: 1, start: 3200}
        probe.UpdateQuotaPopover(1, 3200, 0, 0)
        cur2 := ComputePopoverAnimatedRect("top", rect, 1, 0.3), xf2 := UnfoldContentTransform(cur2, rect)
        px2 := cur2.x - canvas.x + Round(xf2.dx + icon.cx * xf2.cs), py2 := cur2.y - canvas.y + Round(xf2.dy + icon.cy * xf2.cs)
        Check(checks, surface.lastW = canvas.w && surface.lastH = canvas.h && TestPixelAlpha(surface.image, px2, py2) > 0
            && !TestPixelAlpha(surface.image, px2, 0), "Deck at another frame is drawn at its place inside the window")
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
        ; A quota with lines but no layers is not a deck: it shows the plain status card, not an
        ; empty shell.
        Check(checks, rect.w = 440 && rect.h = 304 && compact.w = 164 && compact.h = 40
            && status.w = 164 && status.h = 40, "Deck and status snapshots size independently")
        stale := probe.BackdropStore("pop")
        scene := LayeredSurface()
        try {
            scene.RenderToSelf(status.w, status.h, (g) => Gp("GraphicsClear", "Ptr", g, "UInt", 0xFF697582))
            BackdropCapture(stale, {x: 0, y: 0, w: status.w, h: status.h}, scene.dc)
        } finally scene.Dispose()
        spyGui := {Hwnd: hidden.Hwnd, hides: 0, shows: 0}
        spyGui.DefineProp("Hide", {Call: (self, p*) => (self.hides += 1)})
        spyGui.DefineProp("Show", {Call: (self, p*) => (self.shows += 1)})
        probe.popGui := spyGui, probe.popVisible := true
        probe.DefineProp("EnsureTopmost", {Call: (self, p*) => 0})
        probe.quotas["Antigravity"] := q, probe.quotaMtime := "back-to-deck"
        serial := stale.serial
        probe.UpdateQuotaPopover(1, 3450, 0, 0)
        probe.winRect := probe.winRect.Clone()
        probe.winRect.x += 42
        probe.UpdateQuotaPopover(1, 3600, 0, 0)
        probe.UpdateQuotaPopover(1, 5000, 0, 0)
        Check(checks, spyGui.hides = 0 && spyGui.shows = 0 && probe.popVisible && stale.captured
            && stale.serial = serial && probe.popDisplay.fullRect.w = 440
            && TestPixelAlpha(probe.popCacheBmp, 410, 280) > 200,
            "A shown card keeps its sample and covers the larger panel after its anchor settles")
        probe.apps.Push({name: "Other", badge: ""}), probe.windows.Push(0)
        settledA := probe.popT = 1 && !probe.popMotion && probe.popDisplay.hover = 1
        probe.UpdateQuotaPopover(2, 5100, 0, 0)
        switchAt := 5100 + probe.PopoverDwellMs(false)
        probe.UpdateQuotaPopover(2, switchAt, 0, 0)
        motion := probe.popMotion
        beganB := motion && motion.from = 0 && motion.to = 1 && probe.popT = 0 && probe.popDisplay.hover = 2
        first := second := 0
        if beganB {
            duration := ComputeAnimDurations(probe.settings).popOpenMs
            probe.UpdateQuotaPopover(2, motion.start + duration / 8, 0, 0)
            first := probe.popT
            probe.UpdateQuotaPopover(2, motion.start + duration / 4, 0, 0)
            second := probe.popT
            probe.UpdateQuotaPopover(2, motion.start + duration, 0, 0)
        }
        Check(checks, settledA && beganB && 0 < first && first < second && second < 1
            && probe.popT = 1 && !probe.popMotion && probe.popDisplay.hover = 2
            && spyGui.hides = 0 && spyGui.shows = 0 && probe.popVisible && stale.serial = serial,
            "Switching directly from a settled card unfolds the next card without showing, hiding or replacing the sample")
        probe.settingsWin := {visible: true, closing: false, curRect: {x: 100, y: 100, w: 620, h: 476}}
        probe.UpdateQuotaPopover(1, 3500, 200, 200)
        Check(checks, probe.popHover = 0 && probe.popMotion && probe.popMotion.to = 0,
            "Settings pointer ownership dismisses an overlapping popover")

        probe.settingsWin := 0, probe.settings.popoverDelayMs := 80
        probe.DefineProp("MaybeRefreshQuotaOnDemand", {Call: (*) => 0})
        durs := ComputeAnimDurations(probe.settings)
        probe.UpdateQuotaPopover(0, 5999, 0, 0)
        probe.UpdateQuotaPopover(1, 6000, 0, 0)
        probe.UpdateQuotaPopover(1, 6079, 0, 0)
        waited := !probe.popVisible && !probe.popMotion
        openAt := 5999 + 125
        Loop 3 {
            cycle := A_Index
            probe.UpdateQuotaPopover(1, openAt, 0, 0)
            motion := probe.popMotion
            began := probe.popVisible && motion && motion.from = 0 && motion.to = 1 && probe.popT = 0
            opened := 0
            if began {
                probe.UpdateQuotaPopover(1, motion.start + durs.popOpenMs / 4, 0, 0)
                opened := probe.popT
                probe.UpdateQuotaPopover(1, motion.start + durs.popOpenMs + 1, 0, 0)
            }
            Check(checks, waited && began && opened > 0 && opened < 1 && probe.popT = 1 && !probe.popMotion
                && probe.popDisplay.hover = 1 && spyGui.shows = cycle && spyGui.hides = cycle,
                "Hover round " cycle " starts from zero, advances and settles")
            leave := (began ? motion.start : openAt) + durs.popOpenMs + 20
            probe.UpdateQuotaPopover(0, leave, 0, 0)
            closing := probe.popMotion
            ; The cursor returns while the old window is still closing.
            probe.UpdateQuotaPopover(1, leave + 20, 0, 0)
            pending := probe.popVisible && closing && probe.popMotion = closing && closing.to = 0 && probe.popT < 1
            hiddenAt := leave + durs.popCloseMs + 1
            probe.UpdateQuotaPopover(1, hiddenAt, 0, 0)
            waited := !probe.popVisible && !probe.popMotion && !probe.popDisplay && probe.popT = 0
            probe.UpdateQuotaPopover(1, hiddenAt + 124, 0, 0)
            Check(checks, pending && waited && !probe.popVisible && !probe.popMotion,
                "Hover round " cycle " finishes close and waits for the old backdrop to clear")
            openAt := hiddenAt + 125
        }
    } finally {
        cache.Dispose()
        surface.Dispose()
        probe.ReleaseBackdrops()
        hidden.Destroy()
    }
}

TestPopoverUnfoldContinuity(checks) {
    full := {x: 100, y: 100, w: 880, h: 608}, scale := 2
    hidden := Gui("-Caption +ToolWindow +E0x80000 +E0x08000000")
    cache := LayeredSurface(), surface := LayeredSurface()
    try {
        cache.RenderToSelf(full.w, full.h, (g) => GlassShape(g, 0, 0, full.w, full.h, 24, 0xFFFFFFFF))
        for edge in ["top", "bottom", "left", "right"] {
            canvas := PopoverWindowRect(edge, full, scale)
            fullLocal := {x: full.x - canvas.x, y: full.y - canvas.y, w: full.w, h: full.h}
            steps := []
            motion := {from: 0, to: 1, start: 0}
            for elapsed in [0.05, 0.10, 0.2, 0.4, 0.6, 0.8, 0.95, 1.0]
                steps.Push(StepPopoverMotion(motion, elapsed * 220, 220, 140, 0).t)
            ok := true, tail := ""
            for samples in [steps, [0.95, 0.975, 0.99, 0.998, 1.0]] {
                lastW := lastH := 0
                for t in samples {
                    r := ComputePopoverAnimatedRect(edge, full, scale, t)
                    r.x -= canvas.x, r.y -= canvas.y
                    xf := UnfoldContentTransform(r, fullLocal)
                    surface.PresentUnfolding(cache, r, fullLocal, scale, t, 13, PopoverContentInset(), hidden.Hwnd, 1.0, 0, canvas)
                    DllCall("gdi32\GdiFlush")
                    cx := r.x + r.w // 2, cy := r.y + r.h // 2, w := h := 0
                    Loop canvas.w
                        w += NumGet(surface.bits, (cy * surface.w + A_Index - 1) * 4 + 3, "UChar") > 0
                    Loop canvas.h
                        h += NumGet(surface.bits, ((A_Index - 1) * surface.w + cx) * 4 + 3, "UChar") > 0
                    ok := ok && w >= lastW && h >= lastH && Abs(w - xf.w) <= 1 && Abs(h - xf.h) <= 1
                        && surface.lastW = canvas.w && surface.lastH = canvas.h
                    if t = 1
                        ok := ok && w = full.w && h = full.h && w - lastW <= 2 && h - lastH <= 2
                    lastW := w, lastH := h
                    if samples != steps
                        tail .= " " w "x" h
                }
            }
            Check(checks, ok && !DllCall("IsWindowVisible", "Ptr", hidden.Hwnd),
                "Popover " edge " has monotonic painted size and a continuous tail:" tail)
        }
    } finally {
        surface.Dispose(), cache.Dispose()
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
        ; An idle dock repaints on a 100 ms quantum, so the last repaint is at most one quantum old.
        Check(checks, before = after && frame.breathMs >= 1028 - 100 && frame.breathMs <= 1028
            && probe.dockSurface.dib = dib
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

; The top edge pixel at x = 280 of a rimmed card `w` pixels wide: with a width one past a block
; of four it is the last pixel of the row, otherwise it is a lane of a block of four.
GlassRimPathPixel(w, rim := 0x30, x := 280) {
    h := 60
    sharp := 0, mask := 0, grad := 0
    result := 0
    try {
        sharp := NewBackdropDib(w, h, 24), mask := NewBackdropDib(w, h, 32), grad := NewBackdropDib(w, h, 32)
        Loop h {
            py := A_Index - 1
            Loop w {
                px := A_Index - 1
                NumPut("UChar", 200, "UChar", 200, "UChar", 200, sharp.bits, py * sharp.stride + px * 3)
                NumPut("UInt", (px >= 1 && px <= 290 && py >= 1 && py <= h - 2) ? 0xFFFFFFFF : 0, mask.bits, py * mask.stride + px * 4)
                NumPut("UInt", 0, grad.bits, py * grad.stride + px * 4)
            }
        }
        fn := GlassGradientFunction()
        if !fn || !DllCall(fn, "Ptr", sharp.bits, "Int", sharp.stride, "Ptr", sharp.bits, "Int", sharp.stride,
            "Ptr", mask.bits, "Int", w, "Ptr", grad.bits, "Int", w, "Int", w, "Int", h,
            "Float", 1.0, "Float", 1.0, "Float", 0.94, "Float", 0.62, "UInt", 0x1B202B, "UInt", 0x111520,
            "Float", Min(1.0, Max(0.0, rim / 255.0)), "Int")
            return 0
        result := NumGet(grad.bits, (w + x) * 4, "UInt")
    } finally {
        FreeBackdropDib(sharp)
        FreeBackdropDib(mask)
        FreeBackdropDib(grad)
    }
    return result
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
        fastStable := cached = cache.image && cache.lastBmp = cached
        for rect in [full, {x: 0, y: 0, w: 160, h: 100}] {
            surface.PresentCachedGlow(cache, rect, 1, 14, 1, hidden.Hwnd)
            fastStable := fastStable && TestPixelArgb(surface.image, rect.w // 2, rect.h // 2) = 0xFFFFFFFF
                && !surface.lastBmp && GdiCount() = baseline
        }
        stable := true
        for kind in ["settings", "popover"] {
            for edge in ["top", "bottom", "left", "right"] {
                for t in [0, 0.1, 0.25, 0.5, 0.75, 1, 1.08, 0.25, 0] {
                    cur := kind = "settings" ? ComputeSettingsAnimatedRect(full, 1, t, anchor, edge)
                        : ComputePopoverAnimatedRect(edge, full, 1, t)
                    painter := PaintUnfoldingGlass.Bind(bmp, cur, full, 1, t, 14,
                        0xFF000000, 0xFF000000, 0x36FFFFFF, 1)
                    surface.PresentPainted(cur, painter, hidden.Hwnd, 1, t != 1)
                    stable := stable && surface.dib = dib && GdiCount() = baseline
                    cx := cur.w // 2, cy := cur.h // 2
                    ; The content now follows the frame, so the probe offsets come from the same
                    ; transform the renderer uses instead of from the frame size.
                    xf := UnfoldContentTransform(cur, full, 1)
                    half := 20 * xf.cs
                    inside := Max(1, Round(half * 0.6)), outside := Round(half) + 3
                    want := Round(255 * UnfoldContentAlpha(t))
                    if t = 0.1 || t = 0.25 || t = 0.5 {
                        center := TestPixelAlpha(surface.image, cx, cy)
                        stable := stable && Abs(center - want) <= 3
                            && (t = 0.5 ? center > 140
                                && Abs(TestPixelAlpha(surface.image, cx + inside, cy) - center) <= 2
                                && Abs(TestPixelAlpha(surface.image, cx, cy + inside) - center) <= 2
                                && !TestPixelAlpha(surface.image, cx + outside, cy) : true)
                    }
                    surface.PresentUnfolding(cache, cur, full, 1, t, 14, 1, hidden.Hwnd)
                    center := TestPixelAlpha(surface.image, cx, cy)
                    expected := Round(255 * UnfoldContentAlpha(t))
                    ; The shell follows the content. The frame grows at a different rate on each
                    ; axis, so whatever the frame leaves beside the content has to stay clear.
                    gapX := Round(xf.dx) - 2, gapY := Round(xf.dy) - 2
                    fastStable := fastStable && surface.dib = dib && cache.dib = sourceDib && cache.image = cached
                        && GdiCount() = baseline && Abs(center - expected) <= 3
                        && (gapX < 2 || !TestPixelAlpha(surface.image, gapX, cy))
                        && (gapY < 2 || !TestPixelAlpha(surface.image, cx, gapY))
                        && (t < 0.25 || (Abs(TestPixelAlpha(surface.image, cx + inside, cy) - center) <= 2
                            && Abs(TestPixelAlpha(surface.image, cx, cy + inside) - center) <= 2
                            && !TestPixelAlpha(surface.image, cx + outside, cy)))
                }
            }
        }
        Check(checks, fastStable, "DIB cached glow and uniform centred scaled reveal through 1.08")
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

TestTubePlainDraw(checks) {
    StartDockGdi()
    Row(label, pct, value, reset, timePct, source, group, window := "single") => {label: label, pct: pct,
        value: value, reset: reset, timePct: timePct, source: source, group: group, window: window}
    app := {name: "Antigravity", badge: "AG", icon: A_ScriptDir "\assets\icons\antigravity.png", lines: [
        Row("Gemini 5h", 82, "82%", "Resets 14:35", 67, "antigravity", "gemini", "5h"),
        Row("Claude/GPT 5h", 71, "71%", "Resets 13:20", 68, "antigravity", "claude-gpt", "5h")]}
    icons := LoadDockIcons([app], 112)
    try {
        global DeckTubePlainDraw, DeckTubePlainDraws
        pathsFollow := true
        q := {ok: true, stale: false, header: "Antigravity · Quota", updatedAt: "10:30", lines: app.lines}
        layers := OrderQuotaLayers(app.name, QuotaLayerDefinitions(app.name, q), {orders: Map(), maxSeq: 0}, A_Now)
        rect := {x: 0, y: 0, w: 440, h: 300}, pixels := []
        ; At rest the rings do not touch; with the first one extracted it reaches over the second,
        ; which is the only state where the rear ring is drawn under a cut-out.
        for state in [[0.0, 0.0], [1.0, 0.0]] {
            for plain in [true, false] {
                DeckTubePlainDraw := plain
                drawsBefore := DeckTubePlainDraws
                deck := {layers: layers, values: state, reveal: 1.0, elapsedMs: 1500,
                    pointerX: -1, pointerY: -1, hover: 0, petal: 0}
                frame := {rect: rect, full: rect, scale: 1, deck: deck, quota: q, icon: icons[1], badge: app.badge,
                    surfaceDepth: 1, route: "openai", routeUi: false, nowMs: 500,
                    tangmao: 0, routeMix: 0.0, routeBtn: 0}
                surface := LayeredSurface()
                try {
                    surface.Ensure(rect.w, rect.h)
                    DeckSurfaceDc(surface.graphics, surface)
                    surface.RenderToSelf(rect.w, rect.h, PaintGlassPopoverOverlay.Bind(frame))
                } finally {
                    pixels.Push(BenchSurfaceBytes(surface, rect.w, rect.h))
                    surface.Dispose()
                }
                pathsFollow := pathsFollow && (DeckTubePlainDraws > drawsBefore) = plain
            }
        }
        DeckTubePlainDraw := true
        diff := 0, worst := 0
        Loop rect.w * rect.h * 4 {
            for pair in [[1, 2], [3, 4]] {
                d := Abs(NumGet(pixels[pair[1]], A_Index - 1, "UChar") - NumGet(pixels[pair[2]], A_Index - 1, "UChar"))
                if d
                    diff += 1, worst := Max(worst, d)
            }
        }
        Check(checks, !diff, "Tube bitmaps blend the same pixels through GDI and GDI+ (" diff " bytes differ, largest channel difference " worst ")")
        Check(checks, pathsFollow, "Tube bitmaps blend through GDI only where the ring is not scaled")
    } finally {
        DeckTubeBitmaps.ReleaseAll()
        DisposeDockIcons(icons)
    }
}

; The frame wait runs on every animated frame. Nothing else in the self-test drives the frame
; loop, so an error in the wait would only surface in the live dock.
TestFrameWait(checks) {
    probe := {base: AIDock.Prototype, hiResTimer: false}
    probe.WaitFrameSlot()
    start := QpcMs()
    probe.WaitFrameSlot()
    elapsed := QpcMs() - start
    Check(checks, elapsed >= 15 && elapsed <= 40,
        "The frame wait keeps the 60 Hz cadence (" Round(elapsed, 2) " ms)")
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
                magTargets: targets, magCanvas: canvas, magPainter: painter, magFrame: frame, iconBreathFade: 0.0, stretchedRect: {},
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
                Lum(bmp, x, y) {
                    c := TestPixelArgb(bmp, x, y)
                    return ((c >> 16) & 255) + ((c >> 8) & 255) + (c & 255)
                }
                Check(checks, TestPixelAlpha(cached, ax + 13 * along, ay + 13 * across) > 250
                    && Lum(cached, ax + 5 * across, ay + 5 * along) + 40 < Lum(cached, ax + 13 * along, ay + 13 * across)
                    && Lum(cached, rx, ry) > Lum(cached, Round(idleBar.dotX), Round(idleBar.dotY))
                    && Lum(cached, rx + 13 * along, ry + 13 * across) + 40 < Lum(cached, rx, ry),
                    "Active and running shelf bar pixels " edge)
                probe.expandMotion := {to: 1}, probe.expandT := 0.25
                probe.winRect := InterpolateDockRect(ComputeDockedRect(edge, false, wa, 2, count), full, 0.25)
                probe.RenderFrame(4, 250, full.x, full.y)
                Check(checks, surface.lastBmp = cached && surface.lastW = probe.winRect.w && surface.lastH = probe.winRect.h
                    && probe.dockCacheBmp = cached, "Dock expands on the cached snapshot " edge)
                probe.expandMotion := 0, probe.expandT := 1, probe.winRect := full
                probe.RenderFrame(4, 500, full.x + 6, full.y + 50)
                Check(checks, surface.lastBmp = cached && probe.dockCacheBmp = cached,
                    "Dock at rest keeps the static cache " edge)
                if edge = "left" || edge = "top"
                    TestLiveIconBreath(checks, probe, process)
                center := DockCardCenter(vertical, 4, 2, edge)
                Loop 120
                    probe.UpdateMagnification(A_Index * 8, full.x + center.x, full.y + center.y)
                if edge = "left" || edge = "top"
                    TestLiveIconBreath(checks, probe, process)
                probe.RenderFrame(4, 1600, full.x + center.x, full.y + center.y)
                Check(checks, frame.canvas = canvas && !surface.lastBmp,
                    "Magnified frame paints the whole canvas " edge)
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
        probe.UpdateIsland(100, 0, 0)
        probe.UpdateQuotaPopover(-2, 100, 0, 0)
        islandBmp := probe.islandCacheBmp, popBmp := probe.popCacheBmp
        popRect := probe.popDisplay.fullRect, bounds := PopoverWindowRect("top", popRect, 1)
        px := popRect.w // 2, py := popRect.h // 2
        presented := TestPixelArgb(probe.popSurface.image, popRect.x - bounds.x + px, popRect.y - bounds.y + py)
        probe.UpdateQuotaPopover(-2, 101, 0, 0)
        Check(checks, islandBmp && popBmp && islandBmp = probe.islandCacheBmp && popBmp = probe.popCacheBmp
            && probe.islandSurface.lastBmp = islandBmp && presented = TestPixelArgb(popBmp, px, py)
            && probe.popSurface.lastW = bounds.w && probe.popSurface.lastH = bounds.h,
            "Island and popover composite reuse")
        probe.islandMotion := {from: 0.25, to: 1, start: 500}
        probe.popMotion := {from: 0.25, to: 1, start: 500}
        probe.UpdateIsland(500, 0, 0)
        probe.UpdateQuotaPopover(-2, 500, 0, 0)
        px := probe.popSurface.lastW // 2
        lit := TestPixelArgb(probe.popSurface.image, px, 1)
        Check(checks, probe.islandT = 0.25 && probe.popT = 0.25 && probe.islandSurface.lastBmp = islandBmp
            && !probe.popSurface.lastBmp && probe.islandCacheBmp = islandBmp && probe.popCacheBmp = popBmp,
            "Island and popover reveal at quarter expansion")
        probe.UpdateQuotaPopover(-2, 500, 0, 0)
        Check(checks, lit = TestPixelArgb(probe.popSurface.image, px, 1), "Popover rim stays put during reveal without glow")
        probe.popHover := -3, probe.popT := 1, probe.popMotion := 0
        probe.popDisplay := probe.BuildPopoverSnapshot(-3)
        r := probe.memIslandRect
        hovered := probe.UpdateMemoryIsland(700, r.x + 35, r.y + 35)
        probe.UpdateQuotaPopover(-3, 700, r.x + 35, r.y + 35)
        memBmp := probe.memIslandCacheBmp, popBmp := probe.popCacheBmp
        popRect := probe.popDisplay.fullRect, bounds := PopoverWindowRect("top", popRect, 1)
        px := popRect.w // 2, py := popRect.h // 2
        presented := TestPixelArgb(probe.popSurface.image, popRect.x - bounds.x + px, popRect.y - bounds.y + py)
        probe.UpdateQuotaPopover(-3, 701, r.x + 35, r.y + 35)
        Check(checks, hovered && memBmp && popBmp && memBmp = probe.memIslandCacheBmp && popBmp = probe.popCacheBmp
            && probe.memIslandSurface.lastBmp = memBmp && presented = TestPixelArgb(popBmp, px, py)
            && !DllCall("IsWindowVisible", "Ptr", memory.Hwnd) && !DllCall("IsWindowVisible", "Ptr", pop.Hwnd),
            "Memory hover and hidden composite reuse")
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
    Check(checks, dark.tLight = 0 && mid.tLight = 0.5 && light.tLight = 1
        && mid.coreAccent = LerpArgb(dark.coreAccent, light.coreAccent, 0.5), "Backdrop theme interpolation")
    GdiCount() => DllCall("GetGuiResources", "Ptr", process, "UInt", 0, "UInt")
    for edge in ["left", "right", "top", "bottom"] {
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
                        floatPx: 8.7, nudgeElapsed: elapsed, nudgeAmp: 14, alertTier: 0, breathScale: bs,
                        pillFrame: pillFrame, storeRect: canvas}
                    baseline := GdiCount()
                    painted := DrawDockDib(canvas, PaintCollapsedPillTrail.Bind(trail))
                    delta := GdiCount() - baseline
                    Check(checks, painted && delta = 0, "Vector trail " label " at " elapsed " ms GDI delta " delta)
                    ; With a sample of the desktop behind it the trail composes the glass for the
                    ; stretched pill where it is drawn instead of scaling a baked bitmap.
                    scene := LayeredSurface(), store := NewBackdrop()
                    try {
                        scene.RenderToSelf(canvas.w, canvas.h, (g) => GlassShape(g, 0, 0, canvas.w, canvas.h, 0, 0xFF10141C))
                        BackdropCapture(store, canvas, scene.dc)
                        pf := pillFrame.Clone(), pf.backdrop := store, pf.surfaceDepth := 0
                        trail.pillFrame := pf
                        DrawDockDib(canvas, PaintCollapsedPillTrail.Bind(trail))
                        baseline := GdiCount()
                        painted := DrawDockDib(canvas, PaintCollapsedPillTrail.Bind(trail))
                        delta := GdiCount() - baseline
                    } finally {
                        FreeBackdrop(store)
                        scene.Dispose()
                    }
                    Check(checks, painted && delta = 0, "Glass trail " label " at " elapsed " ms GDI delta " delta)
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
            floatPx: 8.7, nudgeElapsed: 220, nudgeAmp: 14, alertTier: 0, pillFrame: pillFrame, storeRect: canvas}
        Check(checks, DrawDockDib(canvas, PaintCollapsedPillTrail.Bind(trail)), "off-screen trail " edge)
        trail.alertTier := 2
        Check(checks, DrawDockDib(canvas, PaintCollapsedPillTrail.Bind(trail)), "alert trail " edge)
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
        try Check(checks, TestPixelArgb(b0, full.w // 2, Round(full.h * 0.3)) != TestPixelArgb(b1, full.w // 2, Round(full.h * 0.3))
            && TestPixelArgb(b0, full.w // 2, Round(full.h * 0.8)) != TestPixelArgb(b1, full.w // 2, Round(full.h * 0.8)),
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
        try Check(checks, TestPixelArgb(b0, pillRect.w // 2, pillRect.h // 2) != TestPixelArgb(b1, pillRect.w // 2, pillRect.h // 2),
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
        try Check(checks, TestPixelArgb(b0, islRect.w // 2, 24) != TestPixelArgb(b1, islRect.w // 2, 24),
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
        try Check(checks, TestPixelArgb(b0, popRect.w // 2, 60) != TestPixelArgb(b1, popRect.w // 2, 60),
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
        try Check(checks, TestPixelArgb(b0, 158, 40) != TestPixelArgb(b1, 158, 40),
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

    ; A pointer that moves from the petal onto its callout keeps the petal lifted, and one that
    ; crossed the gap in a single step picks the petal up again.
    probe5 := {base: AIDock.Prototype, popT: 1, popMotion: 0, settings: DefaultSettings("top")}
    ; The real Codex card: the one-layer card that carries the route switch in its callout.
    rect5 := {x: 0, y: 0, w: QuotaDeckWidth(1, true), h: QuotaDeckHeight(1) + 2 * QuotaDeckPadPx()}
    quota5 := {lines: rows, updatedAt: "10:30"}
    disp5 := {hover: 1, contentKey: "quota|trace5", layers: [layer], quota: quota5, fullRect: rect5, scale: 1, routeUi: true}
    probe5.UpdateQuotaDeckState(disp5, 1000, -1, -1)
    probe5.UpdateQuotaDeckState(disp5, 3000, -1, -1)
    layout5 := ComputeQuotaDeckLayout(probe5.RouteUiFrame(disp5))
    item5 := layout5.items[1], arcR5 := item5.coreR - 8.5
    rad5 := 300 * 0.017453292519943295
    now := 3000
    Loop 80 {
        now += 16
        probe5.UpdateQuotaDeckState(disp5, now, item5.cx + arcR5 * Cos(rad5), item5.cy + arcR5 * Sin(rad5))
    }
    frame5 := probe5.RouteUiFrame(disp5)
    layout5 := ComputeQuotaDeckLayout(frame5)
    box5 := QuotaCalloutBox(0, frame5, layout5, layout5.items[1], 1)
    Check(checks, IsObject(box5) && box5.toggleH > 0 && probe5.deckPetal = 1, "A hovered petal has a callout to move onto")
    if IsObject(box5) {
        layout5.calloutBox := box5
        right5 := RouteButtonRects(frame5, layout5)[2]
        calloutX := box5.x + box5.w / 2, calloutY := box5.y + box5.h / 2
        held := true
        Loop 20 {
            now += 16
            probe5.UpdateQuotaDeckState(disp5, now, right5.x + 5, right5.y + 5)
            held := held && probe5.deckPetal = 1 && probe5.petalLifts.Has("1|1") && probe5.petalLifts["1|1"].val > 0.9
        }
        Check(checks, held, "Moving onto the callout's route switch keeps the petal lifted")
        ; A pointer that leaves the petal for an empty place keeps it a moment, then lets it go.
        now += 16
        probe5.UpdateQuotaDeckState(disp5, now, rect5.x + 2, rect5.y + 2)
        lingering := probe5.deckPetal = 1
        Loop 14 {
            now += 16
            probe5.UpdateQuotaDeckState(disp5, now, rect5.x + 2, rect5.y + 2)
        }
        Check(checks, lingering && !probe5.deckPetal, "The petal lingers briefly after the pointer leaves, then drops")
        Loop 20 {
            now += 16
            probe5.UpdateQuotaDeckState(disp5, now, calloutX, calloutY)
        }
        Check(checks, probe5.deckPetal = 1 && probe5.petalLifts.Has("1|1")
            && probe5.petalLifts["1|1"].val > 0.9, "Landing on the callout picks the dropped petal up again")
    }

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

    ; Moving the pointer away has to let go, otherwise the petal would stick to a pointer that
    ; left. It may linger for a moment, but not past the gap it was given to reach its callout.
    now += 16
    probe4.UpdateQuotaDeckState(disp4, now, itemAfter.cx, itemAfter.cy)
    Loop 14 {
        now += 16
        probe4.UpdateQuotaDeckState(disp4, now, itemAfter.cx, itemAfter.cy)
    }
    released := !probe4.deckPetal
    Loop 40 {
        now += 16
        probe4.UpdateQuotaDeckState(disp4, now, itemAfter.cx, itemAfter.cy)
        released := released && !probe4.deckPetal
    }
    Check(checks, released && !probe4.petalLifts.Has("1|2"),
        "A petal lets go once the pointer leaves the ring")
}

TestBackdrop(checks, process) {
    gdiBefore := DllCall("GetGuiResources", "Ptr", process, "UInt", 0, "UInt")
    w := 160, h := 120
    store := NewBackdrop(), sharp := 0, src := 0, srcDib := 0
    withBackdrop := placeholder := 0
    try {
        ; A deterministic stand-in for the desktop: one-pixel vertical stripes. A plain copy keeps
        ; them and a blur has to average them away.
        src := DllCall("gdi32\CreateCompatibleDC", "Ptr", 0, "Ptr")
        info := Buffer(40, 0)
        NumPut("UInt", 40, "Int", w, "Int", -h, "UShort", 1, "UShort", 32, info)
        bits := 0
        srcDib := DllCall("gdi32\CreateDIBSection", "Ptr", src, "Ptr", info, "UInt", 0, "Ptr*", &bits,
            "Ptr", 0, "UInt", 0, "Ptr")
        DllCall("gdi32\SelectObject", "Ptr", src, "Ptr", srcDib, "Ptr")
        row := Buffer(w * 4, 0)
        Loop w {
            v := Mod(A_Index, 2) ? 255 : 0
            NumPut("UChar", v, "UChar", v, "UChar", v, "UChar", 255, row, (A_Index - 1) * 4)
        }
        Loop h
            DllCall("kernel32\RtlMoveMemory", "Ptr", bits + (A_Index - 1) * w * 4, "Ptr", row, "UPtr", w * 4)
        sharp := NewBackdropDib(w, h)
        DllCall("gdi32\BitBlt", "Ptr", sharp.dc, "Int", 0, "Int", 0, "Int", w, "Int", h,
            "Ptr", src, "Int", 0, "Int", 0, "UInt", BackdropRop())
        captured := BackdropCapture(store, {x: 0, y: 0, w: w, h: h}, src)
        iw := ih := 0
        if store.image {
            Gp("GetImageWidth", "Ptr", store.image, "UInt*", &iw)
            Gp("GetImageHeight", "Ptr", store.image, "UInt*", &ih)
        }
        Check(checks, captured && store.captured && store.image && iw = w && ih = h && store.w = w && store.h = h,
            "Backdrop bitmap is produced at the panel size")
        sharpLo := 255, sharpHi := 0, blurLo := 255, blurHi := 0
        Loop 200 {
            x := Mod((A_Index - 1) * 37, w), y := Mod((A_Index - 1) * 29, h)
            s := NumGet(sharp.bits, y * sharp.stride + x * 3, "UChar")
            b := NumGet(store.big.bits, y * store.big.stride + x * 3, "UChar")
            sharpLo := Min(sharpLo, s), sharpHi := Max(sharpHi, s)
            blurLo := Min(blurLo, b), blurHi := Max(blurHi, b)
        }
        Check(checks, sharpHi - sharpLo >= 200 && blurHi - blurLo <= (sharpHi - sharpLo) / 8,
            "Backdrop blur removes the stripes (sharp " sharpLo "-" sharpHi ", blurred " blurLo "-" blurHi ")")
        ; The panel has to paint the captured backdrop rather than the placeholder.
        frame := {rect: {x: 0, y: 0, w: w, h: h}, full: {x: 0, y: 0, w: w, h: h}, scale: 1, quota: 0,
            name: "Codex", activeStatus: "active", backdrop: store}
        withBackdrop := RenderToCachedBitmap(w, h, PaintQuotaPopoverStatic.Bind(frame))
        frame.backdrop := 0
        placeholder := RenderToCachedBitmap(w, h, PaintQuotaPopoverStatic.Bind(frame))
        Check(checks, TestPixelArgb(withBackdrop, w // 2, 8) != TestPixelArgb(placeholder, w // 2, 8)
            && TestPixelArgb(withBackdrop, w // 2, h - 6) != TestPixelArgb(placeholder, w // 2, h - 6),
            "Panel paints the captured backdrop instead of the placeholder")
        ; A sharp black/white step must spread smoothly rather than expanding to pixel blocks.
        Loop w
            NumPut("UInt", A_Index <= w // 2 ? 0xFF000000 : 0xFFFFFFFF, row, (A_Index - 1) * 4)
        Loop h
            DllCall("kernel32\RtlMoveMemory", "Ptr", bits + (A_Index - 1) * w * 4, "Ptr", row, "UPtr", w * 4)
        BackdropCapture(store, {x:0, y:0, w:w, h:h}, src)
        peak := levels := prev := 0
        Loop w {
            v := NumGet(store.big.bits, (h // 2) * store.big.stride + (A_Index - 1) * 3, "UChar")
            peak := Max(peak, Abs(v - prev))
            levels += v > prev
            prev := v
        }
        Check(checks, peak < 16 && levels > 28 && prev > 240, "Smooth glass step peak=" peak " levels=" levels)
        ; Test repeated text rows on both themes at the same size as the live quota panel.
        fixture := LayeredSurface()
        try {
            for light in [false, true] {
                fixture.RenderToSelf(880, 644, GlassTextFixture.Bind(light, 880, 644))
                BackdropCapture(store, {x:0, y:0, w:880, h:644}, fixture.dc)
                ripple := 0
                Loop 212 {
                    offset := (240 + A_Index) * store.big.stride + 108 * 3
                    mid := NumGet(store.big.bits, offset, "UChar")
                    left := NumGet(store.big.bits, offset - 14 * store.big.stride, "UChar")
                    right := NumGet(store.big.bits, offset + 14 * store.big.stride, "UChar")
                    ripple := Max(ripple, Abs(mid - (left+right)/2))
                }
                Check(checks, ripple < 5, "Glass text row ripple light=" light " peak=" ripple)
            }
        } finally fixture.Dispose()
        ; Keep recordings functional: plain capture, every panel window
        ; layered, and no display affinity that would hide the app from the user's recordings.
        Check(checks, BackdropRop() = 0x00CC0020 && (BackdropRop() & 0x40000000) = 0,
            "Backdrop capture never passes CAPTUREBLT")
        guiCount := 0, layered := true, banned := false
        needle := "SetWindowDisplay" "Affinity"
        for file in ["ai-dock.ahk", "src\settings-ui.ahk", "src\quota-deck.ahk", "src\quota-extras.ahk",
            "src\window-matching.ahk", "src\backdrop-glass.ahk"] {
            text := FileRead(A_ScriptDir "\" file, "UTF-8")
            if RegExMatch(text, 'i)DllCall\("[^"]*' needle)
                banned := true
            for line in StrSplit(text, "`n") {
                if RegExMatch(line, '[\w.]+ := Gui\("([^"]*)"', &m) {
                    guiCount += 1
                    layered := layered && InStr(m[1], "E0x80000")
                }
            }
        }
        Check(checks, guiCount >= 5 && layered, "Every panel window is layered (" guiCount " windows)")
        Check(checks, !banned, "No SetWindowDisplayAffinity anywhere in the sources")
    } finally {
        DisposeCachedBitmap(&withBackdrop)
        DisposeCachedBitmap(&placeholder)
        FreeBackdrop(store)
        FreeBackdropDib(sharp)
        if srcDib
            DllCall("gdi32\DeleteObject", "Ptr", srcDib)
        if src
            DllCall("gdi32\DeleteDC", "Ptr", src)
    }
    ; Probe screen access separately so a broken BackdropRefresh cannot select the fixture.
    live := NewBackdrop(), fixture := 0, sourceDC := 0
    try {
        wa := QueryDisplayMetrics(0, 0).wa
        rect := {x: wa.l + 40, y: wa.t + 40,
            w: Min(880, Max(64, wa.r - wa.l - 80)), h: Min(680, Max(64, wa.b - wa.t - 80))}
        probe := NewBackdropDib(1, 1), screen := DllCall("user32\GetDC", "Ptr", 0, "Ptr")
        try readable := screen && DllCall("gdi32\BitBlt", "Ptr", probe.dc, "Int", 0, "Int", 0,
            "Int", 1, "Int", 1, "Ptr", screen, "Int", rect.x, "Int", rect.y, "UInt", 0x00CC0020)
        finally {
            if screen
                DllCall("user32\ReleaseDC", "Ptr", 0, "Ptr", screen)
            FreeBackdropDib(probe)
        }
        if !readable {
            fixture := LayeredSurface(), rect.x := rect.y := 0
            fixture.RenderToSelf(rect.w, rect.h, GlassTextFixture.Bind(true, rect.w, rect.h))
            sourceDC := fixture.dc
        }
        sourceName := readable ? "Live" : "Offscreen"
        BackdropLive(true)
        ok := false, now := NowMs()
        ; One warm-up capture pays for the three surfaces, then the measured refreshes follow.
        ok := BackdropRefresh(live, rect, now, sourceDC) || ok
        Check(checks, !BackdropRefresh(live, rect, now + 60000, sourceDC), "Visible panels never resample themselves")
        sample := {x:0, y:0, w:400, h:100}
        Check(checks, !GlassClearRect(sample, 0, 0, 400, 100)
            && GlassClearRect(sample, 100, 0, 200, 12).y = 12, "Exclude own windows and collapsed tab")
        costs := [], downs := [], ups := []
        Loop 9 {
            BackdropInvalidate(live)
            ok := BackdropRefresh(live, rect, now + A_Index * 5000, sourceDC) || ok
            costs.Push(live.cost), downs.Push(live.downMs), ups.Push(live.upMs)
        }
        BackdropLive(false)
        costStat := BackdropStats(costs), downStat := BackdropStats(downs), upStat := BackdropStats(ups)
        Check(checks, ok && live.captured && live.image, sourceName " backdrop refresh produces a bitmap")
        FileAppend("BACKDROP_BENCH region=" rect.w "x" rect.h
            " capture+downscale min=" Round(downStat.min, 1) " med=" Round(downStat.med, 1) " max=" Round(downStat.max, 1)
            " ms | upscale min=" Round(upStat.min, 1) " med=" Round(upStat.med, 1) " max=" Round(upStat.max, 1)
            " ms | refresh min=" Round(costStat.min, 1) " med=" Round(costStat.med, 1) " max=" Round(costStat.max, 1)
            " ms`n", "*")
        Check(checks, live.cost > 0, sourceName " backdrop refresh reports its cost")
    } finally {
        BackdropLive(false)
        FreeBackdrop(live)
        if fixture
            fixture.Dispose()
    }
    gdiAfter := DllCall("GetGuiResources", "Ptr", process, "UInt", 0, "UInt")
    Check(checks, gdiAfter <= gdiBefore, "backdrop surfaces release all GDI handles before=" gdiBefore " after=" gdiAfter)
}

BackdropStats(values) {
    sorted := values.Clone()
    n := sorted.Length
    Loop n - 1 {
        i := A_Index
        Loop n - i {
            j := i + A_Index
            if sorted[j] < sorted[i] {
                t := sorted[i], sorted[i] := sorted[j], sorted[j] := t
            }
        }
    }
    return {min: sorted[1], med: sorted[(n + 1) // 2], max: sorted[n]}
}

Check(checks, passed, label) {
    FileAppend((passed ? "PASS " : "FAIL ") label " `n", "*")
    if !passed
        checks.failures += 1
}


; Rendering checks moved out of the production script.
RunGlassRenderingChecks() {
    checks := {failures: 0}, wa := {l: 0, t: 0, r: 1920, b: 1080}
    module := DllCall("LoadLibraryW", "Str", DeckGlassModulePath(), "Ptr")
    Check(checks, module && DllCall("GetProcAddress", "Ptr", module, "AStr", "RenderTube", "Ptr"),
        "native glass module loads and exports RenderTube")
    for edge in ["left", "right", "top", "bottom"] {
        full := ComputeDockedRect(edge, true, wa, 2, 7)
        for index in [1, 7] {
            targets := NewMagState(7).scales
            targets[index] := 1.5
            layout := ComputeMagLayout(edge, full, 7, 2, targets, 1.5, 22)
            item := layout.items[index], bounds := layout.items.rimBounds
            peak := Min(30, item.bulge * 0.46 + item.factor * 8.4)
            tangent := index = 1 ? bounds.lo : bounds.hi
            vertical := full.vertical
            corner := EvalLiquidBulgeAt(tangent, layout.items, vertical, 2, 30)
            Check(checks, Abs(item.rimPeak - 0.66 * peak) < 0.001 && Abs(item.rimBulge - item.rimPeak) < 0.001
                && corner > 0.25 * peak && corner < item.rimBulge, "R6 end wave and warped corner " edge " item=" index)
        }
    }

    rect := {x: 0, y: 0, w: 440, h: 308}
    row := {label: "Primary", pct: 25, value: "25%", reset: "Daily", timePct: 15}
    layer := {kind: "single", label: "Source", order: 1, rows: [row]}
    frame := {rect: rect, full: rect, scale: 1, quota: {lines: [row]},
        deck: {layers: [layer], values: [0.0], reveal: 1.0, hover: 0}}
    item := ComputeQuotaDeckLayout(frame).items[1], radius := item.coreR - Round(8.5)
    Pixel(bmp, deg) {
        rad := deg * 0.0174532925199433
        return TestPixelArgb(bmp, Round(item.cx + radius * Cos(rad)), Round(item.cy + radius * Sin(rad)))
    }
    PixelAt(bmp, deg, rr) {
        rad := deg * 0.0174532925199433
        return TestPixelArgb(bmp, Round(item.cx + rr * Cos(rad)), Round(item.cy + rr * Sin(rad)))
    }
    bmp := closed := 0
    try {
        bmp := RenderToCachedBitmap(rect.w, rect.h, PaintGlassQuotaDeck.Bind(frame))
        ; The meniscus is a one-pixel antialiased line on a circle around the liquid tip, so scan
        ; the radial band below the tip for the brightest red rather than trusting one pixel.
        filled := Pixel(bmp, -135), empty := Pixel(bmp, 25), meniscus := 0
        Loop 9 {
            probe := TestPixelArgb(bmp, item.cx - radius, item.cy + A_Index - 1)
            if ((probe >> 16) & 255) > ((meniscus >> 16) & 255)
                meniscus := probe
        }
        Check(checks, TestPixelAlpha(bmp, item.cx, item.cy) > 0 && TestPixelAlpha(bmp, item.cx, item.cy + item.r + 7),
            "R6 frosted well covers the centre and floor shadow is visible")
        Check(checks, (filled >> 24) > (empty >> 24) && (filled & 255) > (empty & 255)
            && ((meniscus >> 16) & 255) > ((filled >> 16) & 255),
            "R6 quota fill, empty channel and bright meniscus")
        row.pct := 100
        closed := RenderToCachedBitmap(rect.w, rect.h, PaintGlassQuotaDeck.Bind(frame))
        Check(checks, (Pixel(closed, 25) >> 24) > (empty >> 24), "R6 full quota closes the liquid loop")
    } finally {
        DisposeCachedBitmap(&bmp)
        DisposeCachedBitmap(&closed)
    }
    paired := {kind: "pair", label: "Pair", order: 1, rows: [row, row]}
    frame.deck.layers := [paired]
    bmp := RenderToCachedBitmap(rect.w, rect.h, PaintGlassQuotaDeck.Bind(frame))
    try {
        gap := DeckBandGapDeg(radius, DeckTubeWidth(DeckStroke(0, 1), 1), 1)
        seam := true
        for deg in [270.0 - gap / 2, 330.0 + gap / 2] {
            Loop 7 {
                if PixelAt(bmp, deg, radius - 3 + A_Index - 1) >> 24
                    seam := false
            }
        }
        Check(checks, (Pixel(bmp, 0) >> 24) && (Pixel(bmp, 90) >> 24) && (Pixel(bmp, 180) >> 24)
            && (PixelAt(bmp, 300, radius) >> 24) && (PixelAt(bmp, 240, radius) >> 24) && seam,
            "R13 weekly band and the 5h band share one ring with clear seams")
    } finally DisposeCachedBitmap(&bmp)
    stack := [{index: 1, t: 0.0}, {index: 2, t: 0.5}, {index: 3, t: 1.0}]
    ordered := OrderDeckLayers(stack)
    Check(checks, ordered[1].index = 3 && ordered[2].index = 2 && ordered[3].index = 1,
        "Layers keep their resting stack order whatever their extraction state")
    frame.deck.layers := [layer]
    frame.badge := "AI"
    icon := QuotaDeckIconGeometry(frame, item)
    inner := 76 - Round(8.5) - DeckTubeWidth(Round(3.8), 1) / 2 - 0.45
    Check(checks, icon && icon.cx = item.cx && icon.cy = item.cy && Abs(icon.size / Sqrt(2.0) - 0.59 * inner) < 0.001,
        "R7 quota icon is centered and clears the glass wall")
    clear := true, previousRadius := 0
    Loop 101 {
        frame.deck.values[1] := (A_Index-1)/100
        sample := ComputeQuotaDeckLayout(frame).items[1]
        mark := QuotaDeckIconGeometry(frame, sample)
        clear := clear && sample.r > previousRadius && !(mark && QuotaLayerReadoutMix(sample))
            && (!mark || Abs(mark.size - icon.size) < 0.001)
        previousRadius := sample.r
    }
    Check(checks, clear && DeckStroke(0,1) = 4 && DeckStroke(1,1) > 6, "R14 continuous expansion keeps the icon fixed and separates the readout")
    frame.deck.values[1] := 0.0
    bmp := RenderToCachedBitmap(56, 56, (g) => GlassShape(g, 0, 0, 56, 56, 0, 0xFF4488CC))
    try {
        FeatherQuotaIconClearance(bmp, {x: 0, y: 0, w: 56}, 56, {cx: 28, cy: 28, size: 16, opacity: 1.0}, 1)
        mid := TestPixelAlpha(bmp, 40, 28), edge := TestPixelAlpha(bmp, 44, 28)
        Check(checks, TestPixelAlpha(bmp, 28, 28) = 0 && mid > 0 && edge > mid
            && TestPixelAlpha(bmp, 48, 28) = 255, "R7 rear quota strokes feather away from the icon")
    } finally DisposeCachedBitmap(&bmp)
    frame.deck.layers := [layer, layer], frame.deck.values := [0.0, 0.0]
    layout := ComputeQuotaDeckLayout(frame), face := layout.items[1], back := layout.items[2]
    back.behind := 1, back.overlap := 0
    bmp := RenderToCachedBitmap(rect.w, rect.h, PaintVisibleQuotaLayer.Bind(frame, , back, layout, [back, face], 1))
    try {
        rr := back.coreR - Round(8.5)
        Check(checks, TestPixelAlpha(bmp, Round(back.cx - rr), Round(back.cy)) > 0
            && TestPixelAlpha(bmp, Round(back.cx + 48), Round(back.cy)) > 0,
            "R10 rear arc reads through the front centre island")
    } finally DisposeCachedBitmap(&bmp)
    RunDeckLiquidChecks(checks)
    RunDeckInvalidationChecks(checks)
    return checks.failures
}

RunDeckInvalidationChecks(checks) {
    ; A pointer resting inside the dock used to replace the breathing clock with pointer coordinates,
    ; which froze the icon breath until the mouse moved again.
    Check(checks, InStr(DockLiveFrameKey("base", 5000, "42|1", true, 10, 20), "|42|1")
        && !InStr(DockLiveFrameKey("base", 5000, "", true, 10, 20), "|time|")
        && InStr(DockLiveFrameKey("base", 5000, "", false, 0, 0), "|time|100"),
        "R15 resting pointer keeps the breathing clock in the dock key")
    rect := {x: 0, y: 0, w: QuotaDeckWidth(1, true) * 2, h: (QuotaDeckHeight(1) + 2 * QuotaDeckPadPx()) * 2}
    rows := [{label: "5h Window", pct: 28, value: "28%", reset: "Resets 12/20 00:38", timePct: 9, window: "5h"},
        {label: "Weekly", pct: 64, value: "64%", reset: "Resets 12/24 19:10", timePct: 40, window: "weekly"}]
    layer := {kind: "pair", label: "OpenAI", order: 1, rows: rows}
    frame := {rect: rect, full: rect, scale: 2, quota: {lines: rows},
        tangmao: {ok: true, stale: false, balance: 177.03, unit: "USD", updatedAt: "21:01"},
        deck: {layers: [layer], values: [1.0], reveal: 1.0, hover: 1, petal: 1, petalT: 1.0,
            lifts: Map("1|1", 1.0), calloutKey: "1|1"}}
    layout := ComputeQuotaDeckLayout(frame), item := layout.items[1], area := layout.area
    bmp := RenderToCachedBitmap(rect.w, rect.h, PaintGlassQuotaDeck.Bind(frame))
    try {
        scale := frame.scale
        tubeWidth := DeckTubeWidth(DeckStroke(1.0, scale), scale)
        arcOuter := item.coreR - Round(8.5 * scale) + 12 * scale + tubeWidth * 1.35 / 2
        x0 := Round(item.restCx + arcOuter + 4 * scale), ink := 0
        Loop area.h {
            y := area.y + A_Index - 1, x := x0
            while x < area.x + area.w - 2 {
                if TestPixelAlpha(bmp, x, y) > 40
                    ink += 1
                x += 2
            }
        }
        ; The wallet pill takes the left slot, so a reset string that crosses midnight must shrink to
        ; fit the right one instead of rejecting every candidate and painting nothing.
        Check(checks, ink > 200, "R15 long reset date still paints the petal callout ink=" ink)
    } finally DisposeCachedBitmap(&bmp)
    ; Magnification used to suppress the breath clock, so a pointer resting on a magnified dock
    ; froze the icons until it moved again.
    breathStub := {base: AIDock.Prototype, iconBreathFade: 1.0}
    magContent := "mag|base|1"
    k0 := DockLiveFrameKey(magContent, 5000, breathStub.BreathTimeKey(true, true, false, 5000, false), true, 10, 20)
    k1 := DockLiveFrameKey(magContent, 5200, breathStub.BreathTimeKey(true, true, false, 5200, false), true, 10, 20)
    Check(checks, k0 != k1 && InStr(k0, "|pointer|10|20|")
        && breathStub.BreathTimeKey(true, false, false, 5040, false)
            = breathStub.BreathTimeKey(true, false, false, 5000, false)
        && breathStub.BreathTimeKey(true, true, true, 5000, false) = "",
        "R15 magnified dock with a resting pointer still breathes")
    module := DllCall("LoadLibraryW", "Str", DeckGlassModulePath(), "Ptr")
    render := module ? DllCall("GetProcAddress", "Ptr", module, "AStr", "RenderTube", "Ptr") : 0
    if render {
        TubeAt(ms) => DeckTubePixels(render, 64, 20, 8, 1, -90, 180, 0.7, 0xFF38BDF8, 1.0,
            0.8, 0.6, ms, 0, 0, 0, 7)
        p0 := TubeAt(0), p100 := TubeAt(100), p133 := TubeAt(133)
        ; A settled popover paints every 100 ms; reusing the previous pixels there halves the glint
        ; to 5 fps. Consecutive animation frames still alternate.
        Check(checks, p100 != p0 && p133 == p100,
            "R15 throttled glint paints shade fresh pixels instead of 100ms old ones")
    }
    Check(checks, PopoverRouteGap(false, true, false) = 30 && PopoverRouteGap(true, false, false) = 30
        && PopoverRouteGap(false, false, true) = 30 && PopoverRouteGap(false, false, false) = 100,
        "R15 deck motion keeps the Codex popover off the settled glint throttle")
    ; A fast sweep must neither open a panel nor rebuild an open one once per icon; dwelling opens it.
    dwellStub := {base: AIDock.Prototype, settings: {popoverDelayMs: 300}, popVisible: false}
    openDwell := dwellStub.PopoverDwellMs(true)
    dwellStub.popVisible := true
    Check(checks, openDwell = 300 && dwellStub.PopoverDwellMs(true) = 120 && dwellStub.PopoverDwellMs(false) = 300,
        "R15 popover dwell gates opening and switching separately")
    ; A failed capture stays retryable after the backoff.
    store := NewBackdrop()
    screen := DllCall("user32\GetDC", "Ptr", 0, "Ptr")
    try {
        BackdropRefresh(store, {x: 0, y: 0, w: 4, h: 4}, 5000, screen)
        BackdropRefresh(store, {x: 0, y: 0, w: 4, h: 4}, 5016, screen)
        Check(checks, store.at = 5000 && !store.captured, "R15 failed backdrop capture backs off for a second")
        BackdropRefresh(store, {x: 0, y: 0, w: 4, h: 4}, 6100, screen)
        Check(checks, store.at = 6100, "R15 failed backdrop capture retries once the backoff expires")
    } finally {
        DllCall("user32\ReleaseDC", "Ptr", 0, "Ptr", screen)
        FreeBackdrop(store)
    }
    scene := LayeredSurface(), sizedStore := NewBackdrop(), before := after := 0
    try {
        scene.RenderToSelf(80, 60, (g) => (GlassShape(g, 0, 0, 80, 60, 0, 0xFF000000),
            GlassShape(g, 24, 20, 32, 16, 0, 0xFFFFFFFF)))
        dock := {base: AIDock.Prototype, fullRect: {x: 24, y: 20, w: 32, h: 16},
            magCanvas: {capX: 16, capY: 12, w: 64, h: 48}}
        Check(checks, BackdropCapture(sizedStore, dock.DockBackdropRect(), scene.dc)
            && sizedStore.luma > 0.99, "Dock luma ignores black canvas margins at a nonzero origin")
        BackdropInvalidate(sizedStore)
        BackdropRefresh(sizedStore, {x: 0, y: 0, w: 40, h: 30}, 5000, scene.dc)
        Check(checks, sizedStore.captured && sizedStore.w = 40 && sizedStore.h = 30
            && !BackdropRefresh(sizedStore, {x: 0, y: 0, w: 40, h: 30}, 5016, scene.dc) && sizedStore.w = 40,
            "A sample of the size the card still has is reused")
        serial := sizedStore.serial, image := sizedStore.image, luma := sizedStore.luma
        oldRect := sizedStore.rect, moved := {x: 0, y: 0, w: 60, h: 40}, stable := true
        Loop 16 {
            moved.x := A_Index
            if BackdropRefresh(sizedStore, moved, 5100 + A_Index * 16, scene.dc)
                stable := false
        }
        Check(checks, stable && !BackdropRefresh(sizedStore, moved, 5600, scene.dc) && sizedStore.serial = serial,
            "An open glass surface keeps its sample through size changes and both moving and settled anchors")
        islandFrame := {rect: {x: 0, y: 0, w: 60, h: 40}, scale: 1, backdrop: sizedStore, glassTint: 60}
        before := RenderToCachedBitmap(60, 40, PaintIslandShell.Bind(islandFrame))
        BackdropInvalidate(sizedStore)
        Check(checks, !BackdropRefresh(sizedStore, {x: 0, y: 0, w: 4, h: 4}, 6000, scene.dc)
            && !BackdropRefresh(sizedStore, moved, 6016, scene.dc) && sizedStore.captured
            && sizedStore.serial = serial && sizedStore.image = image && sizedStore.rect = oldRect && sizedStore.luma = luma,
            "Failed and throttled captures keep the last glass texture, origin and tint")
        Check(checks, !BackdropRefresh(sizedStore, moved, 7100, -1) && sizedStore.captured
            && sizedStore.serial = serial && sizedStore.image = image && sizedStore.luma = luma,
            "A GDI copy failure after allocating the replacement preserves the last valid sample")
        after := RenderToCachedBitmap(60, 40, PaintIslandShell.Bind(islandFrame))
        Check(checks, TestPixelArgb(after, 30, 20) = TestPixelArgb(before, 30, 20)
            && TestPixelAlpha(after, 30, 20) = 255 && TestPixelAlpha(after, 0, 0) = 0,
            "A failed refresh keeps the island material and coverage pixel-stable")
        Check(checks, BackdropRefresh(sizedStore, moved, 8200, scene.dc) && sizedStore.serial = serial + 1
            && sizedStore.rect.x = moved.x && sizedStore.w = moved.w && !sizedStore.refresh,
            "A successful capture after backoff replaces the retained sample")
    } finally {
        DisposeCachedBitmap(&before)
        DisposeCachedBitmap(&after)
        FreeBackdrop(sizedStore)
        scene.Dispose()
    }
    TestDockGlassClippedSample(checks)
    TestExpandedDockBackdropRefresh(checks)
    TestPopoverBackdropLifecycle(checks)
}

TestPopoverBackdropLifecycle(checks) {
    monitor := {x: 0, y: 0, w: 224, h: 200}
    main := {x: 32, y: 16, w: 96, h: 28}
    memory := {x: 136, y: 16, w: 32, h: 28}
    island := {x: 176, y: 16, w: 32, h: 28}
    pop := {x: 30, y: 56, w: 184, h: 40}
    canvas := PopoverWindowRect("top", pop, 1)
    display := {fullRect: pop, edge: "top", scale: 1}
    gui := {Hwnd: 0, hides: 0}
    gui.DefineProp("Hide", {Call: (self) => self.hides += 1})
    dock := {base: AIDock.Prototype, dockState: {expanded: true}, expandT: 1, edge: "top", gui: gui,
        fullRect: main, magCanvas: {capX: 4, capY: 4, w: 104, h: 36},
        memIslandRect: memory, memIslandGui: gui, islandRect: island, islandGui: gui, popGui: gui,
        dragging: false, expandMotion: 0, snapMotion: 0, popMotion: 0, highlightMotion: 0,
        magSpringStepped: false, islandMotion: 0, memIslandMotion: 0, pillMotion: 0, contextMenuOpen: false,
        popVisible: false, popHover: 0, popDisplay: 0, popT: 0, settings: DefaultSettings("top")}
    dock.DefineProp("SetPopoverClickThrough", {Call: (*) => 0})
    scene := LayeredSurface()
    bounds := [main, memory, island, canvas]
    stores := [dock.BackdropStore("dock"), dock.BackdropStore("memIsland"),
        dock.BackdropStore("island"), dock.BackdropStore("pop")]
    hidden := [main, memory, island]
    PaintScene(g, withPopover) {
        Gp("GraphicsClear", "Ptr", g, "UInt", 0xFF303840)
        GlassShape(g, 0, 0, monitor.w, 44, 0, 0xFFF0F0F0)
        for rect in hidden
            GlassShape(g, rect.x, rect.y, rect.w, rect.h, 0, 0xFF303840)
        GlassShape(g, 0, 96, monitor.w, 104, 0, 0xFFDFE4EC)
        if withPopover
            GlassShape(g, canvas.x, canvas.y, canvas.w, canvas.h, 0, 0xFFE000D0)
    }
    Poll(slot, now, blockers, foreground := "unchanged foreground") {
        dock.openBackdropSlot := slot - 1
        dock.UpdateOpenBackdrops(now, scene.dc, foreground,
            {bounds: bounds[slot], monitor: monitor, blockers: blockers})
    }
    Sample(store) => store.serial "|" store.luma "|" store.rect.x "|" store.rect.y "|" store.at
        . "|" TestPixelArgb(store.image, 2, 2) "|" TestPixelArgb(store.image, store.w // 2, store.h // 2)
        . "|" TestPixelArgb(store.image, store.w - 3, store.h - 3)
    Stable() {
        for index, store in stores
            if Sample(store) != original[index]
                return false
        return true
    }
    original := [], probes := []
    try {
        scene.RenderToSelf(monitor.w, monitor.h, PaintScene.Bind(, false))
        for index, rect in [dock.DockBackdropRect(), memory, island, pop] {
            BackdropRefresh(stores[index], rect, 1000, scene.dc)
            original.Push(Sample(stores[index]))
        }
        Loop 3 {
            Poll(A_Index, 2000 + (A_Index - 1) * 125, hidden)
            probes.Push(stores[A_Index].followProbe.sourceKey)
        }
        scene.RenderToSelf(monitor.w, monitor.h, PaintScene.Bind(, true))
        dock.popVisible := true, dock.popDisplay := display, dock.popT := 0.5
        dock.popMotion := {from: 0, to: 1, start: 2500}
        Poll(1, 2600, bounds)
        Check(checks, Stable() && dock.openBackdropAt = 2250, "Opening popover keeps all four glass samples")
        dock.popMotion := 0, dock.popT := 1
        Loop 4
            Poll(A_Index, 3000 + (A_Index - 1) * 125, bounds)
        rebased := true
        Loop 3
            rebased := rebased && stores[A_Index].followProbe.sourceKey != probes[A_Index]
        Check(checks, Stable() && rebased && stores[4].followProbe.luma > 0.8,
            "Popover occlusion changes the probe region without replacing any glass pixels")

        dock.StartPopoverDismiss(4000)
        Poll(4, 4050, bounds)
        hiddenAt := 4000 + ComputeAnimDurations(dock.settings).popCloseMs
        dock.UpdateQuotaPopover(0, hiddenAt, 0, 0)
        ; Keep the magenta popover in the DC for the compositor's stale frame after Hide().
        Poll(1, hiddenAt, hidden)
        Check(checks, Stable() && gui.hides = 1 && !dock.popVisible && dock.openBackdropAt = 3375,
            "The hide frame cannot capture stale popover pixels or invalidate its retained backdrop")
        scene.RenderToSelf(monitor.w, monitor.h, PaintScene.Bind(, false))
        Loop 4
            Poll(A_Index, hiddenAt + A_Index * 125, hidden)
        restored := true
        Loop 3
            restored := restored && stores[A_Index].followProbe.sourceKey = probes[A_Index]
        Check(checks, Stable() && restored && dock.openBackdropAt = hiddenAt + 500,
            "The first full refresh round after hide preserves glass brightness, origin and blurred pixels")
        scene.RenderToSelf(monitor.w, monitor.h, (g) => Gp("GraphicsClear", "Ptr", g, "UInt", 0xFFF0F0F0))
        refreshed := true
        Loop 3 {
            Poll(A_Index, hiddenAt + 625 + (A_Index - 1) * 125, hidden)
            refreshed := refreshed && stores[A_Index].serial = 2 && stores[A_Index].luma > 0.85
        }
        Check(checks, refreshed && Sample(stores[4]) = original[4],
            "Real background changes still refresh the dock and both islands after the popover closes")
        dock.popVisible := true, dock.popDisplay := display
        previousSource := stores[1].followProbe.sourceKey
        Poll(1, hiddenAt + 2000, bounds, "new foreground")
        Check(checks, stores[1].serial = 3 && stores[1].followProbe.sourceKey != previousSource,
            "A foreground change still refreshes when the probe region also changes")
    } finally {
        dock.ReleaseBackdrops()
        scene.Dispose()
    }
}

TestExpandedDockBackdropRefresh(checks) {
    scene := LayeredSurface()
    dock := {base: AIDock.Prototype, dockState: {expanded: true}, expandT: 1, edge: "top", gui: {Hwnd: 0},
        fullRect: {x: 16, y: 16, w: 48, h: 24}, magCanvas: {capX: 8, capY: 8, w: 64, h: 40},
        dragging: false, expandMotion: 0, snapMotion: 0, popMotion: 0, highlightMotion: 0,
        magSpringStepped: false, islandMotion: 0, memIslandMotion: 0, pillMotion: 0, contextMenuOpen: false}
    store := dock.BackdropStore("dock"), rect := dock.DockBackdropRect()
    try {
        scene.RenderToSelf(96, 120, (g) => GlassShape(g, 0, 0, 96, 120, 0, 0xFF141414))
        opened := BackdropRefresh(store, rect, 1000, scene.dc)
        dark := store.luma, serial := store.serial
        dock.UpdateOpenBackdrops(2000, scene.dc, "same window and title")
        stable := store.serial = serial
        scene.RenderToSelf(96, 120, (g) => GlassShape(g, 0, 0, 96, 120, 0, 0xFFF0F0F0))
        dock.magSpringStepped := true
        dock.UpdateOpenBackdrops(2500, scene.dc, "same window and title")
        held := store.serial = serial
        dock.magSpringStepped := false
        ; Drive the settled tick to the next main dock slot.
        dock.openBackdropSlot := 4
        dock.UpdateOpenBackdrops(2600, scene.dc, "same window and title")
        Check(checks, opened && stable && held && store.serial = serial + 1
            && dark < 0.15 && store.luma > 0.85 && store.luma - dark > 0.7,
            "An expanded dock follows a dark-to-light background change in the same window after motion settles")
        source := BackdropVisibleSource(rect, rect, {x: 0, y: 0, w: 96, h: 120}, [rect], "top")
        Check(checks, source && source.adjacent && !IntersectBackdropRect(rect, source.rect)
            && BackdropCapture(store, rect, scene.dc, source.rect, source.adjacent) && store.luma > 0.85
            && store.rect.x = rect.x && store.w = rect.w && store.h = rect.h,
            "Visible dock refresh samples outside its window and preserves the texture bounds")
    } finally {
        dock.ReleaseBackdrops()
        scene.Dispose()
    }
}

TestDockGlassClippedSample(checks) {
    wa := {l: 0, t: 0, r: 720, b: 480}
    full := ComputeDockedRect("top", true, wa, 1, 7)
    pill := ComputeDockedRect("top", false, wa, 1, 7, true)
    canvas := ComputeDockCanvasMetrics("top", full, 1)
    dock := {base: AIDock.Prototype, fullRect: full, magCanvas: canvas}
    sample := dock.DockBackdropRect()
    ; The focused pill at the top still covers three pixels of the expanded capsule.
    onScreen := IntersectBackdropRect(sample, {x: 0, y: 0, w: wa.r, h: wa.b})
    clean := GlassClearRect(onScreen, pill.x, pill.y, pill.w, pill.h)
    scene := LayeredSurface(), store := NewBackdrop(), bmp := 0
    try {
        scene.RenderToSelf(wa.r, wa.b, (g) => (
            Gp("GraphicsClear", "Ptr", g, "UInt", 0xFFFF0000),
            GlassShape(g, clean.x, clean.y, clean.w, clean.h, 0, 0xFFBCCCDC)))
        Check(checks, clean.y = 13 && clean.y > full.y && BackdropCapture(store, sample, scene.dc, clean)
            && store.w = canvas.w && store.h = canvas.h && Abs(store.luma - 0.79119) < 0.002,
            "Top dock keeps its full sample grid and measures only the clean capsule")
        apps := []
        Loop 7
            apps.Push({name: "App " A_Index, badge: ""})
        frame := {edge: "top", rect: full, full: full, canvas: canvas, scale: 1, apps: apps, icons: [],
            windows: [0, 0, 0, 0, 0, 0, 0], quotas: Map(), backdrop: store, backdropOrigin: dock.DockBackdropOrigin(),
            magLayout: ComputeMagLayout("top", full, 7, 1, [1, 1, 1.1, 1.44, 1.1, 1, 1]),
            expandT: 1, surfaceDepth: 0, glassTint: 60, glassOpacity: 55,
            sticky: false, active: 0, selection: 0, highlight: 0, hover: 0, snapHint: "", dragging: false}
        bmp := RenderToCachedBitmap(canvas.w, canvas.h, PaintDockGlass.Bind(frame))
        midX := canvas.capX + full.w // 2
        topAlpha := TestPixelAlpha(bmp, midX, canvas.capY + 2)
        cornerAlpha := TestPixelAlpha(bmp, canvas.capX + frame.magLayout.capsule.x + 3, canvas.capY + 2)
        waveAlpha := TestPixelAlpha(bmp, midX, canvas.capY + full.h + 2)
        marginAlpha := TestPixelAlpha(bmp, midX, canvas.h - 1)
        Check(checks, topAlpha >= 200 && cornerAlpha < 80,
            "Top dock keeps its curved outline after source occlusion: " topAlpha "/" cornerAlpha)
        Check(checks, waveAlpha >= 200 && marginAlpha = 0,
            "Top dock has room for the lower magnification wave: " waveAlpha "/" marginAlpha)
    } finally {
        DisposeCachedBitmap(&bmp)
        FreeBackdrop(store)
        scene.Dispose()
    }
}

RunDeckLiquidChecks(checks) {
    scale := 4, r := 122, origin := 160
    stroke := Round(3.8 * scale), width := DeckTubeWidth(stroke, scale), channel := width - 4.15 * scale
    context := {scale: scale, opacity: 1.0, overlap: 0.0, xf: {m11: 1, m12: 0, m21: 0, m22: 1}, nowMs: 0}
    Draw(progress, g) {
        Gp("TranslateWorldTransform", "Ptr", g, "Float", origin, "Float", origin, "Int", 0)
        PaintDeckGlassTube(g, r, -90, 180, stroke, 0xFF38BDF8, progress, context)
    }
    AlphaAt(bmp, deg, offset := 0) {
        rad := deg * 0.0174532925199433
        return TestPixelAlpha(bmp, Round(origin + (r + offset) * Cos(rad)), Round(origin + (r + offset) * Sin(rad)))
    }
    first := second := 0
    try {
        first := RenderToCachedBitmap(320, 320, Draw.Bind(0.7))
        x := origin + Round(1.35 * scale), y := origin - r
        dx := Round(channel * 0.39), dy := Round(channel * 0.34)
        Check(checks, TestPixelAlpha(first, x - dy, y) > TestPixelAlpha(first, x - dy, y + dx) + 32,
            "R8 liquid start has a circular cap")
        w := Round(width * 0.41)
        Check(checks, TestPixelAlpha(first, origin - w, y) > 0 && TestPixelAlpha(first, origin - w, y + w) = 0,
            "R8 glass wall has a circular cap")
        Check(checks, AlphaAt(first, -11) > AlphaAt(first, -11, -0.42 * channel) + 35
            && AlphaAt(first, -11) > AlphaAt(first, -11, 0.42 * channel) + 35,
            "R8 liquid cross section is brightest at the center")
        context.nowMs := 3100
        second := RenderToCachedBitmap(320, 320, Draw.Bind(0.7))
        Check(checks, AlphaAt(first, -63) > AlphaAt(second, -63) + 5
            && AlphaAt(second, 9) > AlphaAt(first, 9) + 5 && AlphaAt(first, 60) = AlphaAt(second, 60),
            "R8 liquid glint travels within the filled arc")
    } finally {
        DisposeCachedBitmap(&first)
        DisposeCachedBitmap(&second)
    }
}

PaintUnfoldingGlass(bmp, curRect, fullRect, scale, t,
    radius, fillTop, fillBot, rimColor, inset, g) {
    if t >= 0.995 && curRect.w = fullRect.w && curRect.h = fullRect.h
        return PaintCachedGlass(bmp, curRect, g)

    p := inset * scale
    w := Max(1, curRect.w - 2 * p), h := Max(1, curRect.h - 2 * p)
    r := Max(1, Min(radius * scale, w / 2, h / 2))
    shellPath := CreateRoundedRectPath(p, p, w, h, r)
    try {
        contentA := UnfoldContentAlpha(t)
        if contentA > 0.01 {
            xf := UnfoldContentTransform(curRect, fullRect, p)
            Gp("SetClipPath", "Ptr", g, "Ptr", shellPath, "Int", 0)
            try GlassImage(g, bmp, xf.dx, xf.dy, xf.w, xf.h, contentA, true)
            finally Gp("ResetClip", "Ptr", g)
        }
    } finally Gp("DeletePath", "Ptr", shellPath)
}

PaintCachedGlass(bmp, rect, g) {
    Gp("DrawImageRectI", "Ptr", g, "Ptr", bmp, "Int", 0, "Int", 0, "Int", rect.w, "Int", rect.h)
}
TestSettingsAndUi(checks, apps, wa, process) {
    global GlassTintPct
    GdiCount() => DllCall("GetGuiResources", "Ptr", process, "UInt", 0, "UInt")
    ; Reading status interrupts PaintSettingsGlass after scaling and before the tab controls.
    ReenterOnStatus(target, probe, self) {
        probe.attempted := target.painting
        result := target.RenderToSelf(1240, 952, (g) => probe.ran := true)
        probe.blocked := target.painting && result = target.image
        matrix := 0, elements := Buffer(24)
        Gp("CreateMatrix", "Ptr*", &matrix)
        try {
            Gp("GetWorldTransform", "Ptr", target.graphics, "Ptr", matrix)
            Gp("GetMatrixElements", "Ptr", matrix, "Ptr", elements)
            probe.scaled := NumGet(elements, 0, "Float") = 2.0 && NumGet(elements, 12, "Float") = 2.0
        } finally Gp("DeleteMatrix", "Ptr", matrix)
        return "Saved"
    }

    RegionDiffers(a, b, x, y, w, h, step := 3) {
        Loop h {
            py := y + A_Index - 1
            Loop w {
                px := x + A_Index - 1
                if Mod(px, step) = 0 && Mod(py, step) = 0 && TestPixelArgb(a, px, py) != TestPixelArgb(b, px, py)
                    return true
            }
        }
        return false
    }

    FxSampleFrame(layout, badge, icons, fx) {
        return {layout: layout, badge: badge, icons: icons, hoverKey: "nav.More",
            status: "Saved", surfaceDepth: 0, fx: fx}
    }

    RichFxSampleFrame(layout, badge, icons) {
        fx := {seg: Map(), knob: Map(), thumb: Map(), morph: Map(), hover: Map(), pulse: Map(), grab: Map(), pressKey: "", press: 0.0}
        return {layout: layout, badge: badge, icons: icons, hoverKey: "", status: "Saved", surfaceDepth: 0, fx: fx}
    }

    for item in [["expandMs", " 550 MS ", 550], ["magRadius", "1.57x", 1.57], ["magLift", "12 px", 12],
        ["contextRefreshSec", "10 s", 10], ["warnTokensK", "80K", 80], ["glassOpacity", "92%", 92],
        ["glassTint", "120%", 120], ["glassTint", "200", 140], ["glassTint", "10", 60],
        ["jellyBounce", "150", 100], ["jellyBounce", "-10", 0], ["jellyBounce", "65%", 65],
        ["breathScale", "40%", 40], ["breathScale", "-5", 0], ["breathScale", "150", 100],
        ["expandMs", "-4", 150], ["expandMs", "9999", 800], ["magMaxScale", "1.456", 1.46]] {
        parsed := ParseAndClampSettingInput(item[1], item[2])
        Check(checks, parsed.ok && parsed.value = item[3], "Numeric input " item[2])
    }
    for invalid in ["", " ms ", "hello", "1.2.3", "55msx"]
        Check(checks, !ParseAndClampSettingInput("expandMs", invalid).ok, "Reject numeric input " invalid)
    Check(checks, SettingStepSize("magRadius") = 0.05 && SettingStepSize("quotaRefreshSec") = 5 && SettingStepSize("jellyBounce") = 5 && SettingStepSize("breathScale") = 5
        && SettingStepSize("expandMs") = 10 && SettingStepSize("warnPct") = 1, "Numeric step sizes")
    for ext in ["ico", "png"]
        Check(checks, !!FileExist(A_ScriptDir "\assets\icons\ai-dock." ext), "Settings asset " ext)
    path := A_Temp "\ai-dock-settings-" DllCall("GetCurrentProcessId") ".tmp"
    s := DefaultSettings("right")
    Check(checks, s.edge = "right" && s.magEnabled && s.magMaxScale = 1.44 && s.magLift = 13
        && s.magRadius = 1.65 && s.glassOpacity = 88 && s.glassTint = 100 && !s.surfaceDepth && s.breathLevel = 1 && s.breathScale = 40 && s.hideDelayMs = 400
        && s.expandMs = 420 && s.collapseMs = 280 && s.jellyBounce = 40 && s.controlMotion = 2 && s.controlMorph
        && s.popoverDelayMs = 300 && s.showTelemetryPill && s.showSecondIsland && s.quotaRefreshSec = 60
        && s.contextRefreshSec = 5 && s.warnTokensK = 150 && s.critTokensK = 250
        && s.warnPct = 50 && s.critPct = 75 && !s.appOrder.Length && !s.disabledApps.Count, "Settings defaults")
    Check(checks, s.codexCliRoute = "openai" && NormalizeCodexRoute("TANGMAO") = "tangmao"
        && NormalizeCodexRoute(" tangmao ") = "tangmao" && NormalizeCodexRoute("weird") = "openai"
        && NormalizeCodexRoute("") = "openai" && CodexRouteLabel("tangmao") = "TANGMAO"
        && CodexRouteLabel("openai") = "OpenAI" && SettingsCodexRoute({}) = "openai", "Codex route helpers")
    durs := ComputeAnimDurations({expandMs: 320, collapseMs: 190})
    Check(checks, durs.islandOpenMs = 240 && durs.islandCloseMs = 150 && durs.popOpenMs = 220
        && durs.popCloseMs = 140, "Legacy animation durations")
    durs := ComputeAnimDurations(s)
    Check(checks, durs.islandOpenMs > 240 && durs.islandCloseMs > 150 && durs.popOpenMs > 220
        && durs.popCloseMs > 140, "Default animation durations scale up")
    Check(checks, durs.settingsOpenMs = 386 && durs.settingsCloseMs = 266, "Default settings unfold durations")
    durs := ComputeAnimDurations({expandMs: 800, collapseMs: 500})
    Check(checks, durs.settingsOpenMs = 736 && durs.settingsCloseMs = 475, "Slow settings unfold durations")
    durs := ComputeAnimDurations({expandMs: 150, collapseMs: 800})
    Check(checks, durs.settingsOpenMs = 360 && durs.settingsCloseMs = 620, "Settings unfold duration limits")
    Check(checks, durs.islandOpenMs = 113 && durs.islandCloseMs = 620 && durs.popOpenMs = 103
        && durs.popCloseMs = 560, "Animation durations at slider limits")
    for missing in [0, {}] {
        durs := ComputeAnimDurations(missing)
        Check(checks, durs.expandMs = 420 && durs.collapseMs = 280, "Animation defaults for missing settings " A_Index)
    }
    try {
        s.appOrder := ["codex", "unknown", "CODEX", "Gemini"]
        s.disabledApps["gEmInI"] := true
        s.magEnabled := false
        s.expandMs := 510, s.collapseMs := 235, s.breathScale := 65, s.surfaceDepth := 1
        s.controlMotion := 1, s.controlMorph := false
        routed := CloneSettings(s), routed.codexCliRoute := "tangmao"
        SaveSettings(path, routed)
        copy := LoadSettings(path)
        Check(checks, copy.edge = "right" && !copy.magEnabled && copy.magMaxScale = 1.44
            && copy.expandMs = 510 && copy.collapseMs = 235 && copy.breathScale = 65 && copy.surfaceDepth = 1
            && copy.controlMotion = 1 && !copy.controlMorph && copy.codexCliRoute = "tangmao"
            && copy.appOrder[4] = "Gemini" && copy.disabledApps.Has("GEMINI"), "Settings round trip")
        ini := FileRead(path)
        Check(checks, RegExMatch(ini, "m)^\[Settings\]$") && RegExMatch(ini, "m)^codexCliRoute=tangmao$"),
            "Route stored in the Settings section")
        copy.critTokensK := 1, copy.warnTokensK := 999, copy.warnPct := 90, copy.critPct := 30
        copy.magMaxScale := 2, copy.magLift := -5, copy.hideDelayMs := 0, copy.contextRefreshSec := 90
        copy.expandMs := 50, copy.collapseMs := 1200, copy.breathScale := 150, copy.surfaceDepth := 9, copy.controlMotion := 99
        copy.codexCliRoute := "weird"
        SaveSettings(path, copy)
        copy := LoadSettings(path)
        Check(checks, copy.warnTokensK = 300 && copy.critTokensK = 325 && copy.warnPct = 80 && copy.critPct = 85
            && copy.expandMs = 150 && copy.collapseMs = 800 && copy.breathScale = 100 && copy.surfaceDepth = 1
            && copy.magMaxScale = 1.65 && !copy.magLift && copy.hideDelayMs = 100 && copy.contextRefreshSec = 30
            && copy.controlMotion = 2 && copy.codexCliRoute = "openai",
            "Settings clamp and replace")
        copy.surfaceDepth := -2
        SaveSettings(path, copy)
        Check(checks, LoadSettings(path).surfaceDepth = 0, "Surface depth lower clamp")
    } finally {
        if FileExist(path)
            FileDelete(path)
    }
    data := ResolveEffectiveApps(apps, s)
    Check(checks, data.orderedAll.Length = apps.Length && data.orderedAll[1].name = "Codex"
        && data.orderedAll[2].name = "Gemini" && data.enabled[2].name = "ChatGPT"
        && data.enabled.Length = apps.Length - 1, "Settings app order and filtering")
    for app in apps
        s.disabledApps[app.name] := true
    data := ResolveEffectiveApps(apps, s)
    Check(checks, data.enabled.Length = 1 && data.enabled[1].name = "Codex" && !data.disabled.Has("codex"),
        "Settings keep first enabled")
    ctx := {ok: true, hasTokens: true, tokens: 300000, pct: 78}
    Check(checks, ComputeContextTier(ctx, copy) = 1 && ComputeContextTier(0, copy) = 0, "Custom token warning")
    ctx.tokens := 325000
    Check(checks, ComputeContextTier(ctx, copy) = 2, "Custom token critical")
    ctx.hasTokens := false, ctx.pct := 85
    Check(checks, ComputeContextTier(ctx, copy) = 2, "Custom ratio critical")
    off := StepBreathState(NewBreathState(), 1, 1, 10, 8, 0, 1, true, 2, 0)
    Check(checks, off.wave = 0.5 && !off.energy && off.alpha = 0.78 && off.floatPx = 0, "Breathing off")
    subtleState := NewBreathState(), vividState := NewBreathState()
    far := StepBreathState(NewBreathState(), 1, 1, 16, 16, 400, 1, true)
    subtlePeak := vividPeak := -1, smooth := true
    Loop 400 {
        subtle := StepBreathState(subtleState, 1, 1, A_Index * 16, 16, 0, 1, true)
        vivid := StepBreathState(vividState, 1, 1, A_Index * 16, 16, 0, 1, true, 0, 2)
        if A_Index = 1
            Check(checks, subtle.energy > far.energy && subtle.floatPx > far.floatPx, "Proximity lifts pill")
        ; Measure continuous breathing separately from the transient double nudge.
        smooth := smooth && subtle.baseFloatPx >= -0.5 && subtle.baseFloatPx <= 6
            && (A_Index = 1 || Abs(subtle.baseFloatPx - previousFloat) < 0.3)
        previousFloat := subtle.baseFloatPx
        subtlePeak := Max(subtlePeak, subtle.baseFloatPx)
        vividPeak := Max(vividPeak, vivid.baseFloatPx)
    }
    Check(checks, smooth && subtlePeak > 4 && vividPeak > subtlePeak, "Smooth subtle float and higher vivid peak")
    for edge in ["left", "right", "top", "bottom"] {
        fits := hits := clears := true
        pill := ComputeDockedRect(edge, false, wa, 1.5, apps.Length)
        shifted := ApplyBreathFloat(pill, edge, 2, 1.5)
        Check(checks, shifted.x - pill.x = (edge = "left" ? 3 : edge = "right" ? -3 : 0)
            && shifted.y - pill.y = (edge = "top" ? 3 : edge = "bottom" ? -3 : 0)
            && shifted.w = pill.w && shifted.h = pill.h && shifted.vertical = pill.vertical, "Inward float " edge)
        baseLength := pill.vertical ? pill.h : pill.w
        for bs in [40, 100] {
            previous := baseLength
            for floatPx in [2, 8, 22] {
                r := ApplyBreathFloat(pill, edge, floatPx, 1.5, bs)
                lower := ApplyBreathFloat(pill, edge, floatPx, 1.5, bs = 100 ? 40 : 0)
                length := pill.vertical ? r.h : r.w
                offset := pill.vertical ? r.y - pill.y : r.x - pill.x
                Check(checks, (pill.vertical ? r.w = pill.w : r.h = pill.h)
                    && length > previous && length > (pill.vertical ? lower.h : lower.w)
                    && Abs(offset + (length - baseLength) / 2) <= 0.5,
                    "Centered breath stretch " edge " scale=" bs " float=" floatPx)
                previous := length
            }
            r := ApplyBreathFloat(pill, edge, 0, 1.5, bs)
            Check(checks, r.x = pill.x && r.y = pill.y && r.w = pill.w && r.h = pill.h,
                "Breath returns to rest " edge " scale=" bs)
        }
        for scale in [1, 1.25, 1.5, 2] {
            full := ComputeDockedRect(edge, true, wa, scale, apps.Length)
            canvas := ComputeDockCanvasMetrics(edge, full, scale, 1.65, 22)
            layout := ComputeMagLayout(edge, full, apps.Length, scale, 0, 1.65, 22)
            targets := NewMagState(apps.Length).scales
            Loop 74 * (apps.Length - 1) + 1 {
                first := layout.items[1].base
                axis := (full.vertical ? first.y : first.x) + (A_Index - 1) * scale
                for i, item in layout.items
                    targets[i] := ComputeMagTargetScale(axis, full.vertical ? item.base.y : item.base.x, 2.2 * 74 * scale, 1.65)
                UpdateMagLayout(layout, full, scale, targets, 1.65, 22)
                grip := layout.grip, cap := layout.capsule
                hits := hits && HitTestMagLayout(layout, grip.x + grip.w / 2, grip.y + grip.h / 2) = -1
                    && HitTestMagLayout(layout, grip.x + grip.w - 9 * scale, grip.y + grip.h - 9 * scale) = -1
                    && HitTestMagLayout(layout, layout.items[1].cx, layout.items[1].cy) = 1
                fits := fits && cap.x > -canvas.padL && cap.y > -canvas.padT
                    && cap.x + cap.w < full.w + canvas.padR && cap.y + cap.h < full.h + canvas.padB
                for item in layout.items {
                    radius := item.rOuter + Round(4 * scale) * (1 + 0.35 * (item.scale - 1)) / 2
                    distance := Abs(item.dotX - item.cx) + Abs(item.dotY - item.cy)
                    near := edge = "left" || edge = "top"
                    innerRim := near ? (full.vertical ? full.w : full.h) + item.rimBulge : -item.rimBulge
                    clears := clears && Abs(Abs(item.barAxis - innerRim) - 5.8 * scale) < 0.0001
                        && (item.factor > 0 || distance > radius + Round(3 * scale) / 2)
                    fits := fits && item.cx - radius > -canvas.padL && item.cy - radius > -canvas.padT
                        && item.cx + radius < full.w + canvas.padR && item.cy + radius < full.h + canvas.padB
                }
            }
        }
        Check(checks, hits, "Grip and first app " edge)
        Check(checks, clears, "Indicator follows shelf and clears resting ring " edge)
        Check(checks, fits, "Maximum zoom and lift inside canvas " edge)
    }
    before := DllCall("GetGuiResources", "Ptr", process, "UInt", 0, "UInt")
    ; Exercise the real apply callback with inert timers and no desktop window scan.
    owner := {base: AIDock.Prototype, scale: 1.5, rawScale: 1.5, allApps: apps, allIcons: Map(), settings: DefaultSettings(),
        settingsPath: path, statePath: path ".state", appStateStore: Map(), wantedExes: Map(), magFrame: {},
        edge: "left", wa: wa, contexts: Map(), contextRevision: 0, lastContextRefresh: 0, expandT: 1, expandMotion: 0,
        pillMorphT: 0, islandRect: 0, popVisible: false, dockCacheBmp: 0, pillCacheBmp: 0, islandCacheBmp: 0,
        dockSurface: LayeredSurface(), popDisplay: 0, popMotion: 0, popCacheBmp: 0, framePeriod: 8, quotaTimer: (*) => 0, startupLink: path ".lnk", dragging: false,
        dockState: {expanded: true, stickyOpen: true}, snapMotion: 0, contextMenuOpen: false, contextMenu: 0}
    owner.DefineProp("RefreshWindows", {Call: (*) => 0})
    for i, icon in LoadDockIcons(apps, 69) {
        owner.allIcons[apps[i].name] := icon
        owner.appStateStore[apps[i].name] := {hwnd: i, appId: "app" i}
    }
    win := SettingsWindow(owner, ObjBindMethod(owner, "OnSettingsChanged"))
    try {
        area := {l: -1200, t: -100, r: 0, b: 800}
        peak := EvalAppleSpring(0.26, 100)
        for scale in [1, 1.25, 1.5, 2] {
            for edge in ["top", "bottom", "left", "right"] {
                anchor := ComputeDockedRect(edge, true, wa, scale, apps.Length)
                target := ComputeSettingsTargetRect(edge, anchor, wa, scale, Round(620 * scale), Round(476 * scale))
                start := ComputeSettingsAnimatedRect(target, scale, 0, anchor)
                over := ComputeSettingsAnimatedRect(target, scale, peak, anchor, edge)
                rest := ComputeSettingsAnimatedRect(target, scale, 1, anchor)
                centered := target.x = wa.l + (wa.r - wa.l - target.w) // 2
                    && target.y = wa.t + (wa.b - wa.t - target.h) // 2
                switch edge {
                    case "top":
                        aligned := start.y + start.h = anchor.y + anchor.h && centered
                            && over.x = target.x && over.y = target.y && over.w = target.w && over.h = target.h
                    case "bottom":
                        aligned := start.y = anchor.y && centered
                            && over.x = target.x && over.y = target.y && over.w = target.w && over.h = target.h
                    case "left":
                        aligned := start.x + start.w = anchor.x + anchor.w && centered
                            && over.x = target.x && over.y = target.y && over.w = target.w && over.h = target.h
                    case "right":
                        aligned := start.x = anchor.x && centered
                            && over.x = target.x && over.y = target.y && over.w = target.w && over.h = target.h
                }
                side := edge = "left" || edge = "right"
                Check(checks, side ? start.h = Round(target.h * 0.24) && start.w = Max(Round(42 * scale), Round(anchor.w * 0.6))
                    : start.w = Round(target.w * 0.24) && start.h = Max(Round(42 * scale), Round(anchor.h * 0.6)),
                    "Settings narrow origin " edge " scale=" scale)
                Check(checks, aligned && rest.x = target.x && rest.y = target.y && rest.w = target.w && rest.h = target.h,
                    "Settings unfold clamps the spring and settles " edge " scale=" scale)
            }
            layout := BuildContextMenuLayout(true, scale)
            valid := layout.items.Length = 4 && layout.items[2].checked && !BuildContextMenuLayout(false, scale).items[2].checked
                && layout.items[4].label = "Hide Dock" && layout.h = 162
            for i, key in ["settings", "pin", "refresh", "hide"] {
                cy := [25, 69, 103, 137][i]
                valid := valid && ContextMenuHitTest(layout, 103 * scale, cy * scale) = key
                    && ContextMenuHitTest(layout, 200 * scale, cy * scale) = ""
            }
            Check(checks, valid && ContextMenuHitTest(layout, 50 * scale, 47 * scale) = ""
                && ContextMenuHitTest(layout, 6 * scale, 8 * scale) = "settings", "Menu hit zones scale=" scale)
            margin := Round(10 * scale)
            tl := ComputeContextMenuRect(-1200, -100, "bottom", area, scale)
            br := ComputeContextMenuRect(0, 800, "right", area, scale)
            Check(checks, tl.x = area.l + margin && tl.y = area.t + margin && !tl.originX && !tl.originY
                && br.x + br.w = area.r - margin && br.y + br.h = area.b - margin && br.originX = 1 && br.originY = 1,
                "Menu clamps to work area scale=" scale)
            full := ComputeContextMenuRect(-600, 300, "left", area, scale)
            above := ComputeContextMenuRect(-60, 400, "bottom", area, scale)
            start := ComputeContextMenuAnimatedRect(full, scale, 0)
            bottomStart := ComputeContextMenuAnimatedRect(above, scale, 0)
            over := ComputeContextMenuAnimatedRect(full, scale, peak)
            rest := ComputeContextMenuAnimatedRect(full, scale, 1)
            Check(checks, full.x = -600 - Round(16 * scale) && full.y = 300 + Round(6 * scale)
                && above.x + above.w = -60 + Round(16 * scale) && above.y + above.h = 400 - Round(6 * scale)
                && start.w < full.w && start.y < full.y && bottomStart.y + bottomStart.h > above.y + above.h
                && over.w > full.w && over.h > full.h && rest.x = full.x && rest.y = full.y && rest.w = full.w && rest.h = full.h,
                "Menu flips, springs and settles scale=" scale)
        }
        clamped := ComputeSettingsTargetRect("right", {x: -1200, y: -100, w: 92, h: 92}, area, 1, 620, 476)
        Check(checks, clamped.x = -910 && clamped.y = 112, "Settings centers on negative monitor coordinates")
        source := {x: -1000, y: 2000}
        pulled := ComputeSettingsAnimatedRect(win.rect, win.scale, 0, source)
        plain := ComputeSettingsAnimatedRect(win.rect, win.scale, 0)
        over := ComputeSettingsAnimatedRect(win.rect, win.scale, peak, source)
        rest := ComputeSettingsAnimatedRect(win.rect, win.scale, 1, source)
        Check(checks, pulled.w < rest.w && pulled.x = plain.x - Round(70 * win.scale)
            && pulled.y = plain.y + Round(52 * win.scale) && over.w = rest.w && over.h = rest.h
            && over.x = rest.x && over.y = rest.y
            && rest.x = win.rect.x && rest.y = win.rect.y && rest.w = win.rect.w && rest.h = win.rect.h,
            "Settings directional pull, default offset and clamped spring")
        baseline := GdiCount()
        full := ComputeContextMenuRect(-600, 300, "left", area, owner.scale)
        frame := {layout: BuildContextMenuLayout(true, owner.scale), hoverKey: "pin"}
        painted := DrawDockDib(full, PaintContextMenuGlass.Bind(frame))
        frame.pressKey := "pin", frame.glassOpacity := 55
        frame.glowMs := 1300, frame.pointerLocal := {x: 45, y: 4}
        painted := painted && DrawDockDib(full, PaintContextMenuGlass.Bind(frame))
        delta := GdiCount() - baseline
        Check(checks, painted && delta = 0, "Menu off-screen hover and press GDI delta " delta)

        ; Build the real menu without displaying it or activating Settings.
        foreground := DllCall("GetForegroundWindow", "Ptr")
        baseline := GdiCount()
        popup := owner.contextMenu := DockContextMenu(owner)
        try {
            popup.fullRect := full, popup.opened := true
            popup.motion := {from: 0, to: 1, start: 100}
            popup.EnsureCache()
            cached := popup.cacheBmp
            popup.Step(100)
            Check(checks, cached && popup.cacheBmp = cached && popup.IsAnimating() && popup.IsOpen()
                && popup.curRect.w < full.w && !DllCall("IsWindowVisible", "Ptr", popup.gui.Hwnd), "Hidden menu opening cache")
            popup.motion.from := 0.25
            popup.Step(100)
            Check(checks, popup.t = 0.25 && popup.surface.lastBmp = cached && popup.cacheBmp = cached,
                "Menu unfolding reuses the cached interior")
            popup.Step(1000)
            Check(checks, popup.IsVisible() && !popup.IsAnimating() && popup.curRect.w = full.w
                && popup.surface.lastBmp = cached, "Menu settles using cached bitmap")
            popup.Step(1024)
            popup.Step(1032)
            popup.Step(1052)
            Check(checks, popup.cacheBmp = cached && popup.surface.lastBmp = cached,
                "Menu stays on the static interior with no idle repaint")
            ; Route the real action into a recorder so Show and WinActivate stay outside the test.
            owner.settingsWin := {Show: (self, pt) => self.origin := pt}
            owner.OpenSettings("Settings...", 2, 0)
            Check(checks, owner.settingsWin.origin = 0, "Tray Settings uses default animation origin")
            rowX := Round(103 * owner.scale), rowY := Round(25 * owner.scale)
            point := rowX | (rowY << 16)
            popup.Mouse(0, rowX | (Round(69 * owner.scale) << 16), 0x201, popup.gui.Hwnd)
            popup.Mouse(0, point, 0x202, popup.gui.Hwnd)
            Check(checks, popup.IsOpen() && !owner.settingsWin.origin, "Menu ignores release on a different row")
            popup.Mouse(0, point, 0x201, popup.gui.Hwnd)
            popup.Mouse(0, point, 0x202, popup.gui.Hwnd)
            origin := owner.settingsWin.origin
            Check(checks, origin && origin.x = full.x + rowX && origin.y = full.y + rowY && !popup.IsOpen(),
                "Menu Settings transition starts at row center")
            popup.Step(popup.motion.start + 30)
            Check(checks, !popup.IsOpen() && popup.IsAnimating() && popup.t > 0 && popup.t < 1, "Menu spring close")
            popup.Step(popup.motion.start + 1000)
            Check(checks, !popup.IsVisible() && !popup.cacheBmp && !DllCall("IsWindowVisible", "Ptr", popup.gui.Hwnd),
                "Menu releases cache after close")
            popup.scale := 2
            popup.opened := true, popup.t := 1
            popup.Step(2000)
            popup.OnDisplayChange(1.5)
            Check(checks, popup.scale = 1.5 && !popup.cache.image && !popup.surface.dc && !popup.IsOpen(),
                "Display change clears menu surfaces and closes menu")
            Check(checks, !popup.cacheBmp && !popup.IsVisible() && !DllCall("IsWindowVisible", "Ptr", popup.gui.Hwnd),
                "Immediate menu close stays hidden")
        } finally {
            popup.Dispose()
            owner.contextMenu := owner.settingsWin := 0
        }
        delta := GdiCount() - baseline
        Check(checks, delta = 0 && foreground = DllCall("GetForegroundWindow", "Ptr"), "Menu lifecycle preserves focus, GDI delta " delta)
        Check(checks, win.badge && win.handles.Length = 2, "Settings PNG and both window icons loaded")
    for page in SettingsPages() {
        layout := BuildSettingsLayout(page, s, data, owner.scale)
        frame := {layout: layout, badge: win.badge, icons: owner.allIcons, hoverKey: "close", status: "Saved",
            glassTint: s.glassTint, settings: s}
        if page = "Appearance" {
            Check(checks, layout.rows.Length = 8 && layout.rowStep = 38 && layout.rows[1].label = "Dock Edge"
                && layout.rows[4].label = "Glass Frost" && layout.rows[5].label = "Surface Depth"
                && layout.rows[8].label = "Context Island When Open"
                && !layout.controls.Has("expandMs") && !layout.controls.Has("borderGlow") && !layout.controls.Has("glowNeon"),
                "Eight appearance rows keep only the settings that change the look")
            hints := true
            for row in layout.rows
                hints := hints && layout.controls.Has("hint." row.key) && SettingsHints().Has(row.key)
            Check(checks, hints, "Every appearance row has a hint button and a text")
            s.magEnabled := false
            Check(checks, BuildSettingsLayout(page, s, data, owner.scale).controls["magMaxScale"].locked,
                "Peak zoom locks while fisheye magnification is off")
            s.magEnabled := true
        } else if page = "More" {
            Check(checks, layout.controls.Has("expandMs") && layout.controls.Has("codexCliRoute.2")
                && layout.controls.Has("startup") && layout.controls.Has("reset")
                && layout.controls["codexCliRoute.1"].label = "OpenAI" && layout.controls["codexCliRoute.2"].label = "TANGMAO"
                && layout.controls["codexCliRoute.1"].value = "openai" && layout.controls["codexCliRoute.1"].selected
                && !layout.controls["codexCliRoute.2"].selected && layout.controls["controlMotion.1"].label = "Off"
                && layout.controls["controlMorph"].kind = "toggle",
                "More Settings holds the fine tuning, the CLI route and startup")
            hints := true
            for row in layout.rows
                if row.HasOwnProp("key")
                    hints := hints && layout.controls.Has("hint." row.key) && SettingsHints().Has(row.key)
            Check(checks, hints, "Every More Settings row has a hint button and a text")
        } else
            Check(checks, layout.rows.Length = data.orderedAll.Length && layout.HasOwnProp("shortcutsY"),
                "Apps page lists every app with its shortcuts")
        valid := true
        for key, c in layout.controls {
            hit := SettingsHitTest(layout, (c.x + c.w / 2) * layout.scale, (c.y + c.h / 2) * layout.scale)
            if hit != (c.locked ? "" : key)
                valid := key ":" hit
        }
        Check(checks, valid = true, "Settings control geometry " page (valid = true ? "" : " (" valid ")"))
        Check(checks, DrawDockDib(win.rect, PaintSettingsGlass.Bind(frame)), "Settings off-screen " page)
        win.surface.PresentPainted(win.rect, PaintSettingsGlass.Bind(frame), win.gui.Hwnd)
    }
    Check(checks, SettingsWrap("one two three four five six", 9).Length = 4, "Hint text wraps to the card width")
    paintBase := GdiCount()
    clean := LayeredSurface(), interrupted := LayeredSurface()
    try {
        scale := 2.0
        sample := {layout: BuildSettingsLayout("Appearance", s, data, scale), badge: win.badge,
            icons: owner.allIcons, hoverKey: "close", status: "Saved"}
        reference := clean.RenderToSelf(1240, 952, PaintSettingsGlass.Bind(sample))
        probe := {attempted: false, ran: false, blocked: false, scaled: false}
        sample.DefineProp("status", {Get: ReenterOnStatus.Bind(interrupted, probe)})
        actual := interrupted.RenderToSelf(1240, 952, PaintSettingsGlass.Bind(sample))
        Check(checks, probe.attempted && probe.blocked && !probe.ran && probe.scaled && !interrupted.painting,
            "Nested Settings render blocked with 2x transform intact")
        for pt in [[84, 103], [168, 207], [336, 414], [1180, 58]]
            Check(checks, TestPixelArgb(actual, pt[1], pt[2]) = TestPixelArgb(reference, pt[1], pt[2]),
                "Settings matches clean 2x render at " pt[1] "," pt[2])
    } finally {
        interrupted.Dispose()
        clean.Dispose()
    }
    Check(checks, GdiCount() = paintBase && !DllCall("IsWindowVisible", "Ptr", win.gui.Hwnd),
        "Nested render stays hidden with zero GDI delta")
    depthBase := GdiCount()
    sLayout := BuildSettingsLayout("Appearance", s, data, 1)
    sf0 := {layout: sLayout, badge: win.badge, icons: owner.allIcons, hoverKey: "nav.More", status: "Saved", surfaceDepth: 0,
        glassTint: s.glassTint, settings: s}
    sf1 := sf0.Clone(), sf1.surfaceDepth := 1
    sb0 := RenderToCachedBitmap(620, 476, PaintSettingsGlass.Bind(sf0))
    sb1 := RenderToCachedBitmap(620, 476, PaintSettingsGlass.Bind(sf1))
    try Check(checks, TestPixelArgb(sb0, 310, 150) != TestPixelArgb(sb1, 310, 150)
        && TestPixelArgb(sb0, 310, 380) != TestPixelArgb(sb1, 310, 380),
        "Settings Liquid vs Sculpted depth rendering differs")
    finally {
        DisposeCachedBitmap(&sb0)
        DisposeCachedBitmap(&sb1)
    }
    ; Without a backdrop behind it the panel falls back to the neutral plate, opaque inside its
    ; outline and clear outside it.
    plateBmp := RenderToCachedBitmap(620, 476, PaintSettingsGlass.Bind(sf0))
    try Check(checks, TestPixelAlpha(plateBmp, 310, 240) = 255 && TestPixelAlpha(plateBmp, 100, 300) = 255
        && TestPixelAlpha(plateBmp, 0, 0) = 0, "Settings panel stays covered with a transparent corner")
    finally DisposeCachedBitmap(&plateBmp)
    probeStore := NewBackdrop()
    try {
        probeStore.captured := true
        probeStore.image := RenderToCachedBitmap(620, 476, (g) => GlassShape(g, 0, 0, 620, 476, 0, 0xFFFF00FF))
        sf3 := sf0.Clone(), sf3.backdrop := probeStore
        tinted := RenderToCachedBitmap(620, 476, PaintSettingsGlass.Bind(sf3))
        plain := RenderToCachedBitmap(620, 476, PaintSettingsGlass.Bind(sf0))
        try Check(checks, TestPixelArgb(tinted, 60, 250) != TestPixelArgb(plain, 60, 250)
            && ((TestPixelArgb(tinted, 60, 250) >> 16) & 255) > ((TestPixelArgb(plain, 60, 250) >> 16) & 255),
            "Settings panel shows the backdrop through a translucent tint")
        finally {
            DisposeCachedBitmap(&tinted)
            DisposeCachedBitmap(&plain)
        }
    } finally FreeBackdrop(probeStore)
    ; With a real sample the material is the same everywhere inside the outline: only the
    ; anti-aliased edge is softer. There is no default rim.
    scene := LayeredSurface(), glassStore := NewBackdrop()
    try {
        scene.RenderToSelf(620, 476, (g) => (GlassShape(g, 0, 0, 310, 476, 0, 0xFFFF00FF),
            GlassShape(g, 310, 0, 310, 476, 0, 0xFF00FFFF)))
        BackdropCapture(glassStore, {x: 0, y: 0, w: 620, h: 476}, scene.dc)
        sg := sf0.Clone(), sg.backdrop := glassStore, sg.hintKey := "", sg.hoverKey := ""
        gradient := RenderToCachedBitmap(620, 476, PaintSettingsGlass.Bind(sg))
        try {
            if GlassGradientFunction() {
                a1 := TestPixelAlpha(gradient, 300, 1), a2 := TestPixelAlpha(gradient, 300, 2)
                a30 := TestPixelAlpha(gradient, 300, 30), aCore := TestPixelAlpha(gradient, 300, 250)
                Check(checks, a1 > 0 && a1 < a2 && a2 = 255 && a30 = aCore
                    && aCore = 255 && TestPixelAlpha(gradient, 0, 0) = 0,
                    "Settings glass is one even material inside a crisp outline " a1 " " a2 " " a30 " " aCore)
                plain := sg.Clone(), plain.rim := 0
                lit := sg.Clone(), lit.rim := 0x30
                unrimmed := rimmed := 0
                try {
                    unrimmed := RenderToCachedBitmap(620, 476, PaintSettingsGlass.Bind(plain))
                    rimmed := RenderToCachedBitmap(620, 476, PaintSettingsGlass.Bind(lit))
                    for point in [[300, 1], [300, 474], [1, 250], [618, 250]]
                        Check(checks, TestPixelArgb(gradient, point*) = TestPixelArgb(unrimmed, point*),
                            "No default glass rim at " point[1] "," point[2])
                    edgeWith := (TestPixelArgb(rimmed, 300, 1) >> 16) & 255
                    edgeWithout := (TestPixelArgb(gradient, 300, 1) >> 16) & 255
                    Check(checks, edgeWith > edgeWithout + 6 && TestPixelArgb(gradient, 300, 30) = TestPixelArgb(rimmed, 300, 30)
                        && TestPixelAlpha(rimmed, 300, 0) = 0, "Explicit rim brightens only the outline")
                } finally {
                    DisposeCachedBitmap(&unrimmed)
                    DisposeCachedBitmap(&rimmed)
                }
                ; The compositor fills four pixels at a time and finishes a row one pixel at a
                ; time; both must draw the same rim on the same pixel.
                Check(checks, GlassRimPathPixel(281) = GlassRimPathPixel(284)
                    && ((GlassRimPathPixel(281) >> 24) & 255) > ((GlassRimPathPixel(281, 0) >> 24) & 255),
                    "The compositor draws the same rim on its fast path and its pixel tail")
                ; A block of four that straddles the corner of the outline mixes inside and
                ; outside pixels; the inside ones still get their rim.
                Check(checks, ((GlassRimPathPixel(281, 0x30, 2) >> 16) & 255) > ((GlassRimPathPixel(281, 0, 2) >> 16) & 255) + 6
                    && TestPixelAlpha(gradient, 0, 0) = 0,
                    "The compositor draws the rim on a block that straddles the outline")
                ; The material is blurred: the stripe boundary at x=310 spreads into both sides,
                ; while a column far from it stays pure.
                redNear := (TestPixelArgb(gradient, 100, 250) >> 16) & 255, redFar := (TestPixelArgb(gradient, 309, 250) >> 16) & 255
                Check(checks, redNear > redFar + 24, "Settings glass blurs the backdrop " redNear " vs " redFar)
            } else
                Check(checks, TestPixelAlpha(gradient, 300, 2) = 255,
                    "Glass module absent, the panel keeps the flat plate")
        } finally DisposeCachedBitmap(&gradient)
    } finally {
        FreeBackdrop(glassStore)
        scene.Dispose()
    }
    ; Over a light page the tint thickens on its own, so the glass stays dark enough for white
    ; text; over a dark page the material keeps the translucency the Frost setting asks for.
    PageFill(color, g) => GlassShape(g, 0, 0, 620, 476, 0, color)
    for , sample in [{name: "white", color: 0xFFFFFFFF, most: 96}, {name: "dark", color: 0xFF141414, least: 18, most: 44}] {
        pageScene := LayeredSurface(), pageStore := NewBackdrop()
        try {
            pageScene.RenderToSelf(620, 476, PageFill.Bind(sample.color))
            BackdropCapture(pageStore, {x: 0, y: 0, w: 620, h: 476}, pageScene.dc)
            pageFrame := sf0.Clone(), pageFrame.backdrop := pageStore, pageFrame.hintKey := "", pageFrame.hoverKey := ""
            pageBmp := RenderToCachedBitmap(620, 476, PaintSettingsGlass.Bind(pageFrame))
            try {
                red := (TestPixelArgb(pageBmp, 300, 250) >> 16) & 255
                Check(checks, red <= sample.most && (!sample.HasOwnProp("least") || red >= sample.least),
                    "Glass over a " sample.name " page keeps white text readable, red=" red)
            } finally DisposeCachedBitmap(&pageBmp)
        } finally {
            FreeBackdrop(pageStore)
            pageScene.Dispose()
        }
    }
    ; A mid-grey page needs no boost. White keeps a visible gradient across the entire slider.
    for background in [{name: "mid-grey", color: 0xFF808080}, {name: "white", color: 0xFFFFFFFF}] {
        frostScene := LayeredSurface(), frostStore := NewBackdrop(), frostReds := Map()
        try {
            frostScene.RenderToSelf(620, 476, PageFill.Bind(background.color))
            BackdropCapture(frostStore, {x: 0, y: 0, w: 620, h: 476}, frostScene.dc)
            for frost in [60, 100, 140] {
                frostFrame := sf0.Clone(), frostFrame.backdrop := frostStore, frostFrame.glassTint := frost
                frostFrame.hoverKey := frostFrame.hintKey := "glassTint"
                frostFrame.settings := CloneSettings(s), frostFrame.settings.glassTint := frost
                frostBmp := RenderToCachedBitmap(620, 476, PaintSettingsGlass.Bind(frostFrame))
                try {
                    frostReds[frost] := (TestPixelArgb(frostBmp, 300, 214) >> 16) & 255
                    hint := SettingsHintRect(frostFrame.layout, "glassTint")
                    preview := (TestPixelArgb(frostBmp, hint.x + 110, hint.y + 62) >> 16) & 255
                    if GlassGradientFunction()
                        Check(checks, Abs(preview - frostReds[frost]) <= 3 && TestPixelAlpha(frostBmp, 300, 214) = 255,
                            "Frost " frost " preview matches the closed panel on " background.name " " preview "/" frostReds[frost])
                } finally DisposeCachedBitmap(&frostBmp)
            }
            gap := background.name = "white" ? 17 : 12
            Check(checks, frostReds[60] > frostReds[100] + gap && frostReds[100] > frostReds[140] + gap
                && (background.name != "white" || (frostReds[60] >= 105 && frostReds[60] <= 118)),
                "Frost 60/100/140 on a " background.name " page " frostReds[60] "/" frostReds[100] "/" frostReds[140])
        } finally {
            FreeBackdrop(frostStore)
            frostScene.Dispose()
        }
    }
    fxA := FxStepMotion({from: 0, to: 3, start: 1000, dur: 200, bounce: 60}, 1000)
    fxMid := FxStepMotion({from: 0, to: 3, start: 1000, dur: 200, bounce: 60}, 1090)
    fxB := FxStepMotion({from: 0, to: 3, start: 1000, dur: 200, bounce: 60}, 1400)
    Check(checks, !fxA.done && fxA.v = 0 && !fxMid.done && fxMid.v > 1 && fxB.done && fxB.v = 3,
        "Fx motion endpoints and mid-spring")
    fxPeak := 0.0
    Loop 40
        fxPeak := Max(fxPeak, FxStepMotion({from: 0, to: 1, start: 0, dur: 240, bounce: 100}, A_Index * 6).v)
    Check(checks, fxPeak > 1.02 && fxPeak < 1.7, "Fx spring overshoot " Round(fxPeak, 2))
    thumbMin := 1.0, thumbPeak := 0.0, thumbArc := 0.0
    Loop 40 {
        step := FxStepMotion({from: 0, to: 1, start: 0, dur: 240, bounce: 0}, A_Index * 6)
        thumbMin := Min(thumbMin, step.v), thumbPeak := Max(thumbPeak, step.v), thumbArc := Max(thumbArc, step.arc)
    }
    Check(checks, thumbMin >= 0 && thumbPeak <= 1.0 && thumbArc > 0.99,
        "Slider transition has no position overshoot and separate morph arc")
    fxBase := fxBmp := fxCalm := fxSlide := fxKnob := fxSquash := fxMorph := 0
    fxKnobOpp := sLayout.controls["magEnabled"].value ? 0.0 : 1.0
    try {
        fxBase := RenderToCachedBitmap(620, 476, PaintSettingsGlass.Bind(sf0))
        fxBmp := RenderToCachedBitmap(620, 476, PaintSettingsGlass.Bind(
            FxSampleFrame(sLayout, win.badge, owner.allIcons, {seg: Map(), knob: Map(), thumb: Map(), pressKey: "", press: 0.0})))
        fxCalm := RenderToCachedBitmap(620, 476, PaintSettingsGlass.Bind(
            FxSampleFrame(sLayout, win.badge, owner.allIcons, {seg: Map("edge", 1.0), knob: Map(), thumb: Map(), pressKey: "", press: 0.0})))
        fxSlide := RenderToCachedBitmap(620, 476, PaintSettingsGlass.Bind(
            FxSampleFrame(sLayout, win.badge, owner.allIcons, {seg: Map("edge", 1.5), knob: Map(), thumb: Map(), pressKey: "", press: 0.0})))
        fxKnob := RenderToCachedBitmap(620, 476, PaintSettingsGlass.Bind(
            FxSampleFrame(sLayout, win.badge, owner.allIcons, {seg: Map(), knob: Map("magEnabled", fxKnobOpp), thumb: Map(), pressKey: "", press: 0.0})))
        fxSquash := RenderToCachedBitmap(620, 476, PaintSettingsGlass.Bind(
            FxSampleFrame(sLayout, win.badge, owner.allIcons, {seg: Map(), knob: Map(), thumb: Map(), pressKey: "magEnabled", press: 1.0})))
        fxMorph := RenderToCachedBitmap(620, 476, PaintSettingsGlass.Bind(
            FxSampleFrame(sLayout, win.badge, owner.allIcons, {seg: Map("edge", 1.0), knob: Map(), thumb: Map(), morph: Map("edge", 1.0), pressKey: "", press: 0.0})))
        ; Sample points inside the magnification toggle, read from the layout.
        tg := sLayout.controls["magEnabled"], tgY := tg.y + tg.h / 2
        Check(checks, TestPixelArgb(fxBmp, 340, 121) = TestPixelArgb(fxBase, 340, 121)
            && TestPixelArgb(fxBmp, tg.x + 20, tgY) = TestPixelArgb(fxBase, tg.x + 20, tgY)
            && TestPixelArgb(fxCalm, 340, 121) = TestPixelArgb(fxBase, 340, 121)
            && TestPixelArgb(fxCalm, 450, 121) = TestPixelArgb(fxBase, 450, 121),
            "Idle settings render matches settled fx")
        Check(checks, TestPixelArgb(fxSlide, 450, 121) != TestPixelArgb(fxBase, 450, 121)
            && TestPixelArgb(fxSlide, 340, 121) = TestPixelArgb(fxBase, 340, 121),
            "Segment thumb slides off its settled cell")
        Check(checks, TestPixelArgb(fxKnob, tg.x + 8, tgY) != TestPixelArgb(fxBase, tg.x + 8, tgY)
            && TestPixelArgb(fxKnob, tg.x + 32, tgY) != TestPixelArgb(fxBase, tg.x + 32, tgY),
            "Toggle knob animates independently of the stored value")
        Check(checks, TestPixelArgb(fxSquash, tg.x + 20, tg.y) != TestPixelArgb(fxBase, tg.x + 20, tg.y),
            "Press feedback compresses the toggle")
        morphDiff := false
        for px in [400, 409, 430]
            for py in [108, 109, 133, 134]
                if TestPixelArgb(fxMorph, px, py) != TestPixelArgb(fxCalm, px, py)
                    morphDiff := true
        Check(checks, morphDiff, "Segment thumb morphs without changing its travel")
    } finally {
        for _, bmp in [fxBase, fxBmp, fxCalm, fxSlide, fxKnob, fxSquash, fxMorph]
            if bmp {
                temp := bmp
                DisposeCachedBitmap(&temp)
            }
    }
    hoverRest := hoverNav := hoverSeg := linkedHover := linkedGrab := 0
    try {
        navRich := RichFxSampleFrame(sLayout, win.badge, owner.allIcons)
        navRich.hoverKey := "nav.More", navRich.fx.hover["nav.More"] := 1.0
        segRich := RichFxSampleFrame(sLayout, win.badge, owner.allIcons)
        segRich.hoverKey := "edge.3", segRich.fx.hover["edge.3"] := 1.0
        linkRich := RichFxSampleFrame(sLayout, win.badge, owner.allIcons)
        linkRich.hoverKey := "magMaxScale", linkRich.fx.hover["magMaxScale"] := 1.0
        grabRich := RichFxSampleFrame(sLayout, win.badge, owner.allIcons)
        grabRich.captureKey := "magMaxScale", grabRich.fx.grab["magMaxScale"] := 1.0
        hoverRest := RenderToCachedBitmap(620, 476, PaintSettingsGlass.Bind(RichFxSampleFrame(sLayout, win.badge, owner.allIcons)))
        hoverNav := RenderToCachedBitmap(620, 476, PaintSettingsGlass.Bind(navRich))
        hoverSeg := RenderToCachedBitmap(620, 476, PaintSettingsGlass.Bind(segRich))
        linkedHover := RenderToCachedBitmap(620, 476, PaintSettingsGlass.Bind(linkRich))
        linkedGrab := RenderToCachedBitmap(620, 476, PaintSettingsGlass.Bind(grabRich))
        Check(checks, RegionDiffers(hoverRest, hoverNav, 502, 61, 36, 26),
            "Header link hover changes its text")
        Check(checks, TestPixelArgb(hoverSeg, 470, 121) != TestPixelArgb(hoverRest, 470, 121),
            "Unselected segment hover paints its own face")
        Check(checks, RegionDiffers(hoverRest, linkedHover, 504, 177, 58, 24)
            && RegionDiffers(hoverRest, linkedGrab, 504, 177, 58, 24),
            "Slider hover and grab illuminate the linked numeric value")
    } finally {
        for _, bmp in [hoverRest, hoverNav, hoverSeg, linkedHover, linkedGrab]
            if bmp {
                temp := bmp
                DisposeCachedBitmap(&temp)
            }
    }
    Check(checks, SettingsHitTest(sLayout, 267, 121) = "hint.edge", "Hint button is hit at its centre")
    sLayout.hintRect := SettingsHintRect(sLayout, "edge")
    Check(checks, SettingsHitTest(sLayout, 420, 240) = "hintcard" && SettingsHitTest(sLayout, 300, 400) = ""
        && SettingsHintRect(sLayout, "edge").h = 124,
        "An open hint card takes the pointer over the rows it covers")
    sLayout.hintRect := 0
    hintFrame := sf0.Clone(), hintFrame.hintKey := "edge", hintFrame.hoverKey := ""
    plainFrame := sf0.Clone(), plainFrame.hintKey := "", plainFrame.hoverKey := ""
    withHint := RenderToCachedBitmap(620, 476, PaintSettingsGlass.Bind(hintFrame))
    noHint := RenderToCachedBitmap(620, 476, PaintSettingsGlass.Bind(plainFrame))
    try {
        Check(checks, RegionDiffers(noHint, withHint, 56, 136, 508, 124)
            && !RegionDiffers(noHint, withHint, 56, 300, 508, 60)
            && TestPixelArgb(withHint, 250, 155) = 0xFF0D121A,
            "An open hint paints a card with a figure under its row")
        Check(checks, TestPixelAlpha(noHint, 420, 240) = 255, "A closed hint leaves the flat plate untouched")
    } finally {
        DisposeCachedBitmap(&withHint)
        DisposeCachedBitmap(&noHint)
    }
    win.tab := "Appearance", win.visible := true, win.hintKey := "", win.layout := sLayout
    win.settings := CloneSettings(s)
    win.Click(sLayout.controls["hint.edge"])
    Check(checks, win.hintKey = "edge", "Clicking a hint button opens its card")
    win.Click(sLayout.controls["hint.edge"])
    Check(checks, win.hintKey = "", "Clicking the same hint button closes its card")
    win.hintKey := "edge", win.OnEscape()
    Check(checks, win.hintKey = "" && win.visible, "Escape closes an open hint before the panel")
    sLayout.hintRect := SettingsHintRect(sLayout, "edge")
    win.layout := sLayout, win.hintKey := "edge"
    tintBefore := owner.settings.glassTint
    cardPoint := 400 | (223 << 16)
    wheelPoint := (win.curRect.x + 400) | ((win.curRect.y + 223) << 16)
    win.Mouse(0, cardPoint, 0x201, win.gui.Hwnd), win.Mouse(0, cardPoint, 0x202, win.gui.Hwnd)
    win.OnKeyMsg(120 << 16, wheelPoint, 0x20A, win.gui.Hwnd)
    Check(checks, owner.settings.glassTint = tintBefore && win.hintKey = "edge" && win.captureKey = ""
        && win.pressCaptureKey = "", "Clicks and the wheel on an open hint card reach nothing underneath (tint "
        owner.settings.glassTint "/" tintBefore ", hint " win.hintKey ", capture " win.captureKey ", press " win.pressCaptureKey ")")
    sLayout.hintRect := 0
    win.hintKey := "edge"
    win.Click(sLayout.controls["nav.More"])
    Check(checks, win.tab = "More" && win.hintKey = "", "The More link opens the second page and closes the hint")
    win.layout := BuildSettingsLayout("More", win.settings, ResolveEffectiveApps(apps, win.settings), win.scale)
    win.Click(win.layout.controls["back"])
    Check(checks, win.tab = "Appearance", "Back returns to the appearance page")
    win.HideImmediate()

        mRect := {x: 0, y: 0, w: 206, h: 162}
        mf0 := {layout: BuildContextMenuLayout(true, 1), hoverKey: "settings", surfaceDepth: 0}
        mf1 := mf0.Clone(), mf1.surfaceDepth := 1
        mb0 := RenderToCachedBitmap(mRect.w, mRect.h, PaintContextMenuGlass.Bind(mf0))
        mb1 := RenderToCachedBitmap(mRect.w, mRect.h, PaintContextMenuGlass.Bind(mf1))
        try Check(checks, TestPixelArgb(mb0, 103, 80) != TestPixelArgb(mb1, 103, 80),
            "Context menu Liquid vs Sculpted depth rendering differs")
        finally {
            DisposeCachedBitmap(&mb0)
            DisposeCachedBitmap(&mb1)
        }
        Check(checks, GdiCount() = depthBase, "Settings and menu depth comparison GDI delta " (GdiCount() - depthBase))
        owner.ApplySettings(false, true)
        win.Sync()
        baseline := GdiCount()
        shrink := ComputeSettingsFitScale({l: 0, t: 0, r: 1920, b: 980}, 2.5)
        Check(checks, ComputeSettingsFitScale(wa, 2) = 2 && shrink < 2.5 && Round(476 * shrink) <= 930,
            "Settings fit large and short displays")
        testOwner := owner.Clone()
        testOwner.scale := 2
        testOwner.frameTimer := (*) => 0
        testOwner.DefineProp("SetFrameRate", {Call: (self, period) => self.requestedPeriod := period})
        panel := SettingsWindow(testOwner, (*) => 0)
        try {
            panel.WarmUp()
            testOwner.wa := {l: 0, t: 0, r: 1920, b: 1032}
            testOwner.scale := 1.25
            panel.OnDisplayChange(testOwner.scale)
            Check(checks, !panel.visible && !DllCall("IsWindowVisible", "Ptr", panel.gui.Hwnd)
                && panel.scale = 1.25 && panel.rect.w = 775 && panel.rect.h = 595 && !panel.uiCacheBmp,
                "Hidden settings resize without showing")
            ; Exercise the visible paint path with the native window still hidden.
            panel.visible := true
            panel.userDragged := true
            panel.rect.x := 2400, panel.rect.y := 1500
            panel.OnDisplayChange(testOwner.scale)
            Check(checks, panel.rect.x > 0 && panel.rect.y > 0 && panel.rect.x + panel.rect.w < 1920
                && panel.rect.y + panel.rect.h < 1032, "Dragged settings clamp inside reduced work area")
            panel.userDragged := false
            testOwner.wa := wa
            testOwner.scale := 2
            panel.OnDisplayChange(testOwner.scale)
            Check(checks, panel.scale = 2 && panel.rect.w = 1240 && panel.rect.h = 952
                && panel.uiCacheBmp && panel.uiCacheSig = panel.ComputeUiCacheSig()
                && panel.uiCache.w = 1240 && panel.uiCache.h = 952 && !panel.inPaint
                && !DllCall("IsWindowVisible", "Ptr", panel.gui.Hwnd), "Settings rebuild visible snapshot at 200%")
            panel.HideImmediate()
            panel.WarmUp()
            panel.SetDockAnchor(true)
            panel.visible := true
            panel.animMotion := {from: 0, to: 1, start: 1000}
            panel.StartAnimTimer()
            Check(checks, testOwner.requestedPeriod = 8, "Settings requests the shared 8 ms frame timer")
            total := worst := overBudget := 0
            frames := Ceil(ComputeAnimDurations(testOwner.settings).settingsOpenMs / 8)
            Loop frames {
                stamp := NowMs()
                panel.StepAnim(1000 + (A_Index - 1) * 8)
                elapsed := NowMs() - stamp
                total += elapsed, worst := Max(worst, elapsed)
                overBudget += elapsed >= 8
            }
            panel.StepAnim(1000 + frames * 8)
            Check(checks, !panel.animMotion && panel.animT = 1 && panel.rect.w = 1240 && panel.rect.h = 952
                && !DllCall("IsWindowVisible", "Ptr", panel.gui.Hwnd), "Settings 200% hidden animation settles")
            FileAppend(Format("BENCH Settings {}x{} frames={} mean={:.3f}ms max={:.3f}ms >=8ms={}",
                panel.rect.w, panel.rect.h, frames, total / frames, worst, overBudget) Chr(10), "*")
        } finally panel.Dispose()
        Check(checks, GdiCount() = baseline, "Settings 200% warm-up and unfold GDI delta " (GdiCount() - baseline))
        win.WarmUp()
        warmed := win.uiCacheBmp, layoutBefore := win.layout, warmCount := GdiCount()
        win.WarmUp()
        Check(checks, warmed && win.layout = layoutBefore && win.uiCacheSig == win.ComputeUiCacheSig()
            && !DllCall("IsWindowVisible", "Ptr", win.gui.Hwnd) && foreground = DllCall("GetForegroundWindow", "Ptr"),
            "Settings hidden warm-up preserves focus and reuses layout")
        win.InvalidateCache()
        invalidated := win.uiCacheSig = ""
        win.WarmUp()
        Check(checks, invalidated && win.layout != layoutBefore && win.uiCacheSig != "" && GdiCount() = warmCount,
            "Settings warm cache invalidation redraws in place")
        layoutBefore := win.layout
        win.PrepareSnapshot()
        win.visible := true
        win.SetDockAnchor(true)
        win.baseRect := win.rect.Clone()
        win.animMotion := {from: 0, to: 1, start: NowMs()}
        win.StepAnim(win.animMotion.start)
        Check(checks, win.layout = layoutBefore && win.uiCacheBmp = warmed && GdiCount() = warmCount,
            "Settings opening reuses pre-warmed DIB without repaint")
        cached := win.uiCacheBmp
        win.animT := 0.25
        win.PresentAnimFrame()
        x := win.curRect.w / 2 + 16, y := win.curRect.h / 2 - 12
        win.MapUnfoldPoint(&x, &y)
        Check(checks, x = win.rect.w / 2 + 16 && y = win.rect.h / 2 - 12, "Settings centered crop hit testing")
        Check(checks, cached && !win.surface.lastBmp && win.curRect.w < win.rect.w
            && !DllCall("IsWindowVisible", "Ptr", win.gui.Hwnd), "Settings hidden opening snapshot")
        px := win.curRect.w // 2
        lit := TestPixelArgb(win.surface.image, px, 1)
        win.PresentAnimFrame()
        Check(checks, lit = TestPixelArgb(win.surface.image, px, 1) && win.uiCacheBmp = cached,
            "Settings rim stays put at quarter expansion without glow")
        win.animMotion.start -= 1000
        win.StepAnim()
        Check(checks, win.uiCacheBmp = cached && !win.animMotion && win.animT = 1 && win.surface.lastBmp = cached
            && win.surface.lastW = win.rect.w, "Settings settles with original full resolution snapshot")
        layoutBefore := win.layout, sigBefore := win.uiCacheSig
        guardBase := GdiCount()
        try {
            win.inPaint := true, win.paintPending := false
            win.Paint()
            Check(checks, win.paintPending && win.inPaint && win.layout = layoutBefore
                && win.uiCacheBmp = cached && win.uiCache.image = cached && win.uiCacheSig == sigBefore,
                "Nested Settings paint requests a retry without rebuilding the snapshot")
        } finally {
            win.inPaint := false, win.paintPending := false
        }
        Check(checks, GdiCount() = guardBase && !DllCall("IsWindowVisible", "Ptr", win.gui.Hwnd),
            "Settings paint guards stay hidden with zero GDI delta")
        cached := win.uiCacheBmp, repaintBefore := GdiCount()
        Loop 6
            win.Paint()
        Check(checks, cached && win.uiCacheBmp = cached && GdiCount() = repaintBefore,
            "Steady panel reuses the UI cache and GDI handles")
        ; A steady panel must not repaint: an unchanged signature keeps the cached snapshot.
        layoutRef := win.layout, sigRef := win.uiCacheSig
        win.Paint()
        Check(checks, win.layout = layoutRef && win.uiCacheSig == sigRef && win.uiCacheBmp = cached,
            "Unchanged signature skips the snapshot repaint")
        ; A frame dropped while a surface is busy has to be replayed on the next tick.
        win.animMotion := {from: 0, to: 1, start: NowMs()}
        win.surface.painting := true
        win.PresentAnimFrame()
        dropped := win.animFramePending
        win.surface.painting := false
        win.StepAnim(win.animMotion.start)
        Check(checks, dropped && !win.animFramePending && win.animT = 0 && win.curRect.w < win.rect.w,
            "Dropped animation frame is replayed")
        win.animMotion := 0, win.animT := 1, win.curRect := win.rect
        ; Hit tests read curRect, so a title bar drag has to move it as well.
        dragRect := win.rect.Clone()
        win.curRect := dragRect.Clone()
        win.captureKey := "drag", win.grabX := 0, win.grabY := 0
        win.Mouse(0, 40 | (20 << 16), 0x200, win.gui.Hwnd)
        Check(checks, win.rect.x = dragRect.x + 40 && win.rect.y = dragRect.y + 20
            && win.curRect.x = win.rect.x && win.curRect.y = win.rect.y,
            "Title bar drag keeps curRect in sync")
        win.captureKey := "", win.userDragged := false
        win.rect := dragRect, win.curRect := dragRect.Clone(), win.baseRect := dragRect.Clone()
        win.InvalidateStartup()
        Check(checks, win.StartupEnabled() = owner.IsStartupEnabled() && win.startupCached,
            "Startup state is read once per cache window")
        Check(checks, CodexRouteKeyAvailable() = CodexRouteKeyAvailable(true), "TANGMAO key probe is cached")
        initialRect := win.rect.Clone(), initialEdge := win.animEdge, initialOwnerEdge := owner.edge
        win.animEdge := "top", owner.edge := "top"
        win.baseRect := {x: 100, y: 100, w: win.rect.w, h: win.rect.h}
        win.rect := win.baseRect.Clone(), win.curRect := win.rect
        owner.popDisplay := {fullRect: {x: 140, y: 60, w: 80, h: 100}}
        owner.popMotion := {to: 1}
        Loop 120
            win.UpdateYield(A_Index * 16)
        Check(checks, win.rect.x = 100 && win.rect.y = 100 && win.baseRect.y = 100
            && win.curRect = win.rect && win.uiCacheBmp = cached && !win.HasOwnProp("yieldState"),
            "Opening popover leaves Settings exactly where it is")
        owner.popMotion := owner.popDisplay := 0
        owner.mag.active := true, owner.magLayout.maxBulge := 20
        Loop 120
            win.UpdateYield(1920 + A_Index * 16)
        Check(checks, win.rect.x = 100 && win.rect.y = 100, "Magnification no longer moves Settings")
        owner.mag.active := false, owner.magLayout.maxBulge := 0
        win.captureKey := "drag"
        Check(checks, !win.UpdateYield(3856) && win.rect.x = 100 && win.rect.y = 100, "Settings stays put during drag")
        win.captureKey := "", win.userDragged := true
        Check(checks, !win.UpdateYield(3872) && win.rect.x = 100 && win.rect.y = 100, "Manual placement persists")
        win.userDragged := false
        Loop 120
            win.UpdateYield(3872 + A_Index * 16)
        Check(checks, win.rect.x = 100 && win.rect.y = 100 && win.uiCacheBmp = cached,
            "Settings never leaves its baseline")
        yieldWa := owner.wa, yieldScale := win.scale
        yieldRect := win.rect.Clone(), yieldBase := win.baseRect.Clone()
        win.scale := 1, owner.wa := {l: 0, t: 0, r: 1366, b: 768}
        win.baseRect := {x: 373, y: 146, w: 620, h: 476}
        win.rect := win.baseRect.Clone(), win.curRect := win.rect
        tallPop := {x: 643, y: 126, w: 440, h: 500}
        owner.popDisplay := {fullRect: tallPop}, owner.popMotion := {to: 1}
        owner.mag.active := true, owner.magLayout.maxBulge := 20
        Loop 120
            win.UpdateYield(8000 + A_Index * 16)
        Check(checks, win.rect.x = 373 && win.rect.y = 146 && win.curRect = win.rect && win.uiCacheBmp = cached,
            "A tall popover no longer glides Settings on either axis")
        owner.popMotion := owner.popDisplay := 0
        owner.mag.active := false, owner.magLayout.maxBulge := 0
        Loop 120
            win.UpdateYield(10000 + A_Index * 16)
        Check(checks, win.rect.x = 373 && win.rect.y = 146 && win.uiCacheBmp = cached,
            "Closing the popover leaves Settings untouched")
        owner.popDisplay := {fullRect: tallPop}, owner.popMotion := {to: 1}
        owner.mag.active := true, owner.magLayout.maxBulge := 20
        Loop 120
            win.UpdateYield(12000 + A_Index * 16)
        win.userDragged := true
        owner.popMotion := owner.popDisplay := 0
        owner.mag.active := false, owner.magLayout.maxBulge := 0
        heldRect := win.rect.Clone()
        Check(checks, !win.UpdateYield(14000) && win.rect.x = heldRect.x && win.rect.y = heldRect.y
            && win.rect.x = 373 && win.rect.y = 146 && win.curRect = win.rect,
            "Manual placement and popover state both leave Settings in place")
        win.userDragged := false, win.scale := yieldScale, owner.wa := yieldWa
        win.rect := yieldRect, win.baseRect := yieldBase, win.curRect := win.rect
        manualRect := win.rect.Clone()
        win.userDragged := true, owner.edge := "right"
        win.SyncDockEdge()
        Check(checks, win.animEdge = "right" && win.rect.x = manualRect.x && win.rect.y = manualRect.y
            && win.baseRect.x = manualRect.x && win.baseRect.y = manualRect.y,
            "Dock edge change preserves manual Settings placement")
        win.userDragged := false, owner.edge := "bottom"
        win.SyncDockEdge()
        expectedRect := ComputeSettingsTargetRect("bottom", win.animDockRect, owner.wa, win.scale, win.rect.w, win.rect.h)
        Check(checks, win.animEdge = "bottom" && win.rect.x = owner.wa.l + (owner.wa.r - owner.wa.l - win.rect.w) // 2
            && win.rect.y = owner.wa.t + (owner.wa.b - owner.wa.t - win.rect.h) // 2
            && win.rect.x = expectedRect.x && win.rect.y = expectedRect.y
            && win.baseRect.x = expectedRect.x && win.baseRect.y = expectedRect.y,
            "Dock edge change keeps automatic Settings centered")
        owner.edge := "right"
        win.SyncDockEdge()
        win.baseRect := {x: 500, y: 200, w: win.rect.w, h: win.rect.h}
        win.rect := win.baseRect.Clone(), win.curRect := win.rect
        owner.popDisplay := {fullRect: {x: 440, y: 220, w: 90, h: 100}}, owner.popMotion := {to: 1}
        Loop 120
            win.UpdateYield(6000 + A_Index * 16)
        Check(checks, win.animEdge = "right" && win.rect.x = 500 && win.rect.y = 200 && win.curRect = win.rect,
            "Popover avoidance on the new dock edge leaves Settings in place")
        owner.popMotion := owner.popDisplay := 0
        win.curRect := win.rect := initialRect, win.baseRect := initialRect.Clone(), win.animEdge := initialEdge
        owner.edge := initialOwnerEdge
        win.Sync()
        Check(checks, win.uiCacheBmp && win.surface.lastBmp = win.uiCacheBmp, "Settings panel stays on its snapshot")
        win.Sync()
        win.visible := false, win.closing := true
        win.RenderSnapshot()
        win.animMotion := {from: 1, to: 0, start: NowMs() - 1000}
        win.StepAnim()
        Check(checks, !win.closing && !win.animMotion && !win.uiCacheBmp && !win.animT, "Settings close releases snapshot")
        win.visible := true
        win.RenderSnapshot()
        win.animMotion := {from: 0, to: 1, start: NowMs()}
        win.HideImmediate()
        delta := GdiCount() - baseline
        Check(checks, !win.visible && !win.closing && !win.animMotion && !win.uiCacheBmp && delta = 0
            && !DllCall("IsWindowVisible", "Ptr", win.gui.Hwnd) && foreground = DllCall("GetForegroundWindow", "Ptr"),
            "Settings animations hidden, focus preserved, GDI delta " delta)
        win.layout := BuildSettingsLayout("Appearance", win.settings, ResolveEffectiveApps(apps, win.settings), win.scale)
        win.captureKey := "magMaxScale"
        win.Slide(507 * win.scale)
        Check(checks, owner.settings.magMaxScale = 1.65 && win.dirty && !FileExist(path)
            && !win.fxThumb.Has("magMaxScale"), "Live slider before save tracks directly")
        win.EndCapture()
        Check(checks, win.dirty && !FileExist(path), "Slider release defers the INI write")
        win.Flush()
        Check(checks, !win.dirty && LoadSettings(path).magMaxScale = 1.65, "Deferred slider flush writes the INI")
        ; Releasing a slider must commit once through the full apply: the glass tint global is synced
        ; only there, so a release that merely writes the INI leaves the dock on the old tint.
        fullCalls := 0, origApply := win.onApply
        win.onApply := (copy, rebuild, defer) => (fullCalls += 1, origApply.Call(copy, rebuild, defer))
        tintCtl := win.layout.controls["glassTint"]
        win.captureKey := "glassTint"
        win.Slide((tintCtl.x + 10 + 0.9 * (tintCtl.w - 20)) * win.scale)
        win.EndCapture()
        win.onApply := origApply
        committedTint := GlassTintPct
        GlassTintPct := 100
        Check(checks, fullCalls = 1 && committedTint = 132 && win.settings.glassTint = 132 && !win.slidePending,
            "Slider release commits once through the full apply")
        ; A live slider preview prefers the owner's light path when it offers one.
        lightCalls := 0
        owner.DefineProp("ApplySettingsLive", {Call: (self, copy) => (self.settings := copy, lightCalls += 1, 0)})
        win.captureKey := "magMaxScale"
        win.Slide(310 * win.scale)
        owner.DeleteProp("ApplySettingsLive")
        win.Flush()
        Check(checks, lightCalls = 1 && owner.settings.magMaxScale = 1.15 && win.settings.magMaxScale = 1.15,
            "Live slider uses the owner light path")
        ; A wheel notch or a click on the rail never produces a drag release, so it has to reach the
        ; full apply on its own or the tint global stays behind the preview.
        owner.DefineProp("ApplySettingsLive", {Call: (self, copy) => (self.settings := copy, 0)})
        win.captureKey := ""
        win.settings.glassTint := 100
        GlassTintPct := 100
        win.StepSetting("glassTint", 1)
        steppedTint := win.settings.glassTint
        Check(checks, win.slidePending && GlassTintPct = 100 && steppedTint > 100,
            "Wheel step previews live without committing yet")
        win.CommitPending()
        Check(checks, !win.slidePending && GlassTintPct = steppedTint,
            "Wheel step commits through the full apply once stepping stops")
        owner.DeleteProp("ApplySettingsLive")
        win.settings.glassTint := 100
        GlassTintPct := 100
        ; A commit that lands while a frame is painting must wait instead of resizing the canvas the
        ; frame is still drawing into, and a second commit must not lose the first one's intent.
        owner.frameLocked := true
        owner.settings.glassTint := 120
        owner.ApplySettings(true, true)
        owner.ApplySettings(false)
        Check(checks, GlassTintPct = 100 && owner.applyPending.save && owner.applyPending.rebuild,
            "A settings commit landing mid-frame waits and merges its intent")
        ; A preview queued during the same paint is older than the commit, and the frame end runs it
        ; first, so the commit has to drop it or it overwrites the newer settings.
        owner.livePending := CloneSettings(owner.settings)
        owner.livePending.glassTint := 101
        owner.ApplySettings(false)
        Check(checks, !owner.livePending, "A deferred commit drops the stale queued preview")
        owner.frameLocked := false
        owner.ApplySettings(false)
        Check(checks, !owner.applyPending && GlassTintPct = 120,
            "A direct apply supersedes the queued commit")
        owner.settings.glassTint := 100
        GlassTintPct := 100
        ; A commit that waits for the frame end keeps the settings it saw, so a preview that slips in
        ; before the drain cannot become the value that gets saved.
        owner.frameLocked := true
        owner.settings.glassTint := 120
        owner.ApplySettings(false)
        owner.settings.glassTint := 999
        Check(checks, owner.applyPending.settings.glassTint = 120,
            "A deferred commit keeps its own settings snapshot")
        owner.frameLocked := false
        owner.applyPending := 0
        owner.settings.glassTint := 100
        ; The light preview path can grow the canvas too, so it waits for the frame end as well.
        owner.frameLocked := true
        liveCopy := CloneSettings(owner.settings)
        liveCopy.magLift := 7
        owner.ApplySettingsLive(liveCopy)
        Check(checks, owner.livePending.magLift = 7 && owner.settings.magLift != 7,
            "A live preview landing mid-frame waits for the frame end")
        owner.frameLocked := false
        owner.livePending := 0
        ; An unconfirmed edit preview must not reach the INI: Escape cannot undo a written file.
        tintBefore := LoadSettings(path).glassTint
        win.StartEdit("glassTint")
        win.editText := "137"
        win.StepSetting("glassTint", 1)
        win.Flush()
        Check(checks, win.previewed && LoadSettings(path).glassTint = tintBefore,
            "An unconfirmed edit preview is not written to the INI")
        win.CancelEdit()
        win.Flush()
        ; A wheel step followed by an edit and Escape still owes the runtime a full apply.
        owner.DefineProp("ApplySettingsLive", {Call: (self, copy) => (self.settings := copy, 0)})
        win.captureKey := ""
        win.settings.glassTint := 100
        GlassTintPct := 100
        win.StepSetting("glassTint", 1)
        escapeTint := win.settings.glassTint
        win.StartEdit("glassTint")
        win.CancelEdit()
        Check(checks, !win.slidePending && GlassTintPct = escapeTint && win.settings.glassTint = escapeTint,
            "Escape after a wheel step still commits the stepped value")
        owner.DeleteProp("ApplySettingsLive")
        win.settings.glassTint := 100
        GlassTintPct := 100
        fxWin := win.visible
        win.visible := true
        win.Click(win.layout.controls["surfaceDepth.1"])
        Check(checks, !win.fxSeg.Has("surfaceDepth"), "No-op segment click arms no slide")
        win.FxSegMove("surfaceDepth", 1)
        win.FxSegMove("edge", 1)
        win.FxToggleFlip("magEnabled", true)
        win.FxThumbMove("glassTint", 125)
        win.BeginPress("reset"), win.EndPress()
        Check(checks, win.fxSeg.Has("surfaceDepth") && win.fxSeg.Has("edge") && win.fxKnob.Has("magEnabled")
            && win.fxThumb.Has("glassTint") && !!win.fxPress && win.FxLive(), "Settings fx armed")
        win.StepFx(NowMs() + 1500)
        Check(checks, !win.FxLive() && !win.fxSeg.Has("surfaceDepth")
            && !win.fxKnob.Has("magEnabled") && !win.fxThumb.Has("glassTint") && !win.fxPress,
            "Settings fx settles and releases")
        win.FxThumbMove("glassTint", 125)
        win.captureKey := "glassTint"
        win.FxThumbGrab("glassTint")
        Check(checks, !win.fxThumb.Has("glassTint") && win.fxShape.Has("glassTint")
            && !win.BuildFx().thumb.Has("glassTint"), "Slider grab cancels position animation")
        fxSlider := win.layout.controls["glassTint"]
        win.grabX := (fxSlider.x + fxSlider.w * 0.20) * win.scale, win.grabAt := NowMs() - 16
        slideExpected := Round(fxSlider.lo + (fxSlider.hi - fxSlider.lo) * 0.50, fxSlider.digits)
        win.Slide(win.grabX + fxSlider.w * 0.30 * win.scale)
        Check(checks, win.settings.glassTint = slideExpected, "Fast slider drag preserves direct value mapping")
        Check(checks, win.fxShape["glassTint"] > 1.5, "Slider velocity strengthens morph")
        ; The value mapping has to agree with the knob the panel actually draws.
        knobOk := true
        for key in ["magMaxScale", "glassTint"] {
            c := win.layout.controls[key]
            for pos in [0, 0.25, 0.5, 0.75, 1] {
                knobX := (c.x + 10 + pos * (c.w - 20)) * win.scale
                want := Round(c.lo + (c.hi - c.lo) * pos, c.digits)
                knobOk := knobOk && Abs(win.SliderValueAt(c, knobX) - want) < 0.0001
            }
            pos := (win.settings.%key% - c.lo) / (c.hi - c.lo)
            knobOk := knobOk && Abs(win.SliderValueAt(c, (c.x + 10 + pos * (c.w - 20)) * win.scale)
                - win.settings.%key%) < 0.0001
        }
        Check(checks, knobOk, "Slider value mapping follows the drawn knob")
        ; A locked control must not hide a control underneath it.
        lockedLayout := {scale: 1, controls: Map()}
        lockedLayout.controls["locked"] := {key: "locked", kind: "button", x: 10, y: 10, w: 40, h: 40, label: "L", locked: true}
        lockedLayout.controls["under"] := {key: "under", kind: "button", x: 20, y: 20, w: 40, h: 40, label: "U", locked: false}
        Check(checks, SettingsHitTest(lockedLayout, 30, 30) = "under" && SettingsHitTest(lockedLayout, 15, 15) = "",
            "Hit test falls through a locked control")
        ; Eight or more apps have to stay inside the 246 px app well above the shortcuts.
        manyApps := []
        for app in apps
            manyApps.Push(app)
        for extra in ["Extra One", "Extra Two", "Extra Three"] {
            clone := apps[1].Clone()
            clone.name := extra
            manyApps.Push(clone)
        }
        manyData := ResolveEffectiveApps(manyApps, s)
        manyLayout := BuildSettingsLayout("Apps", s, manyData, owner.scale)
        fitsApps := manyLayout.rows.Length = manyApps.Length && manyLayout.rowStep = Floor(232 / manyApps.Length)
            && manyLayout.rowStep < 32 && manyLayout.rows[manyApps.Length].y + manyLayout.rowStep <= 336
            && BuildSettingsLayout("Apps", s, data, owner.scale).rowStep = 32
        for key, c in manyLayout.controls {
            if InStr(key, "up.") = 1 || InStr(key, "down.") = 1 || InStr(key, "app.") = 1
                fitsApps := fitsApps && c.y >= 104 && c.y + c.h <= 336
        }
        Check(checks, fitsApps, "Eight or more apps stay inside the app well")
        win.FxThumbRelease("glassTint"), win.captureKey := ""
        win.StepFx(NowMs() + 1500)
        Check(checks, !win.fxShape.Has("glassTint"), "Slider release settles shape only")
        motionMode := owner.settings.controlMotion
        win.FxSegMove("surfaceDepth", 1)
        win.FxHoverTo("nav.More", 1), win.TriggerPulse("reset"), win.FxThumbGrab("glassTint")
        owner.settings.controlMotion := 0
        win.StepFx(NowMs())
        win.FxSegMove("surfaceDepth", 1), win.FxToggleFlip("magEnabled", true), win.FxThumbMove("glassTint", 140)
        Check(checks, !win.FxLive() && !win.fxSeg.Count && !win.fxKnob.Count && !win.fxThumb.Count
            && !win.fxHover.Count && !win.fxPulse.Count && !win.fxGrab.Count
            && win.uiCacheSig == win.ComputeUiCacheSig(), "Control Motion Off disables animation and repaints")
        owner.settings.controlMotion := motionMode
        win.ClearFx()
        win.visible := true, win.tab := "Appearance", win.hoverKey := ""
        win.Sync()
        win.SetHover("nav.More")
        hoverMotion := win.fxHover.Get("nav.More", 0)
        hoverMid := hoverMotion ? FxStepMotion(hoverMotion, hoverMotion.start + hoverMotion.dur * 0.45).v : 0
        Check(checks, win.hoverKey = "nav.More" && hoverMid > 0.05 && hoverMid < 0.95 && win.FxLive(),
            "Hover arms a smooth 100 ms fade-in")
        win.StepFx(NowMs() + 1500)
        Check(checks, !win.fxHover.Count && !win.FxLive(), "Hover fade-in settles without residual animation")
        win.SetHover("")
        fadeMotion := win.fxHover.Get("nav.More", 0)
        Check(checks, fadeMotion && fadeMotion.to = 0 && fadeMotion.dur = win.FxDuration(170),
            "Hover exit arms a smooth 170 ms fade-out")
        win.StepFx(NowMs() + 1500)
        Check(checks, !win.fxHover.Count && !win.FxLive(), "Hover fade-out returns to zero")
        tabControl := win.layout.controls["nav.More"]
        tabPoint := Round((tabControl.x + tabControl.w / 2) * win.scale)
            | (Round((tabControl.y + tabControl.h / 2) * win.scale) << 16)
        win.Mouse(0, tabPoint, 0x201, win.gui.Hwnd)
        Check(checks, win.pressCaptureKey = "nav.More" && win.pressInside && win.tab = "Appearance" && !!win.fxPress,
            "Press captures and sinks without activating early")
        outsidePoint := Round(610 * win.scale) | (Round(460 * win.scale) << 16)
        win.Mouse(0, outsidePoint, 0x200, win.gui.Hwnd)
        Check(checks, !win.pressInside && win.tab = "Appearance", "Dragging outside releases the physical press")
        win.Mouse(0, outsidePoint, 0x202, win.gui.Hwnd)
        Check(checks, win.pressCaptureKey = "" && win.tab = "Appearance" && !win.fxPulse.Has("nav.More"),
            "Outside release cancels activation and confirmation pulse")
        win.StepFx(NowMs() + 1500)
        win.Mouse(0, tabPoint, 0x201, win.gui.Hwnd)
        win.Mouse(0, tabPoint, 0x200, win.gui.Hwnd)
        win.Mouse(0, tabPoint, 0x202, win.gui.Hwnd)
        Check(checks, win.tab = "More" && win.pressCaptureKey = "" && win.fxPulse.Has("nav.More"),
            "Inside release activates once and triggers a confirmation pulse")
        win.StepFx(NowMs() + 1500)
        win.tab := "Appearance", win.hoverKey := ""
        win.ClearFx()
        win.Sync()
        win.ReleaseUiCache()
        win.visible := fxWin
        ; Exercise the visible paint path on the hidden layered window.
        editBefore := DllCall("GetGuiResources", "Ptr", process, "UInt", 0, "UInt")
        win.visible := true, win.tab := "More"
        win.StartEdit("expandMs")
        Check(checks, win.editSelectAll && win.caretOn, "Numeric edit selection")
        for digit in ["5", "5", "0"]
            win.HandleChar(Ord(digit))
        win.ToggleCaret()
        Check(checks, !win.editSelectAll && !win.caretOn && win.editText = "550", "Numeric edit caret")
        win.HandleKeyDown(0x0D)
        win.Flush()
        Check(checks, owner.settings.expandMs = 550 && LoadSettings(path).expandMs = 550
            && win.editKey = "", "Enter commits numeric edit to INI")
        original := owner.settings.collapseMs
        win.StartEdit("collapseMs")
        win.HandleChar(Ord("7"))
        win.OnEscape()
        Check(checks, owner.settings.collapseMs = original && win.visible && win.editKey = "", "Escape cancels edit")
        win.StartEdit("collapseMs")
        win.HandleKeyDown(0x26)
        Check(checks, owner.settings.collapseMs = original + 10, "Live edit step")
        win.OnEscape()
        Check(checks, owner.settings.collapseMs = original, "Escape restores live edit")
        for item in [["expandMs", 120, 560], ["val.expandMs", -120, 550]] {
            c := win.layout.controls[item[1]]
            point := Round((c.x + c.w / 2) * win.scale) | (Round((c.y + c.h / 2) * win.scale) << 16)
            win.OnKeyMsg(item[2] << 16, point, 0x20A, win.gui.Hwnd)
            Check(checks, owner.settings.expandMs = item[3], "Wheel over " item[1])
        }
        win.Flush()
        win.tab := "Appearance"
        win.StartEdit("glassTint")
        for ch in StrSplit("1..48")
            win.OnKeyMsg(Ord(ch), 0, 0x102, win.gui.Hwnd)
        win.HandleKeyDown(0x08)
        win.OnKeyMsg(0, 0, 0x008, win.gui.Hwnd)
        win.Flush()
        Check(checks, LoadSettings(path).glassTint = 60 && win.editKey = "", "Focus loss commits whole number edit")
        win.StartEdit("glassTint")
        win.StepSetting("glassTint", 1)
        win.Mouse(0, Round(200 * win.scale) | (Round(100 * win.scale) << 16), 0x201, win.gui.Hwnd)
        win.Flush()
        Check(checks, LoadSettings(path).glassTint = 61 && win.editKey = "", "Outside click commits step")
        c := win.layout.controls["val.magMaxScale"]
        point := Round((c.x + c.w / 2) * win.scale) | (Round((c.y + c.h / 2) * win.scale) << 16)
        win.Mouse(0, point, 0x201, win.gui.Hwnd)
        win.HandleKeyDown(0x2E)
        win.HandleChar(Ord("9"))
        win.HandleChar(Ord("9"))
        win.Hide()
        Check(checks, win.editKey = "" && !win.visible && LoadSettings(path).magMaxScale = 1.65, "Hide clamps and saves edit")
        editDelta := DllCall("GetGuiResources", "Ptr", process, "UInt", 0, "UInt") - editBefore
        Check(checks, editDelta = 0 && !DllCall("IsWindowVisible", "Ptr", win.gui.Hwnd), "Numeric edit GDI delta " editDelta)
        win.Click(win.layout.controls["edge.4"])
        Check(checks, owner.edge = "bottom" && IniRead(owner.statePath, "Dock", "edge") = "bottom"
            && owner.HitTest(15, owner.fullRect.h - 18) = -1, "Live dock edge and grip")
        win.layout := BuildSettingsLayout("Apps", win.settings, ResolveEffectiveApps(apps, win.settings), win.scale)
        win.appData := ResolveEffectiveApps(apps, win.settings)
        win.Click(win.layout.controls["down.1"])
        win.appData := ResolveEffectiveApps(apps, win.settings)
        win.Click(win.layout.controls["app.1"])
        Check(checks, owner.apps.Length = apps.Length - 1 && owner.trackedHwnds[1] = 1, "Live app disable")
        win.appData := ResolveEffectiveApps(apps, win.settings)
        win.layout := BuildSettingsLayout("Apps", win.settings, win.appData, win.scale)
        win.Click(win.layout.controls["app.1"])
        Check(checks, owner.apps[1].name = apps[2].name && owner.trackedHwnds[1] = 2
            && owner.trackedAppIds[1] = "app2" && owner.icons[1] = owner.allIcons[apps[2].name],
            "Reordering and re-enabling preserve bindings and icons")
        win.layout := BuildSettingsLayout("More", win.settings, win.appData, win.scale)
        win.Click(win.layout.controls["reset"])
        win.Flush()
        Check(checks, owner.apps[1].name = apps[1].name && LoadSettings(path).magMaxScale = 1.44
            && win.settings.edge = "bottom" && owner.edge = "bottom" && LoadSettings(path).edge = "bottom",
            "Reset restores defaults and keeps the current dock edge")
        ; Rebuild the collapsed dock on a hidden layered window.
        owner.gui := Gui("-Caption -DPIScale +E0x80000 +ToolWindow")
        owner.DefineProp("EnsureTopmost", {Call: (*) => 0})
        owner.popCache := LayeredSurface()
        owner.popSurface := LayeredSurface()
        owner.islandSurface := LayeredSurface()
        owner.breath := NewBreathState()
        owner.emptyContext := EmptyContext()
        owner.breathAlpha := 0.76, owner.breathFloat := 0, owner.backdropLuma := 0.2
        owner.expandT := 0, owner.dockState.expanded := false
        owner.settingsWin := win
        monitor := {l: 0, t: 0, r: 1920, b: 1080, sl: 0, st: 0, sr: 1920, sb: 1080}
        try {
            owner.popCache.painting := true
            Check(checks, !owner.SyncDisplayMetrics(), "Display sync waits for active paint")
            owner.popCache.painting := false
            Check(checks, owner.ApplyDisplayMetrics(monitor, 1.25) && owner.scale = 1.25
                && owner.magFrame.icons = owner.icons && owner.icons[1] = owner.allIcons[owner.apps[1].name]
                && owner.pillFrame && !owner.ApplyDisplayMetrics(monitor.Clone(), 1.25),
                "Dock reloads scaled icons and skips unchanged metrics")
            reduced := monitor.Clone(), reduced.b := 1032
            savedIcons := owner.icons
            Check(checks, owner.ApplyDisplayMetrics(reduced, 1.25) && owner.icons = savedIcons
                && owner.wa.b = 1032 && !DllCall("IsWindowVisible", "Ptr", owner.gui.Hwnd),
                "Taskbar change rebuilds dock without reloading icons")
        } finally {
            owner.ReleaseTelemetryCaches()
            owner.gui.Destroy()
        }
    } finally {
        win.Dispose()
        SetTimer(owner.quotaTimer, 0)
        owner.DisposeAllIcons()
        owner.ReleaseBackdrops()
        owner.dockSurface.Dispose()
        for filePath in [path, owner.statePath]
            if FileExist(filePath)
                FileDelete(filePath)
    }
    after := DllCall("GetGuiResources", "Ptr", process, "UInt", 0, "UInt")
    Check(checks, before = after, "Settings GDI handles before=" before " after=" after)
}
