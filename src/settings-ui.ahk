; Settings share one schema for validation and slider bounds.
SettingRanges() {
    static ranges := Map("magMaxScale", [1.15, 1.65, 2], "magLift", [0, 22, 0],
        "magRadius", [1.10, 2.20, 2], "glassOpacity", [55, 100, 0], "glassTint", [60, 140, 0], "surfaceDepth", [0, 1, 0],
        "breathLevel", [0, 2, 0], "breathScale", [0, 100, 0],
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
        case "warnTokensK", "critTokensK", "quotaRefreshSec", "jellyBounce", "breathScale": return 5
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
        glassOpacity: 88, glassTint: 100, surfaceDepth: 0, breathLevel: 1, breathScale: 40, hideDelayMs: 400, popoverDelayMs: 300,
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
        PaintPanelBackdrop(g, frame, panelPath, 1, 1, 618, 474, 1.0, {x: 0, y: 0})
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
        return this.surface.PresentUnfolding(this.uiCache, this.curRect, this.rect, this.scale, this.animT,
            24, SettingsShellFillTop(), SettingsShellFillBot(), 0x58FFFFFF, 1, this.gui.Hwnd, alpha, SurfaceDepthMode(s))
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


