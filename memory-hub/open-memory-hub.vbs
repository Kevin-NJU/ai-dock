Option Explicit
On Error Resume Next
Dim WshShell, fso, dir, result, browser, candidate, url, paths
Set WshShell = CreateObject("WScript.Shell")
Set fso = CreateObject("Scripting.FileSystemObject")
dir = fso.GetParentFolderName(WScript.ScriptFullName)
Err.Clear
result = WshShell.Run("node.exe """ & dir & "\ensure-server.mjs"" --port 47891", 0, True)
If Err.Number <> 0 Or result <> 0 Then WScript.Quit 1
url = "http://127.0.0.1:47891/memory-hub"
paths = Array("C:\Program Files\Google\Chrome\Application\chrome.exe", _
  "C:\Program Files (x86)\Google\Chrome\Application\chrome.exe", _
  "%LOCALAPPDATA%\Google\Chrome\Application\chrome.exe", _
  "C:\Program Files\Microsoft\Edge\Application\msedge.exe", _
  "C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe", _
  "%LOCALAPPDATA%\Microsoft\Edge\Application\msedge.exe")
For Each candidate In paths
  browser = WshShell.ExpandEnvironmentStrings(candidate)
  If fso.FileExists(browser) Then
    WshShell.Run """" & browser & """ --app=" & url & " --window-size=440,920", 1, False
    If Err.Number = 0 Then WScript.Quit 0
    Err.Clear
  End If
Next
WshShell.Run url, 1, False
