; Headless preview renderers: no desktop, no dock, one PNG per state.
RenderMemoryPreviews(outDir) {
    DirCreate(outDir)
    StartDockGdi()
    png := Buffer(16)
    if DllCall("ole32\CLSIDFromString", "WStr", "{557CF406-1A04-11D3-9A73-0000F81EF32E}", "Ptr", png)
        throw Error("Invalid PNG encoder")
    synced := EmptyMemoryCache()
    synced.ok := true, synced.updatedAt := "20:30", synced.pending := 2, synced.handoffs := 17, synced.projects := 3
    synced.latestTitle := "Coach monitoring integrated", synced.latestAuthor := "Antigravity"
    synced.latestNext := "Review the next learning stage"
    synced.coach := EmptyCoachCache()
    synced.coach.ok := true, synced.coach.status := "ok", synced.coach.version := "1.0.0"
    synced.coach.stage := 3, synced.coach.stageTotal := 4, synced.coach.chars := 3180, synced.coach.maxChars := 4500
    synced.coach.exemplars := 8, synced.coach.sessionsStudied := 8, synced.coach.newSessions := 2
    synced.coach.synced := 4, synced.coach.totalAgents := 4, synced.coach.l0Rate := 100, synced.coach.l0Runs := 12
    synced.coach.agentsLine := "AGY:ok | CDX:ok | QDR:ok | CLD:ok"
    synced.coach.note := "8 exemplars | 8 sessions studied"
    attention := synced.Clone(), attention.coach := synced.coach.Clone()
    attention.coach.status := "attention", attention.coach.chars := 3890, attention.coach.staging := 1
    attention.coach.l0Rate := 92, attention.coach.note := "1 draft pending review"
    attention.latestJobTitle := "Review learning draft", attention.latestJobTarget := "Qoder CN"
    attention.latestJobStatus := "pending"
    icon := 0
    iconPath := A_ScriptDir "\assets\icons\memory-hub.png"
    if FileExist(iconPath)
        DllCall("gdiplus\GdipLoadImageFromFile", "WStr", iconPath, "Ptr*", &icon)
    SavePreview(name, rect, painter) {
        bmp := RenderToCachedBitmap(rect.w, rect.h, painter)
        try {
            path := outDir "\" name ".png"
            if FileExist(path)
                try FileDelete(path)
            Gp("SaveImageToFile", "Ptr", bmp, "WStr", path, "Ptr", png, "Ptr", 0)
            FileAppend("MEMORY_PREVIEW " name "`n", "*")
        } finally DisposeCachedBitmap(&bmp)
    }
    try {
        islandRect := {x: 0, y: 0, w: 96, h: 84}
        islandFrame := {rect: islandRect, scale: 1, hover: true, surfaceDepth: 1, icon: icon, memory: synced}
        SavePreview("01-memory-island-ok", islandRect, PaintMemoryIsland.Bind(islandFrame))
        popRect := {x: 0, y: 0, w: 316, h: 290}
        popFrame := {rect: popRect, full: popRect, scale: 1, quota: 0, memoryDetail: synced, surfaceDepth: 1}
        SavePreview("02-memory-popover-ok", popRect, PaintQuotaPopover.Bind(popFrame))
        attentionRect := {x: 0, y: 0, w: 316, h: 312}
        attentionFrame := {rect: attentionRect, full: attentionRect, scale: 1, quota: 0, memoryDetail: attention, surfaceDepth: 1}
        SavePreview("03-memory-popover-attention", attentionRect, PaintQuotaPopover.Bind(attentionFrame))
        ; Long titles, notes and job lines have to be seen at their worst.
        long := attention.Clone(), long.coach := attention.coach.Clone()
        long.latestTitle := "Handoff: 20261220-063255-qoder-handoff-with-a-name-long-enough-to-run-past-the-panel"
        long.latestNext := "Review the next learning stage, merge the staged playbook pages and republish the wiki"
        long.latestJobTitle := "Review the learning draft written by the coach and merge the staged playbook pages"
        long.coach.note := "6 exemplars | 10 studied | L0 100% | 2 drafts are waiting for a mentor to review them"
        longRect := {x: 0, y: 0, w: 316, h: 312}
        longFrame := {rect: longRect, full: longRect, scale: 1, quota: 0, memoryDetail: long, surfaceDepth: 1}
        SavePreview("04-memory-popover-long", longRect, PaintQuotaPopover.Bind(longFrame))
    } finally DisposeCachedBitmap(&icon)
}

RenderDockPreviews(outDir) {
    DirCreate(outDir)
    StartDockGdi()
    png := Buffer(16)
    if DllCall("ole32\CLSIDFromString", "WStr", "{557CF406-1A04-11D3-9A73-0000F81EF32E}", "Ptr", png)
        throw Error("Invalid PNG encoder")
    s := LoadSettings(A_ScriptDir "\data\settings.ini", "top")
    apps := LoadApps(A_ScriptDir "\data\apps.ini")
    metrics := QueryDisplayMetrics(0, 0)
    scale := metrics.scale
    full := ComputeDockedRect(s.edge, true, metrics.wa, scale, apps.Length)
    canvas := ComputeDockCanvasMetrics(s.edge, full, scale, s.magMaxScale, s.magLift)
    icons := LoadDockIcons(apps, Round(56 * scale))
    PreviewScene(light, g) {
        GlassShape(g, 0, 0, canvas.w, canvas.h, 0, light ? 0xFFF3F6FA : 0xFF0A0D13)
        GlassDisc(g, canvas.w * 0.18, canvas.h * 0.5, canvas.h * 0.7, 0x402563EB)
        GlassDisc(g, canvas.w * 0.62, canvas.h * 0.4, canvas.h * 0.55, 0x38DB2777)
        GlassDisc(g, canvas.w * 0.86, canvas.h * 0.6, canvas.h * 0.6, 0x3016A34A)
    }
    PaintPreview(frame, g) {
        PreviewScene(frame.lightScene, g)
        PaintDockGlass(frame, g)
    }
    SavePreview(name, hoverIdx, ms := -1, glowMs := unset) {
        layout := ComputeMagLayout(s.edge, full, apps.Length, scale, 0, s.magMaxScale, s.magLift)
        light := 0
        if hoverIdx > 0 {
            targets := []
            axis := full.vertical ? layout.items[hoverIdx].base.y : layout.items[hoverIdx].base.x
            for item in layout.items
                targets.Push(ComputeMagTargetScale(axis, full.vertical ? item.base.y : item.base.x,
                    s.magRadius * 74 * scale, s.magMaxScale))
            UpdateMagLayout(layout, full, scale, targets, s.magMaxScale, s.magLift)
            hovered := layout.items[hoverIdx]
            light := {x: hovered.cx - canvas.capX + hovered.rOuter * 0.35,
                y: hovered.cy - canvas.capY - hovered.rOuter * 0.3}
        }
        frame := {edge: s.edge, rect: full, full: full, canvas: canvas, magLayout: layout, apps: apps,
            icons: icons, iconsBaked: true, windows: [1, 1, 0, 1, 1, 1, 0], scale: scale, quotas: Map(),
            expandT: 1, sticky: false, active: 4, selection: 0, highlight: 0, hover: hoverIdx,
            snapHint: "", dragging: false, breathMs: ms, breathStrength: ms < 0 ? 0 : 1, breathLevel: s.breathLevel, breathScale: s.breathScale, glowMs: IsSet(glowMs) ? glowMs : Max(0, ms), glowStrength: 1,
            pointerLocal: light, glassOpacity: s.glassOpacity, glassTint: s.glassTint, surfaceDepth: s.surfaceDepth,
            indicators: 0}
        frame.lightScene := InStr(name, "light")
        scene := LayeredSurface(), frame.backdrop := NewBackdrop()
        try {
            scene.RenderToSelf(canvas.w, canvas.h, PreviewScene.Bind(frame.lightScene))
            ; The live dock samples the whole canvas behind the capsule, so the preview does too.
            frame.backdropOrigin := {x: -canvas.capX, y: -canvas.capY}
            BackdropCapture(frame.backdrop, {x:0, y:0, w:canvas.w, h:canvas.h,
                lumaRect: {x:canvas.capX, y:canvas.capY, w:full.w, h:full.h}}, scene.dc)
            bmp := RenderToCachedBitmap(canvas.w, canvas.h, PaintPreview.Bind(frame))
        } finally {
            FreeBackdrop(frame.backdrop)
            scene.Dispose()
        }
        try {
            path := outDir "\" name ".png"
            if FileExist(path)
                try FileDelete(path)
            Gp("SaveImageToFile", "Ptr", bmp, "WStr", path, "Ptr", png, "Ptr", 0)
            FileAppend("DOCK_PREVIEW " name "`n", "*")
        } finally DisposeCachedBitmap(&bmp)
    }
    try {
        SavePreview("dock-rest", 0)
        SavePreview("dock-light", 0)
        SavePreview("dock-light-hover", 4)
        SavePreview("dock-hover-4", 4)
        SavePreview("dock-hover-1", 1)
        SavePreview("dock-hover-last", apps.Length)
        SavePreview("dock-breath-0", 0, 0)
        SavePreview("dock-breath-2600", 0, 2600)
        SavePreview("dock-sweep-2600", 0, -1, 2600)
        SavePreview("dock-sweep-7800", 0, -1, 7800)
        RenderDeckPreviews(outDir)
        RenderBorderComparison(outDir, png)
        panel := {rect: {w: 440, h: 240}, scale: 2, glowMs: 2600, glowStrength: 1,
            surfaceDepth: 1, activeStatus: "active", name: "Antigravity", pointerLocal: {x: 58, y: 4}}
        bmp := RenderToCachedBitmap(panel.rect.w, panel.rect.h, PaintQuotaPopover.Bind(panel))
        try Gp("SaveImageToFile", "Ptr", bmp, "WStr", outDir "\popover-glow-200.png", "Ptr", png, "Ptr", 0)
        finally DisposeCachedBitmap(&bmp)
        RenderGlassPreviewCrops(outDir, png)
    } finally DisposeDockIcons(icons)
}

RenderBorderComparison(outDir, png) {
    Draw(mode, g) {
        bounds := {x: 5.75, y: 5.75, w: 188.5, h: 108.5}, state := 0, scale := 2
        path := CreateRoundedRectPath(bounds.x, bounds.y, bounds.w, bounds.h, 28)
        try {
            GlassShape(g, 0, 0, 202, 122, 0, 0xFF252D3A)
            PaintGlassPath(g, path, bounds.x, bounds.y, bounds.w, bounds.h, 0xFF171A22, 0, 0)
            blended := LerpArgb(0x00D4DFEB, 0x38BDF8, 0.13 * 0.65)
            if mode = "r5-thin" || mode = "r5-both"
                StrokeGlassPath(g, path, 1.0, 0x15000000 | blended)
            if mode = "r5-clip" || mode = "r5-both" {
                Gp("SaveGraphics", "Ptr", g, "UInt*", &state)
                try {
                    Gp("SetClipPath", "Ptr", g, "Ptr", path, "Int", 1)
                    StrokeGlassPath(g, path, 12 * scale, 0x09000000 | blended)
                    StrokeGlassPath(g, path, 6 * scale, 0x10000000 | blended)
                } finally Gp("RestoreGraphics", "Ptr", g, "UInt", state)
            }
        } finally Gp("DeletePath", "Ptr", path)
    }
    for mode in ["r5-thin", "r5-clip", "r5-both"] {
        bmp := RenderToCachedBitmap(202, 122, Draw.Bind(mode))
        try Gp("SaveImageToFile", "Ptr", bmp, "WStr", outDir "\border-" mode ".png", "Ptr", png, "Ptr", 0)
        finally DisposeCachedBitmap(&bmp)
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
    PanelScene(g) {
        GlassShape(g, 0, 0, 930, 714, 0, 0xFF10141C)
        GlassDisc(g, 200, 180, 150, 0x502F6BD8)
        GlassDisc(g, 700, 120, 120, 0x48DB4A7A)
        GlassDisc(g, 780, 560, 140, 0x4019A36A)
        GlassDisc(g, 120, 600, 110, 0x40F0A63C)
    }
    PaintPreview(frame, g) {
        PanelScene(g)
        PaintSettingsGlass(frame, g)
    }
    SavePreview(name, frame) {
        bmp := RenderToCachedBitmap(Round(620 * scale), Round(476 * scale), PaintPreview.Bind(frame))
        try {
            path := outDir "\" name ".png"
            if FileExist(path)
                try FileDelete(path)
            Gp("SaveImageToFile", "Ptr", bmp, "WStr", path, "Ptr", png, "Ptr", 0)
            FileAppend("SETTINGS_PREVIEW " name "`n", "*")
        } finally DisposeCachedBitmap(&bmp)
    }
    scene := LayeredSurface(), store := NewBackdrop()
    try {
        icons := LoadDockIcons(apps)
        badgeIcons := LoadDockIcons([{icon: A_ScriptDir "\assets\icons\ai-dock.png"}])
        for i, app in apps
            iconMap[app.name] := icons[i]
        scene.RenderToSelf(Round(620 * scale), Round(476 * scale), PanelScene)
        BackdropCapture(store, {x: 0, y: 0, w: Round(620 * scale), h: Round(476 * scale)}, scene.dc)
        MakeFrame(page, settings, appData, hintKey := "") => {layout: BuildSettingsLayout(page, settings, appData, scale),
            badge: badgeIcons[1], icons: iconMap, hoverKey: "", status: "Saved", surfaceDepth: settings.surfaceDepth,
            glassOpacity: settings.glassOpacity, glassTint: settings.glassTint,
            settings: settings, hintKey: hintKey, backdrop: store, fx: EmptyFx()}
        liquid := DefaultSettings()
        SavePreview("01-appearance-rest", MakeFrame("Appearance", liquid, ResolveEffectiveApps(apps, liquid)))

        edgeHint := MakeFrame("Appearance", liquid, ResolveEffectiveApps(apps, liquid), "edge")
        SavePreview("02-appearance-hint-edge", edgeHint)

        frost := CloneSettings(liquid), frost.glassTint := 140
        frostHint := MakeFrame("Appearance", frost, ResolveEffectiveApps(apps, frost), "glassTint")
        frostHint.hoverKey := "glassTint"
        SavePreview("03-appearance-hint-glass-frost", frostHint)

        breath := CloneSettings(liquid)
        breathHint := MakeFrame("Appearance", breath, ResolveEffectiveApps(apps, breath), "breathLevel")
        SavePreview("05-appearance-hint-breathing", breathHint)

        SavePreview("06-more", MakeFrame("More", liquid, ResolveEffectiveApps(apps, liquid)))
        moreHint := MakeFrame("More", liquid, ResolveEffectiveApps(apps, liquid), "expandMs")
        SavePreview("07-more-hint", moreHint)
        SavePreview("08-apps", MakeFrame("Apps", liquid, ResolveEffectiveApps(apps, liquid)))

        menuLayout := BuildContextMenuLayout(true, 1)
        menuScene := LayeredSurface(), menuStore := NewBackdrop()
        try {
            menuScene.RenderToSelf(menuLayout.w, menuLayout.h, (g) => GlassShape(g, 0, 0, menuLayout.w, menuLayout.h, 0, 0xFF10141C))
            BackdropCapture(menuStore, {x: 0, y: 0, w: menuLayout.w, h: menuLayout.h}, menuScene.dc)
            menuFrame := {layout: menuLayout, hoverKey: "refresh", surfaceDepth: 1, glassOpacity: 88, backdrop: menuStore}
            menuBmp := RenderToCachedBitmap(menuLayout.w, menuLayout.h, PaintContextMenuGlass.Bind(menuFrame))
            try Gp("SaveImageToFile", "Ptr", menuBmp, "WStr", outDir "\09-context-menu.png", "Ptr", png, "Ptr", 0)
            finally DisposeCachedBitmap(&menuBmp)
            FileAppend("SETTINGS_PREVIEW 09-context-menu`n", "*")
        } finally {
            FreeBackdrop(menuStore)
            menuScene.Dispose()
        }
    } finally {
        FreeBackdrop(store)
        scene.Dispose()
        if IsObject(icons)
            DisposeDockIcons(icons)
        if IsObject(badgeIcons)
            DisposeDockIcons(badgeIcons)
    }
}

GlassTextFixture(light, w, h, g) {
    GlassShape(g, 0, 0, Max(w, 880), Max(h, 644), 0, light ? 0xFFF7F8FB : 0xFF111215)
    GlassShape(g, 390, 38, 514, 86, 12, light ? 0xFF519CFF : 0xFF2D538C)
    GlassShape(g, 435, 76, 362, 12, 3, 0xC8FFFFFF)
    for i, width in [154, 444, 878, 867, 466] {
        Loop Floor(width / 24)
            GlassShape(g, (A_Index - 1)*24, 231+(i-1)*57, 18, 19, 2, light ? 0xDC14181C : 0xA0F4F6FA)
    }
}
PreviewGlassText(frame, outDir, png) {
    for theme in ["dark", "light"] {
        scene := LayeredSurface(), hd := frame.Clone(), hd.scale := 2, hd.surfaceDepth := 0
        hd.rect := hd.full := {x:0, y:0, w:880, h:644}
        hd.backdrop := NewBackdrop()
        try {
            scene.RenderToSelf(880, 644, GlassTextFixture.Bind(theme = "light", 880, 644))
            if !BackdropCapture(hd.backdrop, hd.rect, scene.dc)
                throw Error("Missing fixture backdrop")
            bmp := RenderToCachedBitmap(880, 644, PaintQuotaPopover.Bind(hd))
            try Gp("SaveImageToFile", "Ptr", bmp, "WStr", outDir "\glass-" theme ".png", "Ptr", png, "Ptr", 0)
            finally DisposeCachedBitmap(&bmp)
        } finally {
            FreeBackdrop(hd.backdrop)
            scene.Dispose()
        }
    }
}

RenderPopoverPolishPreview(frame, outDir, png, name, light) {
    hd := frame.Clone(), hd.scale := 2
    hd.rect := hd.full := {x: 48, y: 48, w: frame.rect.w * 2, h: frame.rect.h * 2}
    hd.backdrop := NewBackdrop()
    w := hd.rect.w + 96, h := hd.rect.h + 96
    scene := LayeredSurface(), card := shot := 0
    Compose(g) {
        Gp("DrawImageRectI", "Ptr", g, "Ptr", scene.image, "Int", 0, "Int", 0, "Int", w, "Int", h)
        Gp("DrawImageRectI", "Ptr", g, "Ptr", card, "Int", hd.rect.x, "Int", hd.rect.y, "Int", hd.rect.w, "Int", hd.rect.h)
    }
    try {
        scene.RenderToSelf(w, h, GlassTextFixture.Bind(light, w, h))
        if !BackdropCapture(hd.backdrop, hd.rect, scene.dc)
            throw Error("Missing polish preview backdrop")
        card := RenderToCachedBitmap(hd.rect.w, hd.rect.h, PaintQuotaPopover.Bind(hd))
        shot := RenderToCachedBitmap(w, h, Compose)
        Gp("SaveImageToFile", "Ptr", shot, "WStr", outDir "\polish-" name ".png", "Ptr", png, "Ptr", 0)
    } finally {
        DisposeCachedBitmap(&shot)
        DisposeCachedBitmap(&card)
        FreeBackdrop(hd.backdrop)
        scene.Dispose()
    }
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
            views: [["ag-rest", [0, 0], 0], ["ag-entrance", [0, 0], 0, 360],
                ["ag-extract-1", [1, 0], 1], ["ag-extract-2", [0, 1], 2]]},
        {name: "Qoder CN", badge: "QD", icon: A_ScriptDir "\assets\icons\qoder.png", lines: [
            Row("Primary", 68, "1448/2130", "Resets 01/01", 51, "qoder.primary", "primary"),
            Row("Org Shared", 92, "9204/10000", "Resets 01/01", 51, "qoder.org", "org"),
            Row("Qoder Bot", 100, "998/1000", "Exp 12/17", -1, "qoder.dedicated.bot", "dedicated.bot")],
            views: [["qoder-rest", [0, 0, 0], 0], ["qoder-extract-1", [1, 0, 0], 1]]},
        {name: "Codex", badge: "CX", icon: A_ScriptDir "\assets\icons\codex.png", lines: [
            Row("5h Window", 28, "28%", "Resets 00:07", 9, "codex", "core", "5h"),
            Row("7d Window", 85, "85%", "Resets 12/23 23:10", 85, "codex", "core", "weekly")],
            views: [["codex-rest", [0], 0], ["codex-extract-1", [1], 1]]},
        ; The live Qoder rows, whose long usage fractions are what the callout has to fit.
        {name: "Qoder CN", badge: "QL", icon: A_ScriptDir "\assets\icons\qoder.png", lines: [
            Row("Primary", 0, "0/2130", "Resets 12/31", 40, "qoder.primary", "primary"),
            Row("Org Shared", 45, "13602/30000", "Resets 12/31", 40, "qoder.org", "org")],
            views: [["qoder-live-rest", [0, 0], 0]]}]
    icons := LoadDockIcons(apps, 96)
    cardStores := []
    try {
        for i, app in apps {
            header := app.name = "Codex" ? app.name " · ChatGPT Plus" : app.name " · Quota"
            q := {ok: true, stale: false, header: header, updatedAt: "10:30", lines: app.lines}
            layers := OrderQuotaLayers(app.name, QuotaLayerDefinitions(app.name, q), {orders: Map(), maxSeq: 0}, A_Now)
            routeUi := app.name = "Codex"
            rect := {x: 0, y: 0, w: QuotaDeckWidth(layers.Length, routeUi), h: QuotaDeckHeight(layers.Length)
                + 2 * QuotaDeckPadPx()}
            ; A sample of the fixture behind the card, so the preview shows the live material.
            cardScene := LayeredSurface(), cardStore := NewBackdrop()
            cardStores.Push(cardStore)
            cardScene.RenderToSelf(rect.w, rect.h, GlassTextFixture.Bind(true, rect.w, rect.h))
            BackdropCapture(cardStore, rect, cardScene.dc)
            cardScene.Dispose()
            frame := {rect: rect, full: rect, scale: 1, quota: q, icon: icons[i], badge: app.badge, name: app.name,
                activeStatus: "active", surfaceDepth: 1, route: "openai", routeUi: routeUi, backdrop: cardStore,
                nowMs: 1800, routeMix: 0.0,
                tangmao: routeUi ? {ok: true, stale: false, balance: 12.34, unit: "USD", updatedAt: "10:30"} : 0,
                routeBtn: {sel: [1.0, 0.0], press: [0.0, 0.0], hot: [0.0, 0.0]}}
            for view in app.views {
                frame.deck := {layers: layers, values: view[2], reveal: 1.0, hover: view[3]}
                if view[1] = "ag-rest"
                    PreviewGlassText(frame, outDir, png)
                if view.Length > 3
                    frame.deck.elapsedMs := view[4]
                bmp := RenderToCachedBitmap(rect.w, rect.h, PaintQuotaPopover.Bind(frame))
                try Gp("SaveImageToFile", "Ptr", bmp, "WStr", outDir "\" view[1] ".png", "Ptr", png, "Ptr", 0)
                finally DisposeCachedBitmap(&bmp)
            }
            if app.name = "Antigravity" {
                frame.deck := {layers: layers, values: [0.0, 0.0], reveal: 1.0, hover: 0}
                RenderPopoverPolishPreview(frame, outDir, png, "dual-light", true)
                frame.deck := {layers: layers, values: [0.0, 1.0], reveal: 1.0, hover: 2, tab: 2}
                RenderPopoverPolishPreview(frame, outDir, png, "dual-dark", false)
            }
            ; A lifted petal has to be rendered too, otherwise the callout placement never gets eyes on it.
            for hoverIndex in (layers.Length = 1 ? [1] : [1, 2]) {
                for petal in [1, 2] {
                    values := []
                    Loop layers.Length
                        values.Push(A_Index = hoverIndex ? 1.0 : 0.0)
                    frame.deck := {layers: layers, values: values, reveal: 1.0, hover: hoverIndex,
                        lifts: Map(hoverIndex "|" petal, 1.0), calloutKey: hoverIndex "|" petal}
                    if routeUi && petal = 1 {
                        selected := frame.Clone()
                        selected.route := "tangmao", selected.routeMix := 1.0
                        selected.routeBtn := {sel: [0.0, 1.0], press: [0.0, 0.0], hot: [0.0, 0.0]}
                        selected.tangmao := frame.tangmao.Clone(), selected.tangmao.balance := 439.34
                        selected.deck := frame.deck.Clone(), selected.deck.layers := layers.Clone()
                        pair := layers[hoverIndex].Clone(), pair.rows := pair.rows.Clone()
                        shortRow := pair.rows[petal].Clone(), shortRow.pct := 61, shortRow.value := "61%"
                        pair.rows[petal] := shortRow, selected.deck.layers[hoverIndex] := pair
                        RenderPopoverPolishPreview(selected, outDir, png, "codex-balanced", false)
                    }
                    bmp := RenderToCachedBitmap(rect.w, rect.h, PaintQuotaPopover.Bind(frame))
                    try Gp("SaveImageToFile", "Ptr", bmp, "WStr",
                        outDir "\" app.badge "-callout-" hoverIndex "-" petal ".png", "Ptr", png, "Ptr", 0)
                    finally DisposeCachedBitmap(&bmp)
                }
            }
            if routeUi {
                frame.deck := {layers: layers, values: [0], reveal: 1.0, hover: 0}
                hd := frame.Clone()
                hd.scale := 2
                hd.deck := frame.deck.Clone()
                hd.rect := hd.full := {x: 0, y: 0, w: rect.w*2, h: rect.h*2}
                hdScene := LayeredSurface(), hdStore := NewBackdrop()
                cardStores.Push(hdStore)
                hdScene.RenderToSelf(hd.rect.w, hd.rect.h, GlassTextFixture.Bind(true, hd.rect.w, hd.rect.h))
                BackdropCapture(hdStore, hd.rect, hdScene.dc)
                hdScene.Dispose()
                hd.backdrop := hdStore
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
    } finally {
        for cardStore in cardStores
            FreeBackdrop(cardStore)
        DisposeDockIcons(icons)
    }
}
