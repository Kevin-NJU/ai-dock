QuotaContentSignature(q) {
    if !q || !q.ok
        return "0"
    sig := q.ok "|" q.stale "|" TelemetryUiText(q.header) "|" TelemetryUiText(q.updatedAt)
    for row in q.lines {
        sig .= "|" TelemetryUiText(row.label) "|" Round(row.pct, 2) "|" TelemetryUiText(row.value)
            . "|" TelemetryUiText(row.reset) "|" Round(row.timePct, 2)
            . "|" (row.HasOwnProp("source") ? row.source : "") "|" (row.HasOwnProp("group") ? row.group : "")
            . "|" (row.HasOwnProp("window") ? row.window : "")
    }
    if q.HasOwnProp("layers") {
        for layer in q.layers
            sig .= "|" layer.id ":" layer.order
    }
    return sig
}

QuotaRowWindow(row) {
    if row.window != ""
        return StrLower(row.window)
    label := StrLower(row.label)
    if InStr(label, "5h")
        return "5h"
    if InStr(label, "weekly") || InStr(label, "7d")
        return "weekly"
    return "single"
}

QuotaRowGroup(appName, row, index) {
    if row.HasOwnProp("group") && row.group != ""
        return StrLower(row.group)
    label := StrLower(row.label)
    if appName = "Codex"
        return "core"
    if appName = "Antigravity"
        return InStr(label, "claude") || InStr(label, "gpt") ? "claude-gpt" : "gemini"
    if appName = "Qoder CN" {
        if index = 1
            return "primary"
        if index = 2
            return "org"
    }
    return RegExReplace(label, "[^a-z0-9]+", "-")
}

QuotaLayerDefinitions(appName, q) {
    layers := []
    if !q || !q.ok
        return layers
    index := 1
    while index <= q.lines.Length {
        row := q.lines[index], group := QuotaRowGroup(appName, row, index)
        window := QuotaRowWindow(row)
        ; Qoder's dedicated bot row is drawn as a battery beside the ring, not as a ring of its own.
        if InStr(group, "dedicated.") = 1 {
            index += 1
            continue
        }
        paired := false
        if window = "5h" && index < q.lines.Length {
            next := q.lines[index + 1]
            paired := QuotaRowWindow(next) = "weekly" && QuotaRowGroup(appName, next, index + 1) = group
        }
        ; Qoder's primary and org rows share one ring even though they are not a 5h/weekly pair.
        if appName = "Qoder CN" && index = 1 && q.lines.Length >= 2
            paired := InStr(QuotaRowGroup(appName, q.lines[2], 2), "dedicated.") != 1
        source := row.source != "" ? row.source : StrLower(appName)
        id := source "." group
        if paired {
            label := group = "core" ? (appName = "Codex" ? "ChatGPT" : "Core")
                : group = "gemini" ? "Gemini" : group = "claude-gpt" ? "Claude / GPT"
                : appName = "Qoder CN" ? "Qoder" : row.label
            layers.Push({id: id, label: label, kind: "pair", rows: [row, q.lines[index + 1]], order: 0, firstSeen: ""})
            index += 2
        } else {
            layers.Push({id: id, label: row.label, kind: "single", rows: [row], order: 0, firstSeen: ""})
            index += 1
        }
    }
    return layers
}

QuotaSourceStorageKey(appName, layer) {
    raw := StrLower(appName "|" layer.id), key := ""
    for ch in StrSplit(raw)
        key .= RegExMatch(ch, "[a-z0-9]") ? ch : Format("_{:x}_", Ord(ch))
    return key
}

ReadQuotaSourceOrders(path) {
    state := {orders: Map(), maxSeq: 0}
    state.orders.CaseSense := "Off"
    try raw := IniRead(path, "QuotaSources")
    catch
        return state
    for line in StrSplit(raw, "`n", "`r") {
        parts := StrSplit(line, "=")
        if parts.Length != 2
            continue
        values := StrSplit(parts[2], "|")
        if values.Length = 2 && IsInteger(values[2]) {
            seq := Integer(values[2])
            state.orders[parts[1]] := {firstSeen: values[1], seq: seq}
            state.maxSeq := Max(state.maxSeq, seq)
        }
    }
    return state
}

OrderQuotaLayers(appName, layers, state, now, path := "") {
    for layer in layers {
        key := QuotaSourceStorageKey(appName, layer)
        if !state.orders.Has(key) {
            state.maxSeq += 1
            state.orders[key] := {firstSeen: now, seq: state.maxSeq}
            if path != ""
                try IniWrite(now "|" state.maxSeq, path, "QuotaSources", key)
        }
        saved := state.orders[key]
        layer.firstSeen := saved.firstSeen, layer.order := saved.seq
    }
    Loop layers.Length {
        index := A_Index
        while index > 1 && layers[index].order < layers[index - 1].order {
            temp := layers[index - 1], layers[index - 1] := layers[index], layers[index] := temp
            index -= 1
        }
    }
    return layers
}

QuotaDeckHeight(layerCount) => layerCount = 0 ? 0 : (layerCount = 1 ? 224 : 256)

; A single ring only needs room for itself and the extras parked beside it, so its popover is
; narrower; a stacked deck keeps the full width for the sources that sit side by side. The Codex
; ring carries the route switch in its callout, which needs a wider slot beside the ring.
QuotaRouteInset() => 24
QuotaRouteRingWidth() => 216
QuotaRouteGap() => 24
QuotaRouteColumnWidth() => 120

QuotaDeckWidth(layerCount, routeUi := false) => layerCount = 1
    ? (routeUi ? 2 * QuotaRouteInset() + QuotaRouteRingWidth() + QuotaRouteGap() + QuotaRouteColumnWidth() : 424)
    : 440

; Radial room the outer short-window arc adds beyond the core disc radius.
DeckOuterBand(e, scale) => 1.3 * DeckTubeWidth(DeckStroke(e, scale), scale) - 3.5 * scale

; Two bands share one ring, so each seam needs room for a round cap plus a visible gap.
DeckBandGapDeg(arcR, tubeWidth, scale) => 2.0 * ASin((tubeWidth + 6.0 * scale) / (2 * arcR)) * 57.29577951308232

QuotaDeckArea(frame) {
    S(px) => Round(px * frame.scale)
    full := frame.HasOwnProp("full") ? frame.full : frame.rect
    top := S(QuotaDeckPadPx())
    bottom := S(QuotaDeckPadPx())
    return {x: S(16), y: top, w: full.w - S(16) * 2, h: full.h - top - bottom}
}

; How visible a petal's callout is: it follows the lift and fades while any ring is travelling.
; Painting, hit-testing and hover retention all read this one value.
QuotaCalloutAlpha(frame, layout, item, lift) {
    settle := Min(1.0, Max(0.0, (item.e - 0.9) / 0.08))
    for other in layout.items {
        if other.index != item.index
            ; A ring caught mid-travel fades the text out smoothly instead of cutting it off.
            settle := Min(settle, Max(0.0, 1.0 - 4.0 * other.e * (1.0 - other.e)))
    }
    return lift * settle
}

ComputeDiscTransform3D(yawDeg, pitchDeg, rollDeg) {
    rad := 0.017453292519943295
    yaw := yawDeg * rad, pitch := pitchDeg * rad, roll := rollDeg * rad
    cy := Cos(yaw), sy := Sin(yaw), cp := Cos(pitch), sp := Sin(pitch), cr := Cos(roll), sr := Sin(roll)
    m11 := cr * cy, m12 := -cr * sy * sp + sr * cp
    m21 := -sr * cy, m22 := sr * sy * sp + cr * cp
    nx := -sy, ny := -cy * sp, nz := cy * cp
    return {m11: m11, m12: m12, m21: m21, m22: m22, nx: nx, ny: ny, nz: nz, ex: -nx, ey: -ny}
}

ComputeQuotaDeckLayout(frame) {
    S(px) => Round(px * frame.scale)
    deck := frame.deck, area := QuotaDeckArea(frame), items := [], n := deck.layers.Length, scale := frame.scale
    maxT := 0.0, activeIdx := 0
    for i, value in deck.values {
        if value > maxT {
            maxT := value
            if value > 0.05
                activeIdx := i
        }
    }
    if n = 1 {
        rRest := S(60), rExtract := S(86)
        restCx := area.x + area.w / 2, restCy := area.y + area.h / 2
        routeColumn := 0
        if frame.HasOwnProp("routeUi") && frame.routeUi {
            full := frame.HasOwnProp("full") ? frame.full : frame.rect
            inset := S(QuotaRouteInset()), columnW := S(QuotaRouteColumnWidth())
            routeColumn := {x: full.w - inset - columnW, w: columnW}
            restCx := (inset + routeColumn.x - S(QuotaRouteGap())) / 2
        }
        targetCx := restCx, targetCy := restCy
        appear := QuotaDeckLayerAppear(deck, 1)
        t := deck.values.Length >= 1 ? deck.values[1] : 0.0
        e := Min(1.0, Max(0.0, t))
        appearScale := 0.84 + 0.16 * appear
        coreR := (rRest + (rExtract - rRest) * e) * appearScale
        r := coreR + DeckOuterBand(e, scale) * appearScale
        items.Push({index: 1, layer: deck.layers[1], hasIcon: true, cx: restCx, cy: restCy, restCx: restCx,
            restCy: restCy, r: r, coreR: coreR, restCoreR: rRest * appearScale,
            extractCoreR: rExtract * appearScale,
            rRest: rRest, t: t, e: e,
            appear: appear,
            xf: ComputeDiscTransform3D(0, 0, 0), roll: 0.0, rollDeg: 0.0, pill: 0})
        return {area: area, items: items, maxT: maxT, activeIdx: activeIdx,
            targetCx: targetCx, targetCy: targetCy, splitBaseX: restCx, splitStepX: 0, track: 0, stageH: area.h,
            routeColumn: routeColumn,
            ; The side extras park outside the fully extracted ring, so they stay put while the ring
            ; grows and shrinks underneath them.
            extrasSlot: {right: restCx - (rExtract + DeckOuterBand(1, scale)) - S(8), cy: restCy}}
    }
    ; Sources sit side by side and keep their slot; selecting one only grows it in place.
    rRest := n <= 3 ? S(54) : Max(S(42), S(56 - n * 2)), rExtract := S(79)
    ; A source that grows in place still has to clear its neighbour, so the slot is wide enough for
    ; the extracted band and the resting one side by side.
    restStepX := Max(S(24), Min(Round(rExtract + DeckOuterBand(1, scale) + rRest + DeckOuterBand(0, scale) + S(8)),
        Round((area.w - S(16) - rExtract - rRest) / Max(1, n - 1))))
    stepX := restStepX, stepY := 0
    stackSpanX := (n - 1) * stepX
    centerBaseX := area.x + area.w / 2 - stackSpanX / 2
    trackW := Min(S(104 * n), area.w - 2 * S(8))
    track := {x: area.x + Round((area.w - trackW) / 2), y: area.y + area.h - S(24), w: trackW, h: S(24)}
    segments := PopoverSegmentRects(track, scale, n)
    stageH := track.y - S(8) - area.y
    baseX := centerBaseX, baseY := area.y + stageH / 2
    splitBaseX := centerBaseX, splitStepX := restStepX
    targetCx := activeIdx > 0 ? baseX + (activeIdx - 1) * stepX : baseX, targetCy := baseY
    for index, layer in deck.layers {
        appear := QuotaDeckLayerAppear(deck, index)
        t := deck.values.Length >= index ? deck.values[index] : 0.0
        e := Min(1.0, Max(0.0, t))
        slide := index > 1 ? (1.0 - appear) * 0.78 : 0.0
        restCx := baseX + (index - 1) * stepX - slide * stepX
        restCy := baseY - slide * stepY
        ; A source that is selected only grows in place: no roll and no bounce, so a two-ring deck
        ; behaves like the single-ring ones.
        cx := restCx
        cy := restCy
        roll := 0.0
        xf := ComputeDiscTransform3D(0.0, 0.0, 0.0)
        appearScale := 0.84 + 0.16 * appear
        depthScale := 1.0 - Min(0.12, (index - 1) * 0.032) * (1.0 - e)
        coreR := (rRest * depthScale + (rExtract - rRest * depthScale) * e) * appearScale
        r := coreR + DeckOuterBand(e, scale) * appearScale
        items.Push({index: index, layer: layer, hasIcon: (index = 1), cx: cx, cy: cy, restCx: restCx,
            restCy: restCy, r: r, coreR: coreR,
            restCoreR: rRest * (1.0 - Min(0.12, (index - 1) * 0.032)) * appearScale,
            extractCoreR: rExtract * appearScale,
            rRest: rRest, t: t, e: e, appear: appear,
            xf: xf, roll: roll, rollDeg: roll, pill: segments[index]})
    }
    return {area: area, items: items, maxT: maxT, activeIdx: activeIdx,
        targetCx: targetCx, targetCy: targetCy, splitBaseX: splitBaseX, splitStepX: splitStepX, baseY: baseY,
        extrasSlot: 0, track: track, stageH: stageH}
}

PointInDisc3D(x, y, item) {
    xf := item.xf, dx := x - item.cx, dy := y - item.cy
    det := xf.m11 * xf.m22 - xf.m12 * xf.m21
    if Abs(det) < 0.000001
        return false
    u := (xf.m22 * dx - xf.m12 * dy) / det
    v := (-xf.m21 * dx + xf.m11 * dy) / det
    return u * u + v * v <= item.r * item.r
}

DiscLocal3D(x, y, item) {
    xf := item.xf, dx := x - item.cx, dy := y - item.cy
    det := xf.m11 * xf.m22 - xf.m12 * xf.m21
    if Abs(det) < 0.000001
        return {u: 0, v: 0, inside: false}
    u := (xf.m22 * dx - xf.m12 * dy) / det
    v := (-xf.m21 * dx + xf.m11 * dy) / det
    return {u: u, v: v, inside: u * u + v * v <= item.r * item.r}
}

QuotaDeckPetalAt(frame, item, x, y) {
    if item.layer.kind != "pair"
        return 0
    spot := DiscLocal3D(x, y, item)
    if !spot.inside
        return 0
    scale := frame.scale, stroke := DeckStroke(item.e, scale)
    arcR := item.coreR - Round(8.5 * scale), tubeWidth := DeckTubeWidth(stroke, scale)
    restR := (item.HasOwnProp("restCoreR") ? item.restCoreR : item.coreR) - Round(8.5 * scale)
    reach := Sqrt(spot.u * spot.u + spot.v * spot.v)
    deg := DllCall("msvcrt\atan2", "Double", spot.v, "Double", spot.u, "CDecl Double") * 57.29577951308232
    if deg < 0
        deg += 360
    gap := DeckBandGapDeg(arcR, tubeWidth, scale)
    deck := frame.HasOwnProp("deck") ? frame.deck : 0
    lifts := (deck && deck.HasOwnProp("lifts")) ? deck.lifts : 0
    ; The ring grows while its layer extracts, so the band has to cover the resting and the extracted
    ; radius or a pointer parked on the ring drops out the moment the layer moves.
    tubeHalf := tubeWidth / 2 + 3 * scale
    for petalIndex in [1, 2] {
        key := item.index "|" petalIndex
        lift := (lifts && lifts.Has(key)) ? lifts[key] : 0.0
        ; Only a band that is already lifted keeps the wide band, so the pointer can stay on it while
        ; the ring grows; a band that is not lifted yet is hit at its drawn width, which keeps the
        ; empty inside of the ring from triggering it. A ring that is still travelling also keeps the
        ; wide band, or a pointer parked on it would drop out before the petal ever gets to rise.
        travelling := item.e > 0.02 && item.e < 0.999
        reachRest := (lift > 0 || travelling)
            ? (reach >= Min(arcR, restR) - tubeHalf && reach <= Max(arcR, restR) + tubeHalf)
            : (Abs(reach - arcR) <= tubeHalf)
        reachLifted := lift > 0 && Abs(reach - (arcR + lift * 12 * scale))
            <= tubeWidth * (1.0 + lift * 0.35) / 2 + 3 * scale
        if !reachRest && !reachLifted
            continue
        if petalIndex = 1 && deg >= 270 && deg <= 330
            return 1
        if petalIndex = 2 && (deg >= 330 + gap || deg <= 270 - gap)
            return 2
    }
    return 0
}

QuotaDeckHitDetail(frame, x, y) {
    if !frame.HasOwnProp("deck") || !frame.deck
        return {index: 0, petal: 0, tab: 0}
    layout := ComputeQuotaDeckLayout(frame)
    index := QuotaDeckHitTest(frame, x, y, layout)
    if !index
        return {index: 0, petal: 0, tab: 0}
    item := layout.items[index]
    tab := item.pill && DockContains(item.pill, x, y) ? index : 0
    return {index: index, petal: tab ? 0 : QuotaDeckPetalAt(frame, item, x, y), tab: tab}
}

QuotaDeckHitTest(frame, x, y, layout := 0) {
    if !frame.HasOwnProp("deck") || !frame.deck
        return 0
    if !layout
        layout := ComputeQuotaDeckLayout(frame)
    area := layout.area, n := layout.items.Length
    if !DockContains(area, x, y)
        return 0
    if n = 1 {
        item := layout.items[1]
        return PointInDisc3D(x, y, {cx: item.cx, cy: item.cy, r: item.r, xf: item.xf}) ? 1 : 0
    }
    if DockContains(layout.track, x, y) {
        for item in layout.items {
            if item.appear > 0.001 && DockContains(item.pill, x, y)
                return item.index
        }
        return 0
    }
    active := layout.activeIdx ? layout.items[layout.activeIdx] : 0
    if active && active.t > 0.08 && PointInDisc3D(x, y, active)
        return active.index
    split := active && active.t > 0.08
    rest := {xf: ComputeDiscTransform3D(0, 0, 0)}
    for item in layout.items {
        rest.r := item.rRest * (1.0 - Min(0.12, (item.index - 1) * 0.032)) + DeckOuterBand(0, frame.scale)
        if split {
            rest.cx := layout.splitBaseX + (item.index - 1) * layout.splitStepX
            rest.cy := layout.baseY
        } else {
            rest.cx := item.restCx, rest.cy := item.restCy
        }
        if PointInDisc3D(x, y, rest)
            return item.index
    }
    if split && x >= Min(active.restCx, active.cx)
        && x <= Max(active.restCx, active.cx)
        && Abs(y - active.restCy) <= active.rRest * 0.9
        return active.index
    return 0
}

QuotaDeckLayerAppear(deck, index) {
    if !deck.HasOwnProp("elapsedMs")
        return deck.reveal
    delay := Max(0, index - 1) * 115.0
    p := Min(1.0, Max(0.0, (deck.elapsedMs - delay) / 260.0))
    return (1.0 - (1.0 - p) ** 3) * (deck.HasOwnProp("contentA") ? deck.contentA : 1.0)
}

QuotaDeckArcReveal(deck, index) {
    if !deck.HasOwnProp("elapsedMs")
        return deck.reveal
    delay := 110.0 + Max(0, index - 1) * 115.0
    p := Min(1.0, Max(0.0, (deck.elapsedMs - delay) / 750.0))
    return (1.0 - (1.0 - p) ** 2.4) * (deck.HasOwnProp("contentA") ? deck.contentA : 1.0)
}

QuotaDeckLayerColor(layer, rowIndex) {
    row := layer.rows[rowIndex]
    if row.pct < 15
        return 0xFFF87171
    if layer.kind = "pair"
        return rowIndex = 1 ? 0xFF38BDF8 : 0xFFC084FC
    colors := [0xFF38BDF8, 0xFF34D399, 0xFFC084FC, 0xFFFBBF24, 0xFFFB7185]
    return colors[Mod(Max(1, layer.order) - 1, colors.Length) + 1]
}

PaintQuotaDeckStage(frame, g) {
    area := QuotaDeckArea(frame), scale := frame.scale
    S(px) => Round(px * scale)
    full := frame.HasOwnProp("full") ? frame.full : frame.rect
    cx := area.x + area.w / 2, cy := area.y + area.h * 0.48
    rx := area.w * 0.44, ry := area.h * 0.42
    path := 0
    Gp("CreatePath", "Int", 0, "Ptr*", &path)
    try {
        Gp("AddPathEllipse", "Ptr", path, "Float", cx - rx, "Float", cy - ry, "Float", rx * 2, "Float", ry * 2)
        brush := 0
        Gp("CreatePathGradientFromPath", "Ptr", path, "Ptr*", &brush)
        try {
            center := Buffer(8), edge := Buffer(4), count := 1
            NumPut("Float", cx, "Float", cy, center)
            NumPut("UInt", 0x006A9BD8, edge)
            Gp("SetPathGradientCenterPoint", "Ptr", brush, "Ptr", center)
            Gp("SetPathGradientCenterColor", "Ptr", brush, "UInt", 0x1C6A9BD8)
            Gp("SetPathGradientSurroundColorsWithCount", "Ptr", brush, "Ptr", edge, "Int*", &count)
            Gp("FillPath", "Ptr", g, "Ptr", brush, "Ptr", path)
        } finally Gp("DeleteBrush", "Ptr", brush)
    } finally Gp("DeletePath", "Ptr", path)
}

LiftArgb(color, amount) {
    a := (color >> 24) & 255, r := (color >> 16) & 255, g := (color >> 8) & 255, b := color & 255
    return (a << 24) | (Min(255, Round(r + (255 - r) * amount)) << 16)
        | (Min(255, Round(g + (255 - g) * amount)) << 8) | Min(255, Round(b + (255 - b) * amount))
}

PaintQuotaDeckArcs(frame, g, item, opacity) {
    arcReveal := QuotaDeckArcReveal(frame.deck, item.index)
    S(px) => Round(px * frame.scale)
    layer := item.layer, stroke := DeckStroke(item.e, frame.scale)
    arcR := item.coreR - S(8.5), tubeWidth := DeckTubeWidth(stroke, frame.scale)
    ctx := DeckGlassContext().Get(g, 0)
    deck := frame.deck
    lifts := deck.HasOwnProp("lifts") ? deck.lifts : 0
    ; The seam gap follows the resting tube, so a lifted band never drags the other band's ends.
    gap := DeckBandGapDeg(arcR, tubeWidth, frame.scale)
    DrawTube(r, pen, start, sweep, color, progress, tubeWidth, tubeWall, alpha := 1.0) {
        if IsObject(ctx) {
            ctx.gapDeg := 0
            ctx.tubeWidth := tubeWidth
            ctx.tubeWall := tubeWall
        }
        fade := opacity * alpha
        GlassEllipseArc(g, 0, 0, r, r, pen + S(2), start, sweep,
            (Round((0x30 + 0x18 * item.e) * fade) << 24) | 0x080A0F, 0)
        GlassEllipseArc(g, 0, 0, r, r, pen, start, sweep,
            (Round((0x1A + 0x0A * item.e) * fade) << 24) | 0xFFFFFF, 0)
        GlassEllipseArc(g, 0, 0, r, r, pen + S(3.4), start, sweep, 0,
            ScaleArgbAlpha(0x32000000 | (color & 0xFFFFFF), fade), progress)
        GlassEllipseArc(g, 0, 0, r, r, pen, start, sweep, 0, ScaleArgbAlpha(color, fade), progress)
    }
    for rowIndex, row in layer.rows {
        arcColor := QuotaDeckLayerColor(layer, rowIndex)
        progress := Min(1.0, Max(0.0, row.pct / 100.0)) * arcReveal
        ; The hovered band pushes clear of the ring, brightens and casts a shadow, while the other
        ; band recedes. Its centre angle is untouched.
        key := item.index "|" rowIndex
        lift := (lifts && lifts.Has(key)) ? lifts[key] : 0.0
        gain := 1.0 + lift * 0.35
        r := arcR + lift * 12 * frame.scale
        if layer.kind != "pair" {
            ; Quota drains clockwise from noon, so the liquid runs counter-clockwise.
            start := -90.0, sweep := -360.0
        } else {
            if rowIndex != 1
                start := -90.0 - gap, sweep := -(300.0 - 2.0 * gap)
            else
                start := 270.0, sweep := 60.0
        }
        if lift > 0.01
            GlassEllipseArc(g, 0, 0, r + 3 * frame.scale, r + 3 * frame.scale,
                tubeWidth * gain + 5 * frame.scale, start, sweep, 0,
                ScaleArgbAlpha(0x80000000, lift * opacity), progress)
        if lift > 0
            arcColor := LiftArgb(arcColor, lift * 0.28)
        DrawTube(r, stroke * gain, start, sweep, arcColor, progress, tubeWidth * gain, 0)
    }
}

QuotaRowTag(row) {
    window := row.HasOwnProp("window") ? row.window : ""
    return window = "5h" ? "5H" : window = "weekly" ? "WEEK" : StrUpper(SubStr(TelemetryUiText(row.label), 1, 4))
}

PaintQuotaDeckReadout(g, item, frontAlpha) {
    layer := item.layer, cx := item.cx, cy := item.cy
    ; The type is sized from the ring's final radius, so it does not grow while it fades in.
    r := item.HasOwnProp("extractCoreR") ? item.extractCoreR : item.coreR
    TextLine(label, x, y, w, h, size, color, bold := 0) => GlassText(g, label, cx + (x - w / 2) * r,
        cy + (y - h / 2) * r, w * r, h * r, size * r, bold, ScaleArgbAlpha(color, frontAlpha), 1)
    GlassEllipse(g, cx, cy, r * 0.70, r * 0.70, ScaleArgbAlpha(item.hasIcon ? 0x380F131C : 0xB80F131C, frontAlpha))
    TextLine(TelemetryUiText(layer.label, "Source"), 0, -0.41, 1.18, 0.22, 0.156, 0xFFF1F5F9, 1)
    if layer.kind = "single" {
        row := layer.rows[1]
        TextLine(Round(row.pct) "%", 0, -0.075, 1.26, 0.43, 0.32, 0xFFFFFFFF, 1)
        value := TelemetryUiText(row.value)
        if value != Round(row.pct) "%"
            TextLine(value, 0, 0.22, 1.16, 0.21, 0.137, QuotaDeckLayerColor(layer, 1), 1)
        TextLine(TelemetryUiText(row.reset, "No reset cycle"), 0, 0.41, 1.04, 0.18, 0.116, 0xFFD6DEE8)
        return
    }
    for i, row in layer.rows {
        x := i = 1 ? -0.305 : 0.305, pct := Round(row.pct) "%"
        tag := QuotaRowTag(row)
        TextLine(tag, x, -0.166, 0.57, 0.18, 0.124, QuotaDeckLayerColor(layer, i), 1)
        TextLine(pct, x, 0.065, 0.61, 0.28, StrLen(pct) > 3 ? 0.187 : 0.222, 0xFFFFFFFF, 1)
        value := TelemetryUiText(row.value), reset := RegExReplace(TelemetryUiText(row.reset), "i)^Resets? +")
        detail := value != "" && value != pct ? value : ""
        if detail != "" {
            ; A long usage fraction shrinks to fit its column instead of being cut with an ellipsis.
            detailSize := 0.112
            measured := GlassTextWidth(g, detail, detailSize * r, 0)
            if measured > 0.56 * r
                detailSize := Max(0.088, detailSize * (0.56 * r / measured))
            TextLine(detail, x, 0.27, 0.56, 0.15, detailSize, 0xFFD3DBE5)
            TextLine(reset, x, 0.41, 0.56, 0.16, 0.108, 0xFFD6DEE8)
        } else
            TextLine(reset, x, 0.31, 0.62, 0.16, 0.109, 0xFFD6DEE8)
    }
}

QuotaDeckPillLabel(layer) {
    label := TelemetryUiText(layer.label, "Source")
    if label = "Claude / GPT"
        return "Claude/GPT"
    if InStr(layer.id, "qoder.") = 1 {
        if InStr(label, "Bot")
            return "Bot"
        if InStr(label, "Org") = 1
            return "Org"
    }
    return label
}

PaintQuotaDeckTabs(frame, g, layout) {
    if !layout.track
        return
    deck := frame.deck, track := layout.track
    PaintPopoverSegmentTrack(g, track, frame.scale, layout.items[1].appear)
    for item in layout.items {
        if item.appear <= 0.001
            continue
        hot := deck.HasOwnProp("tab") && deck.tab = item.index
        PaintPopoverSegment(g, item.pill, frame.scale, QuotaDeckPillLabel(item.layer), item.e, hot, 0, item.appear)
    }
}

StepRouteSpring(value, velocity, desired, dtMs, stiffness := 210.0, damping := 26.0) {
    steps := Max(1, Ceil(dtMs / 8.0)), dtSec := dtMs / (1000.0 * steps)
    Loop steps {
        velocity += (stiffness * (desired - value) - damping * velocity) * dtSec
        value += velocity * dtSec
    }
    if Abs(desired - value) < 0.002 && Abs(velocity) < 0.005
        return {value: desired, velocity: 0.0}
    return {value: value, velocity: velocity}
}

; The switch is painted and hit-tested from the same lift, so what is on screen can be clicked.
RouteSwitchReady(lift) => lift >= 0.5

TangmaoBalanceRect(frame, layout) {
    if !IsObject(layout) || !layout.HasOwnProp("routeColumn") || !layout.routeColumn
        || !frame.HasOwnProp("routeUi") || !frame.routeUi
        || !frame.HasOwnProp("route") || NormalizeCodexRoute(frame.route) != "tangmao"
        || !frame.HasOwnProp("tangmao") || !IsObject(frame.tangmao)
        return 0
    S(px) => Round(px * frame.scale)
    ; Keep the balance in the route column below the lifted petal's Updated line.
    column := layout.routeColumn
    return {x: column.x, y: layout.items[1].restCy + S(56), w: column.w, h: S(20)}
}

PaintTangmaoBalance(frame, g, layout) {
    row := TangmaoBalanceRect(frame, layout)
    if !row
        return
    S(px) => Round(px * frame.scale)
    balance := QuotaExtrasField(frame.tangmao, "balance")
    unit := QuotaExtrasCurrencySymbol(QuotaExtrasText(QuotaExtrasField(frame.tangmao, "unit")))
    value := IsNumber(balance) ? QuotaExtrasMoney(Number(balance), unit) : "--"
    alpha := QuotaDeckLayerAppear(frame.deck, 1)
    GlassText(g, "Balance", row.x, row.y, S(48), row.h, S(10), 0, ScaleArgbAlpha(0xFFCDD6E0, alpha))
    GlassText(g, value, row.x + S(48), row.y, row.w - S(48), row.h, S(14), 1, ScaleArgbAlpha(0xFFF1F5F9, alpha))
}

RouteTrackRect(frame, layout := 0) {
    if !IsObject(layout) || !layout.HasOwnProp("calloutBox") || !IsObject(layout.calloutBox)
        || !layout.calloutBox.toggleH
        return 0
    S(px) => Round(px * frame.scale)
    box := layout.calloutBox
    top := box.compact ? 0 : box.labelH + box.valueH + box.resetH
    return {x: box.x, y: box.y + top + S(8), w: box.w, h: S(24)}
}

RouteButtonRects(frame, layout := 0) {
    track := RouteTrackRect(frame, layout)
    return track ? PopoverSegmentRects(track, frame.scale, 2) : []
}

RouteButtonHitTest(frame, x, y, layout := 0) {
    if !frame.HasOwnProp("routeUi") || !frame.routeUi
        return 0
    for i, r in RouteButtonRects(frame, layout) {
        if DockContains(r, x, y)
            return i
    }
    return 0
}

PopoverSegmentRects(track, scale, count) {
    pad := Round(2 * scale), gap := Round(2 * scale)
    slot := (track.w - 2 * pad + gap) / count
    rects := []
    Loop count {
        left := track.x + pad + Round((A_Index - 1) * slot)
        right := track.x + pad + Round(A_Index * slot) - gap
        rects.Push({x: left, y: track.y + pad, w: right - left, h: track.h - 2 * pad})
    }
    return rects
}

PaintPopoverSegmentTrack(g, rect, scale, opacity := 1.0) {
    GlassShape(g, rect.x, rect.y, rect.w, rect.h, Round(8 * scale), ScaleArgbAlpha(0x300B0F18, opacity))
    GlassShape(g, rect.x, rect.y, rect.w, rect.h, Round(8 * scale), ScaleArgbAlpha(0x0FFFFFFF, opacity))
}

PaintPopoverSegment(g, rect, scale, label, selected, hot := 0.0, pressed := 0.0, opacity := 1.0) {
    selected := Min(1.0, Max(0.0, selected))
    hot := Min(1.0, Max(0.0, hot))
    pressed := Min(1.0, Max(0.0, pressed))
    faceAlpha := Round((38 * selected + 13 * hot) * (1 - 0.36 * pressed) * opacity)
    if faceAlpha
        GlassShape(g, rect.x, rect.y, rect.w, rect.h, Round(8 * scale) - Round(2 * scale), (faceAlpha << 24) | 0xFFFFFF)
    color := LerpArgb(0xFFC9D3E0, 0xFFFFFFFF, Max(selected, hot * 0.7))
    GlassText(g, label, rect.x, rect.y, rect.w, rect.h, Round(10 * scale), 1, ScaleArgbAlpha(color, opacity), 1)
}

PaintRouteButtons(frame, g, layout := 0) {
    if !frame.HasOwnProp("routeUi") || !frame.routeUi
        return
    selected := NormalizeCodexRoute(frame.HasOwnProp("route") ? frame.route : "openai") = "tangmao" ? 2 : 1
    labels := [CodexRouteLabel("openai"), CodexRouteLabel("tangmao")]
    btn := frame.HasOwnProp("routeBtn") ? frame.routeBtn : 0
    track := RouteTrackRect(frame, layout)
    if !IsObject(track)
        return
    PaintPopoverSegmentTrack(g, track, frame.scale)
    for i, rect in RouteButtonRects(frame, layout)
        PaintPopoverSegment(g, rect, frame.scale, labels[i], btn ? btn.sel[i] : i = selected,
            btn ? btn.hot[i] : 0, btn ? btn.press[i] : 0)
}






