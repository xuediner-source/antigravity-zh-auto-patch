If WScript.Arguments.Count = 0 Then WScript.Quit 1
Dim shell, cmd, i, arg, exitCode
Set shell = CreateObject("WScript.Shell")
cmd = "powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File """ & WScript.Arguments(0) & """"
For i = 1 To WScript.Arguments.Count - 1
    arg = WScript.Arguments(i)
    If InStr(arg, " ") > 0 Or arg = "" Then
        cmd = cmd & " """ & arg & """"
    Else
        cmd = cmd & " " & arg
    End If
Next
exitCode = shell.Run(cmd, 0, True)
WScript.Quit exitCode
