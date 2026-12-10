# PR 17533 e2e on a Windows controller. The peer is a `--server` of the same build on the same runner,
# reached by direct IP access under two host names, so the two connections are two different peers.
param([string]$Exe, [string]$Out, [string]$Variant)
$ErrorActionPreference = 'Stop'
New-Item -ItemType Directory -Force $Out | Out-Null

Add-Type -AssemblyName System.Windows.Forms, System.Drawing
Add-Type @"
using System; using System.Text; using System.Collections.Generic; using System.Runtime.InteropServices;
public static class W {
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
  public delegate bool EnumProc(IntPtr h, IntPtr p);
  [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc f, IntPtr p);
  [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern int GetWindowText(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
  public static List<string> Windows(uint pid) {
    var l = new List<string>();
    EnumWindows((h, p) => {
      uint wp; GetWindowThreadProcessId(h, out wp);
      if (wp == pid && IsWindowVisible(h)) {
        var sb = new StringBuilder(256); GetWindowText(h, sb, 256);
        RECT r; GetWindowRect(h, out r);
        l.Add(String.Format("[{0}] at {1},{2} size {3}x{4}", sb, r.Left, r.Top, r.Right - r.Left, r.Bottom - r.Top));
      }
      return true;
    }, IntPtr.Zero);
    return l;
  }
}
"@
[W]::SetProcessDPIAware() | Out-Null

function Log($m) { $t = (Get-Date).ToUniversalTime().ToString('HH:mm:ss.fff'); $l = "$t $m"; Write-Host $l; Add-Content "$Out\timeline.txt" $l }
function Shot($name) {
  $b = [Windows.Forms.Screen]::PrimaryScreen.Bounds
  $bmp = New-Object Drawing.Bitmap $b.Width, $b.Height
  $g = [Drawing.Graphics]::FromImage($bmp); $g.CopyFromScreen($b.Location, [Drawing.Point]::Empty, $b.Size)
  $bmp.Save("$Out\$name.png"); $g.Dispose(); $bmp.Dispose()
}
function WriteLf($path, $text) { [IO.File]::WriteAllText($path, $text.Replace("`r`n", "`n")) }

$cfg = "$env:APPDATA\RustDesk\config"
function Rec($label) {
  Log "-- records ($label)"
  foreach ($l in @(Select-String -Path "$cfg\RustDesk_local.toml" -Pattern 'wm_RemoteDesktop' -ErrorAction SilentlyContinue)) { Log "   global: $($l.Line.Trim())" }
  foreach ($f in @(Get-ChildItem "$cfg\peers" -Filter *.toml -ErrorAction SilentlyContinue)) {
    $id = $f.BaseName
    if ($id.StartsWith('base64_')) { $id = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($id.Substring(7))) }
    $m = @(Select-String -Path $f.FullName -Pattern 'wm_RemoteDesktop')
    if ($m.Count -eq 0) { Log "   peer ${id}: (no wm_RemoteDesktop)" }
    foreach ($l in $m) { Log "   peer ${id}: $($l.Line.Trim())" }
  }
}
function UiProcs() { @(Get-CimInstance Win32_Process -Filter "Name='rustdesk.exe'" | Where-Object { $_.CommandLine -notmatch '--server|--cm' }) }
function Wins($label) {
  Log "-- visible windows of the controller ($label)"
  foreach ($p in UiProcs) { foreach ($w in [W]::Windows([uint32]$p.ProcessId)) { Log "   pid $($p.ProcessId): $w" } }
}
function Connect($addr) {
  Log "== connect $addr"
  Start-Process $Exe -ArgumentList '--connect', $addr, '--password', $pw | Out-Null
}
function KillUi() {
  foreach ($p in UiProcs) { Stop-Process -Id $p.ProcessId -Force -ErrorAction SilentlyContinue }
  Start-Sleep -Seconds 3
  Log "== killed the controller"
}

Log "variant: $Variant"
$pw = -join ((48..57) + (97..122) | Get-Random -Count 14 | ForEach-Object { [char]$_ })
Write-Host "::add-mask::$pw"
Remove-Item -Recurse -Force "$env:APPDATA\RustDesk" -ErrorAction SilentlyContinue
New-Item -ItemType Directory -Force $cfg | Out-Null
WriteLf "$cfg\RustDesk.toml" "password = '$pw'`n"
WriteLf "$cfg\RustDesk2.toml" "[options]`ncustom-rendezvous-server = '127.0.0.1:1'`nenable-lan-discovery = 'N'`ndirect-server = 'Y'`n"
# The last normal frame of a remote window, saved while it was fullscreen: 900x600 at the top-left corner.
$frame = '{"width":900.0,"height":600.0,"offsetWidth":0.0,"offsetHeight":30.0,"isMaximized":false,"isFullscreen":true}'
WriteLf "$cfg\RustDesk_local.toml" "[options]`nenable-check-update = 'N'`nenable-open-new-connections-in-tabs = 'Y'`n`n[ui_flutter]`nwm_RemoteDesktop = '$frame'`n"
Add-Content "$env:SystemRoot\System32\drivers\etc\hosts" "`n127.0.0.1 peer-a.test`n127.0.0.1 peer-b.test`n"
$s = [Windows.Forms.Screen]::PrimaryScreen
Log "screen $($s.Bounds.Width)x$($s.Bounds.Height), work area $($s.WorkingArea)"
Log "build: $((Get-Item $Exe).VersionInfo.ProductVersion)"

Start-Process $Exe -ArgumentList '--server' | Out-Null
for ($i = 0; $i -lt 60; $i++) {
  if (Get-NetTCPConnection -LocalPort 21118 -State Listen -ErrorAction SilentlyContinue) { break }
  Start-Sleep -Seconds 1
}
Log "peer listening on 21118: $([bool](Get-NetTCPConnection -LocalPort 21118 -State Listen -ErrorAction SilentlyContinue))"
Rec 'before the first session'

# Round 1: peer-a has no frame of its own, so its window opens from the global record and goes fullscreen.
Connect 'peer-a.test:21118'
Start-Sleep -Seconds 20
Wins 'round 1: peer-a'
Shot 'r1-peer-a'
Rec 'round 1: after the fullscreen save'
KillUi

# Round 2: peer-a again, restored from its own record and replayed to fullscreen. Then peer-b opens as a
# tab of that window: the tab handler leaves fullscreen and skips the restore, so the window falls back
# to the frame peer-a's record gave it.
Connect 'peer-a.test:21118'
Start-Sleep -Seconds 20
Wins 'round 2: peer-a reopened'
Shot 'r2-peer-a'
Rec 'round 2: peer-a reopened'
Connect 'peer-b.test:21118'
Start-Sleep -Seconds 15
Wins 'round 2: peer-b opened as a tab'
Shot 'r2-peer-b-tab'
Rec 'round 2: after peer-b'
KillUi

Get-CimInstance Win32_Process -Filter "Name='rustdesk.exe'" | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
Start-Sleep -Seconds 2
Copy-Item -Recurse -Force "$env:APPDATA\RustDesk\log" "$Out\rustdesk-log" -ErrorAction SilentlyContinue
Log 'done'
