# Types into cmd, then Git Bash, in the najm.exe a CI run just built, and checks
# Najm's own suggestion list: it opens on a match, stays shut without one, lists
# every match, runs the chosen row, and leaves Enter to the shell when nothing is
# chosen. Saves a picture of each list. Runs on a GitHub Windows runner
# (.github/workflows/najm-ci.yml), never on a developer's machine: it types into
# whatever window is in front and writes the account's ~/.bash_history.
param(
    [Parameter(Mandatory)][string]$Exe,
    [Parameter(Mandatory)][string]$OutputDirectory
)
$ErrorActionPreference = 'Stop'
if (-not $env:GITHUB_ACTIONS) { throw 'This script runs on a GitHub runner only.' }

Add-Type -AssemblyName System.Drawing, System.Windows.Forms
Add-Type @'
using System;
using System.Runtime.InteropServices;
public static class SuggestWin {
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int L, T, R, B; }
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll")] public static extern bool MoveWindow(IntPtr h, int x, int y, int w, int height, bool repaint);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern IntPtr FindWindow(string c, string t);
}
'@

function Save-Shot([IntPtr]$window, [string]$name) {
    $rect = New-Object SuggestWin+RECT
    [void][SuggestWin]::GetWindowRect($window, [ref]$rect)
    $bitmap = New-Object System.Drawing.Bitmap ($rect.R - $rect.L), ($rect.B - $rect.T)
    [System.Drawing.Graphics]::FromImage($bitmap).CopyFromScreen($rect.L, $rect.T, 0, 0, $bitmap.Size)
    $path = Join-Path $OutputDirectory "$name.png"
    $bitmap.Save($path, [System.Drawing.Imaging.ImageFormat]::Png)
    Write-Host "Saved $path"
}

function Test-List {
    $list = [SuggestWin]::FindWindow('najm.win32.suggest', $null)
    $list -ne [IntPtr]::Zero -and [SuggestWin]::IsWindowVisible($list)
}

function Send-Keys([string]$keys) {
    [System.Windows.Forms.SendKeys]::SendWait($keys)
    Start-Sleep -Milliseconds 900
}

New-Item -ItemType Directory -Force $OutputDirectory | Out-Null
$directory = Split-Path $Exe
New-Item -ItemType File -Force (Join-Path $directory 'najm.portable') | Out-Null

# 80 commands that match, which is more than PowerShell's list would hold, and
# two that write a file when they run.
$marks = Join-Path $env:RUNNER_TEMP 'suggest-marks'
New-Item -ItemType Directory -Force $marks | Out-Null
$forward = $marks -replace '\\', '/'
$history = @(1..80 | ForEach-Object { "echo zebra number $_" })
$history += "echo picked> `"$forward/cmd.txt`""
$history += "touch `"$forward/bash.txt`""
[IO.File]::WriteAllText((Join-Path $env:USERPROFILE '.bash_history'), ($history -join "`n") + "`n")

$failures = @()
function Assert-That([bool]$ok, [string]$what) {
    if ($ok) { Write-Host "ok: $what" } else { Write-Host "FAILED: $what"; $script:failures += $what }
}

$shells = @(
    @{ Name = 'cmd'; Command = "direct:$env:SystemRoot\System32\cmd.exe /D"; Pick = 'echo pick'; File = 'cmd.txt'; Typed = "echo own> $marks\cmd-own.txt"; Own = 'cmd-own.txt' }
    @{ Name = 'bash'; Command = 'direct:"C:\Program Files\Git\bin\bash.exe" -i'; Pick = 'touch'; File = 'bash.txt'; Typed = "touch $forward/bash-own.txt"; Own = 'bash-own.txt' }
)
foreach ($shell in $shells) {
    $name = $shell.Name
    @"
command = $($shell.Command)
cursor-style-blink = false
font-size = 14
window-save-state = never
window-width = 110
window-height = 34
auto-update = off
"@ | Set-Content (Join-Path $directory 'config.ghostty')

    $process = Start-Process $Exe -PassThru
    for ($i = 0; $i -lt 60; $i++) {
        $process.Refresh()
        if ($process.MainWindowHandle -ne 0) { break }
        Start-Sleep -Milliseconds 500
    }
    $window = $process.MainWindowHandle
    if ($window -eq 0) { throw 'Najm never opened a window' }
    [void][SuggestWin]::SetForegroundWindow($window)
    Start-Sleep -Seconds 6

    Assert-That (-not (Test-List)) "${name}: no list before anything is typed"
    Send-Keys 'zebra'
    Assert-That (Test-List) "${name}: the list opens on a match"
    Save-Shot $window "suggest-$name-open"
    Send-Keys '{DOWN 3}'
    Save-Shot $window "suggest-$name-chosen"
    # Back to no choice. One Up more would reach the shell and recall a line.
    Send-Keys '{UP 3}'
    Send-Keys '{ESC}'
    Assert-That (-not (Test-List)) "${name}: Esc closes the list"
    # Esc holds for that line only, and the list does not stay behind when the
    # window goes.
    Send-Keys '{BACKSPACE 5}'
    Send-Keys 'zebra'
    Assert-That (Test-List) "${name}: the list is back on a fresh line after Esc"
    $rect = New-Object SuggestWin+RECT
    [void][SuggestWin]::GetWindowRect($window, [ref]$rect)
    [void][SuggestWin]::MoveWindow($window, $rect.L + 24, $rect.T + 16, $rect.R - $rect.L, $rect.B - $rect.T, $true)
    Start-Sleep -Milliseconds 500
    Assert-That (-not (Test-List)) "${name}: the list closes when the window moves"
    Send-Keys '{BACKSPACE 5}'
    Send-Keys '{ENTER}'

    Send-Keys 'qqxxqq'
    Assert-That (-not (Test-List)) "${name}: no list without a match"
    Send-Keys '{BACKSPACE 6}'

    Send-Keys $shell.Pick
    Send-Keys '{DOWN}'
    Save-Shot $window "suggest-$name-pick"
    Send-Keys '{ENTER}'
    Start-Sleep -Seconds 1
    Assert-That (Test-Path (Join-Path $marks $shell.File)) "${name}: Enter runs the chosen command"
    Assert-That (-not (Test-List)) "${name}: the list closes when a command runs"

    # The three keys arrive together, before the list has caught up with the
    # second: Enter runs the line, not the row chosen before it changed.
    Remove-Item (Join-Path $marks $shell.File) -ErrorAction SilentlyContinue
    Send-Keys $shell.Pick
    Send-Keys '{DOWN} zz{ENTER}'
    Start-Sleep -Seconds 1
    Assert-That (-not (Test-Path (Join-Path $marks $shell.File))) "${name}: a row typed past does not run"

    Send-Keys $shell.Typed
    Send-Keys '{ENTER}'
    Start-Sleep -Seconds 1
    Assert-That (Test-Path (Join-Path $marks $shell.Own)) "${name}: Enter runs what was typed when nothing is chosen"
    Save-Shot $window "suggest-$name-after"
    Stop-Process $process -Force
    Start-Sleep -Seconds 1
}
if ($failures) { throw "$($failures.Count) check(s) failed: $($failures -join '; ')" }
