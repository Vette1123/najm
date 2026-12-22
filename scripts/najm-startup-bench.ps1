#requires -Version 7.0
<#
Compares the cold start of two or more Najm builds, or configs, on a private desktop.
Each build is copied to a portable scratch directory; launches are interleaved (A B A B), so a
busy moment on the PC slows every variant alike. The number is the app's own render trace,
process start to first swap. Nothing is shown, no real config or history is read.

  pwsh -NoProfile -File scripts/najm-startup-bench.ps1 -Bin <dir A>,<dir B> [-Config <file>] [-Runs 9]

Limits: a private desktop is not composed by DWM, so compare the variants with each other, not
with a visible run.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)] [string[]] $Bin,
    [string[]] $Config = @(''),
    [ValidateRange(3, 50)] [int] $Runs = 9,
    [string] $Scratch = (Join-Path ([IO.Path]::GetTempPath()) "najm-startup-$PID"),
    [switch] $KeepTrace
)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '..\test\windows\interactive-win11-hidden-desktop-lib.ps1')
$cmd = Join-Path $env:SystemRoot 'System32\cmd.exe'
[void](New-Item -ItemType Directory -Path $Scratch)
$variants = foreach ($b in $Bin) {
    foreach ($cfg in $Config) {
        $n = @($variants).Count
        $dir = Join-Path $Scratch "v$([guid]::NewGuid().ToString('N').Substring(0, 6))"
        Copy-Item -LiteralPath $b -Destination $dir -Recurse
        [void](New-Item -ItemType File -Path (Join-Path $dir 'noctty.portable') -Force)
        [void](New-Item -ItemType Directory -Path (Join-Path $dir 'lad'))
        [pscustomobject]@{ Name = "$(Split-Path -Leaf (Split-Path -Parent (Split-Path -Parent $b)))/$(if ($cfg) { Split-Path -Leaf $cfg } else { 'default' })"
            Dir = $dir; Config = $cfg; Samples = [Collections.Generic.List[double]]::new() }
    }
}
$name = "najm-startup-$PID"
$desktop = [HiddenDesktopNative]::CreateDesktopW($name, [IntPtr]::Zero, [IntPtr]::Zero, 0, 0x1FF, [IntPtr]::Zero)
if ($desktop -eq [IntPtr]::Zero) { throw 'CreateDesktopW failed.' }
try {
    # Launch 0 of every variant fills the font cache and is not counted.
    foreach ($i in 0..$Runs) {
        foreach ($v in $variants) {
            $trace = Join-Path $v.Dir "trace-$i.json"
            $exe = Join-Path $v.Dir 'najm.exe'
            $arguments = "`"$exe`" --window-save-state=never --single-instance=false --auto-update=off"
            if ($v.Config) { $arguments += " --config-default-files=false `"--config-file=$($v.Config)`"" }
            $arguments += " `"--command=direct:$cmd /D`""
            $p = Start-Hidden $exe $arguments $v.Dir "WinSta0\$name" -EnvironmentOverrides @{
                NOCTTY_RENDER_TRACE_FILE = $trace; LOCALAPPDATA = (Join-Path $v.Dir 'lad') }
            $started = $p.StartTime
            try {
                $deadline = [DateTime]::UtcNow.AddSeconds(20)
                $ms = 0
                while ($ms -le 0) {
                    if ([DateTime]::UtcNow -gt $deadline) { throw "$($v.Name) launch ${i}: no first frame in 20 s." }
                    Start-Sleep -Milliseconds 40
                    try { $ms = [double](Get-Content -Raw -LiteralPath $trace | ConvertFrom-Json).process_start_to_first_swap_ms } catch { $ms = 0 }
                }
                if ($i -gt 0) { $v.Samples.Add($ms) }
            }
            finally { Stop-Owned $p $exe $started }
        }
    }
}
finally { [void][HiddenDesktopNative]::CloseDesktop($desktop) }
foreach ($v in $variants) {
    $s = @($v.Samples | Sort-Object)
    '{0,-34} median {1,6:n0} ms   min {2,5:n0}   max {3,5:n0}   n={4}' -f $v.Name, $s[[int][math]::Floor($s.Count / 2)], $s[0], $s[-1], $s.Count
}
if ($KeepTrace) { "traces: $Scratch" } else { Remove-Item -LiteralPath $Scratch -Recurse -Force }
