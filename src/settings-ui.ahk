; Settings share one schema for validation and slider bounds.
SettingRanges() {
    static ranges := Map("magMaxScale", [1.15, 1.65, 2], "magLift", [0, 22, 0],
        "magRadius", [1.10, 2.20, 2], "glassOpacity", [55, 100, 0], "glassTint", [60, 140, 0], "surfaceDepth", [0, 1, 0],
        "borderGlow", [0, 100, 0], "glowNeon", [0, 100, 0], "breathLevel", [0, 2, 0], "breathScale", [0, 100, 0],
        "expandMs", [150, 800, 0], "collapseMs", [150, 800, 0], "jellyBounce", [0, 100, 0], "controlMotion", [0, 2, 0],
        "hideDelayMs", [100, 1200, 0], "popoverDelayMs", [0, 500, 0],
        "quotaRefreshSec", [30, 300, 0], "contextRefreshSec", [2, 30, 0],
        "warnTokensK", [50, 300, 0], "critTokensK", [100, 500, 0],
        "warnPct", [20, 80, 0], "critPct", [30, 95, 0])
    return ranges
}

ParseAndClampSettingInput(key, text) {
    cleaned := RegExReplace(text, "i)^\s+|\s*(?:ms|s|px|x|k|%)?\s*$")
    if cleaned = "" || !IsNumber(cleaned) || !SettingRanges().Has(key)
        return {ok: false}
    bounds := SettingRanges()[key]
    return {ok: true, value: Round(Min(bounds[2], Max(bounds[1], Number(cleaned))), bounds[3])}
}

SettingStepSize(key) {
    switch key {
        case "magMaxScale", "magRadius": return 0.05
        case "expandMs", "collapseMs", "hideDelayMs", "popoverDelayMs": return 10
        case "warnTokensK", "critTokensK", "quotaRefreshSec", "jellyBounce", "breathScale", "borderGlow", "glowNeon": return 5
        default: return 1
    }
}

SettingsNameMap() {
    names := Map()
    names.CaseSense := "Off"
    return names
}

NormalizeCodexRoute(value) {
    return RegExMatch(Trim(String(value)), "i)^tangmao$") ? "tangmao" : "openai"
}

CodexRouteLabel(route) {
    return NormalizeCodexRoute(route) = "tangmao" ? "TANGMAO" : "OpenAI"
}

SettingsCodexRoute(settings) {
    return NormalizeCodexRoute(settings.HasOwnProp("codexCliRoute") ? settings.codexCliRoute : "openai")
}

CodexRouteKeyAvailable(refresh := false) {
    ; The registry read blocks the UI thread, so the answer is cached for the process lifetime.
    static cache := {ready: false, value: false}
    if !refresh && cache.ready
        return cache.value
    available := false
    try {
        if Trim(RegRead("HKCU\Environment", "TANGMAO_API_KEY")) != ""
            available := true
    } catch {
    }
    if !available && Trim(EnvGet("TANGMAO_API_KEY")) != ""
        available := true
    cache.ready := true, cache.value := available
    return available
}

DefaultSettings(fallbackEdge := "left") {
    edge := RegExMatch(fallbackEdge, "i)^(left|right|top|bottom)$") ? StrLower(fallbackEdge) : "left"
    return {edge: edge, magEnabled: true, magMaxScale: 1.44, magLift: 13, magRadius: 1.65,
        glassOpacity: 88, glassTint: 100, surfaceDepth: 0, borderGlow: 65, glowNeon: 65, breathLevel: 1, breathScale: 40, hideDelayMs: 400, popoverDelayMs: 300,
        expandMs: 420, collapseMs: 280, jellyBounce: 40, controlMotion: 2, controlMorph: true,
        showTelemetryPill: true, showSecondIsland: true, quotaRefreshSec: 60, contextRefreshSec: 5,
        codexCliRoute: "openai",
        showPaceTicks: true, warnTokensK: 150, critTokensK: 250, warnPct: 50, critPct: 75,
        appOrder: [], disabledApps: SettingsNameMap()}
}

CloneSettings(s) {
    copy := s.Clone()
    copy.appOrder := s.appOrder.Clone()
    copy.disabledApps := s.disabledApps.Clone()
    return copy
}

ClampSettings(s) {
    defaults := DefaultSettings(s.edge)
    s.edge := defaults.edge
    for key, bounds in SettingRanges() {
        value := s.HasOwnProp(key) && IsNumber(s.%key%) ? Number(s.%key%) : defaults.%key%
        s.%key% := Round(Min(bounds[2], Max(bounds[1], value)), bounds[3])
    }
    for key in ["magEnabled", "showTelemetryPill", "showSecondIsland", "showPaceTicks", "controlMorph"]
        s.%key% := !RegExMatch(s.%key%, "i)^(0|false|off|no)$")
    s.codexCliRoute := NormalizeCodexRoute(s.HasOwnProp("codexCliRoute") ? s.codexCliRoute : defaults.codexCliRoute)
    s.critTokensK := Max(s.critTokensK, s.warnTokensK + 25)
    s.critPct := Max(s.critPct, s.warnPct + 5)
    return s
}

LoadSettings(path, fallbackEdge := "left") {
    s := DefaultSettings(fallbackEdge)
    try values := ParseIniUtf8(path).Get("Settings", Map())
    catch
        return s
    for key, value in s.OwnProps()
        if !IsObject(value) && values.Has(key)
            s.%key% := values[key]
    if !RegExMatch(s.edge, "i)^(left|right|top|bottom)$")
        s.edge := fallbackEdge
    for name in StrSplit(values.Get("appOrder", ""), ",")
        if Trim(name) != ""
            s.appOrder.Push(Trim(name))
    for name in StrSplit(values.Get("disabledApps", ""), ",")
        if Trim(name) != ""
            s.disabledApps[Trim(name)] := true
    return ClampSettings(s)
}

SaveSettings(path, settings) {
    s := ClampSettings(CloneSettings(settings))
    body := "[Settings]`n"
    for key, value in s.OwnProps()
        if !IsObject(value)
            body .= key "=" value "`n"
    order := disabled := ""
    for name in s.appOrder
        order .= (order = "" ? "" : ",") name
    for name, off in s.disabledApps
        if off
            disabled .= (disabled = "" ? "" : ",") name
    body .= "appOrder=" order "`ndisabledApps=" disabled "`n"
    tmp := path "." DllCall("GetCurrentProcessId") "." Random(100000, 999999) ".tmp"
    try {
        file := FileOpen(tmp, "w", "UTF-8-RAW")
        try {
            if file.Write(body) != StrPut(body, "UTF-8") - 1
                throw Error("Incomplete settings write.")
        } finally file.Close()
        FileMove(tmp, path, 1)
    } finally {
        if FileExist(tmp)
            FileDelete(tmp)
    }
}

ResolveEffectiveApps(allApps, settings) {
    remaining := SettingsNameMap(), disabled := SettingsNameMap()
    ordered := [], enabled := []
    for app in allApps
        remaining[app.name] := app
    for name in settings.appOrder
        if remaining.Has(name)
            ordered.Push(remaining.Delete(name))
    for app in allApps
        if remaining.Has(app.name)
            ordered.Push(remaining.Delete(app.name))
    for app in ordered {
        if settings.disabledApps.Get(app.name, false)
            disabled[app.name] := true
        else
            enabled.Push(app)
    }
    if !enabled.Length && ordered.Length {
        enabled.Push(ordered[1])
        disabled.Delete(ordered[1].name)
    }
    return {orderedAll: ordered, enabled: enabled, disabled: disabled}
}

ComputeContextTier(ctx, settings) {
    if !ctx || !ctx.ok
        return 0
    tokenTier := ctx.hasTokens ? (ctx.tokens >= settings.critTokensK * 1000 ? 2
        : ctx.tokens >= settings.warnTokensK * 1000 ? 1 : 0) : 0
    pctTier := ctx.pct >= settings.critPct ? 2 : ctx.pct >= settings.warnPct ? 1 : 0
    return Max(tokenTier, pctTier)
}

ComputeAnimDurations(settings) {
    expandMs := settings && settings.HasOwnProp("expandMs") ? settings.expandMs : 420
    collapseMs := settings && settings.HasOwnProp("collapseMs") ? settings.collapseMs : 280
    openRatio := expandMs / 320.0
    closeRatio := collapseMs / 190.0
    return {
        expandMs: expandMs,
        collapseMs: collapseMs,
        settingsOpenMs: Max(360, Min(780, Round(expandMs * 0.92))),
        settingsCloseMs: Max(240, Min(620, Round(collapseMs * 0.95))),
        islandOpenMs: Max(110, Min(620, Round(240 * openRatio))),
        islandCloseMs: Max(110, Min(620, Round(150 * closeRatio))),
        popOpenMs: Max(100, Min(560, Round(220 * openRatio))),
        popCloseMs: Max(100, Min(560, Round(140 * closeRatio)))
    }
}

ShowPaceTicks(frame) => !frame.HasOwnProp("showPaceTicks") || frame.showPaceTicks

QuotaHasPaceTick(frame) {
    q := frame.HasOwnProp("quota") ? frame.quota : 0
    if !q || !q.HasOwnProp("lines")
        return false
    for row in q.lines
        if row.HasOwnProp("timePct") && row.timePct >= 0
            return true
    return false
}

DrawGearIcon(g, cx, cy, r, color) {
    pen := 0
    Gp("CreatePen1", "UInt", color, "Float", Max(1, r * 0.29), "Int", 2, "Ptr*", &pen)
    try {
        Loop 8 {
            angle := A_Index * 0.7853981633974483
            dx := r * Cos(angle), dy := r * Sin(angle)
            Gp("DrawLine", "Ptr", g, "Ptr", pen, "Float", cx + dx * 0.65, "Float", cy + dy * 0.65,
                "Float", cx + dx, "Float", cy + dy)
        }
        for radius in [r * 0.66, r * 0.32]
            Gp("DrawEllipse", "Ptr", g, "Ptr", pen, "Float", cx - radius, "Float", cy - radius,
                "Float", 2 * radius, "Float", 2 * radius)
    } finally Gp("DeletePen", "Ptr", pen)
}

SettingsTabs() => ["Appearance", "Behavior", "Telemetry", "Apps"]

BuildSettingsLayout(tab, settings, appData, scale) {
    layout := {tab: tab, scale: scale, controls: Map(), rows: []}
    Add(key, kind, x, y, w, h, label := "", locked := false) {
        control := {key: key, kind: kind, x: x, y: y, w: w, h: h, label: label, locked: locked}
        layout.controls[key] := control
        return control
    }
    for i, title in SettingsTabs()
        Add("tab." title, "tab", 12, 85 + (i - 1) * 43, 144, 37, title)
    Add("reset", "button", 17, 417, 134, 32, "Reset Defaults")
    Add("close", "close", 578, 16, 26, 26, "×")
    Add("drag", "drag", 0, 0, 620, 56)
    switch tab {
        case "Appearance":
            rows := [["edge", "Dock Edge", ["Left", "Right", "Top", "Bottom"]],
                ["magEnabled", "Fisheye Magnification"], ["magMaxScale", "Peak Zoom", "x"],
                ["magLift", "Inward Lift", " px"], ["magRadius", "Wave Reach", ""],
                ["glassTint", "Glass Tint", "%"], ["surfaceDepth", "Surface Depth", ["Liquid", "Sculpted"]],
                ["breathLevel", "Collapsed Breathing", ["Off", "Subtle", "Vivid"]],
                ["breathScale", "Breath Stretch", "%"]]
        case "Behavior":
            rows := [["expandMs", "Expand Duration", " ms"], ["collapseMs", "Collapse Duration", " ms"],
                ["jellyBounce", "Spring Bounce", "%"], ["controlMotion", "Control Motion", ["Off", "Smooth", "Spring"]],
                ["controlMorph", "Control Morph"], ["hideDelayMs", "Auto-Hide Delay", " ms"], ["popoverDelayMs", "Popover Delay", " ms"],
                ["showTelemetryPill", "Collapsed Telemetry Bar"], ["showSecondIsland", "Expanded Context Island"],
                ["startup", "Launch at Startup"],
                ["codexCliRoute", "CLI Route (New Tasks)", ["OpenAI", "TANGMAO"]]]
        case "Telemetry":
            rows := [["quotaRefreshSec", "Quota Refresh", " s"], ["contextRefreshSec", "Context Refresh", " s"],
                ["showPaceTicks", "Reset-Time Pace Ticks"], ["warnTokensK", "High Context Tokens", "k"],
                ["critTokensK", "Compact Context Tokens", "k"], ["warnPct", "High Context Ratio", "%"],
                ["critPct", "Compact Context Ratio", "%"]]
        case "Apps":
            count := appData.orderedAll.Length
            ; Rows share the 246 px app well, so eight or more apps shrink instead of
            ; landing on the Shortcuts heading below it.
            rowStep := Max(16, Min(35, Floor(246 / Max(1, count))))
            btnH := Min(24, rowStep - 6), toggleH := Min(22, rowStep - 8)
            layout.rowStep := rowStep
            for i, app in appData.orderedAll {
                y := 87 + (i - 1) * rowStep
                enabled := !appData.disabled.Has(app.name)
                layout.rows.Push({name: app.name, y: y, enabled: enabled})
                Add("up." i, "button", 466, y + (rowStep - btnH) / 2, 28, btnH, "↑", i = 1)
                Add("down." i, "button", 500, y + (rowStep - btnH) / 2, 28, btnH, "↓", i = count)
                Add("app." i, "toggle", 546, y + (rowStep - toggleH) / 2, 40, toggleH, "",
                    enabled && appData.enabled.Length = 1).value := enabled
            }
            return layout
    }
    rowStep := rows.Length >= 11 ? 36 : rows.Length >= 10 ? 39 : rows.Length >= 9 ? 43 : rows.Length > 7 ? 49 : 55
    layout.rowStep := rowStep
    segH := rowStep <= 36 ? 26 : rowStep <= 40 ? 28 : 30
    sliderH := rowStep <= 36 ? 26 : rowStep <= 40 ? 28 : 32
    valH := rowStep <= 36 ? 24 : rowStep <= 40 ? 26 : 28
    layout.rowBaseY := rowStep <= 36 ? 56 : rowStep <= 40 ? 60 : 63
    for i, row in rows {
        key := row[1], y := layout.rowBaseY + Round(rowStep / 2) + (i - 1) * rowStep
        layout.rows.Push({label: row[2], y: y})
        if row.Length = 2 {
            Add(key, "toggle", 546, y - 11, 40, 22).value := key = "startup" ? false : settings.%key%
        } else if IsObject(row[3]) {
            w := key = "edge" ? 58 : row[3].Length = 2 ? 84 : 64
            for j, label in row[3] {
                x := 586 - (row[3].Length - j + 1) * w
                part := Add(key "." j, "segment", x, y - segH / 2, w, segH, label)
                part.value := (key = "edge" || key = "codexCliRoute") ? StrLower(label) : j - 1
                part.selected := settings.%key% = part.value
            }
        } else {
            slider := Add(key, "slider", 383, y - sliderH / 2, 124, sliderH)
            bounds := SettingRanges()[key]
            slider.lo := bounds[1], slider.hi := bounds[2], slider.digits := bounds[3]
            slider.value := settings.%key%, slider.unit := row[3]
            val := Add("val." key, "value", 521, y - valH / 2, 66, valH)
            val.targetKey := key, val.lo := bounds[1], val.hi := bounds[2], val.digits := bounds[3]
            val.value := settings.%key%, val.unit := row[3]
            val.label := (val.digits ? Format("{:.2f}", val.value) : val.value) row[3]
        }
    }
    return layout
}

SettingsHitTest(layout, lx, ly) {
    x := lx / layout.scale, y := ly / layout.scale
    for key, c in layout.controls {
        if c.kind = "slider" && y >= c.y && y < c.y + c.h && x >= c.x - 8 && x <= c.x + c.w + 8
            return key
        if DockContains(c, x, y) {
            ; A locked control must not swallow a control underneath it.
            if !c.locked
                return key
        }
    }
    return ""
}

SettingsFxValue(fx, table, key, fallback := 0.0) {
    if fx && fx.HasOwnProp(table) && IsObject(fx.%table%) && fx.%table%.Has(key)
        return fx.%table%[key]
    return fallback
}

SettingsArgb(alpha, rgb) => (Round(Min(255, Max(0, alpha))) << 24) | (rgb & 0xFFFFFF)

PaintSettingsGradient(g, x, y, w, h, r, colorA, colorB, mode := 1) {
    if w <= 0 || h <= 0
        return
    path := CreateRoundedRectPath(x, y, w, h, r), brush := 0
    try {
        box := Buffer(16)
        NumPut("Float", x, "Float", y, "Float", w, "Float", h, box)
        Gp("CreateLineBrushFromRect", "Ptr", box, "UInt", colorA, "UInt", colorB,
            "Int", mode, "Int", 3, "Ptr*", &brush)
        try Gp("FillPath", "Ptr", g, "Ptr", brush, "Ptr", path)
        finally Gp("DeleteBrush", "Ptr", brush)
    } finally Gp("DeletePath", "Ptr", path)
}

PaintSettingsClippedGradient(g, path, x, y, w, h, colorA, colorB) {
    if w <= 0 || h <= 0
        return
    Gp("SetClipPath", "Ptr", g, "Ptr", path, "Int", 0)
    brush := 0
    try {
        box := Buffer(16)
        NumPut("Float", x, "Float", y, "Float", w, "Float", h, box)
        Gp("CreateLineBrushFromRect", "Ptr", box, "UInt", colorA, "UInt", colorB,
            "Int", 1, "Int", 3, "Ptr*", &brush)
        try Gp("FillRectangle", "Ptr", g, "Ptr", brush, "Float", x, "Float", y, "Float", w, "Float", h)
        finally Gp("DeleteBrush", "Ptr", brush)
    } finally Gp("ResetClip", "Ptr", g)
}

PaintSettingsHalo(g, x, y, w, h, r, rgb, strength, spread := 6.0) {
    strength := Min(1.5, Max(0.0, strength))
    if strength <= 0.005
        return
    for layer in [[spread, 5], [spread * 0.78, 9], [spread * 0.58, 14], [spread * 0.38, 20], [spread * 0.20, 27], [0.9, 34]] {
        pad := layer[1], alpha := layer[2] * strength
        GlassShape(g, x - pad, y - pad, w + 2 * pad, h + 2 * pad, r + pad,
            SettingsArgb(alpha, rgb))
    }
}

PaintSettingsWell(g, x, y, w, h, r, topFill, botFill, depth, focusAlpha := 0, accentRgb := 0x4D94FF) {
    if w <= 0 || h <= 0
        return
    r := Min(r, w / 2, h / 2), focusAlpha := Min(255, Max(0, focusAlpha))
    if focusAlpha > 0 {
        PaintSettingsHalo(g, x, y, w, h, r, accentRgb, focusAlpha / 255.0, 5.5)
        focusPath := CreateRoundedRectPath(x - 0.8, y - 0.8, w + 1.6, h + 1.6, r + 0.8)
        try PaintPresetGradientStroke(g, focusPath, {x: x - 0.8, y: y - 0.8, w: w + 1.6, h: h + 1.6}, 1.0,
            [SettingsArgb(focusAlpha * 0.72, accentRgb), SettingsArgb(focusAlpha * 0.46, 0xB9E7FF),
             SettingsArgb(focusAlpha * 0.26, accentRgb), SettingsArgb(focusAlpha * 0.62, accentRgb)],
            [0.0, 0.28, 0.76, 1.0])
        finally Gp("DeletePath", "Ptr", focusPath)
    }
    PaintSettingsGradient(g, x, y, w, h, r, topFill, botFill)
    path := CreateRoundedRectPath(x, y, w, h, r)
    try {
        PaintSettingsClippedGradient(g, path, x, y - 0.5, w, h * 0.30 + 0.5,
            depth ? 0x88000000 : 0x68000000, 0x00000000)
        PaintPresetGradientStroke(g, path, {x: x, y: y, w: w, h: h}, depth ? 1.15 : 0.9,
            [depth ? 0xA0000000 : 0x78000000, 0x36000000, 0x10151B24,
             depth ? 0x4ACFE5FF : 0x30B8D4EC], [0.0, 0.30, 0.76, 1.0])
    } finally Gp("DeletePath", "Ptr", path)
}

PaintSettingsRaised(g, x, y, w, h, r, topFill, botFill, depth, pressed := 0.0, hover := 0.0, glowRgb := 0, pulse := 0.0) {
    if w <= 0 || h <= 0
        return
    p := Min(1.15, Max(-0.62, pressed)), down := Max(0.0, p)
    hov := Min(1.0, Max(0.0, hover)), pulse := Min(1.2, Max(0.0, pulse))
    r := Min(r, w / 2, h / 2)
    dy := 1.45 * p - 0.65 * hov
    squeeze := 1.0 - 0.024 * down + 0.005 * hov
    bw := w * squeeze, bh := h * (1.0 - 0.010 * down)
    bx := x + (w - bw) / 2, by := y + dy + (h - bh) / 2
    shadowSpread := Max(0.7, 3.3 + 1.4 * hov - 2.1 * down)
    shadowY := 2.0 + 0.8 * hov - 1.1 * down
    GlassShape(g, x - shadowSpread, y + shadowY, w + 2 * shadowSpread, h + shadowSpread,
        r + shadowSpread, SettingsArgb(12 + 10 * hov - 4 * down, 0x000000))
    GlassShape(g, x - 1.1, y + 1.3 + shadowY * 0.45, w + 2.2, h + 2.0, r + 1.2,
        SettingsArgb(30 + 10 * hov - 9 * down, 0x000000))
    if glowRgb {
        glowStrength := (0.72 + 0.38 * hov) * (1.0 - 0.58 * Min(1.0, down)) + 0.95 * pulse
        PaintSettingsHalo(g, bx, by, bw, bh, r, glowRgb, glowStrength, 5.5 + 2.5 * pulse)
    } else if pulse > 0.01
        PaintSettingsHalo(g, bx, by, bw, bh, r, 0xB9E7FF, pulse, 5.0 + 3.0 * pulse)
    shade := 0.22 * Min(1.0, down)
    top := LerpArgb(topFill, topFill & 0xFF000000, shade)
    bot := LerpArgb(botFill, botFill & 0xFF000000, shade * 1.25)
    PaintSettingsGradient(g, bx, by, bw, bh, r, top, bot)
    path := CreateRoundedRectPath(bx, by, bw, bh, r)
    try {
        domeAlpha := Min(42, Max(8, 18 + 7 * depth + 7 * hov - 16 * down + 9 * pulse))
        PaintSettingsClippedGradient(g, path, bx, by, bw, bh * 0.46,
            SettingsArgb(domeAlpha, 0xF4FAFF), 0x00F4FAFF)
        if down > 0.01
            PaintSettingsClippedGradient(g, path, bx, by, bw, bh * 0.22,
                SettingsArgb(30 * Min(1.0, down), 0x000000), 0x00000000)
        bevelTop := Min(220, 120 + 34 * depth + 42 * hov + 70 * pulse - 82 * down)
        PaintPresetGradientStroke(g, path, {x: bx, y: by, w: bw, h: bh}, depth ? 1.15 : 0.95,
            [SettingsArgb(bevelTop, 0xFFFFFF), SettingsArgb(48 + 28 * hov, 0xCDEBFF),
             SettingsArgb(92 + 20 * down, 0x030710), SettingsArgb(30 + 18 * hov, 0x8CC9FF)],
            [0.0, 0.26, 0.80, 1.0])
        inset := Min(1.25, r * 0.18)
        jewelPath := CreateRoundedRectPath(bx + inset, by + inset, bw - 2 * inset, bh - 2 * inset,
            Max(1.0, r - inset))
        try PaintPresetGradientStroke(g, jewelPath,
            {x: bx + inset, y: by + inset, w: bw - 2 * inset, h: bh - 2 * inset}, 0.65,
            [SettingsArgb(116 + 70 * hov + 60 * pulse - 88 * down, 0xFFFFFF),
             SettingsArgb(30 + 20 * hov, 0xD6F2FF), 0x00FFFFFF, 0x00000000],
            [0.0, 0.34, 0.78, 1.0])
        finally Gp("DeletePath", "Ptr", jewelPath)
        if pulse > 0.02 && bw > 2 * r + 8 {
            sweepW := Min(bw * 0.32, 38), travel := Max(1, bw - 2 * r - sweepW)
            sx := bx + r + travel * (1.0 - Min(1.0, pulse))
            GlassShape(g, sx, by + 1.0, sweepW, 1.0, 0.5, SettingsArgb(190 * pulse, 0xFFFFFF))
        }
    } finally Gp("DeletePath", "Ptr", path)
}

PaintSettingsControlKnob(g, cx, cy, rx, ry, depth := 0, active := 0.0, grabbed := 0.0, pulse := 0.0, accentRgb := 0x4D94FF) {
    active := Min(1.0, Max(0.0, active)), grabbed := Min(1.0, Max(0.0, grabbed))
    pulse := Min(1.2, Max(0.0, pulse))
    GlassShape(g, cx - rx - 1.5, cy - ry + 2.0, 2 * rx + 3, 2 * ry + 2.5, ry + 1.2,
        SettingsArgb(38 + 12 * grabbed, 0x000000))
    if active > 0.01 || grabbed > 0.01 || pulse > 0.01
        PaintSettingsHalo(g, cx - rx, cy - ry, 2 * rx, 2 * ry, Min(rx, ry), accentRgb,
            0.38 * active + 0.62 * grabbed + pulse, 3.2 + 2.8 * grabbed + 2.0 * pulse)
    top := LerpArgb(0xFFFDFFFF, 0xFFE5F4FF, 0.34 * grabbed)
    bot := LerpArgb(depth ? 0xFFC8D2E0 : 0xFFDCE5F0, 0xFFB9D7F2, 0.28 * grabbed)
    PaintSettingsGradient(g, cx - rx, cy - ry, 2 * rx, 2 * ry, Min(rx, ry), top, bot)
    path := CreateRoundedRectPath(cx - rx, cy - ry, 2 * rx, 2 * ry, Min(rx, ry))
    try {
        PaintSettingsClippedGradient(g, path, cx - rx, cy - ry, 2 * rx, ry * 0.92,
            SettingsArgb(26 + 18 * grabbed, 0xFFFFFF), 0x00FFFFFF)
        PaintPresetGradientStroke(g, path, {x: cx - rx, y: cy - ry, w: 2 * rx, h: 2 * ry}, 0.85,
            [0xEFFFFFFF, SettingsArgb(120 + 40 * grabbed, 0xD5EDFF), 0x80546468, 0xB8F4FBFF],
            [0.0, 0.32, 0.78, 1.0])
    } finally Gp("DeletePath", "Ptr", path)
    arc := 0, pen := 0
    try {
        Gp("CreatePath", "Int", 0, "Ptr*", &arc)
        Gp("AddPathArc", "Ptr", arc, "Float", cx - rx * 0.76, "Float", cy - ry * 0.80,
            "Float", rx * 1.52, "Float", ry * 1.45, "Float", 198, "Float", 142)
        Gp("CreatePen1", "UInt", SettingsArgb(210 - 35 * grabbed + 30 * pulse, 0xFFFFFF),
            "Float", Max(0.75, Min(1.25, ry * 0.12)), "Int", 2, "Ptr*", &pen)
        Gp("DrawPath", "Ptr", g, "Ptr", pen, "Ptr", arc)
    } finally {
        if pen
            Gp("DeletePen", "Ptr", pen)
        if arc
            Gp("DeletePath", "Ptr", arc)
    }
}

; The unfolding shell uses the same solid fills so the panel never turns translucent mid-animation.
SettingsShellFillTop() => 0xFF292B30
SettingsShellFillBot() => 0xFF16171B

PaintSettingsGlass(frame, g) {
    layout := frame.layout, tab := layout.tab
    depth := SurfaceDepthMode(frame)
    Gp("ResetWorldTransform", "Ptr", g)
    Gp("ScaleWorldTransform", "Ptr", g, "Float", layout.scale, "Float", layout.scale, "Int", 0)
    white := 0xFFF7FAFF, muted := 0xFFADB9CA
    hoverKey := frame.HasOwnProp("hoverKey") ? frame.hoverKey : ""
    glassOpacity := frame.HasOwnProp("glassOpacity") ? frame.glassOpacity : 88
    ; The panel follows the tint setting live so dragging the slider shows the glass responding.
    op := Min(1.0, Max(0.55, glassOpacity / 100.0)) * (frame.HasOwnProp("glassTint") ? frame.glassTint : 100) / 100.0
    ; The blurred backdrop replaces the opaque plate: what is behind the panel is blurred instead of
    ; hidden, and the tint keeps the text readable.
    panelPath := CreateRoundedRectPath(1, 1, 618, 474, 24)
    try {
        PaintPanelBackdrop(g, frame, panelPath, 1, 1, 618, 474)
        PaintGlassPath(g, panelPath, 1, 1, 618, 474, ScaleArgbAlpha(0xF0272D38, op * 0.6), 0x54DDEFFF, 0.9,
            ScaleArgbAlpha(0xF60E141D, op * 0.6))
    } finally Gp("DeletePath", "Ptr", panelPath)
    GlassShape(g, 4, 4, 612, 468, 21, 0, depth ? 0x0AFFFFFF : 0x06D6EDFF, 0.8)
    PaintGlassRectDepth(g, 1, 1, 618, 474, 24, 1.0, depth, 0.34)
    PaintSettingsWell(g, 168, 7, 445, 462, 19, 0xB8141A24, 0xD00A111A, depth)
    if frame.badge
        GlassImage(g, frame.badge, 21, 24, 26, 26)
    else
        DrawGearIcon(g, 34, 37, 11, white)
    GlassText(g, "AI Dock", 56, 15, 105, 24, 16, 1, white)
    GlassText(g, "Settings", 56, 37, 100, 19, 12, 0, muted)
    GlassText(g, tab, 193, 12, 350, 36, 20, 1, white)
    status := frame.HasOwnProp("status") ? frame.status : ""
    GlassText(g, status, 12, 383, 144, 24, 11, 1, status = "Saved" ? 0xFF72EDCB : muted, 1)
    if tab = "Apps" {
        step := layout.HasOwnProp("rowStep") ? layout.rowStep : 35
        k := step / 35.0
        iconSize := Max(12, 18 * k), textPx := Max(9.5, 13 * k)
        pillH := Max(12, 20 * k), pillPx := Max(8, 10 * k)
        GlassText(g, "Dock Apps", 194, 56, 200, 24, 13, 1, muted)
        PaintSettingsWell(g, 186, 86, 410, 247, 15, 0x6419232E, 0x780D151E, depth)
        for i, row in layout.rows {
            y := row.y, icon := frame.icons.Get(row.name, 0)
            if i > 1
                PaintEtchedDivider(g, 202, y, 377, 1.0, depth)
            if icon
                GlassImage(g, icon, 202, y + (step - iconSize) / 2, iconSize, iconSize, row.enabled ? 1 : 0.48)
            GlassText(g, row.name, 231, y, 132, step, textPx, 1, row.enabled ? white : muted)
            if IsTelemetryApp(row.name) {
                PaintSettingsRaised(g, 368, y + (step - pillH) / 2, 77, pillH, Min(9, pillH / 2),
                    0x8047CFC0, 0x641B857E, depth)
                GlassText(g, "Telemetry", 368, y + (step - pillH) / 2, 77, pillH, pillPx, 1, 0xFFB5F7E9, 1)
            }
        }
        GlassText(g, "Shortcuts (Read-Only)", 194, 341, 310, 24, 13, 1, muted)
        for i, pair in [["Previous AI", "PgUp"], ["Next AI", "PgDn"], ["Show / Hide Dock", "Home"], ["Switch Last Two", "End"]] {
            x := 189 + Mod(i - 1, 2) * 207, y := 373 + ((i - 1) // 2) * 40
            GlassText(g, pair[1], x, y, 98, 27, 10.5, 0, white)
            PaintSettingsWell(g, x + 99, y, 99, 27, 8, 0x7A1B2530, 0x860F171F, depth)
            GlassText(g, "Ctrl+Alt+" pair[2], x + 99, y, 99, 27, 10.5, 1, white, 1)
        }
    } else {
        step := layout.rowStep, rowStart := layout.rowBaseY
        PaintSettingsWell(g, 186, rowStart, 410, layout.rows.Length * step, 16, 0x5219232E, 0x680D151E, depth)
        for i, row in layout.rows {
            if i > 1 {
                y := row.y - Round(step / 2)
                PaintEtchedDivider(g, 200, y, 382, 1.0, depth)
            }
            GlassText(g, row.label, 201, row.y - 15, 179, 30, 12.5, 1, white)
        }
    }
    fx := frame.HasOwnProp("fx") ? frame.fx : 0
    pressKey := fx && fx.HasOwnProp("pressKey") ? fx.pressKey : ""
    pressValue := fx && fx.HasOwnProp("press") ? fx.press : 0.0
    segGroups := []
    for key, c in layout.controls {
        if c.kind != "segment"
            continue
        parts := StrSplit(key, "."), grpKey := parts[1], idx := Integer(parts[2])
        grp := 0
        for _, prev in segGroups {
            if prev.name = grpKey {
                grp := prev
                break
            }
        }
        if !IsObject(grp) {
            grp := {name: grpKey, cells: [], sel: 1, x0: c.x - (idx - 1) * c.w, w: c.w}
            segGroups.Push(grp)
        }
        grp.cells.Push({c: c, idx: idx})
        if c.selected
            grp.sel := idx
        if c.x - (idx - 1) * c.w < grp.x0
            grp.x0 := c.x - (idx - 1) * c.w
    }
    for _, grp in segGroups {
        grpKey := grp.name, w := grp.w, h := grp.cells[1].c.h, y := grp.cells[1].c.y
        totalW := w * grp.cells.Length
        pos := Min(grp.cells.Length - 1, Max(0, SettingsFxValue(fx, "seg", grpKey, grp.sel - 1)))
        PaintSettingsWell(g, grp.x0, y, totalW, h, 10, 0xD2151C26, 0xE60A111A, depth)
        Loop grp.cells.Length - 1 {
            sx := grp.x0 + A_Index * w
            GlassShape(g, sx - 0.4, y + 6, 0.8, h - 12, 0.4, 0x58000000)
            GlassShape(g, sx + 0.4, y + 6, 0.5, h - 12, 0.25, 0x20D6E9FF)
        }
        groupPulse := 0.0, groupHot := 0.0
        for _, cell in grp.cells {
            key := cell.c.key
            hv := SettingsFxValue(fx, "hover", key, key = hoverKey ? 1.0 : 0.0)
            pv := SettingsFxValue(fx, "pulse", key, 0.0)
            groupPulse := Max(groupPulse, pv)
            if cell.c.selected
                groupHot := Max(groupHot, hv)
            else if hv > 0.01 {
                PaintSettingsRaised(g, cell.c.x + 3, cell.c.y + 3, cell.c.w - 6, cell.c.h - 6,
                    Min(8, (cell.c.h - 6) / 2), 0x465A718C, 0x30344450, depth,
                    pressKey = key ? pressValue : 0.0, hv)
            }
        }
        morph := SettingsFxValue(fx, "morph", grpKey, 0.0)
        baseW := w - 4, baseH := h - 4
        tw := baseW * (1.0 + 0.13 * morph), th := baseH * (1.0 - 0.12 * morph)
        tx := grp.x0 + 2 + pos * w - (tw - baseW) / 2
        tx := Max(grp.x0 + 2, Min(grp.x0 + totalW - 2 - tw, tx))
        ty := y + 2 + (baseH - th) / 2
        pressed := pressKey != "" && InStr(pressKey, grpKey ".") = 1 ? pressValue : 0.0
        PaintSettingsRaised(g, tx, ty, tw, th, Min(8, th / 2), 0xF25B9FFF, 0xF0245FD0, depth,
            pressed, groupHot, 0x4D94FF, groupPulse)
        for _, cell in grp.cells {
            c := cell.c, hv := SettingsFxValue(fx, "hover", c.key, c.key = hoverKey ? 1.0 : 0.0)
            ink := c.locked ? 0x54FFFFFF : (c.selected || hv > 0.01 ? LerpArgb(0xFFC5D0DF, white, Max(c.selected, hv)) : 0xFFC5D0DF)
            GlassText(g, c.label, c.x, c.y + 0.7 * Max(0, pressKey = c.key ? pressValue : 0), c.w, c.h,
                11.5, 1, ink, 1)
        }
    }
    tabPos := 0
    for i, title in SettingsTabs()
        if title = tab
            tabPos := i - 1
    tabPos := Min(3, Max(0, SettingsFxValue(fx, "seg", "tabs", tabPos)))
    tabMorph := SettingsFxValue(fx, "morph", "tabs", 0.0)
    PaintSettingsWell(g, 8, 81, 152, 174, 18, 0xC0171D26, 0xD60A1119, depth)
    for key, c in layout.controls {
        if c.kind != "tab" || c.label = tab
            continue
        hv := SettingsFxValue(fx, "hover", key, key = hoverKey ? 1.0 : 0.0)
        if hv > 0.01
            PaintSettingsRaised(g, c.x + 2, c.y + 2, c.w - 4, c.h - 4, 11,
                0x40536A84, 0x302D3B4D, depth, pressKey = key ? pressValue : 0.0, hv)
    }
    tabW := 144 * (1.0 - 0.09 * tabMorph), tabH := 37 * (1.0 + 0.16 * tabMorph)
    tabX := Max(12, Min(156 - tabW, 12 - (tabW - 144) / 2))
    tabY := Max(85, Min(251 - tabH, 85 + tabPos * 43 - (tabH - 37) / 2))
    selectedTabKey := "tab." tab
    tabPressed := pressKey = selectedTabKey ? pressValue : 0.0
    tabHot := SettingsFxValue(fx, "hover", selectedTabKey, selectedTabKey = hoverKey ? 1.0 : 0.0)
    tabPulse := SettingsFxValue(fx, "pulse", selectedTabKey, 0.0)
    PaintSettingsRaised(g, tabX, tabY, tabW, tabH, 12, 0xF2579DFF, 0xF0255ECC, depth,
        tabPressed, tabHot, 0x4D94FF, tabPulse)
    GlassShape(g, tabX + 5.5, tabY + 9, 5.0, tabH - 18, 2.5, 0x385FE7FF)
    PaintSettingsGradient(g, tabX + 7, tabY + 9, 2.4, tabH - 18, 1.2, 0xFFE9FFFF, 0xFF62D9FF)
    for key, c in layout.controls {
        if c.kind = "segment"
            continue
        x := c.x, y := c.y, w := c.w, h := c.h, cy := y + h / 2
        hot := Min(1.0, Max(0.0, SettingsFxValue(fx, "hover", key, key = hoverKey ? 1.0 : 0.0)))
        pulse := SettingsFxValue(fx, "pulse", key, 0.0)
        pressed := pressKey = key ? pressValue : 0.0
        ink := c.locked ? 0x54FFFFFF : white
        switch c.kind {
            case "tab":
                selected := tab = c.label, textColor := selected || hot > 0.01 ? LerpArgb(muted, white, Max(selected, hot)) : muted
                textY := y + 0.75 * Max(0, pressed) - 0.30 * hot
                if c.label = "Appearance"
                    DrawGearIcon(g, x + 17, cy + 0.75 * Max(0, pressed) - 0.30 * hot, 7, textColor)
                else
                    GlassText(g, c.label = "Apps" ? "▦" : c.label = "Behavior" ? "↔" : "◴", x + 5, textY, 24, h, 16, 0, textColor, 1)
                GlassText(g, c.label, x + 33, textY, w - 34, h, 13, 1, textColor)
            case "toggle":
                kp := Min(1.06, Max(-0.06, SettingsFxValue(fx, "knob", key, c.value ? 1.0 : 0.0)))
                k := Min(1.0, Max(0.0, kp)), morph := SettingsFxValue(fx, "morph", key, 0.0)
                down := Max(0.0, pressed), ty := y + down, th := h - 0.4 * down, tcy := ty + th / 2
                topTrack := LerpArgb(0xF012171E, 0xF00B735B, k)
                botTrack := LerpArgb(0xF0222A33, 0xF020C69A, k)
                accent := LerpArgb(0x007C8DA4, 0x0034D399, k) & 0xFFFFFF
                if c.locked {
                    if c.value {
                        topTrack := LerpArgb(topTrack, 0xC0182026, 0.55)
                        botTrack := LerpArgb(botTrack, 0xD012181E, 0.55)
                    } else {
                        topTrack := 0xC0182026, botTrack := 0xD012181E
                    }
                    hot := 0, pulse := 0
                }
                PaintSettingsWell(g, x, ty, w, th, th / 2, topTrack, botTrack, depth,
                    c.locked ? 0 : 38 * hot + 44 * k + 70 * pulse, accent)
                baseRx := 8.5 * h / 22
                rx := baseRx * (1.0 + 0.26 * down + 0.20 * morph)
                ry := baseRx * Max(0.72, 1.0 - 0.10 * down - 0.12 * morph)
                cx := x + h / 2 + kp * (w - h) + (kp < 0.5 ? 1 : -1) * 1.7 * down
                cx := Max(x + rx + 1.5, Min(x + w - rx - 1.5, cx))
                knobActive := Max(hot, k * 0.32) * (c.locked ? 0.45 : 1.0)
                PaintSettingsControlKnob(g, cx, tcy, rx, ry, depth, knobActive, down, pulse, accent)
                if c.locked
                    GlassShape(g, cx - rx, tcy - ry, 2 * rx, 2 * ry, Min(rx, ry), SettingsArgb(30, 0x182026))
            case "slider":
                grab := Min(1.0, Max(0.0, SettingsFxValue(fx, "grab", key,
                    frame.HasOwnProp("captureKey") && frame.captureKey = key ? 1.0 : 0.0)))
                apos := Min(1.0, Max(0.0, SettingsFxValue(fx, "thumb", key, (c.value - c.lo) / (c.hi - c.lo))))
                shape := SettingsFxValue(fx, "morph", key, 0.0), stretch := Max(0.0, shape - 1.0)
                rx := 8.0 * (1.0 + 0.24 * grab + 0.30 * stretch)
                ry := 8.0 * Max(0.76, 1.0 + 0.07 * grab - 0.09 * stretch)
                travel := Max(1, w - 20), cx := x + 10 + apos * travel
                activity := Max(hot, grab)
                PaintSettingsWell(g, x, cy - 3.5, w, 7, 3.5, 0xE010151D, 0xF0080F17, depth,
                    36 * activity + 48 * pulse, 0x4D94FF)
                fillW := Max(0, Min(w - 2, cx - x - 1))
                if fillW > 0.5 {
                    if activity > 0.01 || pulse > 0.01
                        GlassShape(g, x + 1, cy - 3.0, fillW, 6, 3, SettingsArgb(38 * activity + 42 * pulse, 0x4D94FF))
                    PaintSettingsGradient(g, x + 1, cy - 2.5, fillW, 5, 2.5,
                        LerpArgb(0xFF49C8E8, 0xFF75E8FF, 0.45 * activity),
                        LerpArgb(0xFF3478E8, 0xFF5B9FFF, 0.55 * activity), 0)
                    GlassDisc(g, x + 1 + fillW - 2.5, cy, 1.6, SettingsArgb(125 + 80 * activity, 0x9BEAFF))
                }
                PaintSettingsControlKnob(g, cx, cy, rx, ry, depth, activity, grab, pulse)
            case "value":
                editing := frame.HasOwnProp("editKey") && frame.editKey = c.targetKey
                targetHot := SettingsFxValue(fx, "hover", c.targetKey, c.targetKey = hoverKey ? 1.0 : 0.0)
                targetGrab := SettingsFxValue(fx, "grab", c.targetKey, 0.0)
                targetPulse := SettingsFxValue(fx, "pulse", c.targetKey, 0.0)
                linked := Min(1.0, Max(hot * 0.72, targetHot, targetGrab, targetPulse))
                focusAlpha := editing ? 235 : (linked > 0.01 ? 42 + 138 * linked : 0)
                PaintSettingsWell(g, x, y, w, h, 8,
                    LerpArgb(0xD8151C26, 0xE8182B45, linked), LerpArgb(0xE80A111A, 0xF0102038, linked),
                    depth, focusAlpha, 0x4D94FF)
                if editing {
                    GlassShape(g, x - 2.2, y - 2.2, w + 4.4, h + 4.4, 10, 0, 0x704D94FF, 1.0)
                    GlassShape(g, x - 0.6, y - 0.6, w + 1.2, h + 1.2, 8.6, 0, 0xE08ADCFF, 1.0)
                    text := frame.HasOwnProp("editText") ? frame.editText : ""
                    selected := frame.HasOwnProp("editSelectAll") && frame.editSelectAll
                    if selected && text != ""
                        GlassShape(g, x + 7, y + 4, w - 14, h - 8, 5, 0x883B82F6)
                    GlassText(g, text, x + 4, y, w - 8, h, 12, 1, white, 1)
                    if !selected && frame.HasOwnProp("caretOn") && frame.caretOn {
                        cx := Min(x + w - 8, Max(x + 8, x + w / 2 + StrLen(text) * 3.5 + 1.5))
                        GlassShape(g, cx, y + 6, 1.5, h - 12, 0.75, white)
                    }
                } else
                    GlassText(g, c.label, x + 2, y, w - 4, h, 12, 1, LerpArgb(0xFFD0D9E5, white, linked), 1)
            case "close", "button":
                if c.locked {
                    PaintSettingsWell(g, x + 1, y + 1, w - 2, h - 2, Min(8, h / 2), 0x9010151B, 0xA00A0F14, depth)
                    GlassText(g, c.label, x, y, w, h, 16, 1, 0x50AAB5C2, 1)
                    continue
                }
                restTop := key = "close" ? 0xE8394350 : 0xE83C4A5C
                restBot := key = "close" ? 0xE81C242E : 0xE8202B3A
                hotTop := key = "close" ? 0xF5F58A96 : 0xF05A7190
                hotBot := key = "close" ? 0xEBC43C5B : 0xEB2B405C
                top := LerpArgb(restTop, hotTop, hot), bot := LerpArgb(restBot, hotBot, hot)
                glow := key = "close" && hot > 0.01 ? 0xFF6688 : (pulse > 0.01 ? 0x7FB8FF : 0)
                PaintSettingsRaised(g, x, y, w, h, key = "reset" ? 10 : Min(12, h / 2), top, bot, depth,
                    pressed, hot, glow, pulse)
                GlassText(g, c.label, x, y - 1 + 0.9 * Max(0, pressed) - 0.30 * hot, w, h,
                    key = "reset" ? 12 : (h >= 22 ? 16 : Max(10, h * 0.72)), 1, ink, 1)
        }
    }
}

BuildContextMenuLayout(stickyOpen, scale) {
    items := [
        {key: "settings", label: "Settings...", x: 6, y: 8, w: 194, h: 34, icon: "gear", checked: false},
        {key: "pin", label: "Pin / Auto-Hide", x: 6, y: 52, w: 194, h: 34, icon: "pin", checked: !!stickyOpen},
        {key: "refresh", label: "Refresh Quotas", x: 6, y: 86, w: 194, h: 34, icon: "refresh", checked: false},
        {key: "hide", label: "Hide Dock", x: 6, y: 120, w: 194, h: 34, icon: "hide", checked: false}
    ]
    return {w: 206, h: 162, scale: scale, dividerY: 47, items: items}
}

ContextMenuHitTest(layout, lx, ly) {
    x := lx / layout.scale, y := ly / layout.scale
    for item in layout.items
        if DockContains(item, x, y)
            return item.key
    return ""
}

ComputeContextMenuRect(anchorX, anchorY, edge, wa, scale) {
    w := Round(206 * scale), h := Round(162 * scale)
    margin := Round(10 * scale), gap := Round(6 * scale), shiftX := Round(16 * scale)
    x := anchorX - shiftX
    if x + w > wa.r - margin
        x := anchorX + shiftX - w
    y := edge = "bottom" || anchorY + gap + h > wa.b - margin ? anchorY - gap - h : anchorY + gap
    x := Max(wa.l + margin, Min(x, wa.r - margin - w))
    y := Max(wa.t + margin, Min(y, wa.b - margin - h))
    originX := Min(1.0, Max(0.0, (anchorX - x) / Max(1, w)))
    originY := Min(1.0, Max(0.0, (anchorY - y) / Max(1, h)))
    return {x: x, y: y, w: w, h: h, anchorX: anchorX, anchorY: anchorY, originX: originX, originY: originY}
}

ComputeContextMenuAnimatedRect(fullRect, scale, t) {
    s := 0.78 + 0.22 * t
    w := Max(2, Round(fullRect.w * s)), h := Max(2, Round(fullRect.h * s))
    ox := fullRect.HasOwnProp("originX") ? fullRect.originX : 0.5
    oy := fullRect.HasOwnProp("originY") ? fullRect.originY : 0.0
    offset := Round(8 * scale * (1 - t))
    x := Round(fullRect.x + (fullRect.w - w) * ox)
    y := Round(fullRect.y + (fullRect.h - h) * oy + (oy <= 0.5 ? -offset : offset))
    return {x: x, y: y, w: w, h: h}
}

PaintContextMenuGlass(frame, g) {
    layout := frame.layout
    depth := SurfaceDepthMode(frame)
    Gp("ResetWorldTransform", "Ptr", g)
    Gp("ScaleWorldTransform", "Ptr", g, "Float", layout.scale, "Float", layout.scale, "Int", 0)
    glassOpacity := frame.HasOwnProp("glassOpacity") ? frame.glassOpacity : 88
    op := Min(1.0, Max(0.55, glassOpacity / 100.0))
    w := layout.w - 2, h := layout.h - 2
    GlassShape(g, 1, 1, w, h, 16, Argb(Round(236 * op), "2A3346"), 0x6AFFFFFF, 1, Argb(Round(244 * op), "111622"))
    GlassShape(g, 3, 3, w - 4, h - 4, 14, 0, depth ? 0x14FFFFFF : 0x18FFFFFF, 1)
    PaintGlassRectDepth(g, 1, 1, w, h, 16, 1.0, depth)
    GlassShape(g, 18, 2, 170, 2, 1, 0x22FFFFFF)
    PaintEtchedDivider(g, 16, layout.dividerY, 174, 1.0, depth)
    for item in layout.items {
        hot := item.key = frame.hoverKey
        pressed := hot && frame.HasOwnProp("pressKey") && frame.pressKey = item.key
        if hot
            PaintRaisedPill(g, item.x, item.y, item.w, item.h, 10,
                pressed ? 0xCC2563EB : 0xD83B82F6, pressed ? 0xCC1D4ED8 : 0xD02563EB, 0x58FFFFFF, 1.0, depth, pressed)
        cx := item.x + 17, cy := item.y + item.h / 2
        color := hot ? 0xFFFFFFFF : 0xFFC7D5E8
        switch item.icon {
            case "gear": DrawGearIcon(g, cx, cy, 6.2, color)
            case "pin":
                if item.checked
                    GlassDisc(g, cx, cy, 7.2, 0x3634D399)
                PaintSculptedDot(g, cx, cy, 4.2, item.checked ? 0xFF34D399 : (hot ? 0xE6FFFFFF : 0x709FB0C8), 1.0, depth)
            case "refresh": GlassText(g, "↻", item.x + 6, item.y, 22, item.h, 13.5, 1, color, 1)
            case "hide": GlassText(g, "×", item.x + 6, item.y - 1, 22, item.h, 15, 1, color, 1)
        }
        GlassText(g, item.label, item.x + 33, item.y, item.w - (item.checked ? 62 : 40), item.h,
            12.5, 1, hot ? 0xFFFFFFFF : 0xFFEAF0FA)
        if item.checked
            GlassText(g, "✓", item.x + item.w - 28, item.y, 20, item.h, 12.5, 1, hot ? 0xFFFFFFFF : 0xFF34D399, 1)
    }
}

class DockContextMenu {
    __New(owner) {
        this.inStep := false, this.stepPending := false
        this.owner := owner, this.scale := owner.scale
        this.gui := Gui("-Caption +AlwaysOnTop +ToolWindow +E0x80000 +E0x08000000 -DPIScale", "AI Dock Menu")
        this.surface := LayeredSurface()
        this.cache := LayeredSurface()
        this.opened := this.escapeBound := false
        this.motion := this.t := this.curRect := this.cacheBmp := 0
        this.cacheKey := this.hoverKey := this.pressKey := ""
        this.escape := ObjBindMethod(this, "OnEscape")
        this.mouseHandler := ObjBindMethod(this, "Mouse")
        this.messages := [0x200, 0x201, 0x202, 0x2A3]
        for msg in this.messages
            OnMessage(msg, this.mouseHandler)
    }

    OnDisplayChange(newScale) {
        Critical(100)
        this.Close(true)
        this.scale := newScale
        if !this.surface.painting
            this.surface.Dispose()
    }

    IsOpen() => this.opened
    IsVisible() => this.opened || this.motion || this.t > 0.01
    IsAnimating() => !!this.motion

    BindEscape(on) {
        if on = this.escapeBound
            return
        Hotkey("Esc", this.escape, on ? "On" : "Off")
        this.escapeBound := on
    }

    OnEscape(*) => this.Close()

    ReleaseCache() {
        if this.cache.painting {
            this.stepPending := true
            return
        }
        this.cache.Dispose()
        this.cacheBmp := 0, this.cacheKey := ""
    }

    EnsureCache() {
        if this.cache.painting {
            this.stepPending := true
            return false
        }
        sticky := this.owner.dockState.stickyOpen, opacity := this.owner.settings.glassOpacity
        depth := SurfaceDepthMode(this.owner.settings)
        key := this.scale "|" sticky "|" opacity "|" depth "|" this.hoverKey "|" this.pressKey
        if this.cacheBmp && this.cacheKey = key
            return false
        this.layout := BuildContextMenuLayout(sticky, this.scale)
        frame := {layout: this.layout, hoverKey: this.hoverKey, pressKey: this.pressKey, glassOpacity: opacity,
            surfaceDepth: depth}
        this.cache.RenderToSelf(this.fullRect.w, this.fullRect.h, PaintContextMenuGlass.Bind(frame))
        this.cacheBmp := this.cache.image
        this.cacheKey := key
        return true
    }

    Open(anchorX, anchorY) {
        Critical(100)
        this.scale := this.owner.scale
        this.fullRect := ComputeContextMenuRect(anchorX, anchorY, this.owner.edge, this.owner.wa, this.scale)
        this.surface.Preallocate(this.fullRect.w, this.fullRect.h)
        this.hoverKey := this.pressKey := ""
        this.opened := true, this.t := 0
        this.motion := {from: 0, to: 1, start: NowMs()}
        this.Step(this.motion.start)
        r := this.curRect
        this.gui.Show("NA x" r.x " y" r.y " w" r.w " h" r.h)
        this.BindEscape(true)
        this.owner.SetFrameRate(8)
    }

    Close(immediate := false) {
        Critical(100)
        if !immediate && !this.opened
            return
        this.BindEscape(false)
        this.opened := false
        this.hoverKey := this.pressKey := ""
        if immediate || this.t <= 0.01 {
            this.motion := this.t := this.curRect := 0
            this.gui.Hide()
            this.ReleaseCache()
        } else {
            this.motion := {from: this.t, to: 0, start: NowMs()}
            this.owner.SetFrameRate(8)
        }
    }

    Step(now, mx := unset, my := unset) {
        Critical(100)
        if this.inStep {
            this.stepPending := true
            return
        }
        this.inStep := true
        try {
            Loop {
                this.stepPending := false
                if this.cache.painting || this.surface.painting
                    break
                moving := this.IsAnimating()
                if moving {
                    durs := ComputeAnimDurations(this.owner.settings)
                    bounce := this.owner.settings.jellyBounce
                    step := StepPopoverMotion(this.motion, now, durs.popOpenMs, durs.popCloseMs, bounce, bounce)
                    this.t := step.t
                    if step.done
                        this.motion := 0
                }
                if !this.opened && !this.motion && this.t <= 0.01
                    return this.Close(true)
                rebuilt := this.EnsureCache()
                if !this.opened && !this.motion && this.t <= 0.01
                    return this.Close(true)
                if !rebuilt && !moving && this.surface.lastBmp = this.cacheBmp
                    break
                this.curRect := ComputeContextMenuAnimatedRect(this.fullRect, this.scale, this.t)
                alpha := Min(1.0, Max(0.0, this.t * 1.15))
                this.surface.PresentBitmap(this.cacheBmp, this.curRect, this.gui.Hwnd, alpha, moving)
                if !this.stepPending
                    break
            }
        } finally {
            this.inStep := false
        }
    }

    Mouse(wParam, lParam, msg, hwnd) {
        if hwnd != this.gui.Hwnd || !this.opened
            return
        Critical(100)
        if msg = 0x2A3 {
            this.hoverKey := this.pressKey := ""
        } else {
            r := this.curRect
            x := ((lParam << 48) >> 48) * this.fullRect.w / r.w
            y := ((lParam << 32) >> 48) * this.fullRect.h / r.h
            hit := ContextMenuHitTest(this.layout, x, y)
            this.hoverKey := hit
            if msg = 0x200 {
                track := Buffer(16 + A_PtrSize, 0)
                NumPut("UInt", track.Size, "UInt", 2, "Ptr", hwnd, track)
                DllCall("TrackMouseEvent", "Ptr", track)
            } else if msg = 0x201
                this.pressKey := hit
            else if msg = 0x202 {
                pressed := this.pressKey, this.pressKey := ""
                if hit != "" && hit = pressed {
                    for item in this.layout.items {
                        if item.key != hit
                            continue
                        origin := {x: this.fullRect.x + Round((item.x + item.w / 2) * this.scale),
                            y: this.fullRect.y + Round((item.y + item.h / 2) * this.scale)}
                        this.Close()
                        this.owner.HandleContextMenuAction(hit, origin)
                        return 0
                    }
                }
            }
        }
        this.Step(NowMs())
        return 0
    }

    Dispose() {
        this.Close(true)
        for msg in this.messages
            OnMessage(msg, this.mouseHandler, 0)
        this.surface.Dispose()
        this.gui.Destroy()
        this.mouseHandler := this.escape := this.owner := 0
    }
}

ComputeSettingsFitScale(wa, scale) {
    s := Max(0.75, Min(4.0, Round(scale, 4)))
    if !IsObject(wa)
        return s
    margin := Round(20 * s)
    maxW := Max(120, wa.r - wa.l - margin)
    maxH := Max(120, wa.b - wa.t - margin)
    fit := Min(s, maxW / 620.0, maxH / 476.0)
    return Max(0.5, Round(fit, 4))
}

ComputeSettingsTargetRect(edge, dockRect, wa, scale, w, h) {
    margin := Round(10 * scale)
    x := wa.l + (wa.r - wa.l - w) // 2
    y := wa.t + (wa.b - wa.t - h) // 2
    x := Max(wa.l + margin, Min(x, wa.r - margin - w))
    y := Max(wa.t + margin, Min(y, wa.b - margin - h))
    return {x: x, y: y, w: w, h: h, edge: edge}
}

FxStepMotion(motion, now) {
    progress := motion.dur > 0 ? Min(1.0, Max(0.0, (now - motion.start) / motion.dur)) : 1.0
    if progress >= 1.0
        return {v: motion.to, arc: 0.0, done: true}
    bounce := motion.HasOwnProp("bounce") ? motion.bounce : 40
    return {v: motion.from + (motion.to - motion.from) * EvalAppleSpring(progress, bounce),
        arc: Sin(progress * 3.141592653589793), done: false}
}

ComputeSettingsAnimatedRect(fullRect, scale, t, dockAnchor := 0, edge := "") {
    ; Geometry stops at t=1 so the spring overshoot cannot inflate the panel past its final size.
    tc := Min(1.0, Max(0.0, t))
    if IsObject(dockAnchor) && dockAnchor.HasOwnProp("w") && dockAnchor.HasOwnProp("h") {
        e := edge != "" ? edge : fullRect.HasOwnProp("edge") ? fullRect.edge
            : dockAnchor.HasOwnProp("vertical") && dockAnchor.vertical ? "left" : "top"
        if e = "top" || e = "bottom" {
            sw := Max(Round(92 * scale), Round(fullRect.w * 0.24))
            sh := Max(Round(42 * scale), Round(dockAnchor.h * 0.60))
            sx := dockAnchor.x + (dockAnchor.w - sw) // 2
            sy := e = "top" ? dockAnchor.y + dockAnchor.h - sh : dockAnchor.y
        } else {
            sw := Max(Round(42 * scale), Round(dockAnchor.w * 0.60))
            sh := Max(Round(92 * scale), Round(fullRect.h * 0.24))
            sx := e = "left" ? dockAnchor.x + dockAnchor.w - sw : dockAnchor.x
            sy := dockAnchor.y + (dockAnchor.h - sh) // 2
        }
        return {x: Round(sx + (fullRect.x - sx) * tc), y: Round(sy + (fullRect.y - sy) * tc),
            w: Max(2, Round(sw + (fullRect.w - sw) * tc)), h: Max(2, Round(sh + (fullRect.h - sh) * tc))}
    }
    fromPt := IsObject(dockAnchor) ? dockAnchor : 0
    s := 0.86 + 0.14 * tc
    w := Max(2, Round(fullRect.w * s)), h := Max(2, Round(fullRect.h * s))
    cx := fullRect.x + fullRect.w / 2, cy := fullRect.y + fullRect.h / 2
    limit := 70 * scale
    dx := fromPt ? Min(limit, Max(-limit, fromPt.x - cx)) : 0
    dy := fromPt ? Min(limit, Max(-limit, fromPt.y - cy)) : 18 * scale
    return {x: Round(cx - w / 2 + dx * (1 - tc)), y: Round(cy - h / 2 + dy * (1 - tc)), w: w, h: h}
}

class SettingsWindow {
    __New(owner, onApply) {
        this.inPaint := false, this.paintPending := false
        this.owner := owner, this.onApply := onApply
        this.scale := ComputeSettingsFitScale(owner.wa, owner.scale)
        this.tab := "Appearance", this.status := this.hoverKey := this.captureKey := ""
        this.pressCaptureKey := "", this.pressInside := false, this.sliderDirect := false
        this.visible := this.closing := this.dirty := false
        this.animT := this.animMotion := this.animDockRect := 0
        this.baseRect := 0, this.userDragged := false
        this.animFramePending := false
        this.startupCached := false, this.startupCacheAt := 0, this.startupValue := false
        this.animEdge := ""
        this.fxSeg := Map(), this.fxKnob := Map(), this.fxThumb := Map(), this.fxShape := Map(), this.fxPress := 0
        this.fxHover := Map(), this.fxPulse := Map(), this.fxGrab := Map()
        this.fxSigCache := ""
        this.fxTimer := ObjBindMethod(this, "StepFx")
        this.uiCache := LayeredSurface()
        this.uiCacheSig := ""
        this.uiCacheBmp := 0
        this.backdrop := NewBackdrop()
        this.animTimer := ObjBindMethod(this, "StepAnim")
        this.surface := LayeredSurface()
        this.gui := Gui("-Caption +E0x80000 -DPIScale", "AI Dock Settings")
        try DllCall("imm32\ImmAssociateContext", "Ptr", this.gui.Hwnd, "Ptr", 0, "Ptr")
        this.editKey := this.editText := ""
        this.slidePending := false
        this.editSelectAll := false, this.caretOn := true
        this.caretTimer := ObjBindMethod(this, "ToggleCaret")
        this.keyHandler := ObjBindMethod(this, "OnKeyMsg")
        this.keyMessages := [0x100, 0x102, 0x008, 0x20A]
        for msg in this.keyMessages
            OnMessage(msg, this.keyHandler)
        this.gui.OnEvent("Close", ObjBindMethod(this, "Hide"))
        this.rect := {x: 0, y: 0, w: Round(620 * this.scale), h: Round(476 * this.scale)}
        this.curRect := this.rect
        this.handles := []
        this.LoadWindowIcons()
        this.badge := LoadDockIcons([{icon: A_ScriptDir "\assets\icons\ai-dock.png"}])[1]
        this.saveTimer := ObjBindMethod(this, "Flush")
        this.commitTimer := ObjBindMethod(this, "CommitPending")
        this.mouseHandler := ObjBindMethod(this, "Mouse")
        this.messages := [0x201, 0x200, 0x202, 0x2A3, 0x215]
        for msg in this.messages
            OnMessage(msg, this.mouseHandler)
        this.escape := ObjBindMethod(this, "OnEscape")
        this.BindEscape("On")
    }

    LoadWindowIcons() {
        for icon in this.handles
            DllCall("DestroyIcon", "Ptr", icon)
        this.handles := []
        for i, size in [16, 32] {
            px := Max(16, Round(size * this.scale))
            icon := DllCall("LoadImageW", "Ptr", 0, "Str", A_ScriptDir "\assets\icons\ai-dock.ico",
                "UInt", 1, "Int", px, "Int", px, "UInt", 0x10, "Ptr")
            if icon {
                this.handles.Push(icon)
                DllCall("SendMessageW", "Ptr", this.gui.Hwnd, "UInt", 0x80, "Ptr", i - 1, "Ptr", icon)
            }
        }
    }

    BindEscape(mode) {
        HotIfWinActive("ahk_id " this.gui.Hwnd)
        try Hotkey("Esc", this.escape, mode)
        finally HotIfWinActive()
    }

    StartupEnabled() {
        ; IsStartupEnabled touches the disk, so the answer is cached for a few frames.
        now := NowMs()
        if !this.startupCached || now - this.startupCacheAt > 250 {
            this.startupValue := this.owner.IsStartupEnabled()
            this.startupCached := true, this.startupCacheAt := now
        }
        return this.startupValue
    }

    InvalidateStartup() => this.startupCached := false

    ComputeUiCacheSig(fx := 0) {
        sig := this.scale "|" this.tab "|" this.status "|" this.hoverKey "|" this.editKey "|" this.editText
            . "|" this.editSelectAll "|" this.caretOn "|" this.captureKey
            . "|" this.pressCaptureKey "|" this.pressInside
        if this.tab = "Behavior"
            sig .= "|" this.StartupEnabled()
        for key, value in this.settings.OwnProps() {
            if !IsObject(value)
                sig .= "|" key "=" value
        }
        for name in this.settings.appOrder
            sig .= "|order:" StrLen(name) ":" name
        for name, disabled in this.settings.disabledApps
            sig .= "|disabled:" StrLen(name) ":" name "=" disabled
        ; The fx values are read from the live motions: a string cached during the last full repaint
        ; would let the signature hit swallow every animation frame in between.
        if this.HasOwnProp("fxSeg") {
            if !IsObject(fx)
                fx := this.BuildFx()
            sig .= this.FxSig(fx)
        }
        return sig
    }

    ; Reuse one sample for the whole opening, including tab changes.
    RefreshBackdrop() {
        if !this.HasOwnProp("backdrop")
            return false
        if !BackdropRefresh(this.backdrop, this.rect, NowMs(), 0, this.gui.Hwnd)
            return false
        this.uiCacheSig := ""
        return true
    }

    RenderSnapshot(fx := 0) {
        Critical(100)
        if this.uiCache.painting {
            this.paintPending := true
            return this.uiCacheBmp
        }
        ; The signature is built once per frame and the fx state behind it is the one the repaint
        ; uses, so a frame that repaints no longer pays for two extra fx builds and a second
        ; signature walk over every setting.
        if !IsObject(fx)
            fx := this.BuildFx()
        sig := this.ComputeUiCacheSig(fx)
        ; An unchanged signature means the cached bitmap is still current: skip the full repaint.
        if this.uiCacheBmp && this.uiCacheSig == sig
            return this.uiCacheBmp
        this.uiCache.RenderToSelf(this.rect.w, this.rect.h, PaintSettingsGlass.Bind(this.BuildFrame(fx)))
        this.uiCacheBmp := this.uiCache.image
        this.uiCacheSig := sig
        return this.uiCacheBmp
    }

    InvalidateCache() {
        this.uiCacheSig := ""
    }

    PrepareSnapshot() {
        this.settings := CloneSettings(this.owner.settings)
        this.surface.Preallocate(this.rect.w, this.rect.h)
        this.RenderSnapshot()
    }

    WarmUp() {
        Critical(100)
        if !this.visible && !this.closing && !this.animMotion
            this.PrepareSnapshot()
    }

    StartAnimTimer() {
        if this.owner.HasOwnProp("frameTimer") && this.owner.frameTimer
            this.owner.SetFrameRate(8)
        else
            SetTimer(this.animTimer, 14)
    }

    SyncDockEdge() {
        if !this.visible || this.closing || this.animEdge = this.owner.edge
            return false
        this.SetDockAnchor(true)
        if this.userDragged {
            this.baseRect := this.rect.Clone()
        } else {
            target := ComputeSettingsTargetRect(this.animEdge, this.animDockRect, this.owner.wa,
                this.scale, this.rect.w, this.rect.h)
            this.rect.x := target.x, this.rect.y := target.y, this.rect.edge := target.edge
            this.baseRect := target
            this.curRect := this.rect
            if !this.animMotion
                DllCall("SetWindowPos", "Ptr", this.gui.Hwnd, "Ptr", 0, "Int", target.x, "Int", target.y,
                    "Int", 0, "Int", 0, "UInt", 0x15)
        }
        return true
    }

    UpdateYield(now) {
        ; The panel no longer glides out of the way: the popover avoids it instead.
        ; Kept as a no-op because the frame loop still calls it.
        this.SyncDockEdge()
        ; A capture that failed on opening (the panel was occluded) retries while it stays open
        ; instead of showing the placeholder for the whole opening. BackdropRefresh backs off 1 s.
        if this.HasOwnProp("backdrop") && !this.backdrop.captured && this.RefreshBackdrop()
            this.Paint()
        return false
    }

    SetDockAnchor(opening) {
        owner := this.owner
        anchor := owner.HasOwnProp("visualCapsuleRect") && owner.dockState.expanded && (!opening || owner.expandT >= 0.5)
            ? owner.visualCapsuleRect : owner.DockRect(true)
        ; The magnification spring reuses its rectangle while the panel unfolds.
        this.animDockRect := anchor.Clone()
        this.animEdge := owner.edge
    }

    OnDisplayChange(ownerScale) {
        Critical(100)
        newScale := ComputeSettingsFitScale(this.owner.wa, ownerScale)
        scaleChanged := Abs(newScale - this.scale) > 0.001
        this.scale := newScale
        this.pressCaptureKey := "", this.pressInside := false, this.sliderDirect := false
        this.EndCapture()
        this.ClearFx()
        newW := Round(620 * this.scale), newH := Round(476 * this.scale)
        oldEdge := this.rect.HasOwnProp("edge") ? this.rect.edge : this.owner.edge
        this.rect := {x: this.rect.x, y: this.rect.y, w: newW, h: newH, edge: oldEdge}
        if scaleChanged {
            this.LoadWindowIcons()
            this.ReleaseUiCache()
            if !this.surface.painting
                this.surface.Dispose()
        }
        this.uiCacheSig := ""
        if this.closing {
            this.HideImmediate()
            return
        }
        if !this.visible {
            this.curRect := this.rect
            return
        }
        SetTimer(this.animTimer, 0)
        this.animMotion := 0
        this.animT := 1
        this.SetDockAnchor(true)
        wa := this.owner.wa
        if !this.userDragged {
            target := ComputeSettingsTargetRect(this.animEdge, this.animDockRect, wa, this.scale, newW, newH)
            this.rect.x := target.x, this.rect.y := target.y, this.rect.edge := target.edge
            this.baseRect := target
        } else {
            margin := Round(10 * this.scale)
            maxX := Max(wa.l + margin, wa.r - margin - newW)
            maxY := Max(wa.t + margin, wa.b - margin - newH)
            this.rect.x := Min(Max(wa.l + margin, this.rect.x), maxX)
            this.rect.y := Min(Max(wa.t + margin, this.rect.y), maxY)
            this.baseRect := this.rect.Clone()
        }
        this.curRect := this.rect
        this.settings := CloneSettings(this.owner.settings)
        this.surface.Preallocate(this.rect.w, this.rect.h)
        this.Paint()
    }

    Show(fromPt := 0) {
        Critical(100)
        if !this.visible {
            expected := ComputeSettingsFitScale(this.owner.wa, this.owner.scale)
            if Abs(expected - this.scale) > 0.001 || this.rect.w != Round(620 * expected) || this.rect.h != Round(476 * expected)
                this.OnDisplayChange(this.owner.scale)
            this.SetDockAnchor(true)
            if !this.closing {
                r := this.rect
                target := ComputeSettingsTargetRect(this.animEdge, this.animDockRect, this.owner.wa, this.scale, r.w, r.h)
                r.x := target.x, r.y := target.y, r.edge := target.edge
                this.baseRect := target
                this.userDragged := false
                this.animT := 0
            }
            this.RefreshBackdrop()
            this.PrepareSnapshot()
            this.visible := true, this.closing := false
            now := NowMs()
            this.animFramePending := false
            this.animMotion := {from: this.animT, to: 1, start: now}
            this.PresentAnimFrame(now)
            r := this.curRect
            this.gui.Show("x" r.x " y" r.y " w" r.w " h" r.h)
            this.owner.EnsureTopmost(true)
            this.StartAnimTimer()
        } else {
            this.Sync()
        }
        try WinActivate(this.gui.Hwnd)
    }

    PresentAnimFrame(now := 0) {
        if this.uiCache.painting || this.surface.painting {
            ; Remember the dropped frame so the next animation tick can replay it.
            this.animFramePending := true
            return false
        }
        this.animFramePending := false
        this.curRect := ComputeSettingsAnimatedRect(this.rect, this.scale, this.animT, this.animDockRect, this.animEdge)
        alpha := Min(1.0, Max(0.0, this.animT * 1.35))
        s := this.owner.settings
        glow := this.animT > 0.06 ? s.borderGlow : 0
        return this.surface.PresentUnfolding(this.uiCache, this.curRect, this.rect, this.scale, this.animT,
            now ? now : NowMs(), glow, s.glowNeon, 0, 24, SettingsShellFillTop(),
            SettingsShellFillBot(), 0x58FFFFFF, SurfaceGlowPalette("panel"), 1, this.gui.Hwnd, alpha, SurfaceDepthMode(s))
    }

    StepAnim(now := 0, *) {
        Critical(100)
        if !this.animMotion {
            ; A frame dropped while a surface was busy still has to reach the screen.
            if this.animFramePending && !this.uiCache.painting && !this.surface.painting
                this.PresentAnimFrame(now)
            return
        }
        durs := ComputeAnimDurations(this.owner.settings)
        bounce := this.owner.settings.jellyBounce
        step := StepPopoverMotion(this.animMotion, now ? now : NowMs(), durs.settingsOpenMs, durs.settingsCloseMs, bounce, bounce)
        this.animT := step.t
        if !step.done
            return this.PresentAnimFrame(now)
        if this.animMotion.to < 1
            return this.HideImmediate()
        ; Never settle on a dropped frame: keep ticking until the last one has been presented.
        if this.animFramePending && (this.uiCache.painting || this.surface.painting)
            return
        SetTimer(this.animTimer, 0)
        this.animMotion := 0
        this.animFramePending := false
        this.curRect := this.rect
        this.surface.PresentBitmap(this.uiCacheBmp, this.rect, this.gui.Hwnd)
    }

    FxBounce() => this.owner.settings.jellyBounce

    FxMotionMode() => this.owner.settings.HasOwnProp("controlMotion") ? Round(this.owner.settings.controlMotion) : 2

    FxMorphOn() => !this.settings.HasOwnProp("controlMorph") || this.settings.controlMorph

    FxDuration(base) => this.FxMotionMode() = 1 ? Round(base * 0.58) : base

    FxLive() {
        if this.fxPress || this.fxHover.Count || this.fxPulse.Count || this.fxGrab.Count
            return true
        for key, motion in this.fxSeg
            return true
        for key, motion in this.fxKnob
            return true
        for key, motion in this.fxThumb
            return true
        for key, motion in this.fxShape
            if IsObject(motion)
                return true
        return false
    }

    ClearFx() {
        this.fxSeg := Map(), this.fxKnob := Map(), this.fxThumb := Map(), this.fxShape := Map(), this.fxPress := 0
        this.fxHover := Map(), this.fxPulse := Map(), this.fxGrab := Map()
        this.fxSigCache := ""
        SetTimer(this.fxTimer, 0)
        return false
    }

    StartFxTimer() {
        if this.owner.HasOwnProp("frameTimer") && this.owner.frameTimer {
            this.owner.SetFrameRate(8)
            return
        }
        SetTimer(this.fxTimer, 12)
    }

    FxReady() => this.visible && !this.closing && !this.animMotion && this.FxMotionMode() > 0

    FxPressPos(now) {
        if !this.fxPress
            return 0.0
        return FxStepMotion(this.fxPress, now).v
    }

    BeginPress(key) {
        if !this.FxReady()
            return
        now := NowMs()
        from := this.fxPress && this.fxPress.key = key ? this.FxPressPos(now) : 0.0
        this.fxPress := {key: key, from: from, to: 1.0, start: now, dur: this.FxDuration(90), bounce: 0}
        this.StartFxTimer()
    }

    EndPress() {
        if !this.fxPress
            return
        now := NowMs()
        key := this.fxPress.key
        this.fxPress := {key: key, from: this.FxPressPos(now), to: 0.0, start: now,
            dur: this.FxDuration(220), bounce: this.FxMotionMode() = 1 ? 0 : Min(55, this.FxBounce() + 10)}
        this.StartFxTimer()
    }

    FxHoverTo(key, to, now := 0) {
        if key = "" || !this.FxReady()
            return
        now := now ? now : NowMs()
        from := this.fxHover.Has(key) ? FxStepMotion(this.fxHover[key], now).v : (to ? 0.0 : 1.0)
        if Abs(from - to) < 0.005 {
            this.fxHover.Delete(key)
            return
        }
        this.fxHover[key] := {from: from, to: to, start: now, dur: this.FxDuration(to ? 100 : 170), bounce: 0}
        this.StartFxTimer()
    }

    SetHover(key) {
        if key = this.hoverKey
            return
        old := this.hoverKey, this.hoverKey := key
        if this.FxReady() {
            now := NowMs()
            this.FxHoverTo(old, 0, now)
            this.FxHoverTo(key, 1, now)
        } else if this.FxMotionMode() = 0
            this.fxHover := Map()
        this.Paint()
    }

    TriggerPulse(key) {
        if key = "" || !this.FxReady()
            return
        this.fxPulse[key] := {from: 1.0, to: 0.0, start: NowMs(), dur: this.FxDuration(280), bounce: 0}
        this.StartFxTimer()
    }

    FxSegPos(group, now) {
        if this.fxSeg.Has(group)
            return FxStepMotion(this.fxSeg[group], now).v
        if group = "tabs" {
            for i, title in SettingsTabs()
                if title = this.tab
                    return i - 1
            return 0
        }
        if !this.HasOwnProp("layout") || !this.layout
            return 0
        for key, c in this.layout.controls {
            if c.kind = "segment" && InStr(key, group ".") = 1 && c.selected
                return Integer(StrSplit(key, ".")[2]) - 1
        }
        return 0
    }

    FxSegMove(group, toIdx) {
        if !this.FxReady()
            return
        now := NowMs()
        from := this.FxSegPos(group, now)
        if Abs(from - toIdx) < 0.001
            return
        this.fxSeg[group] := {from: from, to: toIdx, start: now, dur: this.FxDuration(320),
            bounce: this.FxMotionMode() = 1 ? 0 : Min(32, 8 + this.FxBounce() * 0.35)}
        this.StartFxTimer()
    }

    FxToggleFlip(key, cur) {
        if !this.FxReady()
            return
        now := NowMs()
        from := this.fxKnob.Has(key) ? FxStepMotion(this.fxKnob[key], now).v : (cur ? 1.0 : 0.0)
        to := cur ? 0.0 : 1.0
        if Abs(from - to) < 0.001
            return
        this.fxKnob[key] := {from: from, to: to, start: now, dur: this.FxDuration(280),
            bounce: this.FxMotionMode() = 1 ? 0 : Min(30, 10 + this.FxBounce() * 0.25)}
        this.StartFxTimer()
    }

    FxThumbMove(key, toValue, duration := 170) {
        if !this.FxReady() || !SettingRanges().Has(key) || !this.settings.HasOwnProp(key)
            return
        bounds := SettingRanges()[key], span := bounds[2] - bounds[1]
        if span <= 0
            return
        now := NowMs()
        from := this.fxThumb.Has(key) ? FxStepMotion(this.fxThumb[key], now).v
            : (this.settings.%key% - bounds[1]) / span
        to := Min(1.0, Max(0.0, (toValue - bounds[1]) / span))
        if Abs(from - to) < 0.0001
            return
        this.fxThumb[key] := {from: from, to: to, start: now, dur: this.FxDuration(duration), bounce: 0}
        this.StartFxTimer()
    }

    FxThumbGrab(key) {
        if this.fxThumb.Has(key)
            this.fxThumb.Delete(key)
        if !this.FxReady() || !this.FxMorphOn()
            return
        now := NowMs()
        from := this.fxGrab.Has(key) ? FxStepMotion(this.fxGrab[key], now).v : 0.0
        this.fxGrab[key] := {from: from, to: 1.0, start: now, dur: this.FxDuration(90), bounce: 0}
        if this.fxShape.Has(key) && IsObject(this.fxShape[key])
            this.fxShape[key] := Max(1.0, FxStepMotion(this.fxShape[key], now).v)
        else if !this.fxShape.Has(key)
            this.fxShape[key] := 1.0
        this.StartFxTimer()
        this.Paint()
    }

    FxThumbRelease(key) {
        if !this.fxShape.Has(key) && !this.fxGrab.Has(key)
            return
        if !this.FxReady() || !this.FxMorphOn() {
            if this.fxShape.Has(key)
                this.fxShape.Delete(key)
            if this.fxGrab.Has(key)
                this.fxGrab.Delete(key)
            return
        }
        now := NowMs()
        if this.fxShape.Has(key) {
            from := IsObject(this.fxShape[key]) ? FxStepMotion(this.fxShape[key], now).v : this.fxShape[key]
            this.fxShape[key] := {from: from, to: 0.0, start: now, dur: this.FxDuration(280),
                bounce: this.FxMotionMode() = 1 ? 0 : Min(52, 10 + this.FxBounce())}
        }
        fromGrab := this.fxGrab.Has(key) ? FxStepMotion(this.fxGrab[key], now).v : 1.0
        this.fxGrab[key] := {from: fromGrab, to: 0.0, start: now, dur: this.FxDuration(180),
            bounce: this.FxMotionMode() = 1 ? 0 : Min(28, this.FxBounce())}
        this.StartFxTimer()
    }

    StepFx(now := 0, *) {
        Critical(100)
        if !this.FxReady() {
            this.ClearFx()
            if this.visible
                this.Paint()
            return false
        }
        now := now ? now : NowMs()
        live := false
        if this.fxPress {
            if FxStepMotion(this.fxPress, now).done
                this.fxPress := 0
            else
                live := true
        }
        for prop in ["fxHover", "fxPulse", "fxGrab"] {
            table := this.%prop%, done := []
            for key, motion in table {
                if FxStepMotion(motion, now).done
                    done.Push(key)
                else
                    live := true
            }
            for _, key in done
                table.Delete(key)
        }
        done := []
        for key, motion in this.fxSeg {
            if FxStepMotion(motion, now).done
                done.Push(key)
            else
                live := true
        }
        for key, motion in this.fxKnob {
            if FxStepMotion(motion, now).done
                done.Push(key)
            else
                live := true
        }
        for _, key in done {
            if this.fxSeg.Has(key)
                this.fxSeg.Delete(key)
            if this.fxKnob.Has(key)
                this.fxKnob.Delete(key)
        }
        done := []
        for key, motion in this.fxThumb {
            if FxStepMotion(motion, now).done
                done.Push(key)
            else
                live := true
        }
        for _, key in done
            if this.fxThumb.Has(key)
                this.fxThumb.Delete(key)
        done := []
        for key, motion in this.fxShape {
            if IsObject(motion) {
                if FxStepMotion(motion, now).done
                    done.Push(key)
                else
                    live := true
            }
        }
        for _, key in done
            this.fxShape.Delete(key)
        this.Paint()
        if !live
            SetTimer(this.fxTimer, 0)
        return live
    }

    Sync() {
        Critical(100)
        this.SyncDockEdge()
        this.settings := CloneSettings(this.owner.settings)
        this.Paint()
    }

    FxSig(fx) {
        sig := ""
        for key, v in fx.seg
            sig .= "|s" key "=" Round(v * 100)
        for key, v in fx.knob
            sig .= "|k" key "=" Round(v * 100)
        for key, v in fx.thumb
            sig .= "|t" key "=" Round(v * 200)
        for key, v in fx.morph
            sig .= "|m" key "=" Round(v * 100)
        for key, v in fx.hover
            sig .= "|h" key "=" Round(v * 100)
        for key, v in fx.pulse
            sig .= "|u" key "=" Round(v * 100)
        for key, v in fx.grab
            sig .= "|g" key "=" Round(v * 100)
        if fx.pressKey != ""
            sig .= "|p" fx.pressKey "=" Round(fx.press * 100)
        return sig
    }

    BuildFx() {
        fx := {seg: Map(), knob: Map(), thumb: Map(), morph: Map(), hover: Map(), pulse: Map(), grab: Map(), pressKey: "", press: 0.0}
        now := NowMs(), morphOn := this.FxMorphOn()
        for key, motion in this.fxSeg {
            step := FxStepMotion(motion, now)
            fx.seg[key] := step.v
            if morphOn
                fx.morph[key] := step.arc
        }
        for key, motion in this.fxKnob {
            step := FxStepMotion(motion, now)
            fx.knob[key] := step.v
            if morphOn
                fx.morph[key] := step.arc
        }
        for key, motion in this.fxThumb {
            step := FxStepMotion(motion, now)
            fx.thumb[key] := step.v
            if morphOn
                fx.morph[key] := step.arc
        }
        if morphOn {
            for key, motion in this.fxShape
                fx.morph[key] := IsObject(motion) ? FxStepMotion(motion, now).v : motion
        }
        for key, motion in this.fxHover
            fx.hover[key] := FxStepMotion(motion, now).v
        for key, motion in this.fxPulse
            fx.pulse[key] := FxStepMotion(motion, now).v
        for key, motion in this.fxGrab
            fx.grab[key] := FxStepMotion(motion, now).v
        if this.fxPress
            fx.pressKey := this.fxPress.key, fx.press := FxStepMotion(this.fxPress, now).v
        else if this.pressCaptureKey != "" {
            fx.pressKey := this.pressCaptureKey
            fx.press := this.pressInside ? 1.0 : 0.0
        }
        return fx
    }

    BuildFrame(fx := 0) {
        this.appData := ResolveEffectiveApps(this.owner.allApps, this.settings)
        this.layout := BuildSettingsLayout(this.tab, this.settings, this.appData, this.scale)
        if this.tab = "Behavior"
            this.layout.controls["startup"].value := this.StartupEnabled()
        if !IsObject(fx)
            fx := this.BuildFx()
        this.fxSigCache := this.FxSig(fx)
        return {layout: this.layout, hoverKey: this.hoverKey, status: this.status,
            editKey: this.editKey, editText: this.editText, editSelectAll: this.editSelectAll, caretOn: this.caretOn,
            captureKey: this.captureKey, fx: fx, glassOpacity: this.settings.glassOpacity, glassTint: this.settings.glassTint,
            icons: this.owner.allIcons, badge: this.badge, surfaceDepth: SurfaceDepthMode(this.settings),
            backdrop: this.HasOwnProp("backdrop") ? this.backdrop : 0}
    }

    ReleaseUiCache() {
        if this.uiCache.painting {
            this.paintPending := true
            return
        }
        this.uiCache.Dispose()
        this.uiCacheBmp := 0, this.uiCacheSig := ""
    }

    Paint() {
        Critical(100)
        if this.inPaint || this.uiCache.painting || this.surface.painting {
            this.paintPending := true
            return
        }
        this.inPaint := true
        try {
            Loop {
                this.paintPending := false
                if !this.visible {
                    this.ReleaseUiCache()
                    break
                }
                if this.animMotion {
                    this.RenderSnapshot()
                    this.PresentAnimFrame()
                } else {
                    this.curRect := this.rect
                    ; RenderSnapshot keeps the cached bitmap when the signature is unchanged, so a
                    ; steady panel repaints nothing and only presents the snapshot it already holds.
                    this.RenderSnapshot()
                    this.surface.PresentBitmap(this.uiCacheBmp, this.rect, this.gui.Hwnd)
                }
                if !this.paintPending
                    break
            }
        } finally {
            this.inPaint := false
        }
    }

    Apply(rebuild := false, defer := false) {
        ClampSettings(this.settings)
        copy := CloneSettings(this.settings)
        ; A live slider preview must not tear the dock down on every pixel: when the owner offers
        ; a light path, use it instead of the full apply.
        if defer && this.owner.HasMethod("ApplySettingsLive")
            this.owner.ApplySettingsLive(copy)
        else {
            ; A full apply satisfies any pending commit, so a wheel step followed by an edit cannot
            ; leave the runtime behind the value the panel already shows.
            this.slidePending := false
            SetTimer(this.commitTimer, 0)
            this.onApply.Call(copy, rebuild, false)
        }
        this.dirty := true, this.status := ""
        ; The INI write blocks, so it is always scheduled behind the interaction instead of
        ; running inside the click or drag handler.
        this.ScheduleFlush(defer ? 180 : 30)
        this.Paint()
    }

    ScheduleFlush(delayMs := 30) {
        SetTimer(this.saveTimer, -Max(1, delayMs))
    }

    Flush(*) {
        Critical(100)
        SetTimer(this.saveTimer, 0)
        if !this.dirty
            return
        ; An unconfirmed edit preview must not reach the INI: Escape restores the runtime value but
        ; cannot undo a file that was already written.
        if this.editKey != "" && this.previewed
            return
        try {
            SaveSettings(this.owner.settingsPath, this.settings)
            this.status := "Saved", this.dirty := false
        } catch {
            this.status := "Save failed"
        }
        this.Paint()
    }

    StartEdit(key) {
        if this.editKey != key {
            this.CommitEdit()
            this.ScheduleFlush()
            ; The edit takes the value over: a pending wheel commit must not apply an unconfirmed
            ; preview underneath it. The intent stays pending so the edit's own exit applies it.
            SetTimer(this.commitTimer, 0)
            this.editKey := key
            this.editOriginal := CloneSettings(this.settings)
            this.previewed := false
            this.editText := SettingRanges()[key][3] ? Format("{:.2f}", this.settings.%key%) : String(this.settings.%key%)
        }
        this.editSelectAll := this.caretOn := true
        SetTimer(this.caretTimer, 500)
        this.Paint()
    }

    EndEdit() {
        SetTimer(this.caretTimer, 0)
        this.editKey := this.editText := ""
        this.editSelectAll := false
        this.editOriginal := 0
    }

    CommitEdit() {
        key := this.editKey
        if key = ""
            return
        parsed := ParseAndClampSettingInput(key, this.editText)
        if !parsed.ok
            return this.CancelEdit()
        this.EndEdit()
        this.settings.%key% := parsed.value
        this.Apply()
    }

    CancelEdit() {
        if this.editKey = ""
            return
        previewed := this.previewed
        if previewed
            this.settings := this.editOriginal
        this.EndEdit()
        ; Escaping an edit still owes the full apply when a wheel step was pending, or the runtime
        ; keeps the old value while the panel and the INI already show the new one.
        if previewed || this.slidePending
            this.Apply()
        else
            this.Paint()
    }

    StepSetting(key, dir) {
        if this.editKey != key
            this.CommitEdit()
        editing := this.editKey = key
        parsed := editing ? ParseAndClampSettingInput(key, this.editText) : {ok: false}
        current := parsed.ok ? parsed.value : this.settings.%key%
        bounds := SettingRanges()[key]
        next := Round(Min(bounds[2], Max(bounds[1], current + dir * SettingStepSize(key))), bounds[3])
        this.FxThumbMove(key, next)
        this.settings.%key% := next
        this.TriggerPulse(key)
        if !editing {
            this.ScheduleCommit()
            return this.Apply(false, true)
        }
        ; Preview without saving so Escape also restores linked thresholds.
        ClampSettings(this.settings)
        this.previewed := true
        this.onApply.Call(CloneSettings(this.settings), false, false)
        this.editText := bounds[3] ? Format("{:.2f}", this.settings.%key%) : String(this.settings.%key%)
        this.editSelectAll := this.caretOn := true
        this.Paint()
    }

    ToggleCaret(*) {
        Critical(100)
        if this.editKey != "" && !this.editSelectAll {
            this.caretOn := !this.caretOn
            this.Paint()
        }
    }

    HandleKeyDown(vk) {
        if this.editKey = ""
            return false
        switch vk {
            case 0x0D: this.CommitEdit()
            case 0x1B: this.CancelEdit()
            case 0x26, 0x28: this.StepSetting(this.editKey, vk = 0x26 ? 1 : -1)
            case 0x08, 0x2E:
                this.editText := this.editSelectAll ? "" : SubStr(this.editText, 1, -1)
                this.editSelectAll := false, this.caretOn := true
                this.Paint()
            default: return false
        }
        return true
    }

    HandleChar(chCode) {
        if this.editKey = ""
            return false
        text := this.editSelectAll ? "" : this.editText
        if (chCode >= 48 && chCode <= 57)
            || (chCode = 46 && SettingRanges()[this.editKey][3] && !InStr(text, ".")) {
            this.editText := text Chr(chCode)
            this.editSelectAll := false, this.caretOn := true
            this.Paint()
        }
        return true
    }

    OnKeyMsg(wParam, lParam, msg, hwnd) {
        if hwnd != this.gui.Hwnd || !this.visible
            return
        Critical(100)
        switch msg {
            case 0x008: this.CommitEdit()
            case 0x100:
                if this.HandleKeyDown(wParam)
                    return 0
            case 0x102:
                if this.HandleChar(wParam)
                    return 0
            case 0x20A:
                if this.captureKey != ""
                    return
                r := this.curRect
                x := ((lParam << 48) >> 48) - r.x, y := ((lParam << 32) >> 48) - r.y
                if this.animMotion
                    this.MapUnfoldPoint(&x, &y)
                hit := SettingsHitTest(this.layout, x, y)
                delta := (wParam << 32) >> 48
                if hit = "" || !delta
                    return
                c := this.layout.controls[hit]
                if c.kind = "slider" || c.kind = "value" {
                    steps := Max(1, Abs(delta) // 120)
                    this.StepSetting(c.kind = "slider" ? hit : c.targetKey, delta > 0 ? steps : -steps)
                    return 0
                }
        }
    }

    OnEscape(*) {
        Critical(100)
        if this.owner.contextMenu && this.owner.contextMenu.IsOpen()
            return this.owner.contextMenu.Close()
        if this.editKey != ""
            this.CancelEdit()
        else
            this.Hide()
    }

    Click(c) {
        s := this.settings, key := c.key, parts := StrSplit(key, ".")
        switch parts[1] {
            case "val": return this.StartEdit(c.targetKey)
            case "close": return this.Hide()
            case "tab":
                for i, title in SettingsTabs()
                    if title = c.label {
                        this.FxSegMove("tabs", i - 1)
                        break
                    }
                this.tab := c.label
                return this.Paint()
            case "reset":
                ; Keep the dock where the user put it instead of forcing the default edge.
                this.settings := DefaultSettings(this.owner.edge)
                return this.Apply(true)
            case "startup":
                this.InvalidateStartup()
                if !this.owner.SetStartupEnabled(!c.value) {
                    this.status := "Startup failed"
                    return this.Paint()
                }
                this.FxToggleFlip("startup", c.value)
                return this.Apply()
            case "app":
                name := this.appData.orderedAll[parts[2]].name
                if c.value
                    s.disabledApps[name] := true
                else
                    s.disabledApps.Delete(name)
                this.FxToggleFlip(key, c.value)
                return this.Apply(true)
            case "up", "down":
                order := this.appData.orderedAll.Clone()
                i := Integer(parts[2])
                order.InsertAt(i + (parts[1] = "up" ? -1 : 1), order.RemoveAt(i))
                s.appOrder := []
                for app in order
                    s.appOrder.Push(app.name)
                return this.Apply(true)
            case "codexCliRoute":
                if c.value = "tangmao" && !CodexRouteKeyAvailable(true) {
                    this.status := "Key missing"
                    return this.Paint()
                }
                this.FxSegMove(parts[1], Integer(parts[2]) - 1)
                s.codexCliRoute := c.value
                return this.Apply()
            default:
                key := parts[1]
                if c.kind = "segment"
                    this.FxSegMove(key, Integer(parts[2]) - 1)
                else
                    this.FxToggleFlip(key, c.value)
                s.%key% := c.kind = "segment" ? c.value : !c.value
                this.Apply()
        }
    }

    SliderValueAt(c, x) {
        ; The knob is drawn at x + 10 + apos * (w - 20), so the value has to use the same travel.
        t := Max(0, Min(1, (x / this.scale - c.x - 10) / Max(1, c.w - 20)))
        return Round(c.lo + (c.hi - c.lo) * t, c.digits)
    }

    Slide(x) {
        key := this.captureKey, c := this.layout.controls[key]
        if this.fxThumb.Has(key)
            this.fxThumb.Delete(key)
        morphed := false
        if this.fxShape.Has(key) && !IsObject(this.fxShape[key]) {
            now := NowMs(), dx := this.HasOwnProp("grabX") ? Abs(x - this.grabX) : 0
            dt := this.HasOwnProp("grabAt") ? Max(8, now - this.grabAt) : 16
            nextMorph := 1.0 + Min(0.75, dx / 28.0 + (dx / dt) * 0.22)
            morphed := Abs(nextMorph - this.fxShape[key]) > 0.02
            this.fxShape[key] := nextMorph
            this.grabX := x, this.grabAt := now
        }
        value := this.SliderValueAt(c, x)
        if value != this.settings.%key% {
            this.settings.%key% := value
            this.slidePending := true
            this.Apply(false, true)
        } else if morphed
            this.Paint()
    }

    EndCapture(flushNow := false) {
        key := this.captureKey
        this.captureKey := ""
        if key != "" && key != "drag"
            this.FxThumbRelease(key)
        if DllCall("GetCapture", "Ptr") = this.gui.Hwnd
            DllCall("ReleaseCapture")
        ; A drag only previews through the light path; the release commits once through the full
        ; apply so globals synced there (glass tint) and the static glass layers actually update.
        SetTimer(this.commitTimer, 0)
        if this.HasOwnProp("slidePending") && this.slidePending {
            this.slidePending := false
            this.Apply(false, false)
        }
        ; Releasing a slider only schedules the write; teardown still writes immediately.
        if flushNow
            this.Flush()
        else
            this.ScheduleFlush()
    }

    ; A wheel notch, an arrow key or a click on the rail has no drag release to commit on, so the
    ; full apply waits until the stepping stops instead of tearing the dock down on every notch.
    ScheduleCommit() {
        this.slidePending := true
        SetTimer(this.commitTimer, -180)
    }

    CommitPending(*) {
        SetTimer(this.commitTimer, 0)
        if this.captureKey != "" || !this.HasOwnProp("slidePending") || !this.slidePending
            return
        this.slidePending := false
        this.Apply(false, false)
    }

    MapUnfoldPoint(&x, &y) {
        x := x - (this.curRect.w - this.rect.w) / 2
        y := y - (this.curRect.h - this.rect.h) / 2
    }

    Mouse(wParam, lParam, msg, hwnd) {
        if hwnd != this.gui.Hwnd || !this.visible
            return
        Critical(100)
        if msg = 0x215 {
            if this.pressCaptureKey != "" {
                this.pressCaptureKey := "", this.pressInside := false
                this.EndPress()
                this.Paint()
            }
            if this.captureKey != ""
                this.EndCapture()
            return
        }
        if msg = 0x2A3 {
            this.SetHover("")
            return
        }
        x := (lParam << 48) >> 48, y := (lParam << 32) >> 48
        if this.animMotion {
            if msg = 0x200 && this.captureKey = "" && this.pressCaptureKey = ""
                return
            this.MapUnfoldPoint(&x, &y)
        }
        hit := SettingsHitTest(this.layout, x, y)
        if msg = 0x202 {
            if this.pressCaptureKey != "" {
                key := this.pressCaptureKey, inside := this.pressInside && hit = key
                c := this.layout.controls.Get(key, 0)
                this.pressCaptureKey := "", this.pressInside := false
                if DllCall("GetCapture", "Ptr") = hwnd
                    DllCall("ReleaseCapture")
                this.EndPress()
                if inside && c {
                    this.TriggerPulse(key)
                    this.Click(c)
                } else
                    this.Paint()
                return 0
            }
            if this.captureKey != "" {
                key := this.captureKey
                if key != "drag" {
                    if this.sliderDirect
                        this.Slide(x)
                    this.TriggerPulse(key)
                }
                this.sliderDirect := false
                this.EndCapture()
                this.Paint()
            }
            this.EndPress()
            return 0
        }
        if this.pressCaptureKey != "" {
            if msg = 0x200 {
                if hit != this.hoverKey
                    this.SetHover(hit)
                inside := hit = this.pressCaptureKey
                if inside != this.pressInside {
                    this.pressInside := inside
                    if inside
                        this.BeginPress(this.pressCaptureKey)
                    else
                        this.EndPress()
                    this.Paint()
                }
            }
            return 0
        }
        if this.captureKey = "drag" {
            r := this.rect
            r.x += Round(x - this.grabX), r.y += Round(y - this.grabY)
            this.userDragged := true, this.baseRect := r.Clone()
            ; Hit tests read curRect, so it has to follow the drag as well.
            this.curRect := this.rect
            if this.animMotion
                this.PresentAnimFrame()
            else
                DllCall("SetWindowPos", "Ptr", hwnd, "Ptr", 0, "Int", r.x, "Int", r.y, "Int", 0, "Int", 0, "UInt", 0x15)
            return 0
        }
        if this.captureKey != "" {
            if msg = 0x200 {
                if !this.sliderDirect && Abs(x - this.grabX) > 2 * this.scale
                    this.sliderDirect := true
                if this.sliderDirect
                    this.Slide(x)
            }
            return 0
        }
        if msg = 0x201 && this.editKey != "" && hit != "val." this.editKey
            this.CommitEdit()
        if msg = 0x200 {
            track := Buffer(16 + A_PtrSize, 0)
            NumPut("UInt", track.Size, "UInt", 2, "Ptr", hwnd, track)
            DllCall("TrackMouseEvent", "Ptr", track)
            if hit != this.hoverKey
                this.SetHover(hit)
        } else if msg = 0x201 && hit != "" {
            c := this.layout.controls[hit]
            if hit = "drag" || c.kind = "slider" {
                this.captureKey := hit, this.grabX := x, this.grabY := y, this.grabAt := NowMs()
                DllCall("SetCapture", "Ptr", hwnd)
                if hit != "drag" {
                    pos := (this.settings.%hit% - c.lo) / (c.hi - c.lo)
                    knobX := c.x + 10 + pos * (c.w - 20)
                    this.sliderDirect := Abs(x / this.scale - knobX) <= 13
                    this.FxThumbGrab(hit)
                    if this.sliderDirect {
                        this.Slide(x)
                    } else {
                        value := this.SliderValueAt(c, x)
                        this.FxThumbMove(hit, value, 110)
                        if value != this.settings.%hit% {
                            this.settings.%hit% := value
                            this.ScheduleCommit()
                            this.Apply(false, true)
                        }
                    }
                }
            } else if c.kind = "value" {
                this.Click(c)
            } else {
                this.pressCaptureKey := hit, this.pressInside := true
                DllCall("SetCapture", "Ptr", hwnd)
                this.BeginPress(hit)
                this.Paint()
            }
            return 0
        }
    }

    Hide(*) {
        Critical(100)
        if !DllCall("IsWindowVisible", "Ptr", this.gui.Hwnd)
            return this.HideImmediate()
        if this.closing
            return true
        refresh := this.hoverKey != "" || this.editKey != "" || this.dirty || this.fxSigCache != ""
        this.visible := false
        this.hoverKey := ""
        this.pressCaptureKey := "", this.pressInside := false, this.sliderDirect := false
        this.CommitEdit()
        this.EndCapture(true)
        this.ClearFx()
        this.closing := true
        this.SetDockAnchor(false)
        if refresh || !this.uiCacheBmp
            this.RenderSnapshot()
        this.animFramePending := false
        this.animMotion := {from: this.animT, to: 0, start: NowMs()}
        this.StartAnimTimer()
        return true
    }

    HideImmediate() {
        SetTimer(this.animTimer, 0)
        this.ClearFx()
        this.ReleaseUiCache()
        if this.HasOwnProp("backdrop")
            BackdropInvalidate(this.backdrop)
        this.visible := this.closing := false
        this.animMotion := this.animDockRect := this.animT := 0
        this.animFramePending := false
        this.curRect := this.rect
        this.hoverKey := ""
        this.pressCaptureKey := "", this.pressInside := false, this.sliderDirect := false
        this.CommitEdit()
        this.EndCapture(true)
        this.gui.Hide()
        return true
    }

    Dispose() {
        this.HideImmediate()
        this.BindEscape("Off")
        SetTimer(this.caretTimer, 0)
        SetTimer(this.commitTimer, 0)
        for msg in this.keyMessages
            OnMessage(msg, this.keyHandler, 0)
        for msg in this.messages
            OnMessage(msg, this.mouseHandler, 0)
        this.surface.Dispose()
        if this.HasOwnProp("backdrop")
            FreeBackdrop(this.backdrop)
        bmp := this.badge, this.badge := 0
        DisposeCachedBitmap(&bmp)
        this.gui.Destroy()
        for icon in this.handles
            DllCall("DestroyIcon", "Ptr", icon)
        this.handles := []
        this.animTimer := this.caretTimer := this.saveTimer := this.commitTimer := this.keyHandler := this.mouseHandler := this.escape := 0
        this.owner := this.onApply := 0
    }
}

RenderSettingsPreviews(outDir) {
    DirCreate(outDir)
    StartDockGdi()
    png := Buffer(16)
    if DllCall("ole32\CLSIDFromString", "WStr", "{557CF406-1A04-11D3-9A73-0000F81EF32E}", "Ptr", png)
        throw Error("Invalid PNG encoder")
    scale := 1.5, apps := LoadApps(A_ScriptDir "\data\apps.ini")
    icons := 0, badgeIcons := 0, iconMap := Map()
    EmptyFx() => {seg: Map(), knob: Map(), thumb: Map(), morph: Map(), hover: Map(), pulse: Map(), grab: Map(), pressKey: "", press: 0.0}
    PaintPreview(frame, g) {
        Gp("GraphicsClear", "Ptr", g, "UInt", 0xFF090E16)
        PaintSettingsGlass(frame, g)
    }
    SavePreview(name, frame) {
        bmp := RenderToCachedBitmap(Round(620 * scale), Round(476 * scale), PaintPreview.Bind(frame))
        try Gp("SaveImageToFile", "Ptr", bmp, "WStr", outDir "\" name ".png", "Ptr", png, "Ptr", 0)
        finally DisposeCachedBitmap(&bmp)
        FileAppend("SETTINGS_PREVIEW " name "`n", "*")
    }
    try {
        icons := LoadDockIcons(apps)
        badgeIcons := LoadDockIcons([{icon: A_ScriptDir "\assets\icons\ai-dock.png"}])
        for i, app in apps
            iconMap[app.name] := icons[i]
        MakeFrame(tab, settings, appData, fx) => {layout: BuildSettingsLayout(tab, settings, appData, scale),
            badge: badgeIcons[1], icons: iconMap, hoverKey: "", status: "Saved", surfaceDepth: settings.surfaceDepth,
            glassOpacity: settings.glassOpacity, fx: fx}

        liquid := DefaultSettings(), liquid.surfaceDepth := 0, liquid.glassOpacity := 55
        appData := ResolveEffectiveApps(apps, liquid)
        SavePreview("01-appearance-liquid-rest", MakeFrame("Appearance", liquid, appData, EmptyFx()))

        interact := CloneSettings(liquid), interact.magRadius := 1.82
        fx2 := EmptyFx()
        fx2.hover["tab.Behavior"] := 0.90, fx2.hover["edge.3"] := 0.88
        fx2.hover["magRadius"] := 1.0, fx2.grab["magRadius"] := 1.0, fx2.morph["magRadius"] := 1.62
        fx2.knob["magEnabled"] := 0.56, fx2.morph["magEnabled"] := 0.72
        fx2.pulse["edge.1"] := 0.85
        frame2 := MakeFrame("Appearance", interact, ResolveEffectiveApps(apps, interact), fx2)
        frame2.hoverKey := "magRadius", frame2.captureKey := "magRadius"
        SavePreview("02-appearance-liquid-interact", frame2)

        sculpted := CloneSettings(liquid), sculpted.surfaceDepth := 1, sculpted.glassOpacity := 88
        fx3 := EmptyFx()
        fx3.hover["reset"] := 1.0, fx3.hover["glassOpacity"] := 1.0
        fx3.pressKey := "magEnabled", fx3.press := 1.0
        frame3 := MakeFrame("Appearance", sculpted, ResolveEffectiveApps(apps, sculpted), fx3)
        frame3.hoverKey := "reset"
        SavePreview("03-appearance-sculpted-interact", frame3)

        behavior := CloneSettings(liquid)
        fx4 := EmptyFx()
        fx4.hover["close"] := 1.0, fx4.pulse["controlMotion.3"] := 0.90
        fx4.pressKey := "reset", fx4.press := 1.0
        frame4 := MakeFrame("Behavior", behavior, ResolveEffectiveApps(apps, behavior), fx4)
        frame4.hoverKey := "close", frame4.editKey := "expandMs", frame4.editText := "550"
        frame4.editSelectAll := false, frame4.caretOn := true
        SavePreview("04-behavior-edit-press", frame4)

        appSettings := CloneSettings(liquid)
        for i, app in apps
            if i > 1
                appSettings.disabledApps[app.name] := true
        appData5 := ResolveEffectiveApps(apps, appSettings)
        fx5 := EmptyFx()
        fx5.hover["up.2"] := 1.0, fx5.pressKey := "down.3", fx5.press := 1.0
        fx5.pulse["app.2"] := 0.75
        frame5 := MakeFrame("Apps", appSettings, appData5, fx5)
        frame5.hoverKey := "up.2"
        SavePreview("05-apps-buttons-toggles", frame5)

        routed := CloneSettings(liquid), routed.codexCliRoute := "tangmao"
        fx6 := EmptyFx()
        fx6.hover["codexCliRoute.2"] := 0.90
        frame6 := MakeFrame("Behavior", routed, ResolveEffectiveApps(apps, routed), fx6)
        frame6.hoverKey := "codexCliRoute.2"
        SavePreview("06-behavior-route", frame6)

        menuLayout := BuildContextMenuLayout(true, 1)
        menuFrame := {layout: menuLayout, hoverKey: "refresh", surfaceDepth: 1, glassOpacity: 88}
        menuBmp := RenderToCachedBitmap(menuLayout.w, menuLayout.h, PaintContextMenuGlass.Bind(menuFrame))
        try Gp("SaveImageToFile", "Ptr", menuBmp, "WStr", outDir "\07-context-menu.png", "Ptr", png, "Ptr", 0)
        finally DisposeCachedBitmap(&menuBmp)
        FileAppend("SETTINGS_PREVIEW 07-context-menu`n", "*")
    } finally {
        if IsObject(icons)
            DisposeDockIcons(icons)
        if IsObject(badgeIcons)
            DisposeDockIcons(badgeIcons)
    }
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

    FxSampleFrame(layout, badge, icons, fx) {
        return {layout: layout, badge: badge, icons: icons, hoverKey: "tab.Behavior",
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
        ["borderGlow", "65%", 65], ["borderGlow", "-5", 0], ["borderGlow", "150%", 100],
        ["glowNeon", "85%", 85], ["glowNeon", "-5", 0], ["glowNeon", "130%", 100],
        ["breathScale", "40%", 40], ["breathScale", "-5", 0], ["breathScale", "150", 100],
        ["expandMs", "-4", 150], ["expandMs", "9999", 800], ["magMaxScale", "1.456", 1.46]] {
        parsed := ParseAndClampSettingInput(item[1], item[2])
        Check(checks, parsed.ok && parsed.value = item[3], "Numeric input " item[2])
    }
    for invalid in ["", " ms ", "hello", "1.2.3", "55msx"]
        Check(checks, !ParseAndClampSettingInput("expandMs", invalid).ok, "Reject numeric input " invalid)
    Check(checks, SettingStepSize("magRadius") = 0.05 && SettingStepSize("quotaRefreshSec") = 5 && SettingStepSize("jellyBounce") = 5 && SettingStepSize("breathScale") = 5
        && SettingStepSize("borderGlow") = 5 && SettingStepSize("glowNeon") = 5 && SettingStepSize("expandMs") = 10 && SettingStepSize("warnPct") = 1, "Numeric step sizes")
    for ext in ["ico", "png"]
        Check(checks, !!FileExist(A_ScriptDir "\assets\icons\ai-dock." ext), "Settings asset " ext)
    path := A_Temp "\ai-dock-settings-" DllCall("GetCurrentProcessId") ".tmp"
    s := DefaultSettings("right")
    Check(checks, s.edge = "right" && s.magEnabled && s.magMaxScale = 1.44 && s.magLift = 13
        && s.magRadius = 1.65 && s.glassOpacity = 88 && s.glassTint = 100 && !s.surfaceDepth && s.borderGlow = 65 && s.glowNeon = 65 && s.breathLevel = 1 && s.breathScale = 40 && s.hideDelayMs = 400
        && s.expandMs = 420 && s.collapseMs = 280 && s.jellyBounce = 40 && s.controlMotion = 2 && s.controlMorph
        && s.popoverDelayMs = 300 && s.showTelemetryPill && s.showSecondIsland && s.quotaRefreshSec = 60
        && s.contextRefreshSec = 5 && s.showPaceTicks && s.warnTokensK = 150 && s.critTokensK = 250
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
        s.expandMs := 510, s.collapseMs := 235, s.glowNeon := 80, s.breathScale := 65, s.borderGlow := 35, s.surfaceDepth := 1
        s.controlMotion := 1, s.controlMorph := false
        routed := CloneSettings(s), routed.codexCliRoute := "tangmao"
        SaveSettings(path, routed)
        copy := LoadSettings(path)
        Check(checks, copy.edge = "right" && !copy.magEnabled && copy.magMaxScale = 1.44
            && copy.expandMs = 510 && copy.collapseMs = 235 && copy.glowNeon = 80 && copy.breathScale = 65 && copy.borderGlow = 35 && copy.surfaceDepth = 1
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
            owner.settings.borderGlow := 0
            popup.Step(1000)
            Check(checks, popup.IsVisible() && !popup.IsAnimating() && popup.curRect.w = full.w
                && popup.surface.lastBmp = cached, "Menu settles using cached bitmap")
            owner.settings.borderGlow := 65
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
    for tab in SettingsTabs() {
            layout := BuildSettingsLayout(tab, s, data, owner.scale)
            frame := {layout: layout, badge: win.badge, icons: owner.allIcons, hoverKey: "close", status: "Saved"}
            frame.glowMs := 1800, frame.pointerLocal := {x: 150, y: 6}
            valid := true
            if tab = "Appearance" {
                Check(checks, layout.rows.Length = 9 && layout.rowStep = 43 && layout.rowBaseY = 63
                    && layout.rows[7].label = "Surface Depth" && layout.rows[9].label = "Breath Stretch"
                    && !layout.controls.Has("borderGlow") && !layout.controls.Has("glowNeon"),
                    "Nine appearance rows retain breathing without border lights")
            } else if tab = "Behavior" {
                Check(checks, layout.rows.Length = 11 && layout.rowStep = 36
                    && layout.controls["controlMotion.1"].label = "Off" && layout.controls["controlMotion.2"].label = "Smooth"
                    && layout.controls["controlMotion.3"].label = "Spring" && layout.controls["controlMorph"].kind = "toggle"
                    && layout.controls["codexCliRoute.1"].label = "OpenAI" && layout.controls["codexCliRoute.2"].label = "TANGMAO"
                    && layout.controls["codexCliRoute.1"].value = "openai" && layout.controls["codexCliRoute.1"].selected
                    && !layout.controls["codexCliRoute.2"].selected,
                    "Control motion and CLI route settings fit Behavior")
            }
            for key, c in layout.controls {
                hit := SettingsHitTest(layout, (c.x + c.w / 2) * layout.scale, (c.y + c.h / 2) * layout.scale)
                valid := valid && hit = (c.locked ? "" : key)
            }
            Check(checks, valid, "Settings control geometry " tab)
            Check(checks, DrawDockDib(win.rect, PaintSettingsGlass.Bind(frame)), "Settings off-screen " tab)
            win.surface.PresentPainted(win.rect, PaintSettingsGlass.Bind(frame), win.gui.Hwnd)
        }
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
        sf0 := {layout: sLayout, badge: win.badge, icons: owner.allIcons, hoverKey: "tab.Behavior", status: "Saved", surfaceDepth: 0}
        sf1 := sf0.Clone(), sf1.surfaceDepth := 1
        sb0 := RenderToCachedBitmap(620, 476, PaintSettingsGlass.Bind(sf0))
        sb1 := RenderToCachedBitmap(620, 476, PaintSettingsGlass.Bind(sf1))
        try Check(checks, TestPixelArgb(sb0, 310, 3) != TestPixelArgb(sb1, 310, 3),
            "Settings Liquid vs Sculpted depth rendering differs")
        finally {
            DisposeCachedBitmap(&sb0)
            DisposeCachedBitmap(&sb1)
        }
        ; The panel is covered by the backdrop plus a translucent tint, not by an opaque plate.
        sf2 := sf0.Clone(), sf2.glassOpacity := 55
        plateBmp := RenderToCachedBitmap(620, 476, PaintSettingsGlass.Bind(sf2))
        try Check(checks, TestPixelAlpha(plateBmp, 310, 240) = 255 && TestPixelAlpha(plateBmp, 100, 300) = 255
            && TestPixelAlpha(plateBmp, 0, 0) = 0, "Settings panel stays covered with a transparent corner")
        finally DisposeCachedBitmap(&plateBmp)
        ; With a backdrop behind it the panel is no longer a flat plate: the blurred pixels reach
        ; the surface through the tint.
        probeStore := NewBackdrop()
        try {
            probeStore.captured := true
            probeStore.image := RenderToCachedBitmap(620, 476, (g) => GlassShape(g, 0, 0, 620, 476, 0, 0xFFFF00FF))
            sf3 := sf2.Clone(), sf3.backdrop := probeStore
            tinted := RenderToCachedBitmap(620, 476, PaintSettingsGlass.Bind(sf3))
            plain := RenderToCachedBitmap(620, 476, PaintSettingsGlass.Bind(sf2))
            try Check(checks, TestPixelArgb(tinted, 60, 250) != TestPixelArgb(plain, 60, 250)
                && ((TestPixelArgb(tinted, 60, 250) >> 16) & 255) > ((TestPixelArgb(plain, 60, 250) >> 16) & 255),
                "Settings panel shows the backdrop through a translucent tint")
            finally {
                DisposeCachedBitmap(&tinted)
                DisposeCachedBitmap(&plain)
            }
        } finally FreeBackdrop(probeStore)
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
        fxBase := fxBmp := fxCalm := fxSlide := fxKnob := fxSquash := fxMorph := fxTab := 0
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
            fxTab := RenderToCachedBitmap(620, 476, PaintSettingsGlass.Bind(
                FxSampleFrame(sLayout, win.badge, owner.allIcons, {seg: Map("tabs", 1.0), knob: Map(), thumb: Map(), morph: Map("tabs", 1.0), pressKey: "", press: 0.0})))
            Check(checks, TestPixelArgb(fxBmp, 420, 74) = TestPixelArgb(fxBase, 420, 74)
                && TestPixelArgb(fxBmp, 575, 128) = TestPixelArgb(fxBase, 575, 128)
                && TestPixelArgb(fxCalm, 420, 74) = TestPixelArgb(fxBase, 420, 74)
                && TestPixelArgb(fxCalm, 441, 74) = TestPixelArgb(fxBase, 441, 74),
                "Idle settings render matches settled fx")
            Check(checks, TestPixelArgb(fxSlide, 420, 74) != TestPixelArgb(fxBase, 420, 74)
                && TestPixelArgb(fxSlide, 470, 74) != TestPixelArgb(fxBase, 470, 74),
                "Segment pill slides off its settled cell")
            Check(checks, TestPixelArgb(fxKnob, 575, 128) != TestPixelArgb(fxBase, 575, 128)
                && TestPixelArgb(fxKnob, 557, 128) != TestPixelArgb(fxBase, 557, 128),
                "Toggle knob animates independently of the stored value")
            Check(checks, TestPixelArgb(fxSquash, 547, 128) != TestPixelArgb(fxBase, 547, 128),
                "Press feedback compresses the toggle")
            morphDiff := false
            for px in [411, 412, 413, 469, 470, 471]
                for py in [64, 70, 74, 80, 84]
                    if TestPixelArgb(fxMorph, px, py) != TestPixelArgb(fxCalm, px, py)
                        morphDiff := true
            Check(checks, morphDiff, "Segment thumb morphs without changing its travel")
            Check(checks, TestPixelArgb(fxTab, 80, 100) != TestPixelArgb(fxBase, 80, 100)
                && TestPixelArgb(fxTab, 80, 145) != TestPixelArgb(fxBase, 80, 145),
                "Settings tabs use one animated vertical thumb")
        } finally {
            if fxBase
                DisposeCachedBitmap(&fxBase)
            if fxBmp
                DisposeCachedBitmap(&fxBmp)
            if fxCalm
                DisposeCachedBitmap(&fxCalm)
            if fxSlide
                DisposeCachedBitmap(&fxSlide)
            if fxKnob
                DisposeCachedBitmap(&fxKnob)
            if fxSquash
                DisposeCachedBitmap(&fxSquash)
            if fxMorph
                DisposeCachedBitmap(&fxMorph)
            if fxTab
                DisposeCachedBitmap(&fxTab)
        }
        hoverRest := hoverTab := hoverSeg := linkedHover := linkedGrab := 0
        try {
            restRich := RichFxSampleFrame(sLayout, win.badge, owner.allIcons)
            tabRich := RichFxSampleFrame(sLayout, win.badge, owner.allIcons)
            tabRich.hoverKey := "tab.Behavior", tabRich.fx.hover["tab.Behavior"] := 1.0
            segRich := RichFxSampleFrame(sLayout, win.badge, owner.allIcons)
            segRich.hoverKey := "edge.4", segRich.fx.hover["edge.4"] := 1.0
            linkRich := RichFxSampleFrame(sLayout, win.badge, owner.allIcons)
            linkRich.hoverKey := "magRadius", linkRich.fx.hover["magRadius"] := 1.0
            grabRich := RichFxSampleFrame(sLayout, win.badge, owner.allIcons)
            grabRich.captureKey := "magRadius", grabRich.fx.grab["magRadius"] := 1.0
            hoverRest := RenderToCachedBitmap(620, 476, PaintSettingsGlass.Bind(restRich))
            hoverTab := RenderToCachedBitmap(620, 476, PaintSettingsGlass.Bind(tabRich))
            hoverSeg := RenderToCachedBitmap(620, 476, PaintSettingsGlass.Bind(segRich))
            linkedHover := RenderToCachedBitmap(620, 476, PaintSettingsGlass.Bind(linkRich))
            linkedGrab := RenderToCachedBitmap(620, 476, PaintSettingsGlass.Bind(grabRich))
            Check(checks, TestPixelArgb(hoverTab, 80, 145) != TestPixelArgb(hoverRest, 80, 145),
                "Unselected tab hover paints an independent glass capsule")
            Check(checks, TestPixelArgb(hoverSeg, 557, 74) != TestPixelArgb(hoverRest, 557, 74),
                "Unselected segment hover paints its own glass capsule")
            Check(checks, TestPixelArgb(linkedHover, 519, 257) != TestPixelArgb(hoverRest, 519, 257)
                && TestPixelArgb(linkedGrab, 519, 257) != TestPixelArgb(hoverRest, 519, 257),
                "Slider hover and grab illuminate the linked numeric well")
        } finally {
            for _, bmp in [hoverRest, hoverTab, hoverSeg, linkedHover, linkedGrab]
                if bmp {
                    temp := bmp
                    DisposeCachedBitmap(&temp)
                }
        }
        mRect := {x: 0, y: 0, w: 206, h: 162}
        mf0 := {layout: BuildContextMenuLayout(true, 1), hoverKey: "settings", surfaceDepth: 0}
        mf1 := mf0.Clone(), mf1.surfaceDepth := 1
        mb0 := RenderToCachedBitmap(mRect.w, mRect.h, PaintContextMenuGlass.Bind(mf0))
        mb1 := RenderToCachedBitmap(mRect.w, mRect.h, PaintContextMenuGlass.Bind(mf1))
        try Check(checks, TestPixelArgb(mb0, 103, 3) != TestPixelArgb(mb1, 103, 3),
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
        owner.settings.borderGlow := 0
        win.PresentAnimFrame()
        Check(checks, lit = TestPixelArgb(win.surface.image, px, 1) && win.uiCacheBmp = cached,
            "Settings rim stays put at quarter expansion without glow")
        owner.settings.borderGlow := 65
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
        owner.settings.borderGlow := 0
        win.Sync()
        Check(checks, win.uiCacheBmp && win.surface.lastBmp = win.uiCacheBmp, "Settings panel stays on its snapshot")
        owner.settings.borderGlow := 65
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
        win.captureKey := "magLift"
        win.Slide(383 * win.scale)
        owner.DeleteProp("ApplySettingsLive")
        win.Flush()
        Check(checks, lightCalls = 1 && owner.settings.magLift = 0 && win.settings.magLift = 0,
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
        win.FxSegMove("tabs", 1)
        win.FxToggleFlip("magEnabled", true)
        win.FxThumbMove("magRadius", 1.55)
        win.BeginPress("reset"), win.EndPress()
        Check(checks, win.fxSeg.Has("surfaceDepth") && win.fxSeg.Has("tabs") && win.fxKnob.Has("magEnabled")
            && win.fxThumb.Has("magRadius") && !!win.fxPress && win.FxLive(), "Settings fx armed")
        win.StepFx(NowMs() + 1500)
        Check(checks, !win.FxLive() && !win.fxSeg.Has("surfaceDepth")
            && !win.fxKnob.Has("magEnabled") && !win.fxThumb.Has("magRadius") && !win.fxPress,
            "Settings fx settles and releases")
        win.FxThumbMove("magRadius", 1.55)
        win.captureKey := "magRadius"
        win.FxThumbGrab("magRadius")
        Check(checks, !win.fxThumb.Has("magRadius") && win.fxShape.Has("magRadius")
            && !win.BuildFx().thumb.Has("magRadius"), "Slider grab cancels position animation")
        fxSlider := win.layout.controls["magRadius"]
        win.grabX := (fxSlider.x + fxSlider.w * 0.20) * win.scale, win.grabAt := NowMs() - 16
        slideExpected := Round(fxSlider.lo + (fxSlider.hi - fxSlider.lo) * 0.50, fxSlider.digits)
        win.Slide(win.grabX + fxSlider.w * 0.30 * win.scale)
        Check(checks, win.settings.magRadius = slideExpected, "Fast slider drag preserves direct value mapping")
        Check(checks, win.fxShape["magRadius"] > 1.5, "Slider velocity strengthens morph")
        ; The value mapping has to agree with the knob the panel actually draws.
        knobOk := true
        for key in ["magMaxScale", "magLift", "magRadius", "glassTint", "breathScale"] {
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
        fitsApps := manyLayout.rows.Length = manyApps.Length && manyLayout.rowStep = Floor(246 / manyApps.Length)
            && manyLayout.rowStep < 35 && manyLayout.rows[manyApps.Length].y + manyLayout.rowStep <= 333
            && BuildSettingsLayout("Apps", s, data, owner.scale).rowStep = 35
        for key, c in manyLayout.controls {
            if InStr(key, "up.") = 1 || InStr(key, "down.") = 1 || InStr(key, "app.") = 1
                fitsApps := fitsApps && c.y >= 87 && c.y + c.h <= 333
        }
        Check(checks, fitsApps, "Eight or more apps stay inside the app well")
        win.FxThumbRelease("magRadius"), win.captureKey := ""
        win.StepFx(NowMs() + 1500)
        Check(checks, !win.fxShape.Has("magRadius"), "Slider release settles shape only")
        motionMode := owner.settings.controlMotion
        win.FxSegMove("surfaceDepth", 1)
        win.FxHoverTo("tab.Behavior", 1), win.TriggerPulse("reset"), win.FxThumbGrab("magRadius")
        owner.settings.controlMotion := 0
        win.StepFx(NowMs())
        win.FxSegMove("surfaceDepth", 1), win.FxToggleFlip("magEnabled", true), win.FxThumbMove("magRadius", 1.6)
        Check(checks, !win.FxLive() && !win.fxSeg.Count && !win.fxKnob.Count && !win.fxThumb.Count
            && !win.fxHover.Count && !win.fxPulse.Count && !win.fxGrab.Count
            && win.uiCacheSig == win.ComputeUiCacheSig(), "Control Motion Off disables animation and repaints")
        owner.settings.controlMotion := motionMode
        win.ClearFx()
        win.visible := true, win.tab := "Appearance", win.hoverKey := ""
        win.Sync()
        win.SetHover("tab.Behavior")
        hoverMotion := win.fxHover.Get("tab.Behavior", 0)
        hoverMid := hoverMotion ? FxStepMotion(hoverMotion, hoverMotion.start + hoverMotion.dur * 0.45).v : 0
        Check(checks, win.hoverKey = "tab.Behavior" && hoverMid > 0.05 && hoverMid < 0.95 && win.FxLive(),
            "Hover arms a smooth 100 ms fade-in")
        win.StepFx(NowMs() + 1500)
        Check(checks, !win.fxHover.Count && !win.FxLive(), "Hover fade-in settles without residual animation")
        win.SetHover("")
        fadeMotion := win.fxHover.Get("tab.Behavior", 0)
        Check(checks, fadeMotion && fadeMotion.to = 0 && fadeMotion.dur = win.FxDuration(170),
            "Hover exit arms a smooth 170 ms fade-out")
        win.StepFx(NowMs() + 1500)
        Check(checks, !win.fxHover.Count && !win.FxLive(), "Hover fade-out returns to zero")
        tabControl := win.layout.controls["tab.Behavior"]
        tabPoint := Round((tabControl.x + tabControl.w / 2) * win.scale)
            | (Round((tabControl.y + tabControl.h / 2) * win.scale) << 16)
        win.Mouse(0, tabPoint, 0x201, win.gui.Hwnd)
        Check(checks, win.pressCaptureKey = "tab.Behavior" && win.pressInside && win.tab = "Appearance" && !!win.fxPress,
            "Press captures and sinks without activating early")
        outsidePoint := Round(610 * win.scale) | (Round(460 * win.scale) << 16)
        win.Mouse(0, outsidePoint, 0x200, win.gui.Hwnd)
        Check(checks, !win.pressInside && win.tab = "Appearance", "Dragging outside releases the physical press")
        win.Mouse(0, outsidePoint, 0x202, win.gui.Hwnd)
        Check(checks, win.pressCaptureKey = "" && win.tab = "Appearance" && !win.fxPulse.Has("tab.Behavior"),
            "Outside release cancels activation and confirmation pulse")
        win.StepFx(NowMs() + 1500)
        win.Mouse(0, tabPoint, 0x201, win.gui.Hwnd)
        win.Mouse(0, tabPoint, 0x200, win.gui.Hwnd)
        win.Mouse(0, tabPoint, 0x202, win.gui.Hwnd)
        Check(checks, win.tab = "Behavior" && win.pressCaptureKey = "" && win.fxPulse.Has("tab.Behavior"),
            "Inside release activates once and triggers a confirmation pulse")
        win.StepFx(NowMs() + 1500)
        win.tab := "Appearance", win.hoverKey := ""
        win.ClearFx()
        win.Sync()
        win.ReleaseUiCache()
        win.visible := fxWin
        ; Exercise the visible paint path on the hidden layered window.
        editBefore := DllCall("GetGuiResources", "Ptr", process, "UInt", 0, "UInt")
        win.visible := true, win.tab := "Behavior"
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
        win.StartEdit("magRadius")
        for ch in StrSplit("1..48")
            win.OnKeyMsg(Ord(ch), 0, 0x102, win.gui.Hwnd)
        win.HandleKeyDown(0x08)
        win.OnKeyMsg(0, 0, 0x008, win.gui.Hwnd)
        win.Flush()
        Check(checks, LoadSettings(path).magRadius = 1.4 && win.editKey = "", "Focus loss commits decimal edit")
        win.StartEdit("magRadius")
        win.StepSetting("magRadius", 1)
        win.Mouse(0, Round(200 * win.scale) | (Round(100 * win.scale) << 16), 0x201, win.gui.Hwnd)
        win.Flush()
        Check(checks, LoadSettings(path).magRadius = 1.45 && win.editKey = "", "Outside click commits step")
        c := win.layout.controls["val.magLift"]
        point := Round((c.x + c.w / 2) * win.scale) | (Round((c.y + c.h / 2) * win.scale) << 16)
        win.Mouse(0, point, 0x201, win.gui.Hwnd)
        win.HandleKeyDown(0x2E)
        win.HandleChar(Ord("9"))
        win.HandleChar(Ord("9"))
        win.Hide()
        Check(checks, win.editKey = "" && !win.visible && LoadSettings(path).magLift = 22, "Hide clamps and saves edit")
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
                && owner.pillCacheBmp && !owner.ApplyDisplayMetrics(monitor.Clone(), 1.25),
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
        owner.dockSurface.Dispose()
        for filePath in [path, owner.statePath]
            if FileExist(filePath)
                FileDelete(filePath)
    }
    after := DllCall("GetGuiResources", "Ptr", process, "UInt", 0, "UInt")
    Check(checks, before = after, "Settings GDI handles before=" before " after=" after)
}
