BackdropRop() => 0x00CC0020
BackdropStretchMode() => 4

; Keep the full Frost range on dark and mid-grey backgrounds. As the page gets
; brighter, interpolate the endpoints separately (46-78% to 61-81% on white).
GlassCoreTint(pct) => 0.46 + 0.32 * Min(1.0, Max(0.0, (pct - 60) / 80.0))

GlassAdaptiveTint(tint, store) {
    luma := IsObject(store) && store.captured && store.HasOwnProp("luma") ? store.luma : 0.2
    light := Min(1.0, Max(0.0, (luma - 0.52) / 0.48))
    return Min(1.0, Max(0.0, tint + light * Max(0, 0.15 - 0.375 * (tint - 0.46))))
}

; Previews and headless runs have no desktop behind the panel, so a neutral placeholder stands in
; for the blurred backdrop and the panel still renders.
BackdropPlaceholderTop() => 0xFF4A5568
BackdropPlaceholderBot() => 0xFF1E2634

; The capture only runs for the live dock. Every headless entry point leaves it off.
BackdropLive(enabled := unset) {
    static live := false
    if IsSet(enabled)
        live := !!enabled
    return live
}

NewBackdrop() {
    return {small: 0, big: 0, sharp: 0, grad: 0, gradImage: 0, mask: 0, image: 0, w: 0, h: 0, at: 0, followProbe: 0,
        cost: 0.0, downMs: 0.0, upMs: 0.0, captured: false, refresh: true, serial: 0, luma: 0.2, undisposed: []}
}

NewBackdropDib(w, h, bpp := 24) {
    hdc := DllCall("gdi32\CreateCompatibleDC", "Ptr", 0, "Ptr")
    if !hdc
        throw OSError()
    info := Buffer(40, 0)
    ; 24 bits per pixel on purpose: a screen capture leaves the alpha byte of a 32bpp DIB at zero,
    ; which would make the backdrop transparent, and a 24bpp DIB has no alpha to get wrong.
    NumPut("UInt", 40, "Int", w, "Int", -h, "UShort", 1, "UShort", bpp, info)
    bits := 0
    try dib := DllCall("gdi32\CreateDIBSection", "Ptr", hdc, "Ptr", info, "UInt", 0, "Ptr*", &bits,
        "Ptr", 0, "UInt", 0, "Ptr")
    catch as err {
        DllCall("gdi32\DeleteDC", "Ptr", hdc, "Ptr")
        throw err
    }
    if !dib || !bits {
        DllCall("gdi32\DeleteDC", "Ptr", hdc, "Ptr")
        throw OSError()
    }
    failure := 0
    try oldBitmap := DllCall("gdi32\SelectObject", "Ptr", hdc, "Ptr", dib, "Ptr")
    catch as err {
        failure := err, oldBitmap := 0
    }
    if oldBitmap = -1 || !oldBitmap {
        if !IsObject(failure)
            failure := OSError()
        try FreeBackdropDib({dc: hdc, dib: dib, bits: bits, w: w, h: h, oldBitmap: oldBitmap, stride: 0})
        throw failure
    }
    return {dc: hdc, dib: dib, bits: bits, w: w, h: h, oldBitmap: oldBitmap,
        stride: (w * (bpp // 8) + 3) & ~3}
}

FreeBackdropDib(dib) {
    if !IsObject(dib)
        return
    ; A handle is taken off the record before its call, so a second pass never deletes one that is
    ; already gone, and it is put back when the call fails, so the next pass tries it again.
    failure := 0
    Fail(err) {
        if !IsObject(failure)
            failure := err
    }
    ; A call that throws counts as a failure and does not stop the releases after it.
    Call(name, args*) {
        try return DllCall(name, args*)
        catch as err {
            Fail(err)
            return 0
        }
    }
    held := 0
    if dib.oldBitmap && dib.dc {
        previous := dib.oldBitmap, dib.oldBitmap := 0
        selected := Call("gdi32\SelectObject", "Ptr", dib.dc, "Ptr", previous, "Ptr")
        if selected = -1 || !selected {
            ; The bitmap is still selected, so it can only go once the DC is gone. It stays on the
            ; record, so a pass that also fails to delete the DC tries the reselect again.
            dib.oldBitmap := previous, Fail(OSError()), held := dib.dib, dib.dib := 0
        }
    }
    if dib.dib {
        handle := dib.dib, dib.dib := 0
        if !Call("gdi32\DeleteObject", "Ptr", handle)
            dib.dib := handle, Fail(OSError())
    }
    if dib.dc {
        handle := dib.dc, dib.dc := 0
        if !Call("gdi32\DeleteDC", "Ptr", handle) {
            dib.dc := handle, Fail(OSError())
            if held
                dib.dib := held, held := 0
        }
    }
    if held && !Call("gdi32\DeleteObject", "Ptr", held)
        dib.dib := held, Fail(OSError())
    if IsObject(failure)
        throw failure
}

FreeBackdrop(store) {
    if !IsObject(store)
        return
    ; Every handle is released even if one release fails, and each field is cleared before its
    ; handle is released so a second call never touches a handle that is already gone.
    store.captured := false, store.refresh := true, store.w := store.h := store.at := 0
    failure := 0
    Release(name, action) {
        handle := store.%name%, store.%name% := 0
        if !handle
            return
        try action.Call(handle)
        catch as err {
            store.%name% := handle
            if !IsObject(failure)
                failure := err
        }
    }
    Release("image", (handle) => Gp("DisposeImage", "Ptr", handle))
    Release("gradImage", (handle) => Gp("DisposeImage", "Ptr", handle))
    pending := store.HasOwnProp("undisposed") ? store.undisposed : []
    store.undisposed := []
    for image in pending {
        try Gp("DisposeImage", "Ptr", image)
        catch as err {
            store.undisposed.Push(image)
            if !IsObject(failure)
                failure := err
        }
    }
    mask := store.mask, store.mask := 0
    if IsObject(mask) {
        try mask.Dispose()
        catch as err {
            if !IsObject(failure)
                failure := err
        }
    }
    for name in ["small", "big", "sharp", "grad"] {
        ; The gradient image reads the pixels of the gradient surface, so that surface stays
        ; alive until the image has been released.
        if name = "grad" && store.gradImage
            continue
        Release(name, (handle) => FreeBackdropDib(handle))
    }
    if IsObject(failure)
        throw failure
}

; Request a new capture at the next opening. Keep the last good pixels until it succeeds.
BackdropInvalidate(store) {
    if IsObject(store)
        store.refresh := true, store.at := 0
}

; One plain copy per pass, and never CAPTUREBLT.
BackdropStretch(dst, srcDc, sx, sy, sw, sh) {
    DllCall("gdi32\SetStretchBltMode", "Ptr", dst.dc, "Int", BackdropStretchMode())
    DllCall("gdi32\SetBrushOrgEx", "Ptr", dst.dc, "Int", 0, "Int", 0, "Ptr", 0)
    return DllCall("gdi32\StretchBlt", "Ptr", dst.dc, "Int", 0, "Int", 0, "Int", dst.w, "Int", dst.h,
        "Ptr", srcDc, "Int", sx, "Int", sy, "Int", sw, "Int", sh, "UInt", BackdropRop())
}

; A GDI+ bitmap whose release failed stays on the store, and every later pass tries it again.
BackdropRetryImages(store) {
    pending := store.HasOwnProp("undisposed") ? store.undisposed : []
    store.undisposed := []
    for image in pending {
        try Gp("DisposeImage", "Ptr", image)
        catch {
            store.undisposed.Push(image)
        }
    }
}

BackdropCapture(store, rect, sourceDC := 0, clean := 0, adjacent := false) {
    requested := rect
    rect := {x: Round(requested.x), y: Round(requested.y), w: Round(requested.w), h: Round(requested.h)}
    if requested.HasOwnProp("lumaRect")
        rect.lumaRect := requested.lumaRect
    if !adjacent
        clean := IntersectBackdropRect(rect, IsObject(clean) ? clean : rect)
    if !clean || Min(clean.w, clean.h) < 8
        return false
    ; Capture into separate surfaces if a failure would destroy a usable sample.
    candidate := store.captured ? NewBackdrop() : store
    try {
        if !CaptureBackdropPixels(candidate, rect, sourceDC, clean, adjacent)
            return false
        if candidate != store {
            for prop in ["small", "big", "sharp", "grad", "gradImage", "mask", "image", "undisposed", "w", "h"] {
                old := store.%prop%, store.%prop% := candidate.%prop%, candidate.%prop% := old
            }
            store.luma := candidate.luma
            store.cost := candidate.cost, store.downMs := candidate.downMs, store.upMs := candidate.upMs
        }
        store.serial += 1
        store.captured := true, store.refresh := false
        store.followProbe := 0
        store.rect := rect
        return true
    } finally {
        if candidate != store
            try FreeBackdrop(candidate)
    }
}

; Extend the nearest clean pixels into missing margins, keeping the sample origin and canvas size.
BackdropCopy(dst, screen, rect, clean) {
    l := Round(clean.x) - Round(rect.x), t := Round(clean.y) - Round(rect.y)
    w := Round(clean.w), h := Round(clean.h), x := Round(clean.x), y := Round(clean.y)
    if !DllCall("gdi32\BitBlt", "Ptr", dst.dc, "Int", l, "Int", t, "Int", w, "Int", h,
        "Ptr", screen, "Int", x, "Int", y, "UInt", BackdropRop())
        return false
    if l = 0 && t = 0 && w = dst.w && h = dst.h
        return true
    DllCall("gdi32\SetStretchBltMode", "Ptr", dst.dc, "Int", 3)
    ; Each margin uses the bordering row/column, including the four corner pixels.
    cols := [[0, l, x, 1], [l, w, x, w], [l + w, dst.w - l - w, x + w - 1, 1]]
    rows := [[0, t, y, 1], [t, h, y, h], [t + h, dst.h - t - h, y + h - 1, 1]]
    for rowIndex, row in rows {
        for colIndex, col in cols {
            if row[2] <= 0 || col[2] <= 0 || (rowIndex = 2 && colIndex = 2)
                continue
            if !DllCall("gdi32\StretchBlt", "Ptr", dst.dc, "Int", col[1], "Int", row[1],
                "Int", col[2], "Int", row[2], "Ptr", screen, "Int", col[3], "Int", row[3],
                "Int", col[4], "Int", row[4], "UInt", BackdropRop())
                return false
        }
    }
    return true
}

BackdropSampleLuma(dib, rect, area) {
    x0 := Round(area.x) - Round(rect.x), y0 := Round(area.y) - Round(rect.y)
    x1 := x0 + Round(area.w), y1 := y0 + Round(area.h)
    sum := count := 0
    stepX := Max(1, (x1 - x0) // 48), stepY := Max(1, (y1 - y0) // 48)
    sy := y0 + stepY // 2
    while sy < y1 {
        row := sy * dib.stride, sx := x0 + stepX // 2
        while sx < x1 {
            sum += 0.2126 * NumGet(dib.bits, row + sx * 3 + 2, "UChar")
                + 0.7152 * NumGet(dib.bits, row + sx * 3 + 1, "UChar")
                + 0.0722 * NumGet(dib.bits, row + sx * 3, "UChar")
            count += 1, sx += stepX
        }
        sy += stepY
    }
    return count ? sum / count / 255 : 0.2
}

CaptureBackdropPixels(store, rect, sourceDC, clean, adjacent := false) {
    BackdropRetryImages(store)
    w := Round(rect.w), h := Round(rect.h)
    area := adjacent ? rect : rect.HasOwnProp("lumaRect") ? IntersectBackdropRect(clean, rect.lumaRect) : clean
    if !area || w < 8 || h < 8
        return false
    if !IsObject(store.big) || store.w != w || store.h != h {
        FreeBackdrop(store)
        store.small := NewBackdropDib(Max(2, Round(w / 4)), Max(2, Round(h / 4)))
        store.big := NewBackdropDib(w, h)
        ; The edge band of the glass shows the backdrop unblurred, so one plain copy of it is
        ; kept next to the blur.
        store.sharp := NewBackdropDib(w, h)
        store.grad := NewBackdropDib(w, h, 32)
        store.w := w, store.h := h
    }
    screen := sourceDC ? sourceDC : DllCall("user32\GetDC", "Ptr", 0, "Ptr")
    if !screen
        return false
    t0 := t1 := t2 := 0, released := true, failure := 0
    try {
        t0 := QpcMs(), t1 := t0, t2 := t0
        copied := adjacent ? BackdropStretch(store.sharp, screen, clean.x, clean.y, clean.w, clean.h)
            : BackdropCopy(store.sharp, screen, rect, clean)
        if !copied || !DllCall("gdi32\GdiFlush")
            return false
        if !BackdropStretch(store.small, store.sharp.dc, 0, 0, w, h) || !DllCall("gdi32\GdiFlush")
            return false
        store.luma := BackdropSampleLuma(store.sharp, rect, area)
        t1 := QpcMs()
        BlurGlassSample(store.small, store.big)
        t2 := QpcMs()
        ; The GDI+ bitmap is a copy of the DIB, so it is rebuilt on every capture and the DIB stays
        ; allocated for the next one. The new one is stored before the old one is released, so a
        ; failed release cannot take the new one with it.
        image := 0
        Gp("CreateBitmapFromHBITMAP", "Ptr", store.big.dib, "Ptr", 0, "Ptr*", &image)
        previous := store.image, store.image := image
        try {
            if previous
                Gp("DisposeImage", "Ptr", previous)
        } catch as err {
            ; The old bitmap stays on the store and the next capture tries it again.
            store.undisposed.Push(previous)
            throw err
        }
    } catch as err {
        failure := err
    } finally {
        if !sourceDC {
            try released := DllCall("user32\ReleaseDC", "Ptr", 0, "Ptr", screen)
            catch {
                released := false
            }
        }
    }
    if IsObject(failure)
        throw failure
    if !released
        return false
    store.downMs := t1 - t0, store.upMs := t2 - t1, store.cost := t2 - t0
    return true
}

; Native two-axis diffusion, with a GDI+ fallback for portable installs.
BlurGlassSample(src, dst) {
    static module := DllCall("LoadLibraryW", "Str", DeckGlassModulePath(), "Ptr")
    static filter := module ? DllCall("GetProcAddress", "Ptr", module, "AStr", "DiffuseGlass", "Ptr") : 0
    if filter && DllCall(filter, "Ptr", src.bits, "Int", src.w, "Int", src.h,
        "Ptr", dst.bits, "Int", dst.w, "Int", dst.h, "Int")
        return
    static guid := Buffer(16, 0)
    if !NumGet(guid, 0, "UInt")
        DllCall("ole32\CLSIDFromString", "WStr", "{633C80A4-1843-482B-9EF2-BE2834C5FDD4}", "Ptr", guid)
    img := fx := g := attr := target := 0, failure := 0
    try {
        Gp("CreateBitmapFromHBITMAP", "Ptr", src.dib, "Ptr", 0, "Ptr*", &img)
        Gp("CreateEffect", "Ptr", guid, "Ptr*", &fx)
        params := Buffer(8, 0)
        NumPut("Float", Min(36.0, Max(8.0, Min(src.w, src.h) * 0.27)), params)
        Gp("SetEffectParameters", "Ptr", fx, "Ptr", params, "UInt", 8)
        Gp("BitmapApplyEffect", "Ptr", img, "Ptr", fx, "Ptr", 0, "Int", 0, "Ptr", 0, "Ptr", 0)
        Gp("CreateBitmapFromScan0", "Int", dst.w, "Int", dst.h, "Int", dst.stride, "Int", 0x21808, "Ptr", dst.bits, "Ptr*", &target)
        Gp("GetImageGraphicsContext", "Ptr", target, "Ptr*", &g)
        Gp("SetInterpolationMode", "Ptr", g, "Int", 3)
        Gp("SetPixelOffsetMode", "Ptr", g, "Int", 4)
        Gp("CreateImageAttributes", "Ptr*", &attr)
        Gp("SetImageAttributesWrapMode", "Ptr", attr, "Int", 3, "UInt", 0, "Int", 0)
        Gp("DrawImageRectRectI", "Ptr", g, "Ptr", img, "Int", 0, "Int", 0, "Int", dst.w, "Int", dst.h,
            "Int", 0, "Int", 0, "Int", src.w, "Int", src.h, "Int", 2, "Ptr", attr, "Ptr", 0, "Ptr", 0)
    } catch as err {
        failure := err
    }
    ; Every handle is released even when an earlier release fails, and the first failure is
    ; the one reported.
    for release in [[attr, "DisposeImageAttributes"], [g, "DeleteGraphics"], [target, "DisposeImage"],
        [fx, "DeleteEffect"], [img, "DisposeImage"]] {
        if !release[1]
            continue
        try Gp(release[2], "Ptr", release[1])
        catch as err {
            if !IsObject(failure)
                failure := err
        }
    }
    if IsObject(failure)
        throw failure
}

; Find a clean source strip beside a collapsed tab or adjacent island.
GlassClearRect(r, x, y, w, h) {
    right := r.x + r.w, bottom := r.y + r.h
    if x >= right || y >= bottom || x+w <= r.x || y+h <= r.y
        return r
    if y+h <= r.y + r.h * 0.35
        return {x:r.x, y:y+h, w:r.w, h:bottom-y-h}
    if y >= bottom - r.h * 0.35
        return {x:r.x, y:r.y, w:r.w, h:y-r.y}
    if x+w <= r.x + r.w * 0.35
        return {x:x+w, y:r.y, w:right-x-w, h:r.h}
    if x >= right - r.w * 0.35
        return {x:r.x, y:r.y, w:x-r.x, h:r.h}
    return 0
}

IntersectBackdropRect(a, b) {
    x := Max(Round(a.x), Round(b.x)), y := Max(Round(a.y), Round(b.y))
    r := Min(Round(a.x + a.w), Round(b.x + b.w)), bottom := Min(Round(a.y + a.h), Round(b.y + b.h))
    return r > x && bottom > y ? {x: x, y: y, w: r - x, h: bottom - y} : 0
}

BackdropNeedsRefresh(store, now, sourceDC := 0) {
    return IsObject(store) && store.refresh && (sourceDC || BackdropLive())
        && (!store.at || now - store.at >= 1000)
}

BackdropRefresh(store, rect, now, sourceDC := 0, excludeHwnd := 0, clean := 0, adjacent := false) {
    if !BackdropNeedsRefresh(store, now, sourceDC)
        return false
    try {
        if !clean
            clean := rect
        if !sourceDC {
            area := rect.HasOwnProp("lumaRect") ? rect.lumaRect : rect
            rc := Buffer(16)
            NumPut("Int", Round(area.x), "Int", Round(area.y),
                "Int", Round(area.x + area.w), "Int", Round(area.y + area.h), rc)
            monitor := DockMonitorAreaFromHandle(DllCall("user32\MonitorFromRect", "Ptr", rc, "UInt", 2, "Ptr"))
            if !monitor || !(clean := IntersectBackdropRect(rect,
                {x: monitor.sl, y: monitor.st, w: monitor.sr - monitor.sl, h: monitor.sb - monitor.st}))
                return false
            for hwnd in WinGetList("ahk_pid " DllCall("GetCurrentProcessId")) {
                if excludeHwnd && hwnd = excludeHwnd
                    continue
                try WinGetPos(&x, &y, &w, &h, hwnd)
                catch
                    return false
                if w > 0 && h > 0 && !(clean := GlassClearRect(clean, x, y, w, h))
                    return false
            }
        }
        return BackdropCapture(store, rect, sourceDC, clean, adjacent)
    } catch as err {
        LogDockError(err, "Backdrop")
        return false
    } finally {
        store.at := Max(1, now)
    }
}

; A visible layered window can appear in a screen DC even with a plain copy.
; Prefer pixels in the original sample, then use a strip beside the visible window.
BackdropVisibleSource(rect, bounds, monitor, blockers, edge) {
    band := 48
    area := rect.HasOwnProp("lumaRect") ? rect.lumaRect : rect
    strips := Map(
        "left", {x: bounds.x - band, y: area.y, w: band, h: area.h},
        "right", {x: bounds.x + bounds.w, y: area.y, w: band, h: area.h},
        "top", {x: area.x, y: bounds.y - band, w: area.w, h: band},
        "bottom", {x: area.x, y: bounds.y + bounds.h, w: area.w, h: band})
    inward := Map("left", "right", "right", "left", "top", "bottom", "bottom", "top")[edge]
    candidates := [rect, strips[inward]]
    for side, strip in strips
        if side != inward
            candidates.Push(strip)
    for index, candidate in candidates {
        clean := IntersectBackdropRect(candidate, monitor)
        for blocker in blockers {
            if !clean
                break
            clean := GlassClearRect(clean, blocker.x, blocker.y, blocker.w, blocker.h)
        }
        adjacent := index > 1
        probe := clean && !adjacent ? IntersectBackdropRect(clean, area) : clean
        if probe && Min(probe.w, probe.h) >= 8
            return {rect: clean, probe: probe, adjacent: adjacent}
    }
    return 0
}

BackdropFollow(store, rect, now, hwnd, edge, foreground, sourceDC := 0, geometry := 0) {
    if store.at && now - store.at < 1000
        return false
    screen := sourceDC
    try {
        source := {rect: rect, probe: rect.HasOwnProp("lumaRect") ? rect.lumaRect : rect, adjacent: false}
        if !screen {
            if !BackdropLive()
                return false
            monitor := DockMonitorAreaFromHandle(DllCall("user32\MonitorFromWindow", "Ptr", hwnd, "UInt", 2, "Ptr"))
            if !monitor
                return false
            WinGetPos(&x, &y, &w, &h, hwnd)
            bounds := {x: x, y: y, w: w, h: h}
            blockers := [bounds]
            for other in WinGetList("ahk_pid " DllCall("GetCurrentProcessId")) {
                if other = hwnd
                    continue
                WinGetPos(&x, &y, &w, &h, other)
                if w > 0 && h > 0
                    blockers.Push({x: x, y: y, w: w, h: h})
            }
            geometry := {bounds: bounds, blockers: blockers,
                monitor: {x: monitor.sl, y: monitor.st, w: monitor.sr - monitor.sl, h: monitor.sb - monitor.st}}
        }
        if geometry {
            source := BackdropVisibleSource(rect, geometry.bounds, geometry.monitor, geometry.blockers, edge)
            if !source
                return false
        }
        if !screen && !(screen := DllCall("user32\GetDC", "Ptr", 0, "Ptr"))
            return false
        probe := source.probe
        sum := 0
        for point in [[2, 2], [1, 1], [3, 1], [1, 3], [3, 3]] {
            pixel := DllCall("gdi32\GetPixel", "Ptr", screen, "Int", probe.x + probe.w * point[1] // 4,
                "Int", probe.y + probe.h * point[2] // 4, "UInt")
            if pixel = 0xFFFFFFFF
                return false
            sum += 0.2126 * (pixel & 255) + 0.7152 * ((pixel >> 8) & 255) + 0.0722 * ((pixel >> 16) & 255)
        }
        luma := sum / (5 * 255)
        clean := source.rect
        sourceKey := source.adjacent "|" clean.x "|" clean.y "|" clean.w "|" clean.h
            . "|" probe.x "|" probe.y "|" probe.w "|" probe.h
        previous := store.followProbe
        ; A window entering or leaving can change the crop or move it to another strip. That
        ; strip's brightness describes a different part of the desktop, so seed a new baseline.
        sameSource := previous && previous.sourceKey = sourceKey
        foregroundChanged := previous && foreground != previous.foreground
        pending := store.refresh
        if pending || foregroundChanged || (sameSource && Abs(luma - previous.luma) >= 0.16) {
            store.refresh := true
            if !BackdropRefresh(store, rect, now, screen, 0, clean, source.adjacent) {
                store.refresh := pending
                return false
            }
        }
        if !sameSource || !store.followProbe
            store.followProbe := {luma: luma, foreground: foreground, sourceKey: sourceKey}
        return true
    } catch as err {
        LogDockError(err, "Backdrop follow")
        return false
    } finally {
        if screen && !sourceDC
            DllCall("user32\ReleaseDC", "Ptr", 0, "Ptr", screen)
    }
}

; Draws the captured backdrop inside `path`, following the fade the panel itself uses.
; `origin` is the position of the image's top-left pixel in the caller's space; a backdrop
; drawn without it is aligned with the bounds.
PaintBackdropImage(g, store, path, x, y, w, h, alpha := 1.0, origin := 0) {
    if !IsObject(store) || !store.image
        return false
    state := 0
    Gp("SaveGraphics", "Ptr", g, "UInt*", &state)
    m := 0
    try {
        ; Resampling the image into bounds that differ from it by a fraction of a pixel
        ; costs several times a plain copy, and a world transform takes the draw off its
        ; fast path as well. The backdrop is blurred, so where the image covers the bounds
        ; its pixels are drawn where they were sampled, clipped by the same path.
        Gp("CreateMatrix", "Ptr*", &m)
        Gp("GetWorldTransform", "Ptr", g, "Ptr", m)
        e := Buffer(24, 0)
        Gp("GetMatrixElements", "Ptr", m, "Ptr", e)
        m11 := NumGet(e, 0, "Float"), m12 := NumGet(e, 4, "Float"), m21 := NumGet(e, 8, "Float")
        m22 := NumGet(e, 12, "Float"), dx := NumGet(e, 16, "Float"), dy := NumGet(e, 20, "Float")
        ax := m11 * x + m21 * y + dx, ay := m12 * x + m22 * y + dy
        bx := m11 * (x + w) + m21 * (y + h) + dx, by := m12 * (x + w) + m22 * (y + h) + dy
        cx := m11 * (x + w) + m21 * y + dx, cy := m12 * (x + w) + m22 * y + dy
        ex := m11 * x + m21 * (y + h) + dx, ey := m12 * x + m22 * (y + h) + dy
        left := Min(ax, bx, cx, ex), top := Min(ay, by, cy, ey)
        right := Max(ax, bx, cx, ex), bottom := Max(ay, by, cy, ey)
        imgW := imgH := 0
        Gp("GetImageWidth", "Ptr", store.image, "UInt*", &imgW)
        Gp("GetImageHeight", "Ptr", store.image, "UInt*", &imgH)
        ox := IsObject(origin) ? m11 * origin.x + m21 * origin.y + dx : left
        oy := IsObject(origin) ? m12 * origin.x + m22 * origin.y + dy : top
        ; A scaled world can leave the origin on a fraction of a pixel; the backdrop is
        ; blurred, so placing it on the whole pixel above costs nothing and keeps the draw a
        ; plain copy.
        ox := Floor(ox + 0.01), oy := Floor(oy + 0.01)
        if ox <= left && oy <= top && ox + imgW >= right && oy + imgH >= bottom {
            Gp("ResetWorldTransform", "Ptr", g)
            clone := 0
            Gp("ClonePath", "Ptr", path, "Ptr*", &clone)
            try {
                Gp("TransformPath", "Ptr", clone, "Ptr", m)
                Gp("SetClipPath", "Ptr", g, "Ptr", clone, "Int", 1)
            } finally Gp("DeletePath", "Ptr", clone)
            GlassImage(g, store.image, ox, oy, imgW, imgH, alpha, true)
        } else {
            Gp("SetClipPath", "Ptr", g, "Ptr", path, "Int", 1)
            GlassImage(g, store.image, x, y, w, h, alpha, true)
        }
    } finally {
        if m
            Gp("DeleteMatrix", "Ptr", m)
        Gp("RestoreGraphics", "Ptr", g, "UInt", state)
    }
    return true
}

; Match the fallback palette and tint to the native material.
PaintGlassMaterial(g, frame, path, x, y, w, h, opts) {
    store := frame.HasOwnProp("backdrop") ? frame.backdrop : 0
    opts.tint := GlassCoreTint(frame.HasOwnProp("glassTint") ? frame.glassTint : GlassTintPct)
    if PaintGradientGlass(g, frame, path, x, y, w, h, opts)
        return true
    origin := opts.HasOwnProp("origin") && IsObject(opts.origin) ? opts.origin : {x: 0, y: 0}
    alpha := opts.HasOwnProp("alpha") ? opts.alpha : 1.0
    tint := GlassAdaptiveTint(opts.tint, store)
    top := 0xFF000000 | opts.top, bot := 0xFF000000 | opts.bot
    if IsObject(store) && store.captured && PaintBackdropImage(g, store, path, x, y, w, h, alpha, origin) {
        top := ScaleArgbAlpha(top, tint), bot := ScaleArgbAlpha(bot, tint)
    } else {
        ; Keep the legacy opacity setting for the neutral plate.
        if frame.HasOwnProp("glassOpacity")
            tint := Min(1.0, tint * frame.glassOpacity / 88.0)
        top := LerpArgb(BackdropPlaceholderTop(), top, tint)
        bot := LerpArgb(BackdropPlaceholderBot(), bot, tint)
    }
    PaintGlassPath(g, path, x, y, w, h, ScaleArgbAlpha(top, alpha), 0, 0, ScaleArgbAlpha(bot, alpha))
    return false
}

GlassGradientFunction() {
    static fn := -1
    if fn = -1 {
        fn := 0
        module := DllCall("LoadLibraryW", "Str", DeckGlassModulePath(), "Ptr")
        if module
            fn := DllCall("GetProcAddress", "Ptr", module, "AStr", "GradientGlass", "Ptr")
    }
    return fn
}

; Material: the same blur and tint everywhere inside the outline, a hairline of light along it
; and no fade band. The outline is rasterized once as a coverage mask and the native compositor
; fills it, so any outline works, the wavy capsule included. `path` and `origin` (the backdrop
; image's top-left pixel) are in the caller's space. Returns false when there is no backdrop or
; no compositor, so the caller can fall back to the flat tint.
PaintGradientGlass(g, frame, path, x, y, w, h, opts) {
    store := frame.HasOwnProp("backdrop") ? frame.backdrop : 0
    fn := GlassGradientFunction()
    if !fn || !IsObject(store) || !store.captured || !IsObject(store.sharp)
        return false
    origin := opts.HasOwnProp("origin") && IsObject(opts.origin) ? opts.origin : {x: 0, y: 0}
    m := 0
    Gp("CreateMatrix", "Ptr*", &m)
    try {
        Gp("GetWorldTransform", "Ptr", g, "Ptr", m)
        e := Buffer(24, 0)
        Gp("GetMatrixElements", "Ptr", m, "Ptr", e)
        m11 := NumGet(e, 0, "Float"), m12 := NumGet(e, 4, "Float"), m21 := NumGet(e, 8, "Float")
        m22 := NumGet(e, 12, "Float"), dx := NumGet(e, 16, "Float"), dy := NumGet(e, 20, "Float")
    } finally Gp("DeleteMatrix", "Ptr", m)
    ax := m11 * x + m21 * y + dx, ay := m12 * x + m22 * y + dy
    bx := m11 * (x + w) + m21 * y + dx, by := m12 * (x + w) + m22 * y + dy
    cx := m11 * x + m21 * (y + h) + dx, cy := m12 * x + m22 * (y + h) + dy
    ex := m11 * (x + w) + m21 * (y + h) + dx, ey := m12 * (x + w) + m22 * (y + h) + dy
    left := Min(ax, bx, cx, ex), top := Min(ay, by, cy, ey)
    right := Max(ax, bx, cx, ex), bottom := Max(ay, by, cy, ey)
    ; The backdrop is drawn on whole pixels, so the mask and the composited glass use the same grid.
    ox := Floor(m11 * origin.x + m21 * origin.y + dx + 0.01)
    oy := Floor(m12 * origin.x + m22 * origin.y + dy + 0.01)
    ; An open surface can resize while holding its previous texture. Fit only the axes
    ; that would lose coverage, and rasterize the full path into that texture's grid.
    kx := ky := 1.0
    if left < ox || right > ox + store.w {
        ox := Floor(left)
        kx := store.w / Max(1, Ceil(right) - ox)
    }
    if top < oy || bottom > oy + store.h {
        oy := Floor(top)
        ky := store.h / Max(1, Ceil(bottom) - oy)
    }
    ; One pixel of clear backdrop around the outline: the distance to the outline is measured
    ; inside the composed region, so the region has to contain the outside of the shape.
    sx := Max(0, Floor((left - ox) * kx) - 1), sy := Max(0, Floor((top - oy) * ky) - 1)
    sw := Min(store.w, Ceil((right - ox) * kx) + 1) - sx
    sh := Min(store.h, Ceil((bottom - oy) * ky) + 1) - sy
    if sw < 3 || sh < 3
        return false
    if !IsObject(store.mask)
        store.mask := LayeredSurface()
    mask := store.mask
    mask.Ensure(store.w, store.h)
    mg := mask.graphics
    Gp("ResetWorldTransform", "Ptr", mg)
    Gp("ResetClip", "Ptr", mg)
    mask.ClearRect(store.w, store.h)
    Gp("SetSmoothingMode", "Ptr", mg, "Int", 4)
    Gp("SetPixelOffsetMode", "Ptr", mg, "Int", 4)
    mm := 0, brush := 0
    try {
        Gp("CreateMatrix2", "Float", m11 * kx, "Float", m12 * ky, "Float", m21 * kx, "Float", m22 * ky,
            "Float", (dx - ox) * kx, "Float", (dy - oy) * ky, "Ptr*", &mm)
        Gp("SetWorldTransform", "Ptr", mg, "Ptr", mm)
        Gp("CreateSolidFill", "UInt", 0xFFFFFFFF, "Ptr*", &brush)
        Gp("FillPath", "Ptr", mg, "Ptr", brush, "Ptr", path)
    } finally {
        if brush
            Gp("DeleteBrush", "Ptr", brush)
        if mm
            Gp("DeleteMatrix", "Ptr", mm)
    }
    Gp("Flush", "Ptr", mg, "Int", 1)
    Gp("ResetClip", "Ptr", mg)
    if !store.gradImage {
        image := 0
        Gp("CreateBitmapFromScan0", "Int", store.w, "Int", store.h, "Int", store.w * 4,
            "Int", 0x000E200B, "Ptr", store.grad.bits, "Ptr*", &image)
        store.gradImage := image
    }
    ; Outside the outline the mask is empty and the compositor writes zero, so the glass can be
    ; copied over the outline's box without clipping.
    ; Only the blurred sample shows through the tint.
    core := Min(1.0, Max(0.0, opts.HasOwnProp("core") ? opts.core : 1.0))
    fill := Min(1.0, Max(0.0, opts.HasOwnProp("alpha") ? opts.alpha : 1.0))
    core *= fill
    tint := GlassAdaptiveTint(opts.HasOwnProp("tint") ? opts.tint : 0.62, store)
    t0 := FrameLogOn() ? QpcMs() : 0
    rim := opts.HasOwnProp("rim") ? opts.rim : (frame.HasOwnProp("rim") ? frame.rim : 0)
    ok := DllCall(fn, "Ptr", store.sharp.bits + sy * store.sharp.stride + sx * 3, "Int", store.sharp.stride,
        "Ptr", store.big.bits + sy * store.big.stride + sx * 3, "Int", store.big.stride,
        "Ptr", mask.bits + (sy * store.w + sx) * 4, "Int", store.w,
        "Ptr", store.grad.bits + (sy * store.w + sx) * 4, "Int", store.w,
        "Int", sw, "Int", sh, "Float", 1.0, "Float", 1.0, "Float", core, "Float", tint,
        "UInt", opts.HasOwnProp("top") ? opts.top : 0x1A1E27, "UInt", opts.HasOwnProp("bot") ? opts.bot : 0x0C1018,
        "Float", Min(1.0, Max(0.0, rim / 255.0)), "Int")
    ProfEnd("gradientGlass", t0)
    if !ok
        return false
    state := 0
    Gp("SaveGraphics", "Ptr", g, "UInt*", &state)
    try {
        Gp("ResetWorldTransform", "Ptr", g)
        Gp("SetInterpolationMode", "Ptr", g, "Int", 3)
        Gp("SetPixelOffsetMode", "Ptr", g, "Int", 4)
        Gp("DrawImageRectRect", "Ptr", g, "Ptr", store.gradImage,
            "Float", ox + sx / kx, "Float", oy + sy / ky, "Float", sw / kx, "Float", sh / ky,
            "Float", sx, "Float", sy, "Float", sw, "Float", sh, "Int", 2, "Ptr", 0, "Ptr", 0, "Ptr", 0)
    } finally Gp("RestoreGraphics", "Ptr", g, "UInt", state)
    return true
}
