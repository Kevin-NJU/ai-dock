; Settings share one schema for validation and slider bounds.
SettingRanges() {
    static ranges := Map("magMaxScale", [1.15, 1.65, 2], "magLift", [0, 22, 0],
        "magRadius", [1.10, 2.20, 2], "glassOpacity", [55, 100, 0], "glassTint", [60, 140, 0], "surfaceDepth", [0, 1, 0],
        "breathLevel", [0, 2, 0], "breathScale", [0, 100, 0], "edgeFade", [40, 180, 0],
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
        glassOpacity: 88, glassTint: 100, surfaceDepth: 0, breathLevel: 1, breathScale: 40, edgeFade: 100, hideDelayMs: 400, popoverDelayMs: 300,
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

SettingsPages() => ["Appearance", "Apps", "More"]

SettingsMainRows() {
    return [["edge", "Dock Edge", ["Left", "Right", "Top", "Bottom"]],
        ["magEnabled", "Fisheye Magnification"],
        ["magMaxScale", "Peak Zoom", "x"],
        ["glassTint", "Glass Frost", "%"],
        ["edgeFade", "Edge Fade", "%"],
        ["surfaceDepth", "Surface Depth", ["Liquid", "Sculpted"]],
        ["breathLevel", "Collapsed Breathing", ["Off", "Subtle", "Vivid"]],
        ["showTelemetryPill", "Quota Bars When Collapsed"],
        ["showSecondIsland", "Context Island When Open"]]
}

SettingsGroup(title, rows*) => [title, rows]

SettingsMoreColumns() {
    return [
        [
            SettingsGroup("MOTION",
                ["expandMs", "Expand", " ms"],
                ["collapseMs", "Collapse", " ms"],
                ["jellyBounce", "Bounce", "%"],
                ["controlMotion", "Control Motion", ["Off", "Ease", "Spring"]],
                ["controlMorph", "Control Morph"]),
            SettingsGroup("MAGNIFICATION",
                ["magRadius", "Wave Reach", ""],
                ["magLift", "Inward Lift", " px"]),
            SettingsGroup("BREATHING",
                ["breathScale", "Breath Stretch", "%"])
        ],
        [
            SettingsGroup("TIMING",
                ["hideDelayMs", "Auto-Hide", " ms"],
                ["popoverDelayMs", "Popover Delay", " ms"],
                ["quotaRefreshSec", "Quota Refresh", " s"],
                ["contextRefreshSec", "Context Refresh", " s"]),
            SettingsGroup("TELEMETRY",
                ["showPaceTicks", "Pace Ticks"],
                ["warnTokensK", "High Tokens", "k"],
                ["critTokensK", "Compact Tokens", "k"],
                ["warnPct", "High Ratio", "%"],
                ["critPct", "Compact Ratio", "%"]),
            SettingsGroup("SYSTEM",
                ["startup", "Start at Login"],
                ["codexCliRoute", "CLI Route", ["OpenAI", "TANGMAO"]])
        ]
    ]
}

SettingsHints() {
    static hints := Map(
        "edge", "Which screen edge the dock sits on. Move the pointer near that edge to open it.",
        "magEnabled", "Enlarge the icon under the pointer. Off keeps every icon the same size.",
        "magMaxScale", "How large the icon under the pointer grows. A higher value makes a taller wave.",
        "glassTint", "How dark the centre of the glass is. Lower shows more of the wallpaper, higher hides it.",
        "edgeFade", "How far the glass fades out towards its edge. Lower keeps a firm edge, higher melts into the wallpaper.",
        "surfaceDepth", "Liquid is flat and calm. Sculpted adds a stronger highlight and a shadow.",
        "breathLevel", "A slow stretch of the collapsed dock while an app is working. Vivid moves more than Subtle.",
        "showTelemetryPill", "Show the context and quota bars inside the dock while it is collapsed.",
        "showSecondIsland", "Show the context island beside the dock while it is expanded.",
        "expandMs", "How long the dock takes to open, in milliseconds.",
        "collapseMs", "How long the dock takes to close, in milliseconds.",
        "jellyBounce", "How far the icons overshoot and settle after a move. Zero is steady.",
        "controlMotion", "How controls in this panel move. Off snaps, Smooth eases, Spring overshoots.",
        "controlMorph", "Let buttons and sliders stretch slightly while they move.",
        "magRadius", "How many neighbouring icons rise around the pointer.",
        "magLift", "How far the icon under the pointer lifts above the dock.",
        "breathScale", "How far the collapsed dock stretches while it breathes.",
        "hideDelayMs", "How long the dock stays open after the pointer leaves it.",
        "popoverDelayMs", "How long the pointer must rest before a detail card opens.",
        "quotaRefreshSec", "How often the quota numbers are refreshed, in seconds.",
        "contextRefreshSec", "How often the context numbers are refreshed, in seconds.",
        "showPaceTicks", "Show the small tick that marks the reset time on the quota ring.",
        "warnTokensK", "The context size, in thousands of tokens, that turns the indicator amber.",
        "critTokensK", "The context size, in thousands of tokens, that turns the indicator red.",
        "warnPct", "The context share, in percent, that turns the indicator amber.",
        "critPct", "The context share, in percent, that turns the indicator red.",
        "startup", "Start the dock when you sign in.",
        "codexCliRoute", "Which account new Codex tasks are sent to.")
    return hints
}

BuildSettingsLayout(page, settings, appData, scale) {
    layout := {tab: page, scale: scale, controls: Map(), rows: []}
    Add(key, kind, x, y, w, h, label := "", locked := false) {
        control := {key: key, kind: kind, x: x, y: y, w: w, h: h, label: label, locked: locked}
        layout.controls[key] := control
        return control
    }
    AddSlider(key, x, cy, w, unit, valW, h, locked := false) {
        bounds := SettingRanges()[key]
        slider := Add(key, "slider", x, cy - h / 2, w, h, "", locked)
        slider.lo := bounds[1], slider.hi := bounds[2], slider.digits := bounds[3]
        slider.value := settings.%key%, slider.unit := unit
        val := Add("val." key, "value", x + w + 8, cy - 12, valW, 24, "", locked)
        val.targetKey := key, val.lo := bounds[1], val.hi := bounds[2], val.digits := bounds[3]
        val.value := settings.%key%, val.unit := unit
        val.label := (val.digits ? Format("{:.2f}", val.value) : val.value) unit
    }
    AddSegments(key, right, y, cw, h, labels) {
        for j, label in labels {
            part := Add(key "." j, "segment", right - (labels.Length - j + 1) * cw, y, cw, h, label)
            part.value := (key = "edge" || key = "codexCliRoute") ? StrLower(label) : j - 1
            part.selected := settings.%key% = part.value
        }
    }
    AddToggle(key, x, y, w, h, value := unset) {
        toggle := Add(key, "toggle", x, y, w, h)
        toggle.value := IsSet(value) ? value : settings.%key%
    }
    Add("close", "close", 538, 61, 26, 26, "×")
    if page = "Appearance" {
        Add("drag", "drag", 0, 0, 456, 100)
        Add("nav.Apps", "nav", 462, 61, 36, 26, "Apps")
        Add("nav.More", "nav", 502, 61, 36, 26, "More")
        y := 104
        for row in SettingsMainRows() {
            key := row[1]
            layout.rows.Push({key: key, label: row[2], y: y, x: 56, w: 508})
            Add("hint." key, "hint", 258, y + 8, 18, 18)
            if row.Length = 2
                AddToggle(key, 524, y + 6, 40, 22)
            else if IsObject(row[3])
                AddSegments(key, 564, y + 4, row[3].Length = 2 ? 72 : 62, 26, row[3])
            else
                AddSlider(key, 316, y + 17, 180, row[3], 58, 26, key = "magMaxScale" && !settings.magEnabled)
            y += 34
        }
        layout.rowStep := 34, layout.rowStepScale := 1
        return layout
    }
    Add("back", "nav", 56, 61, 62, 26, "‹ Back")
    Add("drag", "drag", 124, 0, 332, 100)
    if page = "Apps" {
        count := Max(1, appData.orderedAll.Length)
        rowStep := Max(18, Min(32, Floor(232 / count)))
        y := 104
        for i, app in appData.orderedAll {
            enabled := !appData.disabled.Has(app.name)
            layout.rows.Push({name: app.name, y: y, enabled: enabled})
            Add("up." i, "button", 464, y + (rowStep - 22) / 2, 22, 22, "↑", i = 1)
            Add("down." i, "button", 490, y + (rowStep - 22) / 2, 22, 22, "↓", i = count)
            AddToggle("app." i, 524, y + (rowStep - 22) / 2, 40, 22, enabled)
            y += rowStep
        }
        layout.rowStep := rowStep
        layout.shortcutsY := 104 + count * rowStep + 14
        return layout
    }
    for ci, groups in SettingsMoreColumns() {
        x := ci = 1 ? 56 : 324
        y := 100
        for group in groups {
            layout.rows.Push({label: group[1], y: y, x: x, w: 240, heading: true})
            y += 14
            for row in group[2] {
                key := row[1]
                layout.rows.Push({key: key, label: row[2], y: y, x: x, w: 240})
                Add("hint." key, "hint", x + 102, y + 5, 15, 15)
                if row.Length = 2
                    AddToggle(key, x + 206, y + 2, 34, 20, key = "startup" ? false : settings.%key%)
                else if IsObject(row[3])
                    AddSegments(key, x + 240, y + 2, row[3].Length = 2 ? 52 : 40, 20, row[3])
                else
                    AddSlider(key, x + 130, y + 12, 56, row[3], 44, 20)
                y += 25
            }
            y += 4
        }
    }
    Add("reset", "button", 56, 402, 124, 24, "Reset Defaults")
    layout.rowStep := 25
    return layout
}

SettingsHintRect(layout, hintKey) {
    hint := layout.controls.Get("hint." hintKey, 0)
    if !IsObject(hint)
        return 0
    lines := SettingsWrap(SettingsHints().Get(hintKey, ""), layout.tab = "More" ? 34 : 44)
    if layout.tab = "More" {
        ch := 20 + 16 * lines.Length
        return {x: hint.x - 104, y: hint.y + 20 + ch <= 424 ? hint.y + 20 : hint.y - ch - 4, w: 240, h: ch}
    }
    ch := 124
    return {x: 56, y: hint.y + 24 + ch <= 424 ? hint.y + 24 : hint.y - ch - 6, w: 508, h: ch}
}

SettingsHitTest(layout, lx, ly) {
    x := lx / layout.scale, y := ly / layout.scale
    if layout.HasOwnProp("hintRect") && IsObject(layout.hintRect) && DockContains(layout.hintRect, x, y)
        return "hintcard"
    for key, c in layout.controls {
        if c.kind = "slider" && y >= c.y && y < c.y + c.h && x >= c.x - 8 && x <= c.x + c.w + 8 {
            if !c.locked
                return key
            continue
        }
        if DockContains(c, x, y) {
            ; A locked control must not swallow a control underneath it.
            if !c.locked
                return key
        }
    }
    return ""
}

SettingsWrap(text, maxChars) {
    lines := [], line := ""
    for word in StrSplit(text, " ") {
        if line = ""
            line := word
        else if StrLen(line) + 1 + StrLen(word) <= maxChars
            line .= " " word
        else {
            lines.Push(line)
            line := word
        }
    }
    if line != ""
        lines.Push(line)
    return lines
}

SettingsFxValue(fx, table, key, fallback := 0.0) {
    if fx && fx.HasOwnProp(table) && IsObject(fx.%table%) && fx.%table%.Has(key)
        return fx.%table%[key]
    return fallback
}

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

PaintSettingsGlass(frame, g) {
    layout := frame.layout, page := layout.tab
    depth := SurfaceDepthMode(frame)
    Gp("ResetWorldTransform", "Ptr", g)
    Gp("ScaleWorldTransform", "Ptr", g, "Float", layout.scale, "Float", layout.scale, "Int", 0)
    white := 0xFFF2F6FB, muted := 0xFFA6B2C4
    hintKey := frame.HasOwnProp("hintKey") ? frame.hintKey : ""
    glassTint := frame.HasOwnProp("glassTint") ? frame.glassTint : 100
    fade := frame.HasOwnProp("edgeFade") ? frame.edgeFade : 100
    panelPath := CreateRoundedRectPath(1, 1, 618, 474, 24)
    try {
        if !PaintGradientGlass(g, frame, panelPath, 1, 1, 618, 474,
            {tint: GlassCoreTint(glassTint), top: depth ? 0x272F3D : 0x1A1F2A, bot: depth ? 0x080B11 : 0x11151E, origin: {x: 0, y: 0},
            band: GlassBandPx(618 * layout.scale, 474 * layout.scale, layout.scale, fade)}) {
            ; Without a sample of what is behind it the panel falls back to the neutral plate.
            op := Min(1.0, Max(0.55, (frame.HasOwnProp("glassOpacity") ? frame.glassOpacity : 88) / 100.0)) * glassTint / 100.0
            PaintPanelBackdrop(g, frame, panelPath, 1, 1, 618, 474, 1.0, {x: 0, y: 0})
            PaintGlassPath(g, panelPath, 1, 1, 618, 474, BackdropTint(depth ? 0xF0272F3D : 0xF0272D38, op * 0.6), 0, 0,
                BackdropTint(depth ? 0xF6080B11 : 0xF60E141D, op * 0.6))
        }
    } finally Gp("DeletePath", "Ptr", panelPath)
    PaintSettingsHeader(g, frame, page, white, muted, depth)
    if page = "Apps"
        PaintSettingsApps(g, frame, layout, depth, white, muted)
    else
        PaintSettingsRows(g, layout, depth, white, muted)
    PaintSettingsControls(g, frame, layout, depth, white, muted)
    if hintKey != ""
        PaintSettingsHint(g, frame, layout, hintKey, white, muted)
}

PaintSettingsHeader(g, frame, page, white, muted, depth) {
    x := page = "Appearance" ? 56 : 128
    if frame.HasOwnProp("badge") && frame.badge
        GlassImage(g, frame.badge, x, 62, 26, 26)
    else
        DrawGearIcon(g, x + 13, 75, 11, white)
    GlassText(g, page = "More" ? "More Settings" : page, x + 38, 58, 260, 34, 20, 1, white)
    status := frame.HasOwnProp("status") ? frame.status : ""
    if status != ""
        GlassText(g, status, page = "Appearance" ? 348 : 418, 62, 100, 26, 11, 2,
            status = "Saved" ? 0xFF72EDCB : muted)
    PaintEtchedDivider(g, 56, 96, 508, 1.0, depth)
}

PaintSettingsRows(g, layout, depth, white, muted) {
    compact := layout.tab = "More"
    previous := 0
    for row in layout.rows {
        if row.HasOwnProp("heading") {
            GlassText(g, row.label, row.x, row.y, row.w, 14, 10, 1, muted)
            previous := row
            continue
        }
        if IsObject(previous) && !previous.HasOwnProp("heading")
            PaintEtchedDivider(g, row.x, row.y - 1, row.w, 1.0, depth)
        GlassText(g, row.label, row.x, row.y, compact ? 100 : 198, compact ? 25 : 34, compact ? 11.5 : 13, 0, white)
        previous := row
    }
}

PaintSettingsControls(g, frame, layout, depth, white, muted) {
    fx := frame.HasOwnProp("fx") ? frame.fx : 0
    hoverKey := frame.HasOwnProp("hoverKey") ? frame.hoverKey : ""
    hintKey := frame.HasOwnProp("hintKey") ? frame.hintKey : ""
    pressKey := IsObject(fx) && fx.HasOwnProp("pressKey") ? fx.pressKey : ""
    pressValue := IsObject(fx) && fx.HasOwnProp("press") ? fx.press : 0.0
    HoverAmount(key) => Min(1.0, Max(0.0, SettingsFxValue(fx, "hover", key, key = hoverKey ? 1.0 : 0.0)))
    PressAmount(key) => pressKey = key ? Min(1.0, Max(0.0, pressValue)) : 0.0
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
            grp := {name: grpKey, cells: [], sel: 1}
            segGroups.Push(grp)
        }
        grp.cells.Push({c: c, idx: idx})
        if c.selected
            grp.sel := idx
    }
    for _, grp in segGroups
        PaintSettingsSegmented(g, grp, fx, pressKey, pressValue, HoverAmount)
    for key, c in layout.controls {
        hot := HoverAmount(key), pressed := PressAmount(key)
        switch c.kind {
            case "hint":
                PaintSettingsHintButton(g, c, hot, key = "hint." hintKey, pressed, white, muted)
            case "nav":
                GlassText(g, c.label, c.x, c.y - 0.4 * hot + 0.6 * pressed, c.w, c.h, 13, 0, LerpArgb(muted, white, hot), 1)
            case "close", "button":
                if c.label = "Reset Defaults"
                    PaintSettingsPillButton(g, c, hot, pressed, white)
                else
                    PaintSettingsCircleButton(g, c, hot, pressed, c.locked ? LerpArgb(muted, white, 0.3) : white)
            case "toggle":
                PaintSettingsToggle(g, c, fx, hot, pressed)
            case "slider":
                PaintSettingsSlider(g, frame, c, fx, hot)
            case "value":
                PaintSettingsValue(g, frame, c, fx, hot, layout.tab = "More")
        }
    }
}

PaintSettingsSegmented(g, grp, fx, pressKey, pressValue, HoverAmount) {
    white := 0xFFF2F6FB
    w := grp.cells[1].c.w, h := grp.cells[1].c.h, y := grp.cells[1].c.y
    x0 := grp.cells[1].c.x, totalW := w * grp.cells.Length
    pos := Min(grp.cells.Length - 1, Max(0, SettingsFxValue(fx, "seg", grp.name, grp.sel - 1)))
    morph := SettingsFxValue(fx, "morph", grp.name, 0.0)
    groupHot := 0.0
    for _, cell in grp.cells {
        if cell.c.selected
            groupHot := Max(groupHot, HoverAmount(cell.c.key))
    }
    pressed := pressKey != "" && InStr(pressKey, grp.name ".") = 1 ? Min(1.0, Max(0.0, pressValue)) : 0.0
    GlassShape(g, x0, y, totalW, h, h / 2, 0x12FFFFFF)
    baseW := w - 3, baseH := h - 3
    tw := baseW * (1.0 + 0.10 * morph), th := baseH * (1.0 - 0.10 * morph)
    tx := x0 + 1.5 + pos * w - (tw - baseW) / 2
    tx := Max(x0 + 1.5, Min(x0 + totalW - 1.5 - tw, tx))
    ty := y + 1.5 + (baseH - th) / 2 + 0.6 * pressed - 0.4 * groupHot
    GlassShape(g, tx, ty, tw, th, th / 2, (Round(0x38 + 0x10 * groupHot - 0x0E * pressed) << 24) | 0xFFFFFF)
    GlassShape(g, tx + th / 2, ty + 0.8, tw - th, 1, 0.5, 0x30FFFFFF)
    for _, cell in grp.cells {
        c := cell.c, hv := HoverAmount(c.key)
        if hv > 0.01 && !c.selected
            GlassShape(g, c.x + 2, c.y + 2, c.w - 4, c.h - 4, (h - 4) / 2, (Round(0x0C + 0x12 * hv) << 24) | 0xFFFFFF)
        ink := c.locked ? 0x50FFFFFF : LerpArgb(0xFFB4BFCE, white, Max(c.selected ? 1.0 : 0.0, hv))
        GlassText(g, c.label, c.x, c.y + (c.selected ? 0.6 * pressed : 0), c.w, c.h, w <= 46 ? 10.5 : 11.5, 1, ink, 1)
    }
}

PaintSettingsToggle(g, c, fx, hot, pressed) {
    x := c.x, y := c.y, w := c.w, h := c.h
    kp := Min(1.06, Max(-0.06, SettingsFxValue(fx, "knob", c.key, c.value ? 1.0 : 0.0)))
    k := Min(1.0, Max(0.0, kp)), morph := SettingsFxValue(fx, "morph", c.key, 0.0)
    down := Max(0.0, pressed), ty := y + 0.6 * down, th := h - 0.4 * down, tcy := ty + th / 2
    track := LerpArgb(0x24FFFFFF, 0x8C34D399, k), knob := LerpArgb(0xFFC9D2DF, 0xFFFAFCFF, Max(hot, k))
    if c.locked {
        track := 0x1CFFFFFF, knob := 0x90C9D2DF
    }
    GlassShape(g, x, ty, w, th, th / 2, track)
    baseRx := 8.5 * h / 22
    rx := baseRx * (1.0 + 0.24 * down + 0.20 * morph)
    ry := baseRx * Max(0.72, 1.0 - 0.10 * down - 0.12 * morph)
    cx := x + h / 2 + kp * (w - h) + (kp < 0.5 ? 1 : -1) * 1.7 * down
    cx := Max(x + rx + 1.5, Min(x + w - rx - 1.5, cx))
    GlassDisc(g, cx, tcy + 1.3, ry + 0.6, 0x38000000)
    GlassDisc(g, cx, tcy, rx, knob)
    GlassDisc(g, cx - rx * 0.2, tcy - ry * 0.3, rx * 0.36, 0x5CFFFFFF)
}

PaintSettingsSlider(g, frame, c, fx, hot) {
    key := c.key
    x := c.x, y := c.y, w := c.w, h := c.h, cy := y + h / 2
    grab := Min(1.0, Max(0.0, SettingsFxValue(fx, "grab", key,
        frame.HasOwnProp("captureKey") && frame.captureKey = key ? 1.0 : 0.0)))
    apos := Min(1.0, Max(0.0, SettingsFxValue(fx, "thumb", key, (c.value - c.lo) / (c.hi - c.lo))))
    shape := SettingsFxValue(fx, "morph", key, 0.0), stretch := Max(0.0, shape - 1.0)
    rx := 7.0 * (1.0 + 0.14 * grab + 0.30 * stretch)
    ry := 7.0 * Max(0.82, 1.0 + 0.04 * grab - 0.09 * stretch)
    cx := x + 10 + apos * (w - 20)
    GlassShape(g, x + 2, cy - 2, w - 4, 4, 2, c.locked ? 0x12FFFFFF : 0x22FFFFFF)
    fillW := Max(0, Min(w - 4, cx - x - 2))
    if fillW > 0.5
        GlassShape(g, x + 2, cy - 2, fillW, 4, 2, c.locked ? 0x30FFFFFF : LerpArgb(0xA6FFFFFF, 0xE6FFFFFF, Max(hot, grab)))
    if c.locked {
        GlassDisc(g, cx, cy, rx, 0x70C9D2DF)
        return
    }
    GlassDisc(g, cx, cy + 1.4, ry + 0.8, 0x3A000000)
    GlassDisc(g, cx, cy, rx, LerpArgb(0xFFF3F7FC, 0xFFFFFFFF, Max(hot, grab)))
    GlassDisc(g, cx - rx * 0.2, cy - ry * 0.3, rx * 0.36, 0x5CFFFFFF)
}

PaintSettingsValue(g, frame, c, fx, hot, compact) {
    x := c.x, y := c.y, w := c.w, h := c.h, white := 0xFFF2F6FB
    editing := frame.HasOwnProp("editKey") && frame.editKey = c.targetKey
    linked := Min(1.0, Max(hot * 0.6, SettingsFxValue(fx, "hover", c.targetKey, 0.0),
        SettingsFxValue(fx, "grab", c.targetKey, 0.0), SettingsFxValue(fx, "pulse", c.targetKey, 0.0)))
    if editing {
        GlassShape(g, x - 4, y, w + 4, h, 8, 0x24FFFFFF)
        GlassShape(g, x - 4, y, w + 4, h, 8, 0, 0x66FFFFFF, 1)
        text := frame.HasOwnProp("editText") ? frame.editText : ""
        selected := frame.HasOwnProp("editSelectAll") && frame.editSelectAll
        if selected && text != ""
            GlassShape(g, x + 4, y + 3, w - 8, h - 6, 5, 0x803B82F6)
        GlassText(g, text, x, y, w - 6, h, compact ? 11.5 : 12.5, 1, white, 1)
        if !selected && frame.HasOwnProp("caretOn") && frame.caretOn {
            cx := Min(x + w - 8, Max(x + 8, x + w / 2 + StrLen(text) * 3.5 + 1.5))
            GlassShape(g, cx, y + 5, 1.5, h - 10, 0.75, white)
        }
        return
    }
    ink := c.locked ? 0x60A6B2C4 : LerpArgb(0xFFC3CCDA, white, linked)
    GlassText(g, c.label, x, y, w, h, compact ? 11.5 : 12.5, 1, ink, 2)
}

PaintSettingsHintButton(g, c, hot, open, pressed, white, muted) {
    x := c.x, y := c.y, w := c.w, h := c.h
    dy := 0.5 * Min(1.0, Max(0.0, pressed))
    px := w >= 18 ? 11.5 : 10
    if open {
        GlassShape(g, x, y + dy, w, h, w / 2, 0xE6FFFFFF)
        GlassText(g, "?", x, y + dy - 1, w, h + 2, px, 1, 0xFF151A23, 1)
    } else {
        GlassShape(g, x, y + dy, w, h, w / 2, (Round(0x1E + 0x16 * hot - 0x0A * Min(1.0, Max(0.0, pressed))) << 24) | 0xFFFFFF)
        GlassText(g, "?", x, y + dy - 1, w, h + 2, px, 1, LerpArgb(muted, white, hot), 1)
    }
}

PaintSettingsCircleButton(g, c, hot, pressed, ink) {
    x := c.x, y := c.y, w := c.w, h := c.h
    p := Min(1.0, Max(0.0, pressed))
    dy := 0.6 * p - 0.5 * hot
    fill := (Round((c.locked ? 0x08 : 0x16) + (c.locked ? 0 : 0x14) * hot - 0x08 * p) << 24) | 0xFFFFFF
    GlassShape(g, x, y + dy, w, h, w / 2, fill)
    GlassText(g, c.label, x, y + dy - 1, w, h + 2, c.label = "×" ? 15 : 12, 1, ink, 1)
}

PaintSettingsPillButton(g, c, hot, pressed, white) {
    x := c.x, y := c.y, w := c.w, h := c.h
    p := Min(1.0, Max(0.0, pressed))
    dy := 0.6 * p - 0.5 * hot
    GlassShape(g, x, y + dy, w, h, h / 2, (Round(0x1E + 0x10 * hot - 0x0A * p) << 24) | 0xFFFFFF)
    GlassText(g, c.label, x, y + dy, w, h, 12, 1, white, 1)
}

PaintSettingsApps(g, frame, layout, depth, white, muted) {
    step := layout.rowStep, k := step / 32.0
    iconSize := Max(12, 20 * k), textPx := Max(9.5, 13 * k)
    pillH := Max(12, 18 * k), pillPx := Max(8, 9.5 * k)
    for i, row in layout.rows {
        y := row.y, icon := frame.icons.Get(row.name, 0)
        if icon
            GlassImage(g, icon, 64, y + (step - iconSize) / 2, iconSize, iconSize, row.enabled ? 1 : 0.42)
        GlassText(g, row.name, 96, y, 210, step, textPx, 0, row.enabled ? white : muted)
        if IsTelemetryApp(row.name) {
            GlassShape(g, 330, y + (step - pillH) / 2, 72, pillH, pillH / 2, 0x3C34D399)
            GlassText(g, "Telemetry", 330, y + (step - pillH) / 2, 72, pillH, pillPx, 1, 0xFFD6FBF0, 1)
        }
        if i > 1
            PaintEtchedDivider(g, 56, y - 1, 508, 1.0, depth)
    }
    y := layout.shortcutsY
    GlassText(g, "SHORTCUTS", 56, y, 200, 14, 10, 1, muted)
    for i, pair in [["Previous AI", "Ctrl+Alt+PgUp"], ["Next AI", "Ctrl+Alt+PgDn"],
        ["Show / Hide Dock", "Ctrl+Alt+Home"], ["Switch Last Two", "Ctrl+Alt+End"]] {
        x := 56 + Mod(i - 1, 2) * 256, ry := y + 22 + ((i - 1) // 2) * 30
        GlassText(g, pair[1], x, ry, 126, 24, 11.5, 0, white)
        GlassShape(g, x + 130, ry, 120, 24, 8, 0x1AFFFFFF)
        GlassText(g, pair[2], x + 130, ry, 120, 24, 11, 1, LerpArgb(muted, white, 0.5), 1)
    }
}

PaintSettingsCard(g, x, y, w, h) {
    ; A sheet lifted over the rows: layered shadows keep its edge soft without a rim.
    GlassShape(g, x + 3, y + 9, w - 6, h, 22, 0x1A000000)
    GlassShape(g, x + 1, y + 4, w - 2, h, 20, 0x24000000)
    GlassShape(g, x, y + 1, w, h, 18, 0x30000000)
    GlassShape(g, x, y, w, h, 18, 0xF0131922)
    GlassShape(g, x + 18, y + 0.8, w - 36, 1, 0.5, 0x2EFFFFFF)
}

PaintSettingsHint(g, frame, layout, hintKey, white, muted) {
    card := SettingsHintRect(layout, hintKey)
    if !IsObject(card)
        return
    lines := SettingsWrap(SettingsHints().Get(hintKey, ""), layout.tab = "More" ? 34 : 44)
    PaintSettingsCard(g, card.x, card.y, card.w, card.h)
    if layout.tab = "More" {
        for i, line in lines
            GlassText(g, line, card.x + 14, card.y + 9 + (i - 1) * 16, card.w - 28, 18, 11.5, 0, white)
        return
    }
    PaintSettingsFigure(g, hintKey, card.x + 12, card.y + 10, 196, 104, frame)
    for i, line in lines
        GlassText(g, line, card.x + 222, card.y + 12 + (i - 1) * 19, 272, 20, 12.5, 0, white)
}

SettingsFigureScene(g, x, y, w, h) {
    GlassShape(g, x, y, w, h, 12, 0xFF0D121A)
    path := CreateRoundedRectPath(x, y, w, h, 12)
    try {
        Gp("SetClipPath", "Ptr", g, "Ptr", path, "Int", 0)
        GlassDisc(g, x + w * 0.22, y + h * 0.6, h * 0.5, 0x402563EB)
        GlassDisc(g, x + w * 0.6, y + h * 0.3, h * 0.42, 0x38DB2777)
        GlassDisc(g, x + w * 0.86, y + h * 0.72, h * 0.46, 0x3016A34A)
        Gp("ResetClip", "Ptr", g)
    } finally Gp("DeletePath", "Ptr", path)
}

SettingsFigureFrost(g, x, y, w, h, r, coreAlpha, band, layers := 8) {
    previous := 0.0
    Loop layers {
        t := A_Index / layers
        target := coreAlpha * t * t * (3 - 2 * t)
        a := (target - previous) / Max(0.05, 1 - previous)
        inset := (1 - t) * band
        GlassShape(g, x + inset, y + inset, Max(1, w - 2 * inset), Max(1, h - 2 * inset),
            Max(1, r - inset), (Round(255 * Min(1, Max(0, a))) << 24) | 0x1C212C)
        previous := previous + a * (1 - previous)
    }
}

PaintSettingsFigure(g, key, x, y, w, h, frame) {
    s := frame.HasOwnProp("settings") && IsObject(frame.settings) ? frame.settings : DefaultSettings()
    white := 0xFFF2F6FB, muted := 0xFF7C8899
    cx := x + w / 2, cy := y + h / 2
    SettingsFigureScene(g, x, y, w, h)
    switch key {
        case "edge":
            for edge in ["top", "right", "bottom", "left"] {
                fill := s.edge = edge ? 0xE6FFFFFF : 0x3CFFFFFF
                if edge = "top"
                    GlassShape(g, cx - 20, y + 8, 40, 8, 4, fill)
                else if edge = "bottom"
                    GlassShape(g, cx - 20, y + h - 16, 40, 8, 4, fill)
                else if edge = "left"
                    GlassShape(g, x + 8, cy - 20, 8, 40, 4, fill)
                else
                    GlassShape(g, x + w - 16, cy - 20, 8, 40, 4, fill)
            }
        case "magEnabled":
            for side in [0, 1] {
                bx := x + 14 + side * (w / 2 + 2)
                Loop 5 {
                    big := side = 1 && A_Index = 3
                    size := big ? 15 : 9
                    GlassShape(g, bx + (A_Index - 1) * 13 + (9 - size) / 2, cy - size / 2 - (big ? 5 : 0),
                        size, size, 2.5, 0xC8CBD5E1)
                }
                active := (side = 1) = !!s.magEnabled
                GlassText(g, side ? "On" : "Off", bx - 6, y + h - 20, 70, 16, 10, 1, active ? white : muted, 1)
            }
        case "magMaxScale":
            zoom := Min(2, Max(1.15, s.magMaxScale)), size := 9 * zoom
            Loop 5 {
                s5 := A_Index = 3 ? size : 9
                lift := A_Index = 3 ? (size - 9) * 0.9 : 0
                GlassShape(g, cx - 26 + (A_Index - 1) * 13 + (9 - s5) / 2, cy - s5 / 2 - lift, s5, s5, 2.5, 0xC8CBD5E1)
            }
            GlassText(g, "x" Format("{:.2f}", zoom), x + w - 60, y + h - 20, 50, 16, 10, 1, white, 2)
        case "glassTint":
            SettingsFigureFrost(g, x + 34, y + 20, w - 68, h - 40, 14, GlassCoreTint(s.glassTint), 10)
        case "edgeFade":
            SettingsFigureFrost(g, x + 34, y + 20, w - 68, h - 40, 14, 0.9,
                3 + (Min(180, Max(40, s.edgeFade)) - 40) / 140 * 24)
        case "surfaceDepth":
            for mode in [0, 1] {
                px := x + 18 + mode * 92, py := cy - 24
                if mode = 0 {
                    GlassShape(g, px, py, 76, 24, 12, 0x3CF2F6FB)
                    GlassShape(g, px + 14, py + 2, 48, 1, 0.5, 0x40FFFFFF)
                } else {
                    GlassShape(g, px, py + 3, 76, 24, 12, 0x5C000000)
                    PaintSettingsGradient(g, px, py, 76, 24, 12, 0x6CF2F6FB, 0x14F2F6FB)
                }
                active := (mode = 1) = !!s.surfaceDepth
                GlassText(g, mode ? "Sculpted" : "Liquid", px - 14, y + h - 20, 104, 16, 10, 1, active ? white : muted, 1)
            }
        case "breathLevel":
            for level in [0, 1, 2] {
                bx := x + 20 + level * 58, by := cy - 8
                GlassShape(g, bx, by, 40, 16, 8, 0x3CF2F6FB)
                if level > 0
                    GlassShape(g, bx - level * 2.5, by - level * 2.5, 40 + level * 5, 16 + level * 5,
                        8 + level * 2.5, 0, 0x40FFFFFF, 1)
                GlassText(g, ["Off", "Subtle", "Vivid"][level + 1], bx - 14, y + h - 20, 68, 16, 10, 1,
                    s.breathLevel = level ? white : muted, 1)
            }
        case "showTelemetryPill":
            for state in [1, 0] {
                bx := x + 20 + (1 - state) * 98
                SettingsFigureFrost(g, bx, cy - 9, 76, 18, 9, 0.85, 4)
                if state {
                    GlassShape(g, bx + 10, cy - 2, 24, 4, 2, 0xE04FD1B5)
                    GlassShape(g, bx + 42, cy - 2, 24, 4, 2, 0xE060A5FA)
                } else
                    GlassShape(g, bx + 26, cy - 1, 24, 2, 1, 0xB4CBD5E1)
                GlassText(g, state ? "On" : "Off", bx - 6, y + h - 20, 88, 16, 10, 1,
                    !!s.showTelemetryPill = !!state ? white : muted, 1)
            }
        case "showSecondIsland":
            for state in [1, 0] {
                dx := x + 16 + (1 - state) * 98, dy := cy + 4
                SettingsFigureFrost(g, dx, dy, 64, 16, 8, 0.85, 4)
                Loop 4
                    GlassShape(g, dx + 8 + (A_Index - 1) * 14, dy + 4, 8, 8, 2, 0xC8CBD5E1)
                if state
                    SettingsFigureFrost(g, dx + 52, dy - 24, 22, 16, 7, 0.85, 4)
                GlassText(g, state ? "On" : "Off", dx - 10, y + h - 34, 88, 16, 10, 1,
                    !!s.showSecondIsland = !!state ? white : muted, 1)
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
    op := Min(1.0, Min(1.0, Max(0.55, glassOpacity / 100.0)) * GlassTintGain())
    w := layout.w - 2, h := layout.h - 2
    menuPath := CreateRoundedRectPath(1, 1, w, h, 16)
    try {
        fade := frame.HasOwnProp("edgeFade") ? frame.edgeFade : 100
        if !PaintGradientGlass(g, frame, menuPath, 1, 1, w, h,
            {tint: GlassCoreTint(GlassTintPct), top: depth ? 0x3A455C : 0x2A3346, bot: depth ? 0x161B27 : 0x1A2030, origin: {x: 0, y: 0},
            band: GlassBandPx(w * layout.scale, h * layout.scale, layout.scale, fade)}) {
            PaintGlassPath(g, menuPath, 1, 1, w, h, Argb(Round(236 * op), depth ? "3A455C" : "2A3346"), 0, 1,
                Argb(Round(244 * op), depth ? "161B27" : "111622"))
        }
    } finally Gp("DeletePath", "Ptr", menuPath)
    PaintEtchedDivider(g, 16, layout.dividerY, 174, 1.0, depth)
    for item in layout.items {
        hot := item.key = frame.hoverKey
        pressed := hot && frame.HasOwnProp("pressKey") && frame.pressKey = item.key
        sink := hot && pressed ? 0.6 : 0
        if hot
            GlassShape(g, item.x, item.y + sink, item.w, item.h, 10, pressed ? 0x2EFFFFFF : 0x1CFFFFFF)
        cx := item.x + 17, cy := item.y + item.h / 2 + sink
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
        GlassText(g, item.label, item.x + 33, item.y + sink, item.w - (item.checked ? 62 : 40), item.h,
            12.5, 1, hot ? 0xFFFFFFFF : 0xFFEAF0FA)
        if item.checked
            GlassText(g, "✓", item.x + item.w - 28, item.y + sink, 20, item.h, 12.5, 1, hot ? 0xFFFFFFFF : 0xFF34D399, 1)
    }
}

class DockContextMenu {
    __New(owner) {
        this.inStep := false, this.stepPending := false
        this.owner := owner, this.scale := owner.scale
        this.gui := Gui("-Caption +AlwaysOnTop +ToolWindow +E0x80000 +E0x08000000 -DPIScale", "AI Dock Menu")
        this.surface := LayeredSurface()
        this.cache := LayeredSurface()
        this.backdrop := NewBackdrop()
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
        BackdropInvalidate(this.backdrop)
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
        fade := this.owner.settings.edgeFade
        ; One sample of what is behind the menu, taken before the window is first shown.
        BackdropRefresh(this.backdrop, this.fullRect, NowMs(), 0, this.gui.Hwnd)
        key := this.scale "|" sticky "|" opacity "|" depth "|" fade "|" this.backdrop.serial
            . "|" this.owner.settings.glassTint "|" this.hoverKey "|" this.pressKey
        if this.cacheBmp && this.cacheKey = key
            return false
        this.layout := BuildContextMenuLayout(sticky, this.scale)
        frame := {layout: this.layout, hoverKey: this.hoverKey, pressKey: this.pressKey, glassOpacity: opacity,
            edgeFade: fade, backdrop: this.backdrop, surfaceDepth: depth}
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
            BackdropInvalidate(this.backdrop)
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
        FreeBackdrop(this.backdrop)
        this.backdrop := 0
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
        this.tab := "Appearance", this.status := this.hoverKey := this.captureKey := this.hintKey := ""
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
        sig := this.scale "|" this.tab "|" this.hintKey "|" this.status "|" this.hoverKey "|" this.editKey "|" this.editText
            . "|" this.editSelectAll "|" this.caretOn "|" this.captureKey
            . "|" this.pressCaptureKey "|" this.pressInside
        if this.tab = "More"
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
        BackdropInvalidate(this.backdrop)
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
            24, 1, this.gui.Hwnd, alpha)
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
        this.layout.hintRect := this.hintKey != "" ? SettingsHintRect(this.layout, this.hintKey) : 0
        if this.layout.controls.Has("startup")
            this.layout.controls["startup"].value := this.StartupEnabled()
        if !IsObject(fx)
            fx := this.BuildFx()
        this.fxSigCache := this.FxSig(fx)
        return {layout: this.layout, hoverKey: this.hoverKey, status: this.status,
            editKey: this.editKey, editText: this.editText, editSelectAll: this.editSelectAll, caretOn: this.caretOn,
            captureKey: this.captureKey, fx: fx, glassOpacity: this.settings.glassOpacity, glassTint: this.settings.glassTint,
            edgeFade: this.settings.edgeFade, hintKey: this.hintKey, settings: this.settings,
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
                if hit = "" || hit = "hintcard" || !delta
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
        if this.hintKey != "" {
            this.hintKey := ""
            return this.Paint()
        }
        if this.editKey != ""
            this.CancelEdit()
        else
            this.Hide()
    }

    Click(c) {
        s := this.settings, key := c.key, parts := StrSplit(key, ".")
        if c.locked
            return this.Paint()
        switch parts[1] {
            case "val": return this.StartEdit(c.targetKey)
            case "close": return this.Hide()
            case "hint":
            {
                target := SubStr(key, 6)
                this.hintKey := this.hintKey = target ? "" : target
                return this.Paint()
            }
            case "hintcard":
                return this.Paint()
            case "nav", "back":
                this.tab := parts[1] = "back" ? "Appearance" : parts[2]
                this.hintKey := ""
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
        if msg = 0x201 && hit = "hintcard"
            return 0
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
            if this.hintKey != "" && c.kind != "hint" {
                this.hintKey := ""
                this.Paint()
            }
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
        } else if msg = 0x201 && this.hintKey != "" {
            this.hintKey := ""
            this.Paint()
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
        this.hintKey := ""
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


