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
    frame := {rect: rect, full: rect, scale: scale, badge: "QD", quota: {lines: rows},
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

; Renders the quota popover at several points of its unfold over a fixture backdrop, so the shell
; and the content can be compared without a screen recording.
BenchUnfoldShots(outDir) {
    StartDockGdi()
    png := Buffer(16)
    if DllCall("ole32\CLSIDFromString", "WStr", "{557CF406-1A04-11D3-9A73-0000F81EF32E}", "Ptr", png)
        throw Error("Invalid PNG encoder")
    DirCreate(outDir)
    Row(label, pct, value, reset, timePct, source, group, window := "single") => {label: label, pct: pct,
        value: value, reset: reset, timePct: timePct, source: source, group: group, window: window}
    app := {name: "Antigravity", badge: "AG", icon: A_ScriptDir "\assets\icons\antigravity.png", lines: [
        Row("Gemini 5h", 82, "82%", "Resets 14:35", 67, "antigravity", "gemini", "5h"),
        Row("Gemini Weekly", 47, "47%", "Resets 12/21 13:38", 62, "antigravity", "gemini", "weekly"),
        Row("Claude/GPT 5h", 71, "71%", "Resets 13:20", 68, "antigravity", "claude-gpt", "5h"),
        Row("Claude/GPT Weekly", 94, "94%", "Resets 12/22 09:30", 74, "antigravity", "claude-gpt", "weekly")]}
    apps := [app]
    icons := LoadDockIcons(apps, 112)
    scale := 2.0, depth := 1
    try {
        s := LoadSettings(A_ScriptDir "\data\settings.ini", "top")
        depth := s.HasOwnProp("surfaceDepth") ? s.surfaceDepth : 0
        q := {ok: true, stale: false, header: app.name " · Google AI", updatedAt: "03:07", lines: app.lines}
        layers := OrderQuotaLayers(app.name, QuotaLayerDefinitions(app.name, q), {orders: Map(), maxSeq: 0}, A_Now)
        deckW := QuotaDeckWidth(layers.Length), deckH := QuotaDeckHeight(layers.Length)
        fade := s.HasOwnProp("edgeFade") ? s.edgeFade : 100
        sized := SizePopoverCard(deckW, deckH + 2 * QuotaDeckPadPx(), scale, fade)
        rect := {x: 0, y: 0, w: Round(sized.w * scale), h: Round(sized.h * scale)}
        backdrop := NewBackdrop(), scene := LayeredSurface(), cache := LayeredSurface(), surface := LayeredSurface()
        hidden := Gui("-Caption +ToolWindow +E0x80000 +E0x08000000")
        ; The frame starts above the card, towards the dock, so the shot keeps room for it.
        top := Round(14 * scale) + 8
        try {
            scene.RenderToSelf(rect.w, rect.h, GlassTextFixture.Bind(false))
            if !BackdropCapture(backdrop, rect, scene.dc)
                throw Error("Missing fixture backdrop")
            frame := {rect: rect, full: rect, scale: scale, backdrop: backdrop, quota: q, icon: icons[1],
                badge: app.badge, name: app.name, activeStatus: "active", surfaceDepth: depth,
                route: "openai", routeUi: false, inset: sized.inset, edgeFade: fade}
            cache.RenderToSelf(rect.w, rect.h, PaintQuotaPopoverStatic.Bind(frame))
            for step in [[0.2, 0], [0.5, 0], [0.8, 0], [0.95, 70]] {
                t := step[1]
                cur := ComputePopoverAnimatedRect("top", rect, scale, t)
                deck := {layers: layers, values: [0.0, 0.0], reveal: 0.0, elapsedMs: step[2],
                    pointerX: -1, pointerY: -1, hover: 0, petal: 0, contentA: UnfoldContentAlpha(t)}
                deckFrame := {rect: rect, full: rect, scale: scale, deck: deck, quota: q, icon: icons[1],
                    badge: app.badge, surfaceDepth: depth, route: "openai", routeUi: false,
                    nowMs: 500, tangmao: 0, routeMix: 0.0, routeBtn: 0, inset: sized.inset, edgeFade: fade}
                ; As in the live dock: one window rectangle for the whole motion, the frame inside it.
                canvas := PopoverWindowRect("top", rect, scale)
                anim := {x: cur.x - canvas.x, y: cur.y - canvas.y, w: cur.w, h: cur.h}
                full := {x: rect.x - canvas.x, y: rect.y - canvas.y, w: rect.w, h: rect.h}
                surface.PresentUnfolding(cache, anim, full, scale, t, 13, 1.5,
                    hidden.Hwnd, Min(1, t * 1.4), PaintGlassPopoverOverlay.Bind(deckFrame), canvas)
                shot := RenderToCachedBitmap(canvas.w, canvas.h, PaintUnfoldCanvasShot.Bind(scene, surface, rect, canvas))
                try Gp("SaveImageToFile", "Ptr", shot, "WStr", outDir "\unfold-" Format("{:.2f}", t) ".png", "Ptr", png, "Ptr", 0)
                finally DisposeCachedBitmap(&shot)
            }
            FileAppend("UNFOLD_SHOTS " outDir "`n", "*")
        } finally {
            hidden.Destroy()
            cache.Dispose(), surface.Dispose(), scene.Dispose()
            FreeBackdrop(backdrop)
        }
    } finally DisposeDockIcons(icons)
}

; The window of an unfolding popover with the backdrop behind its card, as it is presented.
PaintUnfoldCanvasShot(scene, surface, rect, canvas, g) {
    Gp("DrawImageRectI", "Ptr", g, "Ptr", scene.image, "Int", rect.x - canvas.x, "Int", rect.y - canvas.y,
        "Int", rect.w, "Int", rect.h)
    Gp("DrawImageRectI", "Ptr", g, "Ptr", surface.image, "Int", 0, "Int", 0, "Int", canvas.w, "Int", canvas.h)
}

PaintUnfoldShot(scene, surface, cur, rect, top, g) {
    Gp("DrawImageRectI", "Ptr", g, "Ptr", scene.image, "Int", 0, "Int", top, "Int", rect.w, "Int", rect.h)
    Gp("DrawImageRectI", "Ptr", g, "Ptr", surface.image, "Int", cur.x, "Int", cur.y + top, "Int", cur.w, "Int", cur.h)
}

BenchTemp() {
    StartDockGdi()
    bmp := g := 0
    Gp("CreateBitmapFromScan0", "Int", 400, "Int", 400, "Int", 0, "Int", 0x000E200B, "Ptr", 0, "Ptr*", &bmp)
    Gp("GetImageGraphicsContext", "Ptr", bmp, "Ptr*", &g)
    Gp("SetTextRenderingHint", "Ptr", g, "Int", 3)
    scale := 1.5, r := 62
    context := {scale: scale, opacity: 1.0, xf: {m11: 1, m12: 0, m21: 0, m22: 1}, nowMs: 0,
        behind: 0, gapDeg: 4, tubeWall: 0}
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

; Drives the real frame loop through a scripted pointer path with every window parked
; off-screen. The dock writes its own frame log to `outFile`; the step timeline (and the
; cost of each settings click) goes to `outFile` + ".steps".
BenchInteraction(outFile) {
    global bench
    if FileExist(outFile)
        FileDelete(outFile)
    stepsPath := outFile ".steps"
    if FileExist(stepsPath)
        FileDelete(stepsPath)
    orig := AIDock.Prototype.ApplySettings
    AIDock.Prototype.DefineProp("ApplySettings", {Call: BenchApplyOffscreen.Bind(orig)})
    try {
        EnvSet("AIDOCK_FRAME_LOG", outFile)
        dock := AIDock(LoadApps(A_ScriptDir "\data\apps.ini"))
    } finally {
        AIDock.Prototype.DefineProp("ApplySettings", {Call: orig})
    }
    SetTimer(dock.frameTimer, 0)
    for name in ["SyncDisplayMetrics", "RefreshQuota", "UpdateFocusedTelemetry", "EnsureMemoryHubServer"]
        dock.DefineProp(name, {Call: BenchNoop})
    if dock.edge != "top"
        throw Error("the interaction bench expects the top edge, found " dock.edge)
    dock.probePointer := {x: 0, y: 0}
    full := dock.fullRect
    items := dock.magLayout.items
    strip := DockEdgeStrip(dock.edge, dock.wa, dock.DockRect(false), dock.S(4))
    stripAt := {x: strip.x + strip.w / 2, y: strip.y + strip.h / 2}
    far := {x: full.x - 1500, y: full.y + full.h + 900}
    first := BenchItemAt(full, items, 1), last := BenchItemAt(full, items, items.Length)
    agy := BenchItemAt(full, items, 4), codex := BenchItemAt(full, items, 2), qoder := BenchItemAt(full, items, 6)
    win := dock.settingsWin ? dock.settingsWin : SettingsWindow(dock, ObjBindMethod(dock, "OnSettingsChanged"))
    dock.settingsWin := win
    bench := {dock: dock, win: win, stepsPath: stepsPath, step: 0, stepEnd: 0, done: false}
    bench.steps := [
        {name: "idle-collapsed", ms: 600, fixed: far},
        {name: "enter", ms: 120, from: far, to: stripAt},
        {name: "expand", ms: 1000, fixed: stripAt},
        {name: "lift", ms: 150, from: stripAt, to: first},
        {name: "sweep", ms: 700, from: first, to: last},
        {name: "dwell-antigravity", ms: 1800, fixed: agy},
        {name: "fast-sweep-back", ms: 100, from: agy, to: codex},
        {name: "dwell-codex", ms: 1500, fixed: codex},
        {name: "hop", ms: 60, from: codex, to: qoder},
        {name: "dwell-qoder", ms: 1500, fixed: qoder},
        {name: "leave", ms: 200, from: qoder, to: far},
        {name: "collapse", ms: 2000, fixed: far},
        {name: "settings-open", ms: 900, call: BenchOpenSettings.Bind(win)},
        {name: "hint-edge-fade", ms: 600, call: BenchSettingsTab.Bind(win, "hint.edgeFade")},
        {name: "hint-close", ms: 600, call: BenchSettingsTab.Bind(win, "hint.edgeFade")},
        {name: "tab-more", ms: 600, call: BenchSettingsTab.Bind(win, "nav.More")},
        {name: "tab-back", ms: 600, call: BenchSettingsTab.Bind(win, "back")},
        {name: "tab-apps", ms: 600, call: BenchSettingsTab.Bind(win, "nav.Apps")},
        {name: "tab-appearance", ms: 600, call: BenchSettingsTab.Bind(win, "back")},
        {name: "settings-hover", ms: 900, call: BenchSettingsHover.Bind(win)},
        {name: "settings-drag", ms: 700, call: BenchSettingsDrag.Bind(win)},
        {name: "settings-close", ms: 800, call: BenchHideSettings.Bind(win)},
        {name: "end", ms: 600, fixed: far}
    ]
    driver := BenchDriver(bench)
    bench.driver := driver
    ; The driver runs inside the frame loop: a timer of its own would compete with the frame
    ; timer and show up as stalls that the live dock does not have.
    dock.probePointer := ObjBindMethod(driver, "Drive")
    ; The constructor leaves its thread critical, which would keep every timer from firing.
    Critical("Off")
    SetTimer(dock.frameTimer, 1)
    while !bench.done
        Sleep(100)
    ; The frame log flushes in batches, so marked filler rows push the last real frames out.
    Loop 90
        dock.LogFrame(0, 0, 0, "END", "", 0)
    FileAppend(Round(QpcMs(), 3) ",step,end`n", stepsPath)
}

BenchNoop(*) {
    return 0
}

; The reference draw clips the image with the panel path, which is what the optimised
; PaintBackdropImage has to reproduce pixel for pixel.
BenchReferenceBackdrop(store, path, x, y, w, h, alpha, g) {
    state := 0
    Gp("SaveGraphics", "Ptr", g, "UInt*", &state)
    try {
        Gp("SetClipPath", "Ptr", g, "Ptr", path, "Int", 1)
        GlassImage(g, store.image, x, y, w, h, alpha, true)
    } finally Gp("RestoreGraphics", "Ptr", g, "UInt", state)
}

BenchPaintNew(store, path, x, y, w, h, alpha, transform, g) {
    BenchApplyTransform(g, transform)
    PaintBackdropImage(g, store, path, x, y, w, h, alpha)
}

BenchPaintOld(store, path, x, y, w, h, alpha, transform, g) {
    BenchApplyTransform(g, transform)
    BenchReferenceBackdrop(store, path, x, y, w, h, alpha, g)
}

BenchApplyTransform(g, transform) {
    if transform = "scale"
        Gp("ScaleWorldTransform", "Ptr", g, "Float", 1.5, "Float", 1.5, "Int", 0)
    else if transform = "shift"
        Gp("TranslateWorldTransform", "Ptr", g, "Float", 37.25, "Float", 19.5, "Int", 0)
}

BenchSurfaceBytes(surface, w, h) {
    rect := Buffer(16, 0), data := Buffer(32 + A_PtrSize, 0)
    NumPut("UInt", 0, "Int", 0, "Int", w, "Int", h, rect)
    Gp("BitmapLockBits", "Ptr", surface.image, "Ptr", rect, "UInt", 1, "Int", 0x000E200B, "Ptr", data)
    try {
        buf := Buffer(h * w * 4)
        Loop h
            DllCall("kernel32\RtlMoveMemory", "Ptr", buf.Ptr + (A_Index - 1) * w * 4,
                "Ptr", NumGet(data, 16, "Ptr") + (A_Index - 1) * NumGet(data, 8, "Int"), "UPtr", w * 4)
        return buf
    } finally Gp("BitmapUnlockBits", "Ptr", surface.image, "Ptr", data)
}

BenchBackdropEquivalence(outFile) {
    StartDockGdi()
    png := Buffer(16, 0)
    DllCall("ole32\CLSIDFromString", "WStr", "{557CF406-1A04-11D3-9A73-0000F81EF32E}", "Ptr", png)
    SW := 1300, SH := 760
    src := DllCall("gdi32\CreateCompatibleDC", "Ptr", 0, "Ptr")
    info := Buffer(40, 0)
    NumPut("UInt", 40, "Int", SW, "Int", -SH, "UShort", 1, "UShort", 32, info)
    bits := 0
    dib := DllCall("gdi32\CreateDIBSection", "Ptr", src, "Ptr", info, "UInt", 0, "Ptr*", &bits, "Ptr", 0, "UInt", 0, "Ptr")
    DllCall("gdi32\SelectObject", "Ptr", src, "Ptr", dib, "Ptr")
    Loop SH {
        yy := A_Index
        Loop SW {
            xx := A_Index
            NumPut("UInt", 0xFF000000 | ((xx * 255 // SW) << 16) | ((yy * 255 // SH) << 8), bits, ((yy - 1) * SW + (xx - 1)) * 4)
        }
    }
    DllCall("gdi32\GdiFlush")
    report := ""
    cases := [
        {name: "dock canvas", transform: "shift", alpha: 1.0, storeW: 1276, storeH: 328, x: 0.75, y: 0.75, w: 1274.5, h: 326.5},
        {name: "popover", transform: "none", alpha: 1.0, storeW: 880, storeH: 680, x: 0.75, y: 0.75, w: 878.5, h: 678.5},
        {name: "popover faded", transform: "none", alpha: 0.85, storeW: 880, storeH: 680, x: 0.75, y: 0.75, w: 878.5, h: 678.5},
        {name: "settings scaled world", transform: "scale", alpha: 1.0, storeW: 930, storeH: 714, x: 1, y: 1, w: 618, h: 474},
        {name: "resampled", transform: "shift", alpha: 0.85, storeW: 880, storeH: 680, x: 0.75, y: 0.75, w: 902.5, h: 702.5}
    ]
    for c in cases {
        store := NewBackdrop()
        if !BackdropCapture(store, {x: 0, y: 0, w: c.storeW, h: c.storeH}, src) {
            report .= c.name ": capture failed`n"
            continue
        }
        path := CreateRoundedRectPath(c.x, c.y, c.w, c.h, 13)
        a := LayeredSurface(), b := LayeredSurface()
        factor := c.transform = "scale" ? 1.5 : 1
        fw := Ceil(c.w * factor) + 80, fh := Ceil(c.h * factor) + 80
        try {
            a.Ensure(fw, fh), b.Ensure(fw, fh)
            ba := BenchPaintedBytes(a, fw, fh, BenchPaintNew, store, path, c)
            bb := BenchPaintedBytes(b, fw, fh, BenchPaintOld, store, path, c)
            diff := 0, worst := 0
            Loop fw * fh * 4 {
                d := Abs(NumGet(ba, A_Index - 1, "UChar") - NumGet(bb, A_Index - 1, "UChar"))
                if d
                    diff += 1
                worst := Max(worst, d)
            }
            report .= c.name ": differing bytes=" diff ", largest channel difference=" worst "`n"
            ta := tb := 0.0
            Loop 40 {
                ta += BenchTimedDraw(a, BenchPaintNew, store, path, c, A_Index > 5)
                tb += BenchTimedDraw(b, BenchPaintOld, store, path, c, A_Index > 5)
            }
            report .= c.name ": new " Format("{:.3f}", ta / 35) " ms, clipped " Format("{:.3f}", tb / 35) " ms per draw`n"
        } finally {
            Gp("DeletePath", "Ptr", path)
            a.Dispose(), b.Dispose()
            FreeBackdrop(store)
        }
    }
    DllCall("gdi32\DeleteObject", "Ptr", dib), DllCall("gdi32\DeleteDC", "Ptr", src)
    report .= BenchIconAlignment(outFile, png)
    FileAppend(report, outFile)
    ExitApp(0)
}

; Renders a magnified dock twice, with the icons drawn through GDI+ and through GDI, and
; reports where the two pictures disagree: a misaligned blit shows up as a large count.
BenchIconAlignment(outFile, png) {
    apps := LoadApps(A_ScriptDir "\data\apps.ini")
    icons := LoadDockIcons(apps, Round(56 * 2))
    report := "", surfaces := [], pixels := []
    try {
        s := LoadSettings(A_ScriptDir "\data\settings.ini", "top")
        metrics := QueryDisplayMetrics(0, 0)
        full := ComputeDockedRect(s.edge, true, metrics.wa, metrics.scale, apps.Length)
        layout := ComputeMagLayout(s.edge, full, apps.Length, metrics.scale, 0, s.magMaxScale, s.magLift)
        canvas := ComputeDockCanvasMetrics(s.edge, full, metrics.scale, s.magMaxScale, s.magLift)
        targets := []
        for item in layout.items
            targets.Push(ComputeMagTargetScale(layout.items[4].base.x, item.base.x,
                s.magRadius * 74 * metrics.scale, s.magMaxScale))
        UpdateMagLayout(layout, full, metrics.scale, targets, s.magMaxScale, s.magLift)
        for mode in ["gdiplus", "gdi"] {
            surface := LayeredSurface()
            surfaces.Push(surface), surface.Ensure(canvas.w, canvas.h)
            frame := {edge: s.edge, rect: full, full: full, canvas: canvas, magLayout: layout, apps: apps,
                icons: icons, windows: [1, 1, 0, 1, 1, 1, 0], scale: metrics.scale, quotas: Map(),
                glassOpacity: s.glassOpacity, surfaceDepth: s.surfaceDepth,
                indicators: 0, breathMs: -1, breathStrength: 0.0, breathLevel: s.breathLevel,
                breathScale: s.breathScale, expandT: 1.0, sticky: false, active: 4, selection: 0,
                highlight: 0, hover: 4, snapHint: "", dragging: false}
            if mode = "gdi"
                frame.blitDC := surface.dc
            surface.RenderToSelf(canvas.w, canvas.h, PaintDockGlass.Bind(frame))
            pixels.Push(BenchSurfaceBytes(surface, canvas.w, canvas.h))
            shot := 0
            Gp("CreateBitmapFromScan0", "Int", canvas.w, "Int", canvas.h, "Int", 0, "Int", 0x000E200B, "Ptr", 0, "Ptr*", &shot)
            try {
                sg := 0
                Gp("GetImageGraphicsContext", "Ptr", shot, "Ptr*", &sg)
                try {
                    Gp("DrawImageRectI", "Ptr", sg, "Ptr", surface.image, "Int", 0, "Int", 0, "Int", canvas.w, "Int", canvas.h)
                    Gp("Flush", "Ptr", sg, "Int", 1)
                } finally Gp("DeleteGraphics", "Ptr", sg)
                SplitPath outFile, , &outDir
                path := StrReplace(outDir, "/", "\") "\icons-" mode ".png"
                if FileExist(path)
                    FileDelete(path)
                Gp("SaveImageToFile", "Ptr", shot, "WStr", path, "Ptr", png, "Ptr", 0)
            } finally Gp("DisposeImage", "Ptr", shot)
        }
        count := 0, sx := 0.0, sy := 0.0
        Loop canvas.w * canvas.h {
            o := (A_Index - 1) * 4
            d := 0
            Loop 4
                d := Max(d, Abs(NumGet(pixels[1], o + A_Index - 1, "UChar") - NumGet(pixels[2], o + A_Index - 1, "UChar")))
            if d > 48 {
                count += 1, sx += Mod(A_Index - 1, canvas.w), sy += (A_Index - 1) // canvas.w
            }
        }
        report := "icon alignment: " canvas.w "x" canvas.h " canvas, capX=" canvas.capX " capY=" canvas.capY . ", tileDib=" IsObject(icons[1].iconDib) "," IsObject(icons[1].shadowDib) . ", " count " pixels differ by more than 48"
        if count
            report .= ", centre of the differences at (" Round(sx / count) "," Round(sy / count) ")"
        report .= "`n"
    } finally {
        for surface in surfaces
            surface.Dispose()
        DisposeDockIcons(icons)
    }
    return report
}

BenchPaintedBytes(surface, fw, fh, painter, store, path, c) {
    surface.RenderToSelf(fw, fh, painter.Bind(store, path, c.x, c.y, c.w, c.h, c.alpha, c.transform))
    return BenchSurfaceBytes(surface, fw, fh)
}

BenchTimedDraw(surface, painter, store, path, c, timed) {
    g := surface.graphics
    Gp("ResetClip", "Ptr", g), Gp("ResetWorldTransform", "Ptr", g)
    t0 := QpcMs()
    painter.Call(store, path, c.x, c.y, c.w, c.h, c.alpha, c.transform, g)
    Gp("Flush", "Ptr", g, "Int", 1)
    return timed ? QpcMs() - t0 : 0.0
}

BenchItemAt(full, items, idx) {
    return {x: full.x + items[idx].cx, y: full.y + items[idx].cy}
}

; The real apply runs first; the work area is then moved off-screen and the layout is
; rebuilt on top of it, before the constructor shows the dock.
BenchApplyOffscreen(orig, self, save := true, rebuild := false) {
    result := orig.Call(self, save, rebuild)
    wa := self.wa.Clone()
    for name in ["l", "r", "sl", "sr"]
        if wa.HasOwnProp(name)
            wa.%name% -= 30000
    self.wa := wa
    self.fullRect := self.DockRect(true)
    self.winRect := InterpolateDockRect(self.DockRect(false), self.fullRect, self.expandT)
    self.baseCollapsedRect := self.winRect, self.presentedRect := self.winRect
    self.ResetLayout()
    return result
}

class BenchDriver {
    point := {x: 0, y: 0}

    __New(state) {
        this.state := state
    }

    Drive() {
        bench := this.state
        now := QpcMs()
        if bench.step = 0 || now >= bench.stepEnd {
            if bench.step >= bench.steps.Length {
                bench.done := true
                return this.point
            }
            bench.step += 1
            step := bench.steps[bench.step]
            bench.stepEnd := now + step.ms
            FileAppend(Round(now, 3) ",step," step.name "`n", bench.stepsPath)
            if step.HasOwnProp("call") {
                t0 := QpcMs()
                step.call.Call()
                FileAppend(Round(QpcMs(), 3) ",call," step.name "," Round(QpcMs() - t0, 2) "`n", bench.stepsPath)
            }
        }
        step := bench.steps[bench.step]
        if step.HasOwnProp("fixed") {
            if step.fixed
                this.point := step.fixed
        } else if step.HasOwnProp("from") {
            t := Min(1, Max(0, (now - (bench.stepEnd - step.ms)) / step.ms))
            this.point := BenchLerp(step.from, step.to, t)
        }
        return this.point
    }
}

BenchLerp(a, b, t) {
    return {x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t}
}

; SettingsWindow.Show activates its window, which must never happen on the user's desktop.
BenchOpenSettings(win) {
    win.SetDockAnchor(true)
    target := ComputeSettingsTargetRect(win.animEdge, win.animDockRect, win.owner.wa, win.scale, win.rect.w, win.rect.h)
    r := win.rect
    r.x := target.x, r.y := target.y, r.edge := target.edge
    win.baseRect := target, win.userDragged := false, win.animT := 0
    win.RefreshBackdrop()
    win.PrepareSnapshot()
    win.visible := true, win.closing := false, win.animFramePending := false
    now := NowMs()
    win.animMotion := {from: 0, to: 1, start: now}
    win.PresentAnimFrame(now)
    c := win.curRect
    win.gui.Show("NA x" c.x " y" c.y " w" c.w " h" c.h)
    win.owner.EnsureTopmost(true)
    win.StartAnimTimer()
}

BenchHideSettings(win) {
    win.Hide()
}

BenchSettingsPoint(win, c, click) {
    x := Round((c.x + c.w / 2) * win.scale), y := Round((c.y + c.h / 2) * win.scale)
    lParam := (y << 16) | (x & 0xFFFF)
    win.Mouse(0, lParam, 0x200, win.gui.Hwnd)
    if click {
        win.Mouse(1, lParam, 0x201, win.gui.Hwnd)
        win.Mouse(0, lParam, 0x202, win.gui.Hwnd)
    }
    return {x: win.curRect.x + x, y: win.curRect.y + y}
}

BenchSettingsTab(win, key) {
    global bench
    c := win.layout.controls.Get(key, 0)
    if !c
        throw Error("missing settings control " key)
    bench.driver.point := BenchSettingsPoint(win, c, true)
}

BenchSettingsHover(win) {
    global bench
    for key, c in win.layout.controls {
        if A_Index > 14
            break
        t0 := QpcMs()
        bench.driver.point := BenchSettingsPoint(win, c, false)
        FileAppend(Round(QpcMs(), 3) ",hover," key "," Round(QpcMs() - t0, 2) "`n", bench.stepsPath)
        Sleep(45)
    }
}

BenchSettingsDrag(win) {
    global bench
    slider := 0, sliderKey := ""
    for key, c in win.layout.controls {
        if c.kind = "slider" {
            slider := c, sliderKey := key
            break
        }
    }
    if !slider
        return
    y := Round((slider.y + slider.h / 2) * win.scale)
    x := Round(slider.x * win.scale) + 20
    win.Mouse(1, (y << 16) | (x & 0xFFFF), 0x201, win.gui.Hwnd)
    Loop 12 {
        x += 14
        t0 := QpcMs()
        win.Mouse(0, (y << 16) | (x & 0xFFFF), 0x200, win.gui.Hwnd)
        FileAppend(Round(QpcMs(), 3) ",slide," sliderKey "," Round(QpcMs() - t0, 2) "`n", bench.stepsPath)
        bench.driver.point := {x: win.curRect.x + x, y: win.curRect.y + y}
        Sleep(40)
    }
    win.Mouse(0, (y << 16) | (x & 0xFFFF), 0x202, win.gui.Hwnd)
}
