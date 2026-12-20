; Headless frame benchmarks; they write a report file and exit.
BenchDockFrames(outFile) {
    StartDockGdi()
    s := LoadSettings(A_ScriptDir "\data\settings.ini", "top")
    apps := LoadApps(A_ScriptDir "\data\apps.ini")
    metrics := QueryDisplayMetrics(0, 0)
    scale := metrics.scale
    full := ComputeDockedRect(s.edge, true, metrics.wa, scale, apps.Length)
    canvas := ComputeDockCanvasMetrics(s.edge, full, scale, s.magMaxScale, s.magLift)
    icons := LoadDockIcons(apps, Round(56 * scale))
    surface := LayeredSurface()
    layout := ComputeMagLayout(s.edge, full, apps.Length, scale, 0, s.magMaxScale, s.magLift)
    frame := {edge: s.edge, rect: full, full: full, canvas: canvas, magLayout: layout, apps: apps,
        icons: icons, iconsBaked: true, windows: [1, 1, 0, 1, 1, 1, 0], scale: scale, quotas: Map(),
        expandT: 1, sticky: false, active: 4, selection: 0, highlight: 0, hover: 4,
        snapHint: "", dragging: false, breathMs: -1, breathStrength: 0, glowMs: -1, glowStrength: 1.0,
        pointerLocal: 0, glassOpacity: s.glassOpacity, surfaceDepth: s.surfaceDepth,
        indicators: 0}
    painter := PaintDockGlass.Bind(frame)
    report := "BENCH canvas=" canvas.w "x" canvas.h " scale=" scale " apps=" apps.Length "`n"
    try {
        for mode in ["sweep", "still", "still-glow"] {
            samples := []
            lastKey := "", painted := 0, skipped := 0
            sampleClock := A_TickCount
            Loop 130 {
                i := A_Index
                if mode = "sweep" {
                    px := full.w * (0.18 + 0.64 * ((i - 1) / 129.0))
                    hover := 1, best := 1.0e18
                    for idx, item in layout.items {
                        d := Abs(px - item.base.x)
                        if d < best
                            best := d, hover := idx
                    }
                    frame.hover := hover
                    targets := []
                    for item in layout.items
                        targets.Push(ComputeMagTargetScale(px, item.base.x, s.magRadius * 74 * scale, s.magMaxScale))
                    UpdateMagLayout(layout, full, scale, targets, s.magMaxScale, s.magLift)
                    frame.pointerLocal := {x: px, y: full.h * 0.5}
                } else if i = 1 {
                    anchor := layout.items[4].base.x
                    targets := []
                    for item in layout.items
                        targets.Push(ComputeMagTargetScale(anchor, item.base.x, s.magRadius * 74 * scale, s.magMaxScale))
                    UpdateMagLayout(layout, full, scale, targets, s.magMaxScale, s.magLift)
                    frame.hover := 4
                    frame.pointerLocal := {x: anchor, y: full.h * 0.5}
                }
                frame.glowMs := sampleClock + i * 16
                key := DockLiveFrameKey(frame.hover, frame.glowMs, "", true, frame.pointerLocal.x, frame.pointerLocal.y)
                if mode = "still-glow"
                    key .= "|" Floor(frame.glowMs / 32)
                if key = lastKey {
                    skipped += 1
                    continue
                }
                lastKey := key
                painted += 1
                t0 := QpcMs()
                surface.RenderToSelf(canvas.w, canvas.h, painter)
                t1 := QpcMs()
                if i > 10
                    samples.Push(t1 - t0)
            }
            Loop samples.Length - 1 {
                i := A_Index + 1
                v := samples[i], j := i - 1
                while j >= 1 && samples[j] > v {
                    samples[j + 1] := samples[j]
                    j -= 1
                }
                samples[j + 1] := v
            }
            total := 0.0
            for v in samples
                total += v
            report .= "BENCH " mode " painted=" painted " skipped=" skipped " frames=" samples.Length
            if samples.Length {
                p95 := samples[Max(1, Round(samples.Length * 0.95))]
                report .= " avg=" Format("{:.2f}", total / samples.Length)
                    . " p95=" Format("{:.2f}", p95) " max=" Format("{:.2f}", samples[samples.Length])
            }
            report .= "`n"
        }
        report .= BenchQuotaDeckOverlay(scale)
    } finally {
        DisposeDockIcons(icons)
    }
    FileAppend(report, "*")
    try FileAppend(report, outFile)
}

BenchQuotaDeckOverlay(scale) {
    rows := [], layers := []
    for i, pct in [68, 92, 100] {
        row := {label: "Quota " i, pct: pct, value: pct "%", reset: "Daily", timePct: 51}
        rows.Push(row)
        layers.Push({id: "qoder.bench." i, kind: "single", label: row.label, order: i, rows: [row]})
    }
    rect := {x: 0, y: 0, w: Round(440 * scale), h: Round(400 * scale)}
    frame := {rect: rect, full: rect, scale: scale, badge: "QD", quota: {lines: rows}, showPaceTicks: true,
        deck: {layers: layers, values: [0.0, 0.0, 0.0], reveal: 1.0, hover: 0}}
    surface := LayeredSurface(), painter := PaintGlassQuotaDeck.Bind(frame)
    total := peak := 0.0
    Loop 130 {
        frame.nowMs := (A_Index - 1) * 48
        t0 := QpcMs()
        surface.RenderToSelf(rect.w, rect.h, painter)
        elapsed := QpcMs() - t0
        if A_Index > 10 {
            total += elapsed
            peak := Max(peak, elapsed)
        }
    }
    return "BENCH quota-three-layer-overlay canvas=" rect.w "x" rect.h " frames=120 avg="
        . Format("{:.2f}", total / 120) " max=" Format("{:.2f}", peak) "`n"
}

BenchTemp() {
    StartDockGdi()
    bmp := g := 0
    Gp("CreateBitmapFromScan0", "Int", 400, "Int", 400, "Int", 0, "Int", 0x000E200B, "Ptr", 0, "Ptr*", &bmp)
    Gp("GetImageGraphicsContext", "Ptr", bmp, "Ptr*", &g)
    Gp("SetTextRenderingHint", "Ptr", g, "Int", 3)
    scale := 1.5, r := 62
    context := {scale: scale, opacity: 1.0, xf: {m11: 1, m12: 0, m21: 0, m22: 1}, nowMs: 0,
        behind: 0, gapDeg: 4, tick: 0.4, strength: 1, tubeWall: 0}
    Gp("TranslateWorldTransform", "Ptr", g, "Float", 200, "Float", 200, "Int", 0)
    ; A realistic deck frame: six tubes, one entrance frame after another.
    t0 := QpcMs()
    Loop 60 {
        i := A_Index
        context.nowMs := i * 16.67
        reveal := 1 - (1 - i / 60.0) ** 3
        for row in [1, 2, 3, 4, 5, 6]
            PaintDeckGlassTube(g, r + (row - 1) * 0.5, -90, -300 + row, 6, 0xFF38BDF8 + row, reveal * (0.3 + 0.1 * row), context)
    }
    t1 := QpcMs()
    FileAppend("BENCH tube entrance 360 calls total=" Round(t1 - t0, 2) " ms, per call=" Round((t1 - t0) / 360, 3) " ms`n", "*")
    t0 := QpcMs()
    Loop 60 {
        i := A_Index
        context.nowMs := 5000 + i * 16.67
        for row in [1, 2, 3, 4, 5, 6]
            PaintDeckGlassTube(g, r + (row - 1) * 0.5, -90, -300 + row, 6, 0xFF38BDF8 + row, 0.3 + 0.1 * row, context)
    }
    t1 := QpcMs()
    FileAppend("BENCH tube settled 360 calls total=" Round(t1 - t0, 2) " ms, per call=" Round((t1 - t0) / 360, 3) " ms`n", "*")
    t0 := QpcMs()
    Loop 60 {
        i := A_Index
        context.nowMs := 9000 + i * 16.67
        lift := 1 - (1 - i / 60.0) ** 3
        for row in [1, 2, 3, 4, 5, 6]
            PaintDeckGlassTube(g, r + lift * 12, -90, -300 + row, 6 + lift * 2, 0xFF38BDF8 + row, 0.3 + 0.1 * row, context)
    }
    t1 := QpcMs()
    FileAppend("BENCH tube lift 360 calls total=" Round(t1 - t0, 2) " ms, per call=" Round((t1 - t0) / 360, 3) " ms`n", "*")
    context.nowMs := 1000
    t2 := QpcMs()
    Loop 120
        PaintDeckGlassTube(g, r, -90, -300, 6, 0xFF38BDF8, 0.5, context)
    t3 := QpcMs()
    FileAppend("BENCH tube repeated 120 calls total=" Round(t3 - t2, 2) " ms, per call=" Round((t3 - t2) / 120, 3) " ms`n", "*")
    Gp("ResetWorldTransform", "Ptr", g)
    t4 := QpcMs()
    Loop 300
        GlassText(g, "Quota 82%", 10, 10, 200, 24, 14.5, 1, 0xFFFFFFFF, 1)
    t5 := QpcMs()
    FileAppend("BENCH glasstext 300 calls total=" Round(t5 - t4, 2) " ms, per call=" Round((t5 - t4) / 300, 3) " ms`n", "*")
    t6 := QpcMs()
    Loop 100 {
        i := A_Index
        GlassText(g, "Row " i, 10, 10 + i, 200, 24, 10 + i * 0.37, i & 1, 0xFFFFFFFF, Mod(i, 3))
    }
    t7 := QpcMs()
    FileAppend("BENCH glasstext varying 100 calls total=" Round(t7 - t6, 2) " ms, per call=" Round((t7 - t6) / 100, 3) " ms`n", "*")
    Gp("DeleteGraphics", "Ptr", g)
    Gp("DisposeImage", "Ptr", bmp)
}
