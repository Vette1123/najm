# The PSReadLine list view shows every matching history entry, not 10 (Najm).
#
#   pwsh -NoProfile -File test/windows/powershell-suggestion-list.ps1
#
# Runs a real pwsh in a pseudoconsole (no window, no focus, no clipboard) with a
# scratch LOCALAPPDATA and a scratch history of 30 matching commands, types a
# prefix, and counts which of them reach the screen.
#
#   with integration.ps1    all 30 in a 45-row pane; only what fits in 24 rows,
#                           with the rest reachable by the arrow
#   without it (control)    PSReadLine's own 10; if this ever shows more, the
#                           oracle or PSReadLine changed and the test says so
#
# Limits: pwsh 7.2+ with PSReadLine 2.2.2+; it reads the text ConPTY emits, not
# the layout of the rows.
param([string]$RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path)
$ErrorActionPreference = 'Stop'

Add-Type -TypeDefinition @'
using System;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;
using Microsoft.Win32.SafeHandles;

public sealed class PtyChild : IDisposable
{
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    struct STARTUPINFOEX { public int cb; public IntPtr a, b, c; public int x, y, xs, ys, xc, yc, fill, flags; public short show, cb2; public IntPtr r2, i, o, e, attrs; }
    [StructLayout(LayoutKind.Sequential)] struct PROCESS_INFORMATION { public IntPtr process, thread; public int pid, tid; }
    [DllImport("kernel32")] static extern bool CreatePipe(out SafeFileHandle r, out SafeFileHandle w, IntPtr sa, int size);
    [DllImport("kernel32")] static extern int CreatePseudoConsole(int size, SafeFileHandle i, SafeFileHandle o, uint flags, out IntPtr pty);
    [DllImport("kernel32")] static extern void ClosePseudoConsole(IntPtr pty);
    [DllImport("kernel32")] static extern bool InitializeProcThreadAttributeList(IntPtr l, int n, int f, ref IntPtr size);
    [DllImport("kernel32")] static extern bool UpdateProcThreadAttribute(IntPtr l, uint f, IntPtr a, IntPtr v, IntPtr s, IntPtr p, IntPtr r);
    [DllImport("kernel32", CharSet = CharSet.Unicode, SetLastError = true)] static extern bool CreateProcessW(string app, StringBuilder cmd, IntPtr p, IntPtr t, bool inherit, uint flags, IntPtr env, string cwd, ref STARTUPINFOEX si, out PROCESS_INFORMATION pi);
    [DllImport("kernel32")] static extern bool TerminateProcess(IntPtr h, uint code);
    [DllImport("kernel32")] static extern bool CloseHandle(IntPtr h);

    readonly StringBuilder text = new StringBuilder();
    IntPtr pty; PROCESS_INFORMATION pi; FileStream input; long last;

    public PtyChild(string cmd, int cols, int rows)
    {
        SafeFileHandle ir, iw, or, ow;
        CreatePipe(out ir, out iw, IntPtr.Zero, 0); CreatePipe(out or, out ow, IntPtr.Zero, 0);
        int hr = CreatePseudoConsole(cols | rows << 16, ir, ow, 0, out pty);
        if (hr != 0) throw new Exception("CreatePseudoConsole 0x" + hr.ToString("x"));
        ir.Dispose(); ow.Dispose();
        IntPtr size = IntPtr.Zero;
        InitializeProcThreadAttributeList(IntPtr.Zero, 1, 0, ref size);
        var si = new STARTUPINFOEX(); si.cb = Marshal.SizeOf<STARTUPINFOEX>(); si.flags = 0x100;
        si.attrs = Marshal.AllocHGlobal(size);
        InitializeProcThreadAttributeList(si.attrs, 1, 0, ref size);
        UpdateProcThreadAttribute(si.attrs, 0, (IntPtr)0x20016, pty, (IntPtr)IntPtr.Size, IntPtr.Zero, IntPtr.Zero);
        if (!CreateProcessW(null, new StringBuilder(cmd), IntPtr.Zero, IntPtr.Zero, false, 0x80000, IntPtr.Zero, null, ref si, out pi))
            throw new Exception("CreateProcess " + Marshal.GetLastWin32Error());
        input = new FileStream(iw, FileAccess.Write);
        var output = new FileStream(or, FileAccess.Read);
        last = Environment.TickCount64;
        new Thread(() => {
            var buf = new byte[65536]; var dec = Encoding.UTF8.GetDecoder(); var chars = new char[65536];
            try { int n; while ((n = output.Read(buf, 0, buf.Length)) > 0) { int c = dec.GetChars(buf, 0, n, chars, 0); lock (text) text.Append(chars, 0, c); Interlocked.Exchange(ref last, Environment.TickCount64); } } catch { }
        }) { IsBackground = true }.Start();
    }
    public void Send(string s) { var b = Encoding.UTF8.GetBytes(s); input.Write(b, 0, b.Length); input.Flush(); }
    public string Take() { lock (text) { var s = text.ToString(); text.Clear(); return s; } }
    public string Peek() { lock (text) return text.ToString(); }
    public long QuietMs { get { return Environment.TickCount64 - Interlocked.Read(ref last); } }
    public void Dispose() { TerminateProcess(pi.process, 0); ClosePseudoConsole(pty); CloseHandle(pi.process); CloseHandle(pi.thread); }
}
'@

$scratch = Join-Path ([IO.Path]::GetTempPath()) ("najm-suggest-" + [guid]::NewGuid().ToString('n'))
$history = Join-Path $scratch 'history.txt'
$integration = Join-Path $RepoRoot 'src\shell-integration\powershell\integration.ps1'
$count = 30
$savedLocal = $env:LOCALAPPDATA

function Wait-Quiet($Child, [string]$Until, [int]$TimeoutMs = 40000) {
    $clock = [Diagnostics.Stopwatch]::StartNew()
    while ($clock.ElapsedMilliseconds -lt $TimeoutMs) {
        if (($Child.Peek() -match $Until) -and $Child.QuietMs -gt 700) { return }
        Start-Sleep -Milliseconds 50
    }
    throw "Timed out waiting for /$Until/. Last output: $($Child.Peek() -replace '\x1b', '<ESC>')"
}

function Get-Tasks([string]$Text) {
    @([regex]::Matches($Text, 'task-(\d\d)') | ForEach-Object { $_.Groups[1].Value } | Sort-Object -Unique)
}

# Types `Typed` and returns the tasks drawn, then those drawn while `Down` steps
# through the list.
function Measure-List([int]$Rows, [bool]$Integrated, [int]$Down = 0, [string]$Typed = 'zq') {
    $load = if ($Integrated) { "& { . '$integration' };" } else { '' }
    # SaveAtExit reads the scratch history and, because the child is killed,
    # never writes one. Encoded, so no quoting rule stands between this text and the child.
    $script = "Set-PSReadLineOption -HistorySavePath '$history' -HistorySaveStyle SaveAtExit -MaximumHistoryCount 30000 -PredictionSource HistoryAndPlugin -PredictionViewStyle ListView
function global:prompt { 'READY> ' }
Set-PSReadLineKeyHandler -Key DownArrow -Function NextSuggestion
$load 'ERRORS=' + `$Global:Error.Count"
    $encoded = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($script))
    $child = [PtyChild]::new("`"$((Get-Process -Id $PID).Path)`" -NoLogo -NoProfile -NoExit -EncodedCommand $encoded", 110, $Rows)
    try {
        Wait-Quiet $child 'ERRORS=\d[\s\S]*READY>'
        $startup = $child.Take()
        if ($startup -notmatch 'ERRORS=0') { throw "The integration left errors in `$Error: $startup" }
        foreach ($c in $Typed.ToCharArray()) { $child.Send([string]$c); Start-Sleep -Milliseconds 150 }
        Wait-Quiet $child 'task-'
        $drawn = Get-Tasks $child.Take()
        $seen = $drawn
        for ($i = 0; $i -lt $Down; $i++) { $child.Send("`e[B"); Start-Sleep -Milliseconds 40 }
        if ($Down) { Wait-Quiet $child 'task-'; $seen = @($drawn + (Get-Tasks $child.Take()) | Sort-Object -Unique) }
        [pscustomobject]@{ Drawn = $drawn; Seen = $seen }
    } finally { $child.Dispose() }
}

function Assert-Equal($Actual, $Expected, [string]$What) {
    if ($Actual -ne $Expected) { throw "${What}: expected $Expected, got $Actual" }
    Write-Host "ok: $What = $Actual"
}

try {
    [void](New-Item -ItemType Directory -Force $scratch)
    # Half start with the typed text and half only contain it.
    # Among 20,000 other lines: the search has PSReadLine's 20 ms to answer.
    $matching = 1..$count | ForEach-Object { $id = 'task-{0:d2}' -f $_; if ($_ % 2) { "zqrun $id" } else { "echo zq $id" } }
    $other = 1..20000 | ForEach-Object { "git commit -m 'change number $_ in the parser'" }
    [IO.File]::WriteAllLines($history, [string[]]($matching[0..14] + $other + $matching[15..($count - 1)]))
    $env:LOCALAPPDATA = $scratch

    Assert-Equal (Measure-List 45 $false).Drawn.Count 10 'stock PSReadLine, 45 rows (negative control)'
    Assert-Equal (Measure-List 45 $true).Drawn.Count $count 'with the integration, 45 rows: every match'
    if (@(Get-ChildItem (Join-Path $scratch 'najm\powershell') -Filter 'suggestions-*.dll').Count -ne 1) { throw 'Expected one compiled copy.' }

    $small = Measure-List 24 $true $count
    if ($small.Drawn.Count -le 10 -or $small.Drawn.Count -ge $count) { throw "24 rows: expected more than 10 and fewer than $count, got $($small.Drawn.Count)" }
    Write-Host "ok: 24 rows shows $($small.Drawn.Count)"
    Assert-Equal $small.Seen.Count $count '24 rows, after the arrow: every match'
} finally {
    $env:LOCALAPPDATA = $savedLocal
    Remove-Item -LiteralPath $scratch -Recurse -Force -ErrorAction SilentlyContinue
}
