; quota-extras.ahk - standalone glass widgets for the AI Dock quota panel.
;
;   PaintQuotaBattery(g, x, y, w, h, level, opacity := 1.0)
;   PaintBalancePill(g, x, y, w, h, data, opacity := 1.0)
;   RunQuotaExtrasChecks(checks)
;
; Host globals this file relies on (all defined in ai-dock.ahk):
;   Gp, GlassText, ScaleArgbAlpha, LerpArgb, RenderToCachedBitmap,
;   DisposeCachedBitmap, Check.
; Every GDI+ call goes through Gp(); nothing here DllCalls into gdiplus.
; The file is pure ASCII on purpose: glyphs such as the yen sign are built with Chr(),
; so the file reads the same with or without a UTF-8 BOM.
;
; One light source, upper left, on the same 37 degree axis as the quota tube:
; gradients run from the lit top-left corner to the shaded bottom-right corner.
; Corners are superellipses (n = 2.5), so a corner meets a straight edge without the
; curvature jump a circular arc leaves behind. Every fill is derived from the container
; outline inset by the wall, so the wall keeps one thickness along edge, corner and face.

QuotaExtrasCornerPoints(cx, cy, r, startDeg, steps, e) {
    points := []
    Loop steps + 1 {
        theta := (startDeg + 90.0 * (A_Index - 1) / steps) * 0.0174532925199433
        c := Cos(theta), s := Sin(theta)
        points.Push([cx + r * (c < 0 ? -1 : 1) * Abs(c) ** e,
            cy + r * (s < 0 ? -1 : 1) * Abs(s) ** e])
    }
    return points
}

; Closed outline of a superellipse-rounded rectangle.
; radii is a number or [topLeft, topRight, bottomRight, bottomLeft].
QuotaExtrasOutlinePoints(x, y, w, h, radii, n := 2.5, steps := 14) {
    if radii is Array
        rTL := radii[1], rTR := radii[2], rBR := radii[3], rBL := radii[4]
    else
        rTL := rTR := rBR := rBL := radii
    limit := Min(w / 2, h / 2)
    rTL := Max(0.0, Min(rTL, limit)), rTR := Max(0.0, Min(rTR, limit))
    rBR := Max(0.0, Min(rBR, limit)), rBL := Max(0.0, Min(rBL, limit))
    e := 2.0 / Max(1.0, n)
    points := []
    for corner in [[x + w - rTR, y + rTR, -90.0, rTR], [x + w - rBR, y + h - rBR, 0.0, rBR],
        [x + rBL, y + h - rBL, 90.0, rBL], [x + rTL, y + rTL, 180.0, rTL]]
        for point in QuotaExtrasCornerPoints(corner[1], corner[2], corner[4], corner[3], steps, e)
            points.Push(point)
    return points
}

; Open polyline of the right end only: top-right corner, right edge, bottom-right corner.
QuotaExtrasRightEndPoints(x, y, w, h, radii, n := 2.5, steps := 14) {
    points := QuotaExtrasOutlinePoints(x, y, w, h, radii, n, steps)
    head := []
    Loop 2 * (steps + 1)
        head.Push(points[A_Index])
    return head
}

QuotaExtrasPathFromPoints(points, closed := true) {
    pointBuffer := Buffer(points.Length * 8), path := 0
    for i, point in points
        NumPut("Float", point[1], "Float", point[2], pointBuffer, (i - 1) * 8)
    Gp("CreatePath", "Int", 0, "Ptr*", &path)
    try {
        Gp("AddPathLine2", "Ptr", path, "Ptr", pointBuffer, "Int", points.Length)
        if closed
            Gp("ClosePathFigure", "Ptr", path)
        return path
    } catch {
        if path
            Gp("DeletePath", "Ptr", path)
        throw
    }
}

QuotaExtrasWithPath(points, closed, paint) {
    path := QuotaExtrasPathFromPoints(points, closed)
    try paint(path)
    finally Gp("DeletePath", "Ptr", path)
}

QuotaExtrasGradientBrush(bounds, angleDeg, colors, positions) {
    box := Buffer(16), stops := Buffer(colors.Length * 4), offsets := Buffer(colors.Length * 4), brush := 0
    NumPut("Float", bounds.x, "Float", bounds.y, "Float", bounds.w, "Float", bounds.h, box)
    for i, color in colors {
        NumPut("UInt", color, stops, (i - 1) * 4)
        NumPut("Float", positions[i], offsets, (i - 1) * 4)
    }
    Gp("CreateLineBrushFromRectWithAngle", "Ptr", box, "UInt", colors[1], "UInt", colors[-1],
        "Float", angleDeg, "Int", 0, "Int", 3, "Ptr*", &brush)
    try Gp("SetLinePresetBlend", "Ptr", brush, "Ptr", stops, "Ptr", offsets, "Int", colors.Length)
    catch {
        Gp("DeleteBrush", "Ptr", brush)
        throw
    }
    return brush
}

QuotaExtrasFillGradient(g, path, bounds, angleDeg, colors, positions) {
    brush := 0
    try {
        brush := QuotaExtrasGradientBrush(bounds, angleDeg, colors, positions)
        Gp("FillPath", "Ptr", g, "Ptr", brush, "Ptr", path)
    } finally {
        if brush
            Gp("DeleteBrush", "Ptr", brush)
    }
}

QuotaExtrasStrokeGradient(g, path, bounds, angleDeg, width, colors, positions) {
    brush := pen := 0
    try {
        brush := QuotaExtrasGradientBrush(bounds, angleDeg, colors, positions)
        Gp("CreatePen2", "Ptr", brush, "Float", width, "Int", 2, "Ptr*", &pen)
        Gp("SetPenLineJoin", "Ptr", pen, "Int", 2)
        Gp("DrawPath", "Ptr", g, "Ptr", pen, "Ptr", path)
    } finally {
        if pen
            Gp("DeletePen", "Ptr", pen)
        if brush
            Gp("DeleteBrush", "Ptr", brush)
    }
}

QuotaExtrasStrokeSolid(g, path, width, color) {
    pen := 0
    try {
        Gp("CreatePen1", "UInt", color, "Float", width, "Int", 2, "Ptr*", &pen)
        Gp("SetPenLineJoin", "Ptr", pen, "Int", 2)
        Gp("SetPenStartCap", "Ptr", pen, "Int", 2)
        Gp("SetPenEndCap", "Ptr", pen, "Int", 2)
        Gp("DrawPath", "Ptr", g, "Ptr", pen, "Ptr", path)
    } finally {
        if pen
            Gp("DeletePen", "Ptr", pen)
    }
}

QuotaExtrasEllipse(g, cx, cy, rx, ry, color) {
    brush := 0
    try {
        Gp("CreateSolidFill", "UInt", color, "Ptr*", &brush)
        Gp("FillEllipse", "Ptr", g, "Ptr", brush, "Float", cx - rx, "Float", cy - ry,
            "Float", 2 * rx, "Float", 2 * ry)
    } finally {
        if brush
            Gp("DeleteBrush", "Ptr", brush)
    }
}

; Path-gradient soft falloff, the same trick PaintQuotaTubeShadow uses for the floor shadow.
QuotaExtrasPathGlow(g, path, color) {
    brush := 0
    try {
        Gp("CreatePathGradientFromPath", "Ptr", path, "Ptr*", &brush)
        edge := Buffer(4, 0), count := 1
        Gp("SetPathGradientCenterColor", "Ptr", brush, "UInt", color)
        Gp("SetPathGradientSurroundColorsWithCount", "Ptr", brush, "Ptr", edge, "Int*", &count)
        Gp("FillPath", "Ptr", g, "Ptr", brush, "Ptr", path)
    } finally {
        if brush
            Gp("DeleteBrush", "Ptr", brush)
    }
}

QuotaExtrasRoundGlow(g, cx, cy, r, color) {
    path := 0
    Gp("CreatePath", "Int", 0, "Ptr*", &path)
    try {
        Gp("AddPathEllipse", "Ptr", path, "Float", cx - r, "Float", cy - r, "Float", 2 * r, "Float", 2 * r)
        QuotaExtrasPathGlow(g, path, color)
    } finally {
        Gp("DeletePath", "Ptr", path)
    }
}

; Liquid colour by charge band: muted red, then amber, then emerald. Saturation stays
; below the quota ring accents so the battery never competes with the purple/blue tubes.
; The bands are flat, with a 5 percent crossfade at each edge: a wide amber-to-green blend
; would sit on olive for every level in between.
QuotaExtrasBatteryRgb(level) {
    low := 0xE0706A, mid := 0xE0B655, high := 0x3FC79B
    if level <= 0.20
        return low
    if level < 0.25
        return LerpArgb(low, mid, (level - 0.20) / 0.05) & 0xFFFFFF
    if level <= 0.55
        return mid
    if level < 0.60
        return LerpArgb(mid, high, (level - 0.55) / 0.05) & 0xFFFFFF
    return high
}

QuotaExtrasText(value) => IsObject(value) || value = "" ? "" : String(value)

QuotaExtrasField(data, name) {
    if !IsObject(data)
        return ""
    if data is Map
        return data.Has(name) ? data[name] : ""
    return data.HasOwnProp(name) ? data.%name% : ""
}

QuotaExtrasCurrencySymbol(unit) {
    switch unit {
        case "USD", "usd": return "$"
        case "RMB", "CNY", "rmb", "cny": return Chr(0xA5)
        case "EUR", "eur": return Chr(0x20AC)
        case "GBP", "gbp": return Chr(0xA3)
        case "JPY", "jpy": return Chr(0xA5)
        default: return unit = "" ? "" : unit " "
    }
}

QuotaExtrasMoney(value, symbol := "") {
    text := Format("{:.2f}", value)
    dot := InStr(text, ".")
    whole := dot ? SubStr(text, 1, dot - 1) : text
    fraction := dot ? SubStr(text, dot) : ""
    sign := ""
    if SubStr(whole, 1, 1) = "-" {
        sign := "-"
        whole := SubStr(whole, 2)
    }
    grouped := ""
    while StrLen(whole) > 3 {
        grouped := "," SubStr(whole, StrLen(whole) - 2) grouped
        whole := SubStr(whole, 1, StrLen(whole) - 3)
    }
    return sign symbol whole grouped fraction
}

QuotaExtrasPixel(bmp, x, y) {
    pixel := 0
    Gp("BitmapGetPixel", "Ptr", bmp, "Int", x, "Int", y, "UInt*", &pixel)
    return pixel
}

; Number of non-transparent samples inside the central 60 percent of a bitmap.
QuotaExtrasCoverage(bmp, w, h) {
    covered := 0
    Loop 9 {
        px := Round(w * (0.20 + 0.60 * (A_Index - 1) / 8))
        Loop 5 {
            py := Round(h * (0.20 + 0.60 * (A_Index - 1) / 4))
            if (QuotaExtrasPixel(bmp, px, py) >> 24) > 0
                covered += 1
        }
    }
    return covered
}

; ---------------------------------------------------------------------------
; Battery: glass body, positive terminal on the right, liquid inside.
; x, y, w, h describe the whole widget including the terminal.
; ---------------------------------------------------------------------------
PaintQuotaBattery(g, x, y, w, h, level, opacity := 1.0) {
    if !g || !(w > 0) || !(h > 0) || !(opacity > 0.003)
        return
    op := Min(1.0, Max(0.0, opacity))
    lvl := Min(1.0, Max(0.0, IsNumber(level) ? level : 0.0))
    Tint(argb) => ScaleArgbAlpha(argb, op)

    nubW := Max(1.2, Min(h * 0.105, w * 0.12))
    gap := Max(0.6, Min(h * 0.024, w * 0.02))
    body := {x: x, y: y, w: Max(2.0, w - nubW - gap), h: h}
    wall := Max(0.7, Min(h * 0.078, body.w * 0.2, h * 0.24))
    rOut := Min(body.h * 0.30, body.w / 2, body.h / 2)
    rIn := Max(0.0, rOut - wall)
    cav := {x: body.x + wall, y: body.y + wall, w: body.w - 2 * wall, h: body.h - 2 * wall}
    if cav.w < 1 || cav.h < 1
        return
    rimW := Max(0.9, Min(h * 0.032, wall * 0.55))
    rgb := QuotaExtrasBatteryRgb(lvl)
    ; A nearly empty cell warms its own rim.
    warn := Min(1.0, Max(0.0, (0.18 - lvl) / 0.18)) * 0.55
    Edge(argb) => ScaleArgbAlpha((LerpArgb(argb & 0xFFFFFF, 0xFB7185 & 0xFFFFFF, warn) & 0xFFFFFF)
        | (argb & 0xFF000000), op)

    ; 1. Floor shadow, pushed down and right by the upper-left light.
    pad := h * 0.05
    QuotaExtrasWithPath(QuotaExtrasOutlinePoints(body.x - pad + h * 0.03, body.y - pad + h * 0.10,
        body.w + 2 * pad, body.h + 2 * pad, rOut + pad, 2.5, 10), true,
        (path) => QuotaExtrasPathGlow(g, path, Tint(0x3C000000)))

    ; 2. Glass body: translucent, lit on the upper left, bounce light on the far side.
    QuotaExtrasWithPath(QuotaExtrasOutlinePoints(body.x, body.y, body.w, body.h, rOut), true,
        (path) => QuotaExtrasFillGradient(g, path, body, 37.0,
            [Tint(0x62E4F0FF), Tint(0x36A8BCD4), Tint(0x26344C66), Tint(0x4CA6C0DA)],
            [0.0, 0.35, 0.68, 1.0]))

    ; 3. Hollow channel, inset by the wall so the wall reads evenly thick.
    QuotaExtrasWithPath(QuotaExtrasOutlinePoints(cav.x, cav.y, cav.w, cav.h, rIn), true,
        (path) => QuotaExtrasFillGradient(g, path, cav, 37.0,
            [Tint(0x42101C2C), Tint(0x2E0B1424), Tint(0x200B1424)], [0.0, 0.5, 1.0]))

    ; 4. Liquid: same outline family as the channel, rounded head instead of a flat cut.
    if lvl > 0.004 {
        inset := Max(0.5, wall * 0.16)
        liq := {x: cav.x + inset, y: cav.y + inset, w: Max(0.6, (cav.w - 2 * inset) * lvl), h: cav.h - 2 * inset}
        if liq.w > 0.6 && liq.h > 0.6 {
            rL := Min(Max(0.0, rIn - inset), liq.w / 2, liq.h / 2)
            lit := LerpArgb(rgb, 0xF6F8FF, 0.20) & 0xFFFFFF
            shade := LerpArgb(rgb, 0x101D32, 0.14) & 0xFFFFFF
            QuotaExtrasWithPath(QuotaExtrasOutlinePoints(liq.x, liq.y, liq.w, liq.h, rL), true,
                (path) => QuotaExtrasFillGradient(g, path, liq, 90.0,
                    [Tint((0xE2 << 24) | lit), Tint((0xF2 << 24) | rgb), Tint((0xDC << 24) | shade)],
                    [0.0, 0.30, 1.0]))
            streak := {x: liq.x + liq.h * 0.24, y: liq.y + liq.h * 0.15,
                w: liq.w - liq.h * 0.48, h: liq.h * 0.20}
            if streak.w > 1.2 && streak.h > 0.6
                QuotaExtrasWithPath(QuotaExtrasOutlinePoints(streak.x, streak.y, streak.w, streak.h,
                    streak.h / 2, 2.5, 8), true,
                    (path) => QuotaExtrasFillGradient(g, path, streak, 0.0,
                        [Tint(0x00FFFFFF), Tint(0x8CFFFFFF), Tint(0x52FFFFFF), Tint(0x12FFFFFF)],
                        [0.0, 0.14, 0.6, 1.0]))
            ; The head is a free surface, so its bright line fades once the liquid reaches the wall.
            ; The line sits one half pen width inside the liquid, so no cap pokes past the surface.
            headW := Max(0.8, rimW * 0.9)
            headAlpha := 1.0 - 0.6 * Min(1.0, Max(0.0, (lvl - 0.90) / 0.10))
            if liq.h - headW > 1 && liq.w - headW / 2 > 1
                QuotaExtrasWithPath(QuotaExtrasRightEndPoints(liq.x, liq.y + headW / 2,
                    liq.w - headW / 2, liq.h - headW, Max(0.0, rL - headW / 2)), false,
                    (path) => QuotaExtrasStrokeSolid(g, path, headW,
                        ScaleArgbAlpha(0xC2F2FAFF, op * headAlpha)))
        }
    }

    ; 5. Inner wall edge: shadow on the lit side, transmitted light on the far side.
    QuotaExtrasWithPath(QuotaExtrasOutlinePoints(cav.x, cav.y, cav.w, cav.h, rIn), true,
        (path) => QuotaExtrasStrokeGradient(g, path, cav, 37.0, Max(0.8, rimW * 0.75),
            [Tint(0x70101C2C), Tint(0x1A000000), Tint(0x5EE6F1FF)], [0.0, 0.5, 1.0]))

    ; 6. Outer wall edge, the brightest line of the widget.
    QuotaExtrasWithPath(QuotaExtrasOutlinePoints(body.x, body.y, body.w, body.h, rOut), true,
        (path) => QuotaExtrasStrokeGradient(g, path, body, 37.0, rimW,
            [Edge(0xD6FFFFFF), Edge(0x8CF2FAFF), Edge(0x40A8BCD4), Edge(0x8AE6F1FF)],
            [0.0, 0.32, 0.68, 1.0]))

    ; 7. Positive terminal.
    nubH := Max(1.0, h * 0.42)
    nub := {x: body.x + body.w + gap, y: y + (h - nubH) / 2, w: nubW, h: nubH}
    if nub.w > 0.5 {
        nubR := Min(nub.w / 2, nub.h / 2)
        QuotaExtrasWithPath(QuotaExtrasOutlinePoints(nub.x, nub.y, nub.w, nub.h, nubR, 2.5, 8), true,
            (path) => QuotaExtrasFillGradient(g, path, nub, 37.0,
                [Tint(0x6CE4F0FF), Tint(0x3AA8BCD4), Tint(0x2A344C66), Tint(0x50A6C0DA)],
                [0.0, 0.35, 0.68, 1.0]))
        QuotaExtrasWithPath(QuotaExtrasOutlinePoints(nub.x, nub.y, nub.w, nub.h, nubR, 2.5, 8), true,
            (path) => QuotaExtrasStrokeGradient(g, path, nub, 37.0, Max(0.8, rimW * 0.8),
                [Edge(0xC8FFFFFF), Edge(0x70F2FAFF), Edge(0x38A8BCD4), Edge(0x7AE6F1FF)],
                [0.0, 0.32, 0.68, 1.0]))
    }
}

; ---------------------------------------------------------------------------
; Balance pill: glass capsule, status dot, amount and a small second line.
; data = {balance: 222.03, unit: "USD", rate: 22.20, rateUnit: "RMB", updatedAt: "10:30"}
; ---------------------------------------------------------------------------
PaintBalancePill(g, x, y, w, h, data, opacity := 1.0) {
    if !g || !(w > 0) || !(h > 0) || !(opacity > 0.003)
        return
    op := Min(1.0, Max(0.0, opacity))
    Tint(argb) => ScaleArgbAlpha(argb, op)

    hasBalance := false, balance := 0.0, hasRate := false, rate := 0.0
    unit := QuotaExtrasText(QuotaExtrasField(data, "unit"))
    rateUnit := QuotaExtrasText(QuotaExtrasField(data, "rateUnit"))
    updatedAt := QuotaExtrasText(QuotaExtrasField(data, "updatedAt"))
    rawBalance := QuotaExtrasField(data, "balance")
    rawRate := QuotaExtrasField(data, "rate")
    if IsNumber(rawBalance)
        hasBalance := true, balance := Number(rawBalance)
    if IsNumber(rawRate)
        hasRate := true, rate := Number(rawRate)

    symbol := QuotaExtrasCurrencySymbol(unit)
    main := hasBalance ? QuotaExtrasMoney(balance, symbol) : (symbol != "" ? symbol " --" : "--")
    sub := ""
    if hasBalance && hasRate
        sub := Chr(0x2248) " " QuotaExtrasMoney(balance * rate, QuotaExtrasCurrencySymbol(rateUnit))
    if updatedAt != ""
        sub .= (sub != "" ? " " Chr(0xB7) " " : "") updatedAt

    r := Min(h / 2, w / 2)
    bounds := {x: x, y: y, w: w, h: h}
    rimW := Max(1.0, Min(h * 0.03, 3.0))
    inner := {x: x + rimW, y: y + rimW, w: w - 2 * rimW, h: h - 2 * rimW}

    QuotaExtrasWithPath(QuotaExtrasOutlinePoints(x, y, w, h, r, 2.5, 16), true,
        (path) => QuotaExtrasFillGradient(g, path, bounds, 37.0,
            [Tint(0x56E4F0FF), Tint(0x32A8BCD4), Tint(0x24344C66), Tint(0x44A6C0DA)],
            [0.0, 0.35, 0.68, 1.0]))
    if inner.w > 1 && inner.h > 1
        QuotaExtrasWithPath(QuotaExtrasOutlinePoints(inner.x, inner.y, inner.w, inner.h,
            Max(0.0, r - rimW), 2.5, 16), true,
            (path) => QuotaExtrasStrokeGradient(g, path, inner, 37.0, Max(0.8, rimW * 0.7),
                [Tint(0x3E101C2C), Tint(0x12000000), Tint(0x40E6F1FF)], [0.0, 0.5, 1.0]))
    QuotaExtrasWithPath(QuotaExtrasOutlinePoints(x, y, w, h, r, 2.5, 16), true,
        (path) => QuotaExtrasStrokeGradient(g, path, bounds, 37.0, rimW,
            [Tint(0xD0FFFFFF), Tint(0x7CF2FAFF), Tint(0x3CA8BCD4), Tint(0x84E6F1FF)],
            [0.0, 0.32, 0.68, 1.0]))

    dotR := Max(1.5, h * 0.115)
    dotX := x + h * 0.40, dotY := y + h / 2
    dotRgb := hasBalance ? 0x34D399 : 0x64748B
    QuotaExtrasRoundGlow(g, dotX, dotY, dotR * 2.4, Tint((0x44 << 24) | dotRgb))
    QuotaExtrasEllipse(g, dotX, dotY, dotR, dotR, Tint(0xFF000000 | dotRgb))
    QuotaExtrasEllipse(g, dotX - dotR * 0.30, dotY - dotR * 0.32, dotR * 0.34, dotR * 0.30, Tint(0x9CFFFFFF))

    textX := x + h * 0.62
    textW := w - h * 0.62 - h * 0.30
    if textW > 4 {
        if sub != "" {
            GlassText(g, main, textX, y + h * 0.04, textW, h * 0.58, h * 0.38, 1, Tint(0xFFFFFFFF), 0)
            GlassText(g, sub, textX, y + h * 0.56, textW, h * 0.40, h * 0.28, 0, Tint(0xFFB6C2D4), 0)
        } else
            GlassText(g, main, textX, y, textW, h, h * 0.42, 1, Tint(0xFFFFFFFF), 0)
    }
}

; ---------------------------------------------------------------------------
; Self test. Call with the shared {failures: 0} table used by selftests.ahk.
; ---------------------------------------------------------------------------
RunQuotaExtrasChecks(checks) {
    bmp := 0
    try {
        for spec in [[0.0, "0"], [0.5, "0.5"], [1.0, "1.0"]] {
            level := spec[1]
            bmp := RenderToCachedBitmap(168, 84, PaintQuotaBattery.Bind(, 10, 12, 148, 60, level))
            coverage := QuotaExtrasCoverage(bmp, 168, 84)
            Check(checks, coverage > 0, "Battery renders a non-empty bitmap at level " spec[2]
                " (centre coverage " coverage "/45)")
            DisposeCachedBitmap(&bmp)
        }

        bmp := RenderToCachedBitmap(168, 84, PaintQuotaBattery.Bind(, 10, 12, 148, 60, 0.0))
        emptyTail := QuotaExtrasPixel(bmp, 117, 42)
        DisposeCachedBitmap(&bmp)
        bmp := RenderToCachedBitmap(168, 84, PaintQuotaBattery.Bind(, 10, 12, 148, 60, 1.0))
        fullTail := QuotaExtrasPixel(bmp, 117, 42)
        Check(checks, (fullTail >> 24) > (emptyTail >> 24),
            "Battery liquid reaches the far end only when charged (alpha " (emptyTail >> 24) " -> " (fullTail >> 24) ")")
        DisposeCachedBitmap(&bmp)

        tiny := false
        try {
            bmp := RenderToCachedBitmap(24, 12, PaintQuotaBattery.Bind(, 0, 0, 24, 12, 0.35))
            tiny := QuotaExtrasCoverage(bmp, 24, 12) > 0
        } catch {
            tiny := false
        }
        Check(checks, tiny, "Battery survives a 24x12 box")
        DisposeCachedBitmap(&bmp)

        full := {balance: 222.03, unit: "USD", rate: 22.20, rateUnit: "RMB", updatedAt: "10:30"}
        bmp := RenderToCachedBitmap(232, 56, PaintBalancePill.Bind(, 4, 4, 224, 48, full))
        coverage := QuotaExtrasCoverage(bmp, 232, 56)
        Check(checks, coverage > 0, "Balance pill renders with full data (centre coverage " coverage "/45)")
        DisposeCachedBitmap(&bmp)

        for index, partial in [{}, {balance: ""}, {balance: 12.5}, 0] {
            survived := false
            try {
                bmp := RenderToCachedBitmap(232, 56, PaintBalancePill.Bind(, 4, 4, 224, 48, partial))
                survived := QuotaExtrasCoverage(bmp, 232, 56) > 0
            } catch {
                survived := false
            }
            Check(checks, survived, "Balance pill renders with missing fields, case " index)
            DisposeCachedBitmap(&bmp)
        }
    } finally {
        DisposeCachedBitmap(&bmp)
    }
}
