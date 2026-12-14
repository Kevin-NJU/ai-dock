; Settings share one schema for validation and slider bounds.
SettingRanges() {
    static ranges := Map("magMaxScale", [1.15, 1.65, 2], "magLift", [0, 22, 0],
        "magRadius", [1.10, 2.20, 2], "glassOpacity", [55, 100, 0], "breathLevel", [0, 2, 0], "breathScale", [0, 100, 0],
        "expandMs", [150, 800, 0], "collapseMs", [150, 800, 0], "jellyBounce", [0, 100, 0],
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

DefaultSettings(fallbackEdge := "left") {
    edge := RegExMatch(fallbackEdge, "i)^(left|right|top|bottom)$") ? StrLower(fallbackEdge) : "left"
    return {edge: edge, magEnabled: true, magMaxScale: 1.44, magLift: 13, magRadius: 1.65,
        glassOpacity: 88, breathLevel: 1, breathScale: 40, hideDelayMs: 400, popoverDelayMs: 180,
        expandMs: 420, collapseMs: 280, jellyBounce: 40,
        showTelemetryPill: true, showSecondIsland: true, quotaRefreshSec: 60, contextRefreshSec: 5,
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
        value := IsNumber(s.%key%) ? Number(s.%key%) : defaults.%key%
        s.%key% := Round(Min(bounds[2], Max(bounds[1], value)), bounds[3])
    }
    for key in ["magEnabled", "showTelemetryPill", "showSecondIsland", "showPaceTicks"]
        s.%key% := !RegExMatch(s.%key%, "i)^(0|false|off|no)$")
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
        islandOpenMs: Max(110, Min(620, Round(240 * openRatio))),
        islandCloseMs: Max(110, Min(620, Round(150 * closeRatio))),
        popOpenMs: Max(100, Min(560, Round(220 * openRatio))),
        popCloseMs: Max(100, Min(560, Round(140 * closeRatio)))
    }
}

ShowPaceTicks(frame) => !frame.HasOwnProp("showPaceTicks") || frame.showPaceTicks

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
                ["glassOpacity", "Glass Opacity", "%"], ["breathLevel", "Collapsed Breathing", ["Off", "Subtle", "Vivid"]],
                ["breathScale", "Breath Stretch", "%"]]
        case "Behavior":
            rows := [["expandMs", "Expand Duration", " ms"], ["collapseMs", "Collapse Duration", " ms"],
                ["jellyBounce", "Spring Bounce", "%"], ["hideDelayMs", "Auto-Hide Delay", " ms"], ["popoverDelayMs", "Popover Delay", " ms"],
                ["showTelemetryPill", "Collapsed Telemetry Bar"], ["showSecondIsland", "Expanded Context Island"],
                ["startup", "Launch at Startup"]]
        case "Telemetry":
            rows := [["quotaRefreshSec", "Quota Refresh", " s"], ["contextRefreshSec", "Context Refresh", " s"],
                ["showPaceTicks", "Reset-Time Pace Ticks"], ["warnTokensK", "High Context Tokens", "k"],
                ["critTokensK", "Compact Context Tokens", "k"], ["warnPct", "High Context Ratio", "%"],
                ["critPct", "Compact Context Ratio", "%"]]
        case "Apps":
            for i, app in appData.orderedAll {
                y := 87 + (i - 1) * 35
                enabled := !appData.disabled.Has(app.name)
                layout.rows.Push({name: app.name, y: y, enabled: enabled})
                Add("up." i, "button", 466, y + 5, 28, 24, "↑", i = 1)
                Add("down." i, "button", 500, y + 5, 28, 24, "↓", i = appData.orderedAll.Length)
                Add("app." i, "toggle", 546, y + 6, 40, 22, "", enabled && appData.enabled.Length = 1).value := enabled
            }
            return layout
    }
    rowStep := rows.Length > 7 ? 49 : 55
    layout.rowStep := rowStep
    for i, row in rows {
        key := row[1], y := 63 + Round(rowStep / 2) + (i - 1) * rowStep
        layout.rows.Push({label: row[2], y: y})
        if row.Length = 2 {
            Add(key, "toggle", 546, y - 11, 40, 22).value := key = "startup" ? false : settings.%key%
        } else if IsObject(row[3]) {
            w := key = "edge" ? 58 : 64
            for j, label in row[3] {
                x := 586 - (row[3].Length - j + 1) * w
                part := Add(key "." j, "segment", x, y - 15, w, 30, label)
                part.value := key = "edge" ? StrLower(label) : j - 1
                part.selected := settings.%key% = part.value
            }
        } else {
            slider := Add(key, "slider", 383, y - 16, 124, 32)
            bounds := SettingRanges()[key]
            slider.lo := bounds[1], slider.hi := bounds[2], slider.digits := bounds[3]
            slider.value := settings.%key%, slider.unit := row[3]
            val := Add("val." key, "value", 521, y - 14, 66, 28)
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
        if DockContains(c, x, y)
            return c.locked ? "" : key
    }
    return ""
}

PaintSettingsGlass(frame, g) {
    layout := frame.layout, tab := layout.tab
    Gp("ScaleWorldTransform", "Ptr", g, "Float", layout.scale, "Float", layout.scale, "Int", 0)
    white := 0xFFF6F8FF, muted := 0xFFB1BFD4
    GlassShape(g, 1, 1, 618, 474, 24, 0xF3374258, 0x77FFFFFF, 1, 0xF3121621)
    GlassShape(g, 4, 4, 612, 468, 21, 0, 0x13FFFFFF)
    GlassShape(g, 168, 7, 445, 462, 19, 0x82101522, 0x23FFFFFF, 1, 0x50171C2A)
    if frame.badge
        GlassImage(g, frame.badge, 21, 24, 26, 26)
    else
        DrawGearIcon(g, 34, 37, 11, white)
    GlassText(g, "AI Dock", 56, 15, 105, 24, 16, 1, white)
    GlassText(g, "Settings", 56, 37, 100, 19, 12, 0, muted)
    GlassText(g, tab, 193, 12, 350, 36, 20, 1, white)
    GlassText(g, frame.status, 12, 383, 144, 24, 11, 1, frame.status = "Saved" ? 0xFF66E8BA : muted, 1)
    if tab = "Apps" {
        GlassText(g, "Dock Apps", 194, 56, 200, 24, 13, 1, muted)
        GlassShape(g, 186, 86, 410, 247, 15, 0x10FFFFFF, 0x1DFFFFFF)
        for i, row in layout.rows {
            y := row.y, icon := frame.icons.Get(row.name, 0)
            if i > 1
                GlassShape(g, 202, y, 377, 1, 0, 0x14FFFFFF)
            if icon
                GlassImage(g, icon, 202, y + 8, 18, 18, row.enabled ? 1 : 0.48)
            GlassText(g, row.name, 231, y, 132, 34, 13, 1, row.enabled ? white : muted)
            if IsTelemetryApp(row.name) {
                GlassShape(g, 368, y + 7, 77, 20, 10, 0x2541D8CB, 0x2952EBD1)
                GlassText(g, "Telemetry", 368, y + 7, 77, 20, 10, 1, 0xFF8EEBD8, 1)
            }
        }
        GlassText(g, "Shortcuts (Read-Only)", 194, 341, 310, 24, 13, 1, muted)
        for i, pair in [["Previous AI", "PgUp"], ["Next AI", "PgDn"], ["Show / Hide Dock", "Home"], ["Switch Last Two", "End"]] {
            x := 189 + Mod(i - 1, 2) * 207, y := 373 + ((i - 1) // 2) * 40
            GlassText(g, pair[1], x, y, 98, 27, 10.5, 0, white)
            GlassShape(g, x + 99, y, 99, 27, 8, 0x25FFFFFF, 0x34FFFFFF, 1, 0x0FFFFFFF)
            GlassText(g, "Ctrl+Alt+" pair[2], x + 99, y, 99, 27, 10.5, 1, white, 1)
        }
    } else {
        step := layout.HasOwnProp("rowStep") ? layout.rowStep : 55
        GlassShape(g, 186, 63, 410, layout.rows.Length * step, 16, 0x12FFFFFF, 0x22FFFFFF, 1, 0x08FFFFFF)
        for i, row in layout.rows {
            if i > 1 {
                y := row.y - Round(step / 2)
                GlassShape(g, 200, y, 382, 1, 0, 0x17FFFFFF)
            }
            GlassText(g, row.label, 201, row.y - 15, 179, 30, 12.5, 1, white)
        }
    }
    for key, c in layout.controls {
        x := c.x, y := c.y, w := c.w, h := c.h, cy := y + h / 2
        hot := key = frame.hoverKey
        ink := c.locked ? 0x54FFFFFF : white
        switch c.kind {
            case "tab":
                selected := tab = c.label
                if selected || hot
                    GlassShape(g, x, y, w, h, 11, selected ? 0xCE458CFD : 0x19FFFFFF,
                        selected ? 0x58FFFFFF : 0, 1, selected ? 0xCF2462DA : 0x0FFFFFFF)
                if c.label = "Appearance"
                    DrawGearIcon(g, x + 17, cy, 7, selected ? white : muted)
                else
                    GlassText(g, c.label = "Apps" ? "▦" : c.label = "Behavior" ? "↔" : "◴", x + 5, y, 24, h, 16, 0, selected ? white : muted, 1)
                GlassText(g, c.label, x + 33, y, w - 34, h, 13, 1, selected || hot ? white : muted)
            case "toggle":
                GlassShape(g, x, y, w, h, 11, c.locked ? 0x5544DAAB : c.value ? 0xFF26C593 : 0x486F809F,
                    hot ? 0xCCFFFFFF : 0x42FFFFFF)
                GlassDisc(g, x + (c.value ? 29 : 11), cy + 1, 9, 0x37000000)
                GlassDisc(g, x + (c.value ? 29 : 11), cy, 8.5, ink)
            case "slider":
                pos := w * (c.value - c.lo) / (c.hi - c.lo)
                GlassShape(g, x, cy - 2, w, 4, 2, 0x42FFFFFF)
                if pos > 0
                    GlassShape(g, x, cy - 2, Max(4, pos), 4, 2, 0xFF69AEFF)
                GlassDisc(g, x + pos, cy, hot ? 14 : 11, hot ? 0x534696FF : 0x274696FF)
                GlassDisc(g, x + pos, cy + 1, 8, 0x54000000)
                GlassDisc(g, x + pos, cy, 7.5, white)
            case "value":
                editing := frame.HasOwnProp("editKey") && frame.editKey = c.targetKey
                if editing {
                    GlassShape(g, x - 2, y - 2, w + 4, h + 4, 10, 0x2A4696FF)
                    GlassShape(g, x, y, w, h, 8, 0xE6141B2B, 0xEE69AEFF, 1.5)
                    text := frame.HasOwnProp("editText") ? frame.editText : ""
                    selected := frame.HasOwnProp("editSelectAll") && frame.editSelectAll
                    if selected && text != ""
                        GlassShape(g, x + 7, y + 4, w - 14, h - 8, 5, 0x883B82F6)
                    GlassText(g, text, x + 4, y, w - 8, h, 12, 1, white, 1)
                    if !selected && frame.HasOwnProp("caretOn") && frame.caretOn {
                        cx := Min(x + w - 8, Max(x + 8, x + w / 2 + StrLen(text) * 3.5 + 1.5))
                        GlassShape(g, cx, y + 6, 1.5, h - 12, 0.75, white)
                    }
                } else {
                    GlassShape(g, x, y, w, h, 8, hot ? 0x26FFFFFF : 0x16FFFFFF, hot ? 0x7269AEFF : 0x24FFFFFF, 1)
                    GlassText(g, c.label, x + 2, y, w - 4, h, 12, 1, hot ? white : 0xFFBCDCFF, 1)
                }
            case "segment":
                GlassShape(g, x, y, w, h, 9, c.selected ? 0xDD397EED : hot ? 0x27FFFFFF : 0x12FFFFFF,
                    c.selected ? 0x69FFFFFF : 0x15FFFFFF)
                GlassText(g, c.label, x, y, w, h, 11.5, 1, ink, 1)
            case "close", "button":
                GlassShape(g, x, y, w, h, h / 2, hot ? (key = "close" ? 0xDEEF6262 : 0x3FFFFFFF) : 0x16FFFFFF, 0x24FFFFFF)
                GlassText(g, c.label, x, y - 1, w, h, key = "reset" ? 12 : 16, 1, ink, 1)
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
    Gp("ScaleWorldTransform", "Ptr", g, "Float", layout.scale, "Float", layout.scale, "Int", 0)
    glassOpacity := frame.HasOwnProp("glassOpacity") ? frame.glassOpacity : 88
    op := Min(1.0, Max(0.55, glassOpacity / 100.0))
    GlassShape(g, 1, 1, 204, 160, 16, Argb(Round(236 * op), "2A3346"), 0x6AFFFFFF, 1, Argb(Round(244 * op), "111622"))
    GlassShape(g, 3, 3, 200, 156, 14, 0, 0x18FFFFFF, 1)
    GlassShape(g, 18, 2, 170, 2, 1, 0x22FFFFFF)
    GlassShape(g, 16, layout.dividerY, 174, 1, 0, 0x22FFFFFF)
    for item in layout.items {
        hot := item.key = frame.hoverKey
        pressed := hot && frame.HasOwnProp("pressKey") && frame.pressKey = item.key
        if hot
            GlassShape(g, item.x, item.y, item.w, item.h, 10, pressed ? 0xCC2563EB : 0xD83B82F6,
                0x58FFFFFF, 1, pressed ? 0xCC1D4ED8 : 0xD02563EB)
        cx := item.x + 17, cy := item.y + item.h / 2
        color := hot ? 0xFFFFFFFF : 0xFFC7D5E8
        switch item.icon {
            case "gear": DrawGearIcon(g, cx, cy, 6.2, color)
            case "pin":
                if item.checked
                    GlassDisc(g, cx, cy, 7.2, 0x3634D399)
                GlassDisc(g, cx, cy, 4.2, item.checked ? 0xFF34D399 : (hot ? 0xE6FFFFFF : 0x709FB0C8))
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
        this.owner := owner, this.scale := owner.scale
        this.gui := Gui("-Caption +AlwaysOnTop +ToolWindow +E0x80000 +E0x08000000 -DPIScale", "AI Dock Menu")
        this.surface := LayeredSurface()
        this.opened := this.escapeBound := false
        this.motion := this.t := this.curRect := this.cacheBmp := 0
        this.cacheKey := this.hoverKey := this.pressKey := ""
        this.escape := ObjBindMethod(this, "OnEscape")
        this.mouseHandler := ObjBindMethod(this, "Mouse")
        this.messages := [0x200, 0x201, 0x202, 0x2A3]
        for msg in this.messages
            OnMessage(msg, this.mouseHandler)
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
        bmp := this.cacheBmp, this.cacheBmp := 0, this.cacheKey := ""
        DisposeCachedBitmap(&bmp)
    }

    EnsureCache() {
        sticky := this.owner.dockState.stickyOpen, opacity := this.owner.settings.glassOpacity
        key := this.scale "|" sticky "|" opacity "|" this.hoverKey "|" this.pressKey
        if this.cacheBmp && this.cacheKey = key
            return false
        this.ReleaseCache()
        this.layout := BuildContextMenuLayout(sticky, this.scale)
        frame := {layout: this.layout, hoverKey: this.hoverKey, pressKey: this.pressKey, glassOpacity: opacity}
        this.cacheBmp := RenderToCachedBitmap(this.fullRect.w, this.fullRect.h, PaintContextMenuGlass.Bind(frame))
        this.cacheKey := key
        return true
    }

    Open(anchorX, anchorY) {
        Critical()
        this.scale := this.owner.scale
        this.fullRect := ComputeContextMenuRect(anchorX, anchorY, this.owner.edge, this.owner.wa, this.scale)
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
        Critical()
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

    Step(now) {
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
        if !this.EnsureCache() && !moving
            return
        this.curRect := ComputeContextMenuAnimatedRect(this.fullRect, this.scale, this.t)
        alpha := Min(1.0, Max(0.0, this.t * 1.15))
        this.surface.PresentBitmap(this.cacheBmp, this.curRect, this.gui.Hwnd, alpha)
    }

    Mouse(wParam, lParam, msg, hwnd) {
        if hwnd != this.gui.Hwnd || !this.opened
            return
        Critical()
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

ComputeSettingsAnimatedRect(fullRect, scale, t, fromPt := 0) {
    s := 0.86 + 0.14 * t
    w := Max(2, Round(fullRect.w * s)), h := Max(2, Round(fullRect.h * s))
    cx := fullRect.x + fullRect.w / 2, cy := fullRect.y + fullRect.h / 2
    limit := 70 * scale
    dx := fromPt ? Min(limit, Max(-limit, fromPt.x - cx)) : 0
    dy := fromPt ? Min(limit, Max(-limit, fromPt.y - cy)) : 18 * scale
    return {x: Round(cx - w / 2 + dx * (1 - t)), y: Round(cy - h / 2 + dy * (1 - t)), w: w, h: h}
}

class SettingsWindow {
    __New(owner, onApply) {
        this.owner := owner, this.onApply := onApply
        this.scale := owner.scale
        this.tab := "Appearance", this.status := this.hoverKey := this.captureKey := ""
        this.visible := this.closing := this.dirty := false
        this.animT := this.animMotion := this.animOrigin := this.animCacheBmp := 0
        this.animTimer := ObjBindMethod(this, "StepAnim")
        this.surface := LayeredSurface()
        this.gui := Gui("-Caption +E0x80000 -DPIScale", "AI Dock Settings")
        try DllCall("imm32\ImmAssociateContext", "Ptr", this.gui.Hwnd, "Ptr", 0, "Ptr")
        this.editKey := this.editText := ""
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
        for i, size in [16, 32] {
            px := Round(size * this.scale)
            icon := DllCall("LoadImageW", "Ptr", 0, "Str", A_ScriptDir "\icons\ai-dock.ico",
                "UInt", 1, "Int", px, "Int", px, "UInt", 0x10, "Ptr")
            if icon {
                this.handles.Push(icon)
                DllCall("SendMessageW", "Ptr", this.gui.Hwnd, "UInt", 0x80, "Ptr", i - 1, "Ptr", icon)
            }
        }
        this.badge := LoadDockIcons([{icon: A_ScriptDir "\icons\ai-dock.png"}])[1]
        this.saveTimer := ObjBindMethod(this, "Flush")
        this.mouseHandler := ObjBindMethod(this, "Mouse")
        this.messages := [0x201, 0x200, 0x202, 0x2A3, 0x215]
        for msg in this.messages
            OnMessage(msg, this.mouseHandler)
        this.escape := ObjBindMethod(this, "OnEscape")
        this.BindEscape("On")
    }

    BindEscape(mode) {
        HotIfWinActive("ahk_id " this.gui.Hwnd)
        try Hotkey("Esc", this.escape, mode)
        finally HotIfWinActive()
    }

    ReleaseAnimCache() {
        bmp := this.animCacheBmp, this.animCacheBmp := 0
        DisposeCachedBitmap(&bmp)
    }

    RenderSnapshot() {
        this.ReleaseAnimCache()
        this.animCacheBmp := RenderToCachedBitmap(this.rect.w, this.rect.h, PaintSettingsGlass.Bind(this.BuildFrame()))
        return this.animCacheBmp
    }

    Show(fromPt := 0) {
        Critical()
        if !this.visible {
            if !this.closing {
                wa := this.owner.wa, r := this.rect
                r.x := wa.l + (wa.r - wa.l - r.w) // 2
                r.y := wa.t + (wa.b - wa.t - r.h) // 2
                this.animOrigin := fromPt
                this.animT := 0
            }
            this.settings := CloneSettings(this.owner.settings)
            this.visible := true, this.closing := false
            this.RenderSnapshot()
            this.PresentAnimFrame()
            r := this.curRect
            this.gui.Show("x" r.x " y" r.y " w" r.w " h" r.h)
            this.animMotion := {from: this.animT, to: 1, start: NowMs()}
            SetTimer(this.animTimer, 8)
        } else {
            this.Sync()
        }
        try WinActivate(this.gui.Hwnd)
    }

    PresentAnimFrame() {
        this.curRect := ComputeSettingsAnimatedRect(this.rect, this.scale, this.animT, this.animOrigin)
        alpha := Min(1.0, Max(0.0, this.animT * 1.15))
        this.surface.PresentBitmap(this.animCacheBmp, this.curRect, this.gui.Hwnd, alpha)
    }

    StepAnim(*) {
        Critical()
        if !this.animMotion
            return
        durs := ComputeAnimDurations(this.owner.settings)
        bounce := this.owner.settings.jellyBounce
        step := StepPopoverMotion(this.animMotion, NowMs(), durs.popOpenMs, durs.popCloseMs, bounce, bounce)
        this.animT := step.t
        if !step.done
            return this.PresentAnimFrame()
        if this.animMotion.to < 1
            return this.HideImmediate()
        SetTimer(this.animTimer, 0)
        this.animMotion := 0
        this.ReleaseAnimCache()
        this.Paint()
    }

    Sync() {
        this.settings := CloneSettings(this.owner.settings)
        this.Paint()
    }

    BuildFrame() {
        this.appData := ResolveEffectiveApps(this.owner.allApps, this.settings)
        this.layout := BuildSettingsLayout(this.tab, this.settings, this.appData, this.scale)
        if this.tab = "Behavior"
            this.layout.controls["startup"].value := this.owner.IsStartupEnabled()
        return {layout: this.layout, hoverKey: this.hoverKey, status: this.status,
            editKey: this.editKey, editText: this.editText, editSelectAll: this.editSelectAll, caretOn: this.caretOn,
            icons: this.owner.allIcons, badge: this.badge}
    }

    Paint() {
        if !this.visible
            return
        if this.animMotion {
            this.RenderSnapshot()
            return this.PresentAnimFrame()
        }
        this.curRect := this.rect
        this.surface.PresentPainted(this.rect, PaintSettingsGlass.Bind(this.BuildFrame()), this.gui.Hwnd)
    }

    Apply(rebuild := false, defer := false) {
        ClampSettings(this.settings)
        this.onApply.Call(CloneSettings(this.settings), rebuild, false)
        this.dirty := true, this.status := ""
        if defer {
            SetTimer(this.saveTimer, -180)
            this.Paint()
        } else
            this.Flush()
    }

    Flush(*) {
        Critical()
        SetTimer(this.saveTimer, 0)
        if !this.dirty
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
            this.Flush()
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
        if this.previewed {
            this.settings := this.editOriginal
            this.onApply.Call(CloneSettings(this.settings), false, false)
        }
        this.EndEdit()
        this.Paint()
    }

    StepSetting(key, dir) {
        if this.editKey != key
            this.CommitEdit()
        editing := this.editKey = key
        parsed := editing ? ParseAndClampSettingInput(key, this.editText) : {ok: false}
        current := parsed.ok ? parsed.value : this.settings.%key%
        bounds := SettingRanges()[key]
        this.settings.%key% := Round(Min(bounds[2], Max(bounds[1], current + dir * SettingStepSize(key))), bounds[3])
        if !editing
            return this.Apply(false, true)
        ; Preview without saving so Escape also restores linked thresholds.
        ClampSettings(this.settings)
        this.previewed := true
        this.onApply.Call(CloneSettings(this.settings), false, false)
        this.editText := bounds[3] ? Format("{:.2f}", this.settings.%key%) : String(this.settings.%key%)
        this.editSelectAll := this.caretOn := true
        this.Paint()
    }

    ToggleCaret(*) {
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
        Critical()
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
                x := (((lParam << 48) >> 48) - r.x) * this.rect.w / r.w
                y := (((lParam << 32) >> 48) - r.y) * this.rect.h / r.h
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
                this.tab := c.label
                return this.Paint()
            case "reset":
                this.settings := DefaultSettings()
                return this.Apply(true)
            case "startup":
                if !this.owner.SetStartupEnabled(!c.value) {
                    this.status := "Startup failed"
                    return this.Paint()
                }
                return this.Apply()
            case "app":
                name := this.appData.orderedAll[parts[2]].name
                if c.value
                    s.disabledApps[name] := true
                else
                    s.disabledApps.Delete(name)
                return this.Apply(true)
            case "up", "down":
                order := this.appData.orderedAll.Clone()
                i := Integer(parts[2])
                order.InsertAt(i + (parts[1] = "up" ? -1 : 1), order.RemoveAt(i))
                s.appOrder := []
                for app in order
                    s.appOrder.Push(app.name)
                return this.Apply(true)
            default:
                key := parts[1]
                s.%key% := c.kind = "segment" ? c.value : !c.value
                this.Apply()
        }
    }

    Slide(x) {
        key := this.captureKey, c := this.layout.controls[key]
        t := Max(0, Min(1, (x / this.scale - c.x) / c.w))
        value := Round(c.lo + (c.hi - c.lo) * t, c.digits)
        if value != this.settings.%key% {
            this.settings.%key% := value
            this.Apply(false, true)
        }
    }

    EndCapture() {
        this.captureKey := ""
        if DllCall("GetCapture", "Ptr") = this.gui.Hwnd
            DllCall("ReleaseCapture")
        this.Flush()
    }

    Mouse(wParam, lParam, msg, hwnd) {
        if hwnd != this.gui.Hwnd || !this.visible
            return
        Critical()
        if msg = 0x215 {
            if this.captureKey != ""
                this.EndCapture()
            return
        }
        if msg = 0x2A3 {
            this.hoverKey := ""
            this.Paint()
            return
        }
        x := (lParam << 48) >> 48, y := (lParam << 32) >> 48
        if this.animMotion {
            x *= this.rect.w / this.curRect.w
            y *= this.rect.h / this.curRect.h
        }
        if msg = 0x202 {
            if this.captureKey != "" {
                if this.captureKey != "drag"
                    this.Slide(x)
                this.EndCapture()
            }
            return 0
        }
        if this.captureKey = "drag" {
            r := this.rect
            r.x += Round(x - this.grabX), r.y += Round(y - this.grabY)
            if this.animMotion
                this.PresentAnimFrame()
            else
                DllCall("SetWindowPos", "Ptr", hwnd, "Ptr", 0, "Int", r.x, "Int", r.y, "Int", 0, "Int", 0, "UInt", 0x15)
            return 0
        }
        if this.captureKey != "" {
            this.Slide(x)
            return 0
        }
        hit := SettingsHitTest(this.layout, x, y)
        if msg = 0x201 && this.editKey != "" && hit != "val." this.editKey
            this.CommitEdit()
        if msg = 0x200 {
            track := Buffer(16 + A_PtrSize, 0)
            NumPut("UInt", track.Size, "UInt", 2, "Ptr", hwnd, track)
            DllCall("TrackMouseEvent", "Ptr", track)
            if hit != this.hoverKey {
                this.hoverKey := hit
                this.Paint()
            }
        } else if hit != "" {
            c := this.layout.controls[hit]
            if hit = "drag" || c.kind = "slider" {
                this.captureKey := hit, this.grabX := x, this.grabY := y
                DllCall("SetCapture", "Ptr", hwnd)
                if hit != "drag"
                    this.Slide(x)
            } else
                this.Click(c)
            return 0
        }
    }

    Hide(*) {
        Critical()
        if !DllCall("IsWindowVisible", "Ptr", this.gui.Hwnd)
            return this.HideImmediate()
        if this.closing
            return true
        this.visible := false
        this.hoverKey := ""
        this.CommitEdit()
        this.EndCapture()
        this.closing := true
        this.RenderSnapshot()
        this.animMotion := {from: this.animT, to: 0, start: NowMs()}
        SetTimer(this.animTimer, 8)
        return true
    }

    HideImmediate() {
        SetTimer(this.animTimer, 0)
        this.visible := this.closing := false
        this.animMotion := this.animOrigin := this.animT := 0
        this.curRect := this.rect
        this.hoverKey := ""
        this.CommitEdit()
        this.EndCapture()
        this.ReleaseAnimCache()
        this.gui.Hide()
        return true
    }

    Dispose() {
        this.HideImmediate()
        this.BindEscape("Off")
        SetTimer(this.caretTimer, 0)
        for msg in this.keyMessages
            OnMessage(msg, this.keyHandler, 0)
        for msg in this.messages
            OnMessage(msg, this.mouseHandler, 0)
        this.surface.Dispose()
        bmp := this.badge, this.badge := 0
        DisposeCachedBitmap(&bmp)
        this.gui.Destroy()
        for icon in this.handles
            DllCall("DestroyIcon", "Ptr", icon)
        this.handles := []
        this.animTimer := this.caretTimer := this.saveTimer := this.keyHandler := this.mouseHandler := this.escape := 0
        this.owner := this.onApply := 0
    }
}

TestSettingsAndUi(checks, apps, wa, process) {
    GdiCount() => DllCall("GetGuiResources", "Ptr", process, "UInt", 0, "UInt")
    for item in [["expandMs", " 550 MS ", 550], ["magRadius", "1.57x", 1.57], ["magLift", "12 px", 12],
        ["contextRefreshSec", "10 s", 10], ["warnTokensK", "80K", 80], ["glassOpacity", "92%", 92],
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
        Check(checks, !!FileExist(A_ScriptDir "\icons\ai-dock." ext), "Settings asset " ext)
    path := A_Temp "\ai-dock-settings-" DllCall("GetCurrentProcessId") ".ini"
    s := DefaultSettings("right")
    Check(checks, s.edge = "right" && s.magEnabled && s.magMaxScale = 1.44 && s.magLift = 13
        && s.magRadius = 1.65 && s.glassOpacity = 88 && s.breathLevel = 1 && s.breathScale = 40 && s.hideDelayMs = 400
        && s.expandMs = 420 && s.collapseMs = 280 && s.jellyBounce = 40
        && s.popoverDelayMs = 180 && s.showTelemetryPill && s.showSecondIsland && s.quotaRefreshSec = 60
        && s.contextRefreshSec = 5 && s.showPaceTicks && s.warnTokensK = 150 && s.critTokensK = 250
        && s.warnPct = 50 && s.critPct = 75 && !s.appOrder.Length && !s.disabledApps.Count, "Settings defaults")
    durs := ComputeAnimDurations({expandMs: 320, collapseMs: 190})
    Check(checks, durs.islandOpenMs = 240 && durs.islandCloseMs = 150 && durs.popOpenMs = 220
        && durs.popCloseMs = 140, "Legacy animation durations")
    durs := ComputeAnimDurations(s)
    Check(checks, durs.islandOpenMs > 240 && durs.islandCloseMs > 150 && durs.popOpenMs > 220
        && durs.popCloseMs > 140, "Default animation durations scale up")
    durs := ComputeAnimDurations({expandMs: 150, collapseMs: 800})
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
        s.expandMs := 510, s.collapseMs := 235, s.breathScale := 65
        SaveSettings(path, s)
        copy := LoadSettings(path)
        Check(checks, copy.edge = "right" && !copy.magEnabled && copy.magMaxScale = 1.44
            && copy.expandMs = 510 && copy.collapseMs = 235 && copy.breathScale = 65
            && copy.appOrder[4] = "Gemini" && copy.disabledApps.Has("GEMINI"), "Settings round trip")
        copy.critTokensK := 1, copy.warnTokensK := 999, copy.warnPct := 90, copy.critPct := 30
        copy.magMaxScale := 2, copy.magLift := -5, copy.hideDelayMs := 0, copy.contextRefreshSec := 90
        copy.expandMs := 50, copy.collapseMs := 1200, copy.breathScale := 150
        SaveSettings(path, copy)
        copy := LoadSettings(path)
        Check(checks, copy.warnTokensK = 300 && copy.critTokensK = 325 && copy.warnPct = 80 && copy.critPct = 85
            && copy.expandMs = 150 && copy.collapseMs = 800 && copy.breathScale = 100
            && copy.magMaxScale = 1.65 && !copy.magLift && copy.hideDelayMs = 100 && copy.contextRefreshSec = 30,
            "Settings clamp and replace")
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
                    clears := clears && distance > radius + Round(4.5 * scale) / 2
                    fits := fits && item.cx - radius > -canvas.padL && item.cy - radius > -canvas.padT
                        && item.cx + radius < full.w + canvas.padR && item.cy + radius < full.h + canvas.padB
                }
            }
        }
        Check(checks, hits, "Grip and first app " edge)
        Check(checks, clears, "Active dot clears ring stroke " edge)
        Check(checks, fits, "Maximum zoom and lift inside canvas " edge)
    }
    before := DllCall("GetGuiResources", "Ptr", process, "UInt", 0, "UInt")
    ; Exercise the real apply callback with inert timers and no desktop window scan.
    owner := {base: AIDock.Prototype, scale: 1.5, allApps: apps, allIcons: Map(), settings: DefaultSettings(),
        settingsPath: path, statePath: path ".state", appStateStore: Map(), wantedExes: Map(), magFrame: {},
        edge: "left", wa: wa, contexts: Map(), contextRevision: 0, lastContextRefresh: 0, expandT: 1, expandMotion: 0,
        pillMorphT: 0, islandRect: 0, popVisible: false, dockCacheBmp: 0, pillCacheBmp: 0, islandCacheBmp: 0,
        popCacheBmp: 0, framePeriod: 8, quotaTimer: (*) => 0, startupLink: path ".lnk", dragging: false,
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
            layout := BuildContextMenuLayout(true, scale)
            valid := layout.items.Length = 4 && layout.items[2].checked && !BuildContextMenuLayout(false, scale).items[2].checked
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
        source := {x: -1000, y: 2000}
        pulled := ComputeSettingsAnimatedRect(win.rect, win.scale, 0, source)
        plain := ComputeSettingsAnimatedRect(win.rect, win.scale, 0)
        over := ComputeSettingsAnimatedRect(win.rect, win.scale, peak, source)
        rest := ComputeSettingsAnimatedRect(win.rect, win.scale, 1, source)
        Check(checks, pulled.w < rest.w && pulled.x = plain.x - Round(70 * win.scale)
            && pulled.y = plain.y + Round(52 * win.scale) && over.w > rest.w && over.h > rest.h
            && rest.x = win.rect.x && rest.y = win.rect.y && rest.w = win.rect.w && rest.h = win.rect.h,
            "Settings directional pull, default offset and spring overshoot")
        baseline := GdiCount()
        full := ComputeContextMenuRect(-600, 300, "left", area, owner.scale)
        frame := {layout: BuildContextMenuLayout(true, owner.scale), hoverKey: "pin"}
        painted := DrawDockDib(full, PaintContextMenuGlass.Bind(frame))
        frame.pressKey := "pin", frame.glassOpacity := 55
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
            popup.Step(1000)
            Check(checks, popup.IsVisible() && !popup.IsAnimating() && popup.curRect.w = full.w
                && popup.surface.lastBmp = cached, "Menu settles using cached bitmap")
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
            popup.opened := true, popup.t := 1
            popup.Step(2000)
            popup.Close(true)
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
            valid := true
            for key, c in layout.controls {
                hit := SettingsHitTest(layout, (c.x + c.w / 2) * layout.scale, (c.y + c.h / 2) * layout.scale)
                valid := valid && hit = (c.locked ? "" : key)
            }
            Check(checks, valid, "Settings control geometry " tab)
            Check(checks, DrawDockDib(win.rect, PaintSettingsGlass.Bind(frame)), "Settings off-screen " tab)
            win.surface.PresentPainted(win.rect, PaintSettingsGlass.Bind(frame), win.gui.Hwnd)
        }
        owner.ApplySettings(false, true)
        win.Sync()
        baseline := GdiCount()
        win.visible := true, win.animOrigin := source
        win.RenderSnapshot()
        win.animMotion := {from: 0, to: 1, start: NowMs()}
        win.StepAnim()
        Check(checks, win.animCacheBmp && win.surface.lastBmp = win.animCacheBmp
            && !DllCall("IsWindowVisible", "Ptr", win.gui.Hwnd), "Settings hidden opening snapshot")
        win.animMotion.start -= 1000
        win.StepAnim()
        Check(checks, !win.animCacheBmp && !win.animMotion && win.animT = 1 && !win.surface.lastBmp
            && win.surface.lastW = win.rect.w, "Settings settles with full resolution repaint")
        win.visible := false, win.closing := true
        win.RenderSnapshot()
        win.animMotion := {from: 1, to: 0, start: NowMs() - 1000}
        win.StepAnim()
        Check(checks, !win.closing && !win.animMotion && !win.animCacheBmp && !win.animT, "Settings close releases snapshot")
        win.visible := true
        win.RenderSnapshot()
        win.animMotion := {from: 0, to: 1, start: NowMs()}
        win.HideImmediate()
        delta := GdiCount() - baseline
        Check(checks, !win.visible && !win.closing && !win.animMotion && !win.animCacheBmp && delta = 0
            && !DllCall("IsWindowVisible", "Ptr", win.gui.Hwnd) && foreground = DllCall("GetForegroundWindow", "Ptr"),
            "Settings animations hidden, focus preserved, GDI delta " delta)
        win.layout := BuildSettingsLayout("Appearance", win.settings, ResolveEffectiveApps(apps, win.settings), win.scale)
        win.captureKey := "magMaxScale"
        win.Slide(507 * win.scale)
        Check(checks, owner.settings.magMaxScale = 1.65 && win.dirty && !FileExist(path), "Live slider before save")
        win.EndCapture()
        Check(checks, !win.dirty && LoadSettings(path).magMaxScale = 1.65, "Slider release flush")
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
        Check(checks, LoadSettings(path).magRadius = 1.4 && win.editKey = "", "Focus loss commits decimal edit")
        win.StartEdit("magRadius")
        win.StepSetting("magRadius", 1)
        win.Mouse(0, Round(200 * win.scale) | (Round(100 * win.scale) << 16), 0x201, win.gui.Hwnd)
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
        Check(checks, owner.apps[1].name = apps[1].name && LoadSettings(path).magMaxScale = 1.44, "Reset restores defaults")
    } finally {
        win.Dispose()
        SetTimer(owner.quotaTimer, 0)
        owner.DisposeAllIcons()
        for filePath in [path, owner.statePath]
            if FileExist(filePath)
                FileDelete(filePath)
    }
    after := DllCall("GetGuiResources", "Ptr", process, "UInt", 0, "UInt")
    Check(checks, before = after, "Settings GDI handles before=" before " after=" after)
}
