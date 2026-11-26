Dim fso, shell, scriptDir, baseDir, appDir, exePath, asarPath, nodePath, checkJs, healPs1
Set fso = CreateObject("Scripting.FileSystemObject")
Set shell = CreateObject("WScript.Shell")

scriptDir = fso.GetParentFolderName(WScript.ScriptFullName)
baseDir = fso.GetParentFolderName(scriptDir)
appDir = shell.ExpandEnvironmentStrings("%LOCALAPPDATA%") & "\Programs\antigravity"
If Not fso.FileExists(appDir & "\Antigravity.exe") Then
    If fso.FileExists(shell.ExpandEnvironmentStrings("%ProgramFiles%") & "\Antigravity\Antigravity.exe") Then
        appDir = shell.ExpandEnvironmentStrings("%ProgramFiles%") & "\Antigravity"
    End If
End If
exePath = appDir & "\Antigravity.exe"
asarPath = appDir & "\resources\app.asar"

If Not fso.FileExists(exePath) Then
    MsgBox "Antigravity.exe not found at: " & exePath, vbExclamation, "Antigravity"
    WScript.Quit 1
End If

nodePath = "node.exe"
If fso.FileExists(shell.ExpandEnvironmentStrings("%ProgramFiles%") & "\nodejs\node.exe") Then
    nodePath = shell.ExpandEnvironmentStrings("%ProgramFiles%") & "\nodejs\node.exe"
ElseIf fso.FileExists(shell.ExpandEnvironmentStrings("%LOCALAPPDATA%") & "\Programs\nodejs\node.exe") Then
    nodePath = shell.ExpandEnvironmentStrings("%LOCALAPPDATA%") & "\Programs\nodejs\node.exe"
End If

checkJs = scriptDir & "\launch-check.js"
healPs1 = scriptDir & "\self-heal.ps1"

If fso.FileExists(checkJs) And fso.FileExists(asarPath) Then
    Dim checkCode
    On Error Resume Next
    checkCode = shell.Run("""" & nodePath & """ """ & checkJs & """ """ & asarPath & """", 0, True)
    If Err.Number <> 0 Then
        Err.Clear
        checkCode = shell.Run("node.exe """ & checkJs & """ """ & asarPath & """", 0, True)
        If Err.Number <> 0 Then checkCode = 0
    End If
    On Error GoTo 0

    If checkCode = 2 And fso.FileExists(healPs1) Then
        On Error Resume Next
        shell.Run "powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File """ & healPs1 & """ -BaseDir """ & baseDir & """ -AsarPath """ & asarPath & """ -NoWait -WaitForMutex", 0, True
        On Error GoTo 0
    End If
End If

Dim argsStr, i
argsStr = ""
For i = 0 To WScript.Arguments.Count - 1
    argsStr = argsStr & " """ & WScript.Arguments(i) & """"
Next

shell.CurrentDirectory = appDir
shell.Run """" & exePath & """" & argsStr, 1, False
