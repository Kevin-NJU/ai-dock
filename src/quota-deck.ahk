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

QuotaDeckHeight(layerCount) => layerCount = 0 ? 0 : (layerCount = 1 ? 244 : 256)

; Radial room the outer short-window arc adds beyond the core disc radius.
DeckOuterBand(e, scale) => 1.3 * DeckTubeWidth(DeckStroke(e, scale), scale) - 3.5 * scale

; Two bands share one ring, so each seam needs room for a round cap plus a visible gap.
DeckBandGapDeg(arcR, tubeWidth, scale) => 2.0 * ASin((tubeWidth + 6.0 * scale) / (2 * arcR)) * 57.29577951308232

QuotaDeckArea(frame) {
    S(px) => Round(px * frame.scale)
    full := frame.HasOwnProp("full") ? frame.full : frame.rect
    top := S(40 + (frame.HasOwnProp("extraTop") ? frame.extraTop : 0))
    bottom := S(30 + (frame.HasOwnProp("extraBottom") ? frame.extraBottom : 0))
    return {x: S(12), y: top, w: full.w - S(24), h: full.h - top - bottom}
}

QuotaDeckTickReveal(reveal, timePct) {
    if timePct < 0
        return 0
    at := 0.65 * Min(100, Max(0, timePct)) / 100.0
    return Min(1.0, Max(0.0, (reveal - at) / Max(0.001, 1.0 - at)))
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
        restCx := area.x + area.w / 2, restCy := area.y + Round(area.h / 2) - S(2)
        targetCx := restCx, targetCy := restCy - S(2)
        appear := QuotaDeckLayerAppear(deck, 1)
        t := deck.values.Length >= 1 ? deck.values[1] : 0.0
        e := Min(1.0, Max(0.0, t))
        cy := restCy + (targetCy - restCy) * e
        appearScale := 0.84 + 0.16 * appear
        coreR := (rRest + (rExtract - rRest) * e) * appearScale
        r := coreR + DeckOuterBand(e, scale) * appearScale
        items.Push({index: 1, layer: deck.layers[1], hasIcon: true, cx: restCx, cy: cy, restCx: restCx,
            restCy: restCy, r: r, coreR: coreR, restCoreR: rRest * appearScale,
            extractCoreR: rExtract * appearScale,
            rRest: rRest, t: t, e: e,
            appear: appear, tiltFactor: 0.0,
            xf: ComputeDiscTransform3D(0, 0, 0), yaw: 0.0, pitch: 0.0, roll: 0.0, rollDeg: 0.0, pill: 0})
        return {area: area, items: items, maxT: maxT, activeIdx: activeIdx, tiltT: 0.0,
            targetCx: targetCx, targetCy: targetCy, splitBaseX: restCx, splitStepX: 0,
            ; The side extras park outside the fully extracted ring, so they stay put while the ring
            ; grows and shrinks underneath them.
            extrasSlot: {right: restCx - (rExtract + DeckOuterBand(1, scale)) - S(6), cy: restCy}}
    }
    tiltT := deck.HasOwnProp("tiltT") ? Min(1.0, Max(0.0, deck.tiltT)) : (maxT > 0.05 ? 1.0 : 0.0)
    rRest := n <= 3 ? S(54) : Max(S(42), S(56 - n * 2)), rExtract := S(79)
    restStepX := n <= 3 ? S(24) : Max(S(14), Round(S(68) / n))
    tiltAdd := n <= 3 ? S(8) : S(4)
    splitBaseX := area.x + S(64)
    splitStepX := restStepX + tiltAdd
    if n >= 4
        splitStepX := Min(splitStepX, Max(S(10), (area.x + area.w * 0.46 - rRest - splitBaseX) / (n - 1)))
    stepX := restStepX + (splitStepX - restStepX) * tiltT
    stepY := 0
    stackSpanX := (n - 1) * stepX
    centerBaseX := area.x + area.w / 2 - stackSpanX / 2
    baseX := centerBaseX + (splitBaseX - centerBaseX) * maxT, baseY := area.y + S(108)
    ; The extracted ring still has to fit once its band lifts and thickens, so the target keeps the
    ; lifted outer radius clear of the stage edge.
    targetCx := area.x + area.w - S(104), targetCy := baseY
    slot := Min(S(96), (area.w - S(16)) / Max(1, n)), gap := Min(S(8), slot * 0.14)
    pillLeft := area.x + (area.w - (n * slot - gap)) / 2
    for index, layer in deck.layers {
        appear := QuotaDeckLayerAppear(deck, index)
        t := deck.values.Length >= index ? deck.values[index] : 0.0
        e := Min(1.0, Max(0.0, t))
        partX := partY := 0
        if activeIdx > 0 && index != activeIdx
            partX := index < activeIdx ? -S(7) * maxT : S(9) * maxT
        slide := index > 1 ? (1.0 - appear) * 0.78 : 0.0
        restCx := baseX + (index - 1) * stepX + partX - slide * stepX
        restCy := baseY + (index - 1) * stepY + partY - slide * stepY
        wave := e = 1.0 ? 0.0 : Sin(e * 3.141592653589793)
        cx := restCx + (targetCx - restCx) * e
        cy := restCy + (targetCy - restCy) * e - wave * S(14)
        tiltFactor := tiltT * (1.0 - e)
        yaw := 26.0 * tiltFactor, pitch := 15.0 * tiltFactor, roll := wave * 36.0
        xf := ComputeDiscTransform3D(yaw, pitch, roll)
        appearScale := 0.84 + 0.16 * appear
        depthScale := 1.0 - Min(0.12, (index - 1) * 0.032) * (1.0 - e)
        coreR := (rRest * depthScale + (rExtract - rRest * depthScale) * e) * appearScale
        r := coreR + DeckOuterBand(e, scale) * appearScale
        pill := {x: pillLeft + (index - 1) * slot, y: area.y + area.h - S(21), w: slot - gap, h: S(16)}
        items.Push({index: index, layer: layer, hasIcon: (index = 1), cx: cx, cy: cy, restCx: restCx,
            restCy: restCy, r: r, coreR: coreR,
            restCoreR: rRest * (1.0 - Min(0.12, (index - 1) * 0.032)) * appearScale,
            extractCoreR: rExtract * appearScale,
            rRest: rRest, t: t, e: e, appear: appear, tiltFactor: tiltFactor,
            xf: xf, yaw: yaw, pitch: pitch, roll: roll, rollDeg: roll, pill: pill})
    }
    return {area: area, items: items, maxT: maxT, activeIdx: activeIdx, tiltT: tiltT,
        targetCx: targetCx, targetCy: targetCy, splitBaseX: splitBaseX, splitStepX: splitStepX, baseY: baseY,
        extrasSlot: 0}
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
    index := QuotaDeckHitTest(frame, x, y)
    if !index
        return {index: 0, petal: 0}
    layout := ComputeQuotaDeckLayout(frame)
    return {index: index, petal: QuotaDeckPetalAt(frame, layout.items[index], x, y)}
}

QuotaDeckHitTest(frame, x, y) {
    if !frame.HasOwnProp("deck") || !frame.deck
        return 0
    layout := ComputeQuotaDeckLayout(frame), area := layout.area, n := layout.items.Length
    if !DockContains(area, x, y)
        return 0
    if n = 1 {
        item := layout.items[1]
        return PointInDisc3D(x, y, {cx: item.cx, cy: item.cy, r: item.r, xf: item.xf}) ? 1 : 0
    }
    for item in layout.items {
        p := item.pill
        if p && x >= p.x && x <= p.x + p.w && y >= p.y && y <= p.y + p.h
            return item.index
    }
    active := layout.activeIdx ? layout.items[layout.activeIdx] : 0
    if active && active.t > 0.08 && PointInDisc3D(x, y, active)
        return active.index
    split := active && active.t > 0.08
    tilt := split ? 1.0 : layout.tiltT
    rest := {xf: ComputeDiscTransform3D(26 * tilt, 15 * tilt, 0)}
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

QuotaDeckLayerAccent(layer) {
    static colors := [0xFF38BDF8, 0xFFC084FC, 0xFF34D399, 0xFFFBBF24]
    if layer.kind = "single" || layer.rows[1].pct < 15
        return QuotaDeckLayerColor(layer, 1)
    return colors[Mod(Max(1, layer.order) - 1, colors.Length) + 1]
}

PaintQuotaDeckStage(frame, g) {
    area := QuotaDeckArea(frame), scale := frame.scale
    S(px) => Round(px * scale)
    full := frame.HasOwnProp("full") ? frame.full : frame.rect
    PaintEtchedDivider(g, S(14), area.y - S(2), full.w - S(28), scale, SurfaceDepthMode(frame))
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

; Darken the colour only. The alpha has to stay untouched, because the glass renderer recognises
; the liquid pass by its alpha matching the layer opacity and skips the whole tube otherwise.
DimArgb(color, amount) {
    a := (color >> 24) & 255
    return (a << 24) | (Round(((color >> 16) & 255) * (1 - amount)) << 16)
        | (Round(((color >> 8) & 255) * (1 - amount)) << 8) | Round((color & 255) * (1 - amount))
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
    layerLift := 0.0
    for rowIndex, row in layer.rows {
        key := item.index "|" rowIndex
        if lifts && lifts.Has(key)
            layerLift := Max(layerLift, lifts[key])
    }
    DrawTube(r, pen, start, sweep, color, progress, timePct, tubeWidth, tubeWall, alpha := 1.0) {
        if IsObject(ctx) {
            ctx.gapDeg := 0
            ctx.tick := Max(0, Min(1, timePct / 100))
            ctx.strength := ShowPaceTicks(frame) && timePct >= 0 ? QuotaDeckTickReveal(arcReveal, timePct) : 0
            ctx.nativeTick := false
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
        if ShowPaceTicks(frame) && timePct >= 0 && !(IsObject(ctx) && ctx.nativeTick)
            GlassEllipseTick(g, 0, 0, r, r, pen, start + sweep * (timePct / 100.0), 0xF00E1015, 0xFFFFFFFF,
                QuotaDeckTickReveal(arcReveal, timePct) * fade)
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
        else if layerLift > 0
            arcColor := DimArgb(arcColor, layerLift * 0.3)
        DrawTube(r, stroke * gain, start, sweep, arcColor, progress, row.timePct, tubeWidth * gain, 0)
    }
}

PaintQuotaDeckFace(frame, g, item, color, frontAlpha, opacity) {
    S(px) => Round(px * frame.scale)
    r := item.r, e := item.e, box := Buffer(16), brush := 0
    NumPut("Float", -r, "Float", -r, "Float", 2 * r, "Float", 2 * r, box)
    for gradient in [[LerpArgb(0xCC283244, 0xE0222B3C, e), LerpArgb(0xE0121722, 0xEE0F131C, e)],
        [0x2CFFFFFF, 0x00FFFFFF]] {
        Gp("CreateLineBrushFromRect", "Ptr", box, "UInt", ScaleArgbAlpha(gradient[1], opacity),
            "UInt", ScaleArgbAlpha(gradient[2], opacity), "Int", 2, "Int", 3, "Ptr*", &brush)
        try Gp("FillEllipse", "Ptr", g, "Ptr", brush, "Float", -r, "Float", -r, "Float", 2 * r, "Float", 2 * r)
        finally Gp("DeleteBrush", "Ptr", brush)
    }
    GlassEllipse(g, 0, 0, r, r, (Round((0x1C + 0x10 * e) * opacity) << 24) | (color & 0xFFFFFF))
    GlassEllipseArc(g, 0, 0, r, r, frame.scale * (1 + 0.45 * e), 0, 360,
        ScaleArgbAlpha(LerpArgb(0x64FFFFFF, 0x9CFFFFFF, e), opacity), 0)
    GlassEllipseArc(g, 0, 0, r, r, frame.scale * 1.55, -162, 108,
        ScaleArgbAlpha(LerpArgb(0x88FFFFFF, 0xC4FFFFFF, e), opacity), 0)
    GlassEllipseArc(g, 0, 0, r, r, frame.scale * 1.1, 22, 95,
        ScaleArgbAlpha(0x34000000 | (color & 0xFFFFFF), opacity), 0)
    PaintQuotaDeckArcs(frame, g, item, opacity)
    if !item.hasIcon
        return
    ; This clip lives only for the saved face transform. Intersect the unfolding clip.
    ; The idle well shrinks so the inner short-window arc has room beside the outer ring.
    wellR := item.coreR * (0.55 + 0.07 * e), iconR := item.coreR * 0.40, path := 0
    iconAlpha := opacity * (1.0 - 0.90 * frontAlpha)
    GlassEllipse(g, 0, 0, wellR, wellR, ScaleArgbAlpha(0xC60B0F18, opacity))
    GlassEllipseArc(g, 0, 0, wellR, wellR, frame.scale, 0, 360, ScaleArgbAlpha(0x34FFFFFF, opacity), 0)
    Gp("CreatePath", "Int", 0, "Ptr*", &path)
    try {
        Gp("AddPathEllipse", "Ptr", path, "Float", -wellR, "Float", -wellR, "Float", 2 * wellR, "Float", 2 * wellR)
        Gp("SetClipPath", "Ptr", g, "Ptr", path, "Int", 1)
        if frame.HasOwnProp("icon") && frame.icon
            GlassImage(g, QuotaIconDepth(frame.icon), -iconR, -iconR, 2 * iconR, 2 * iconR, iconAlpha)
        else
            GlassText(g, TelemetryUiText(frame.HasOwnProp("badge") ? frame.badge : "", "AI"),
                -wellR, -wellR, 2 * wellR, 2 * wellR, r * 0.43, 1, ScaleArgbAlpha(0xFFFFFFFF, iconAlpha), 1)
    } finally Gp("DeletePath", "Ptr", path)
}

PaintQuotaDeckReadout(g, item, frontAlpha) {
    layer := item.layer, cx := item.cx, cy := item.cy
    ; The type is sized from the ring's final radius, so it does not grow while it fades in.
    r := item.HasOwnProp("extractCoreR") ? item.extractCoreR : item.coreR
    TextLine(label, x, y, w, h, size, color, bold := 0) => GlassText(g, label, cx + (x - w / 2) * r,
        cy + (y - h / 2) * r, w * r, h * r, size * r, bold, ScaleArgbAlpha(color, frontAlpha), 1)
    GlassEllipse(g, cx, cy, r * 0.70, r * 0.70, ScaleArgbAlpha(item.hasIcon ? 0x380F131C : 0xB80F131C, frontAlpha))
    GlassEllipseArc(g, cx, cy, r * 0.70, r * 0.70, 1, 0, 360, ScaleArgbAlpha(0x30FFFFFF, frontAlpha), 0)
    TextLine(TelemetryUiText(layer.label, "Source"), 0, -0.40, 1.18, 0.22, 0.144, 0xFFE2E8F0, 1)
    if layer.kind = "single" {
        row := layer.rows[1]
        TextLine(Round(row.pct) "%", 0, -0.075, 1.26, 0.43, 0.32, 0xFFFFFFFF, 1)
        TextLine(TelemetryUiText(row.value), 0, 0.22, 1.16, 0.21, 0.145, QuotaDeckLayerColor(layer, 1), 1)
        TextLine(TelemetryUiText(row.reset, "No reset cycle"), 0, 0.41, 1.04, 0.18, 0.112, 0xFFC1CBDA)
        return
    }
    GlassShape(g, cx - r * 0.006, cy - r * 0.225, r * 0.012, r * 0.59, 0, ScaleArgbAlpha(0x35FFFFFF, frontAlpha))
    for i, row in layer.rows {
        x := i = 1 ? -0.305 : 0.305, pct := Round(row.pct) "%"
        window := row.HasOwnProp("window") ? row.window : ""
        tag := window = "5h" ? "5H" : window = "weekly" ? "WEEK" : StrUpper(SubStr(TelemetryUiText(row.label), 1, 4))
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
            TextLine(detail, x, 0.27, 0.56, 0.15, detailSize, 0xFFCBD5E1)
            TextLine(reset, x, 0.40, 0.55, 0.16, 0.112, 0xFFB3C0D2)
        } else
            TextLine(reset, x, 0.30, 0.62, 0.16, 0.104, 0xFFB3C0D2)
    }
}

PaintQuotaDeckLayer(frame, g, item, maxT, activeIdx) {
    S(px) => Round(px * frame.scale)
    opacity := item.appear * (activeIdx > 0 && item.index != activeIdx ? (1.0 - 0.24 * maxT) : 1.0)
    if opacity <= 0.001
        return
    r := item.r, e := item.e, xf := item.xf
    ; The readout only appears once the ring has nearly landed, so the text does not drift while the
    ; disc is still travelling.
    frontAlpha := e > 0.92 ? Min(1.0, (e - 0.92) / 0.08) : 0.0
    color := QuotaDeckLayerAccent(item.layer)
    slabThick := S(9.0) * item.tiltFactor
    depth := item.tiltFactor + e
    ; Shadow, four back slices, then face. Each local transform composes with the shell translation.
    for pass in [5, 4, 3, 2, 1, 0] {
        if pass && pass < 5 && item.tiltFactor <= 0.03
            continue
        dx := pass = 5 ? frame.scale * (1.5 + 4.0 * depth) : slabThick * pass / 4
        dy := pass = 5 ? frame.scale * (3.0 + 5.5 * depth) : slabThick * 0.42 * pass / 4
        if pass = 5 && frame.deck.layers.Length = 1
            stage := QuotaDeckArea(frame), dy := Min(dy, stage.y + stage.h - item.cy - r - S(10))
        state := matrix := 0
        Gp("SaveGraphics", "Ptr", g, "UInt*", &state)
        try {
            Gp("CreateMatrix2", "Float", xf.m11, "Float", xf.m12, "Float", xf.m21, "Float", xf.m22,
                "Float", item.cx + dx, "Float", item.cy + dy, "Ptr*", &matrix)
            try Gp("MultiplyWorldTransform", "Ptr", g, "Ptr", matrix, "Int", 0)
            finally Gp("DeleteMatrix", "Ptr", matrix)
            if pass = 5 {
                Loop 3 {
                    sr := r + S(8 - 2.5 * A_Index)
                    GlassEllipse(g, 0, 0, sr, sr, Round(A_Index * (7 + 9 * depth) * opacity) << 24)
                }
            } else if pass {
                GlassEllipse(g, 0, 0, r, r, ScaleArgbAlpha(0x2E101624, opacity))
                rim := Round(0x70 - (pass - 1) * (0x70 - 0x24) / 3)
                GlassEllipseArc(g, 0, 0, r, r, frame.scale, 0, 360,
                    ScaleArgbAlpha((rim << 24) | (color & 0xFFFFFF), opacity), 0)
                if pass = 1
                    GlassEllipseArc(g, 0, 0, r, r, frame.scale * 1.1, -155, 95,
                        ScaleArgbAlpha(0x34FFFFFF, opacity), 0)
            } else
                PaintQuotaDeckFace(frame, g, item, color, frontAlpha, opacity)
        } finally Gp("RestoreGraphics", "Ptr", g, "UInt", state)
    }
    if frontAlpha > 0
        PaintQuotaDeckReadout(g, item, frontAlpha * opacity)
}

PaintQuotaDeckFloorShadow(frame, g, activeItem) {
    S(px) => Round(px * frame.scale)
    fx := activeItem.cx, fy := activeItem.cy + activeItem.r + S(6)
    stage := QuotaDeckArea(frame)
    available := Max(1, stage.y + stage.h - fy - S(2))
    ratio := activeItem.r / Max(1.0, S(66))
    shadowE := Min(1.0, Max(0.0, (activeItem.e - 0.04) / 0.72)) * activeItem.appear
    if shadowE <= 0
        return
    rgb := QuotaDeckLayerAccent(activeItem.layer) & 0xFFFFFF
    center := Buffer(8), edge := Buffer(4)
    NumPut("Float", fx, "Float", fy, center)
    for spec in [[64, 13, 0x8A000000], [36, 5.5, 0xAE000000], [52, 9.5, 0x42000000 | rgb]] {
        rx := S(spec[1]) * ratio * (0.65 + 0.35 * shadowE), ry := Min(available, S(spec[2]) * (0.85 + 0.15 * ratio))
        path := brush := 0, count := 1
        NumPut("UInt", spec[3] & 0xFFFFFF, edge)
        Gp("CreatePath", "Int", 0, "Ptr*", &path)
        try {
            Gp("AddPathEllipse", "Ptr", path, "Float", fx - rx, "Float", fy - ry, "Float", 2 * rx, "Float", 2 * ry)
            Gp("CreatePathGradientFromPath", "Ptr", path, "Ptr*", &brush)
            try {
                Gp("SetPathGradientCenterPoint", "Ptr", brush, "Ptr", center)
                Gp("SetPathGradientCenterColor", "Ptr", brush, "UInt", ScaleArgbAlpha(spec[3], shadowE))
                Gp("SetPathGradientSurroundColorsWithCount", "Ptr", brush, "Ptr", edge, "Int*", &count)
                Gp("FillPath", "Ptr", g, "Ptr", brush, "Ptr", path)
            } finally Gp("DeleteBrush", "Ptr", brush)
        } finally Gp("DeletePath", "Ptr", path)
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

PaintQuotaDeckPill(frame, g, item, activeIdx) {
    S(px) => Round(px * frame.scale)
    if !item.pill
        return
    p := item.pill, deck := frame.deck, opacity := item.appear
    if opacity <= 0.001
        return
    hot := item.index = (deck.HasOwnProp("hover") && deck.hover ? deck.hover : activeIdx)
    color := QuotaDeckLayerAccent(item.layer), rgb := color & 0xFFFFFF
    GlassShape(g, p.x, p.y, p.w, p.h, p.h / 2, ScaleArgbAlpha(hot ? (0x34000000 | rgb) : 0x0EFFFFFF, opacity),
        ScaleArgbAlpha(hot ? (0xA8000000 | rgb) : 0x16FFFFFF, opacity), frame.scale,
        ScaleArgbAlpha(hot ? (0x14000000 | rgb) : 0, opacity))
    dot := Min(S(2.2), p.w * 0.13), midY := p.y + p.h / 2
    dotX := p.x + Min(S(11), p.w / 2)
    GlassEllipse(g, dotX, midY, dot * 1.6, dot * 1.6, ScaleArgbAlpha(0x28000000 | rgb, opacity))
    GlassEllipse(g, dotX, midY, dot, dot, ScaleArgbAlpha(color, opacity))
    if p.w > S(30)
        GlassText(g, QuotaDeckPillLabel(item.layer), p.x + S(15), p.y, p.w - S(21), p.h,
            S(10), 1, ScaleArgbAlpha(hot ? 0xFFFFFFFF : 0xFFC5D0E0, opacity), 1)
}

PaintQuotaDeck(frame, g) {
    if !frame.HasOwnProp("deck") || !frame.deck || !frame.deck.layers.Length
        return
    S(px) => Round(px * frame.scale)
    layout := ComputeQuotaDeckLayout(frame), area := layout.area, moving := [], state := 0
    Gp("SaveGraphics", "Ptr", g, "UInt*", &state)
    try {
        Gp("SetClipRect", "Ptr", g, "Float", area.x, "Float", area.y, "Float", area.w, "Float", layout.items.Length = 1 ? area.h : area.h - S(24), "Int", 1)
        Loop layout.items.Length {
            item := layout.items[layout.items.Length - A_Index + 1]
            if item.t <= 0.12
                PaintQuotaDeckLayer(frame, g, item, layout.maxT, layout.activeIdx)
            else {
                pos := moving.Length + 1
                while pos > 1 && moving[pos - 1].t > item.t
                    pos -= 1
                moving.InsertAt(pos, item)
            }
        }
        if layout.activeIdx && layout.items[layout.activeIdx].e > 0.04
            PaintQuotaDeckFloorShadow(frame, g, layout.items[layout.activeIdx])
        for item in moving
            PaintQuotaDeckLayer(frame, g, item, layout.maxT, layout.activeIdx)
    } finally Gp("RestoreGraphics", "Ptr", g, "UInt", state)
    for item in layout.items
        PaintQuotaDeckPill(frame, g, item, layout.activeIdx)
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

ActivePoolRects(frame) {
    S(px) => Round(px * frame.scale)
    full := frame.HasOwnProp("full") ? frame.full : frame.rect
    lines := frame.quota.lines.Length
    x := S(8), w := full.w - S(16)
    return {openai: {x: x, y: S(36), w: w, h: S(7)},
        tangmao: {x: x, y: S(BalanceRowTop(lines) - BALANCE_GLOW_PAD_PX), w: w,
            h: S(BALANCE_ROW_PX + 2 * BALANCE_GLOW_PAD_PX)}}
}

RouteTrackRect(frame) {
    S(px) => Round(px * frame.scale)
    full := frame.HasOwnProp("full") ? frame.full : frame.rect
    area := QuotaDeckArea(frame)
    return {x: S(14), y: area.y + area.h + S(6), w: full.w - S(28), h: S(30 + 2 * ROUTE_TRACK_PAD_PX)}
}

RouteButtonRects(frame) {
    track := RouteTrackRect(frame)
    S(px) => Round(px * frame.scale)
    pad := S(ROUTE_TRACK_PAD_PX), gap := S(ROUTE_TRACK_GAP_PX)
    w := (track.w - 2 * pad - gap) / 2, y := track.y + pad, h := track.h - 2 * pad
    return [{x: track.x + pad, y: y, w: w, h: h}, {x: track.x + pad + w + gap, y: y, w: w, h: h}]
}

RouteButtonHitTest(frame, x, y) {
    if !frame.HasOwnProp("routeUi") || !frame.routeUi
        return 0
    for i, r in RouteButtonRects(frame) {
        if x >= r.x && x <= r.x + r.w && y >= r.y && y <= r.y + r.h
            return i
    }
    return 0
}

; Stacked feathered plates: even coverage over the whole area, fading to nothing on every edge.
; The 8-bit alpha budget is shared out by largest remainder so the plate follows `alpha` one step
; at a time. Rounding each layer on its own snaps the whole plate between a few fixed levels.
PaintSoftPlate(g, x, y, w, h, radius, color, alpha, featherX, featherY, steps := 10) {
    if alpha <= 0.004 || w <= 2 || h <= 2 || steps < 2
        return
    total := Round(((color >> 24) & 0xFF) * alpha)
    if total <= 0
        return
    wsum := steps * (steps + 1) / 2
    alphas := [], fracs := [], sum := 0
    Loop steps {
        q := total * A_Index / wsum
        f := Floor(q)
        alphas.Push(f), fracs.Push(q - f)
        sum += f
    }
    while sum < total {
        best := 1, bestFrac := -1.0
        Loop steps {
            if fracs[A_Index] > bestFrac {
                bestFrac := fracs[A_Index], best := A_Index
            }
        }
        alphas[best] += 1, fracs[best] := -1.0, sum += 1
    }
    Loop steps {
        a := alphas[A_Index]
        if a <= 0
            continue
        i := A_Index - 1
        ix := featherX * i / (steps - 1), iy := featherY * i / (steps - 1)
        lw := w - 2 * ix, lh := h - 2 * iy
        if lw <= 1 || lh <= 1
            break
        GlassShape(g, x + ix, y + iy, lw, lh, Max(1.0, radius - Min(ix, iy)),
            (a << 24) | (color & 0xFFFFFF))
    }
}

PaintPoolGlow(frame, g, rect, accent, strength, nowMs) {
    if strength <= 0.004
        return
    S(px) => Round(px * frame.scale)
    breath := 0.5 - 0.5 * Cos(6.283185307179586 * Mod(nowMs, 3600.0) / 3600.0)
    k := strength * (0.5 + 0.5 * breath)
    bleed := S(GLOW_BLEED_PX)
    x := rect.x - bleed, y := rect.y - bleed
    w := rect.w + 2 * bleed, h := rect.h + 2 * bleed
    PaintSoftPlate(g, x, y, w, h, S(12), accent, 0.2 * k, S(22), S(14), 12)
    bandW := S(220)
    bx := x - bandW / 2 + w * (Mod(nowMs, 4200.0) / 4200.0)
    PaintSoftPlate(g, bx, y, bandW, h, S(12), 0xFFFFFFFF, 0.06 * k, bandW * 0.46, S(14), 16)
}

PaintPoolDotPulse(frame, g, cx, cy, accent, strength, nowMs) {
    if strength <= 0.004
        return
    t := Mod(nowMs, 3600.0) / 3600.0
    radius := 3.25 * frame.scale + (1.0 + 4.5 * t) * frame.scale
    GlassEllipseArc(g, cx, cy, radius, radius, Max(1.0, 1.1 * frame.scale), 0, 360, 0,
        ScaleArgbAlpha(accent, 0.5 * strength * (1 - t) ** 2))
}

PaintActivePoolGlow(frame, g) {
    if !frame.HasOwnProp("routeUi") || !frame.routeUi || !frame.HasOwnProp("quota") || !frame.quota
        return
    S(px) => Round(px * frame.scale)
    mix := frame.HasOwnProp("routeMix") ? Min(1.0, Max(0.0, frame.routeMix))
        : (NormalizeCodexRoute(frame.HasOwnProp("route") ? frame.route : "openai") = "tangmao" ? 1.0 : 0.0)
    nowMs := frame.HasOwnProp("nowMs") ? frame.nowMs : 0
    lines := frame.quota.lines.Length
    rects := ActivePoolRects(frame)
    dot := S(6.5)
    state := 0
    Gp("SaveGraphics", "Ptr", g, "UInt*", &state)
    try {
        if mix < 0.996 {
            PaintPoolGlow(frame, g, rects.openai, 0xFF38BDF8, 1.0 - mix, nowMs)
            Loop Min(2, lines)
                PaintPoolDotPulse(frame, g, S(14) + dot / 2, S(41 + (A_Index - 1) * 50 + 10), 0xFF38BDF8, 1.0 - mix, nowMs)
        }
        if mix > 0.004 {
            PaintPoolGlow(frame, g, rects.tangmao, 0xFF34D399, mix, nowMs)
            PaintPoolDotPulse(frame, g, S(14) + dot / 2, S(BalanceRowTop(lines) + 10), 0xFF34D399, mix, nowMs)
        }
    } finally Gp("RestoreGraphics", "Ptr", g, "UInt", state)
}

PaintFaceInnerShadow(g, x, y, w, h, radius, alpha) {
    if alpha <= 0.01 || w <= 2 || h <= 2
        return
    path := CreateRoundedRectPath(x, y, w, h, radius)
    brush := 0
    try {
        box := Buffer(16), stops := Buffer(12), offsets := Buffer(12)
        NumPut("Float", x, "Float", y, "Float", w, "Float", h, box)
        Gp("CreateLineBrushFromRect", "Ptr", box, "UInt", 0x00000000, "UInt", 0x00000000,
            "Int", 1, "Int", 3, "Ptr*", &brush)
        NumPut("UInt", ScaleArgbAlpha(0xFF000000, alpha), stops, 0)
        NumPut("UInt", 0x00000000, stops, 4)
        NumPut("UInt", 0x00000000, stops, 8)
        NumPut("Float", 0.0, offsets, 0), NumPut("Float", 0.4, offsets, 4), NumPut("Float", 1.0, offsets, 8)
        Gp("SetLinePresetBlend", "Ptr", brush, "Ptr", stops, "Ptr", offsets, "Int", 3)
        Gp("FillPath", "Ptr", g, "Ptr", brush, "Ptr", path)
    } finally {
        if brush
            Gp("DeleteBrush", "Ptr", brush)
        Gp("DeletePath", "Ptr", path)
    }
}

PaintRouteButton(frame, g, rect, label, accent, selected, down, hot, depth) {
    S(px) => Round(px * frame.scale)
    r := S(10), lip := S(2.6) * (1 - down)
    faceH := rect.h - lip
    if selected
        PaintSoftPlate(g, rect.x - S(8), rect.y - S(8), rect.w + S(16), rect.h + S(16), r + S(8),
            accent, 0.3 * down, S(14), S(14), 10)
    if lip >= 0.5 {
        GlassShape(g, rect.x, rect.y + faceH - S(1.5), rect.w, lip + S(1.5), r, 0xF20A0D13)
        GlassShape(g, rect.x + S(2), rect.y + rect.h, rect.w - S(4), S(2.5), S(1.2),
            ScaleArgbAlpha(0xFF000000, 0.26 * (1 - down)))
    }
    if selected
        top := LerpArgb(0xE8161D29, accent, 0.55), bot := LerpArgb(0xE81D2635, accent, 0.28)
    else if down > 0.5
        top := 0xE8242D3D, bot := 0xE81B2230
    else
        top := LerpArgb(0xE82C3646, 0xF05A7190, hot), bot := LerpArgb(0xE81E2634, 0xEB2B405C, hot)
    PaintRaisedPill(g, rect.x, rect.y, rect.w, faceH, r, top, bot, 0x00FFFFFF, frame.scale, depth, down > 0.5)
    PaintFaceInnerShadow(g, rect.x, rect.y, rect.w, faceH, r, 0.34 * down)
    textColor := selected ? 0xFFFFFFFF : down > 0.5 ? 0xFFE2E8F0 : LerpArgb(0xFF94A3B8, 0xFFFFFFFF, hot)
    GlassText(g, label, rect.x, rect.y, rect.w, rect.h, S(12), 1, textColor, 1)
}

PaintRouteButtons(frame, g) {
    if !frame.HasOwnProp("routeUi") || !frame.routeUi
        return
    S(px) => Round(px * frame.scale)
    depth := SurfaceDepthMode(frame)
    selected := NormalizeCodexRoute(frame.HasOwnProp("route") ? frame.route : "openai") = "tangmao" ? 2 : 1
    labels := [CodexRouteLabel("openai"), CodexRouteLabel("tangmao")]
    accents := [0xFF38BDF8, 0xFF34D399]
    btn := frame.HasOwnProp("routeBtn") ? frame.routeBtn : 0
    track := RouteTrackRect(frame)
    state := 0
    Gp("SaveGraphics", "Ptr", g, "UInt*", &state)
    try {
        PaintRecessedGroove(g, track.x, track.y, track.w, track.h, S(14), 0x40000000, frame.scale, depth)
        for i, rect in RouteButtonRects(frame) {
            down := i = selected ? 1.0 : 0.0, hot := 0.0
            if btn {
                down := Max(btn.sel[i], btn.press[i])
                hot := btn.hot[i]
            }
            PaintRouteButton(frame, g, rect, labels[i], accents[i], i = selected, down, hot, depth)
        }
    } finally Gp("RestoreGraphics", "Ptr", g, "UInt", state)
}

PaintPopoverOverlay(frame, g) {
    PaintQuotaDeck(frame, g)
    PaintRouteButtons(frame, g)
}

RenderDeckPreviews(outDir) {
    Row(label, pct, value, reset, timePct, source, group, window := "single") => {label: label, pct: pct,
        value: value, reset: reset, timePct: timePct, source: source, group: group, window: window}
    DirCreate(outDir)
    StartDockGdi()
    png := Buffer(16)
    if DllCall("ole32\CLSIDFromString", "WStr", "{557CF406-1A04-11D3-9A73-0000F81EF32E}", "Ptr", png)
        throw Error("Invalid PNG encoder")
    apps := [
        {name: "Antigravity", badge: "AG", icon: A_ScriptDir "\assets\icons\antigravity.png", lines: [
            Row("Gemini 5h", 82, "82%", "Resets 14:35", 67, "antigravity", "gemini", "5h"),
            Row("Gemini Weekly", 47, "47%", "Resets 12/21 13:38", 62, "antigravity", "gemini", "weekly"),
            Row("Claude/GPT 5h", 71, "71%", "Resets 13:20", 68, "antigravity", "claude-gpt", "5h"),
            Row("Claude/GPT Weekly", 94, "94%", "Resets 12/22 09:30", 74, "antigravity", "claude-gpt", "weekly")],
            views: [["ag-rest", [0, 0], 0, 0], ["ag-entrance", [0, 0], 0, 0, 360],
                ["ag-tilt", [0, 0], 1, 0], ["ag-extract-1", [1, 0], 1, 1], ["ag-extract-2", [0, 1], 1, 2]]},
        {name: "Qoder CN", badge: "QD", icon: A_ScriptDir "\assets\icons\qoder.png", lines: [
            Row("Primary", 68, "1448/2130", "Resets 01/01", 51, "qoder.primary", "primary"),
            Row("Org Shared", 92, "9204/10000", "Resets 01/01", 51, "qoder.org", "org"),
            Row("Qoder Bot", 100, "998/1000", "Exp 12/17", -1, "qoder.dedicated.bot", "dedicated.bot")],
            views: [["qoder-rest", [0, 0, 0], 0, 0], ["qoder-tilt", [0, 0, 0], 1, 0],
                ["qoder-extract-1", [1, 0, 0], 1, 1]]},
        {name: "Codex", badge: "CX", icon: A_ScriptDir "\assets\icons\codex.png", lines: [
            Row("5h Window", 28, "28%", "Resets 00:07", 9, "codex", "core", "5h"),
            Row("7d Window", 85, "85%", "Resets 12/23 23:10", 85, "codex", "core", "weekly")],
            views: [["codex-rest", [0], 0, 0], ["codex-extract-1", [1], 1, 1]]},
        ; The live Qoder rows, whose long usage fractions are what the callout has to fit.
        {name: "Qoder CN", badge: "QL", icon: A_ScriptDir "\assets\icons\qoder.png", lines: [
            Row("Primary", 0, "0/2130", "Resets 12/31", 40, "qoder.primary", "primary"),
            Row("Org Shared", 45, "13602/30000", "Resets 12/31", 40, "qoder.org", "org")],
            views: [["qoder-live-rest", [0, 0], 0, 0]]}]
    icons := LoadDockIcons(apps, 96)
    try {
        for i, app in apps {
            header := app.name = "Codex" ? app.name " · ChatGPT Plus" : app.name " · Quota"
            q := {ok: true, stale: false, header: header, updatedAt: "10:30", lines: app.lines}
            layers := OrderQuotaLayers(app.name, QuotaLayerDefinitions(app.name, q), {orders: Map(), maxSeq: 0}, A_Now)
            routeUi := app.name = "Codex"
            extraTop := routeUi ? RouteExtraTop(q.lines.Length) : 0
            extraBottom := routeUi ? ROUTE_ROW_PX : 0
            rect := {x: 0, y: 0, w: 440, h: 38 + 28 + QuotaDeckHeight(layers.Length)
                + extraTop + extraBottom}
            frame := {rect: rect, full: rect, scale: 1, quota: q, icon: icons[i], badge: app.badge, name: app.name,
                activeStatus: "active", surfaceDepth: 1, showPaceTicks: true, route: "openai", routeUi: routeUi,
                extraTop: extraTop, extraBottom: extraBottom, nowMs: 1800, routeMix: 0.0,
                tangmao: routeUi ? {ok: true, stale: false, balance: 281.99982021, unit: "USD", updatedAt: "10:30"} : 0,
                routeBtn: {sel: [1.0, 0.0], press: [0.0, 0.0], hot: [0.0, 0.0]}}
            for view in app.views {
                frame.deck := {layers: layers, values: view[2], reveal: 1.0, tiltT: view[3], hover: view[4]}
                if view.Length > 4
                    frame.deck.elapsedMs := view[5]
                bmp := RenderToCachedBitmap(rect.w, rect.h, PaintQuotaPopover.Bind(frame))
                try Gp("SaveImageToFile", "Ptr", bmp, "WStr", outDir "\" view[1] ".png", "Ptr", png, "Ptr", 0)
                finally DisposeCachedBitmap(&bmp)
            }
            ; A lifted petal has to be rendered too, otherwise the callout placement never gets eyes on it.
            for hoverIndex in (layers.Length = 1 ? [1] : [1, 2]) {
                for petal in [1, 2] {
                    values := []
                    Loop layers.Length
                        values.Push(A_Index = hoverIndex ? 1.0 : 0.0)
                    frame.deck := {layers: layers, values: values, reveal: 1.0,
                        tiltT: layers.Length > 1 ? 1 : 0, hover: hoverIndex,
                        lifts: Map(hoverIndex "|" petal, 1.0), calloutKey: hoverIndex "|" petal}
                    bmp := RenderToCachedBitmap(rect.w, rect.h, PaintQuotaPopover.Bind(frame))
                    try Gp("SaveImageToFile", "Ptr", bmp, "WStr",
                        outDir "\" app.badge "-callout-" hoverIndex "-" petal ".png", "Ptr", png, "Ptr", 0)
                    finally DisposeCachedBitmap(&bmp)
                }
            }
            if routeUi {
                frame.deck := {layers: layers, values: [0], reveal: 1.0, tiltT: 0, hover: 0}
                hd := frame.Clone()
                hd.scale := 2
                hd.deck := frame.deck.Clone()
                hd.rect := hd.full := {x: 0, y: 0, w: rect.w*2, h: rect.h*2}
                bmp := RenderToCachedBitmap(hd.rect.w, hd.rect.h, PaintQuotaPopover.Bind(hd))
                try Gp("SaveImageToFile", "Ptr", bmp, "WStr", outDir "\codex-rest-200.png", "Ptr", png, "Ptr", 0)
                finally DisposeCachedBitmap(&bmp)
                for step in [0.35, 0.65, 1.0] {
                    hd.deck.values := [step]
                    bmp := RenderToCachedBitmap(hd.rect.w, hd.rect.h, PaintQuotaPopover.Bind(hd))
                    try Gp("SaveImageToFile", "Ptr", bmp, "WStr", outDir "\codex-expand-" Round(step*100) ".png", "Ptr", png, "Ptr", 0)
                    finally DisposeCachedBitmap(&bmp)
                }
                for route in ["openai", "tangmao"] {
                    frame.route := route
                    frame.routeMix := route = "tangmao" ? 1.0 : 0.0
                    frame.routeBtn := {sel: route = "tangmao" ? [0.0, 1.0] : [1.0, 0.0], press: [0.0, 0.0], hot: [0.0, 0.0]}
                    bmp := RenderToCachedBitmap(rect.w, rect.h, PaintQuotaPopover.Bind(frame))
                    try Gp("SaveImageToFile", "Ptr", bmp, "WStr", outDir "\codex-route-" route ".png", "Ptr", png, "Ptr", 0)
                    finally DisposeCachedBitmap(&bmp)
                }
            }
        }
    } finally DisposeDockIcons(icons)
}

