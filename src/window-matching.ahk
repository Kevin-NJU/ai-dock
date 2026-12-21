GuidBuffer(guid) {
    guidBytes := Buffer(16)
    if DllCall("ole32\CLSIDFromString", "WStr", guid, "Ptr", guidBytes, "Int") < 0
        throw Error("Invalid GUID " guid)
    return guidBytes
}

OpenWindowPropertyStore(hwnd, &storePtr) {
    static iid := GuidBuffer("{886D8EEB-8CF2-4446-8D02-CDBA1DBDCF99}")
    return DllCall("shell32\SHGetPropertyStoreForWindow", "Ptr", hwnd, "Ptr", iid,
        "Ptr*", &storePtr, "Int")
}

AppUserModelKey(pid) {
    static fmtid := GuidBuffer("{9F4C2855-9F79-4B39-A8D0-E1D42DE1D5F3}")
    key := Buffer(20)
    NumPut("Int64", NumGet(fmtid, 0, "Int64"), "Int64", NumGet(fmtid, 8, "Int64"),
        "UInt", pid, key)
    return key
}

ReadWindowStringProperty(storePtr, key) {
    propVar := Buffer(24, 0)
    try {
        if ComCall(5, storePtr, "Ptr", key, "Ptr", propVar, "Int") >= 0
            && NumGet(propVar, 0, "UShort") = 31 {
            ptr := NumGet(propVar, 8, "Ptr")
            if ptr
                return StrGet(ptr, "UTF-16")
        }
        return ""
    } finally {
        DllCall("ole32\PropVariantClear", "Ptr", propVar, "Int")
    }
}

GetWindowIdentity(hwnd) {
    static appIdKey := AppUserModelKey(5), relaunchKey := AppUserModelKey(2)
    identity := {appId: "", relaunch: ""}
    storePtr := 0
    try {
        if OpenWindowPropertyStore(hwnd, &storePtr) >= 0 && storePtr {
            identity.appId := ReadWindowStringProperty(storePtr, appIdKey)
            identity.relaunch := ReadWindowStringProperty(storePtr, relaunchKey)
        }
    } finally {
        if storePtr
            ObjRelease(storePtr)
    }
    return identity
}

IsGenericBrowserAppId(appId) {
    return appId = "" || RegExMatch(appId, "i)^Chrome(\.Profile\d+|\.Default)?$")
}

HasExcludedSuffix(appCfg, title) {
    suffix := appCfg.title_exclude_suffix
    return suffix != "" && StrLen(title) >= StrLen(suffix)
        && SubStr(title, 1 - StrLen(suffix) + StrLen(title)) = suffix
}

MatchesAppExe(appCfg, processName) {
    for exe in appCfg.match_exes {
        if processName = exe
            return true
    }
    return false
}

WindowMatches(appCfg, candidate, trackedHwnd := 0, trackedAppId := "") {
    if !candidate.visible || Trim(candidate.title) = ""
        return false
    if candidate.minmax != -1 && (candidate.w <= 100 || candidate.h <= 100)
        return false
    if !MatchesAppExe(appCfg, candidate.exe)
        return false
    excluded := HasExcludedSuffix(appCfg, candidate.title)
    if !excluded {
        if trackedHwnd && candidate.hwnd = trackedHwnd
            return true
        if trackedAppId != "" && candidate.appId != "" && candidate.appId = trackedAppId
            return true
        if appCfg.appid_contains != "" && (InStr(candidate.appId, appCfg.appid_contains)
            || InStr(candidate.relaunch, appCfg.appid_contains))
            return true
    }
    return appCfg.title_contains = "" || InStr(candidate.title, appCfg.title_contains)
}

PickBestWindowCandidate(appCfg, candidates, trackedHwnd := 0, trackedAppId := "") {
    best := 0
    bestScore := -1
    for candidate in candidates {
        if !WindowMatches(appCfg, candidate, trackedHwnd, trackedAppId)
            continue
        score := (candidate.cloaked ? 0 : 4) + (HasExcludedSuffix(appCfg, candidate.title) ? 0 : 2)
            + ((trackedHwnd && candidate.hwnd = trackedHwnd) ? 1 : 0)
        if score > bestScore {
            best := candidate
            bestScore := score
        }
    }
    return best
}

GetWindowCandidates(wantedExes) {
    if wantedExes is Array {
        names := wantedExes, wantedExes := Map()
        wantedExes.CaseSense := "Off"
        for name in names
            wantedExes[name] := true
    }

    candidates := []
    for hwnd in WinGetList() {
        try {
            if !(WinGetStyle(hwnd) & 0x10000000)
                continue
            exe := WinGetProcessName(hwnd)
            if !wantedExes.Has(exe)
                continue
            title := WinGetTitle(hwnd)
            if Trim(title) = ""
                continue
            minmax := WinGetMinMax(hwnd)
            WinGetPos(,, &w, &h, hwnd)
            if minmax != -1 && (w <= 100 || h <= 100)
                continue
            cloaked := 0
            try DllCall("dwmapi\DwmGetWindowAttribute", "Ptr", hwnd, "UInt", 14,
                "UInt*", &cloaked, "UInt", 4)
            identity := {appId: "", relaunch: ""}
            if wantedExes[exe]
                try identity := GetWindowIdentity(hwnd)
            candidates.Push({hwnd: hwnd, exe: exe, title: title, visible: true,
                minmax: minmax, w: w, h: h, cloaked: cloaked,
                appId: identity.appId, relaunch: identity.relaunch})
        }
    }
    return candidates
}
