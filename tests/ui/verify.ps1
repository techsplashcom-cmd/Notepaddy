$ErrorActionPreference = 'Continue'
$root = $env:GITHUB_WORKSPACE
$exe = Join-Path $root 'Notepaddy.exe'
$out = Join-Path $root 'report.txt'
function Say($s) { $s | Tee-Object -FilePath $out -Append }

Say '== Icon'
$ico = [IO.File]::ReadAllBytes("$root\assets\Notepaddy.ico")
$bytes = [Text.Encoding]::Latin1.GetString([IO.File]::ReadAllBytes($exe))
$n = [BitConverter]::ToUInt16($ico, 4); $found = 0
for ($i = 0; $i -lt $n; $i++) {
  $len = [BitConverter]::ToInt32($ico, 6 + 16 * $i + 8); $at = [BitConverter]::ToInt32($ico, 6 + 16 * $i + 12)
  if ($bytes.Contains([Text.Encoding]::Latin1.GetString($ico, $at, $len))) { $found++ }
}
Say "icon images found unchanged in the exe: $found of $n"

Say '== Names and links in the exe'
$raw = [IO.File]::ReadAllBytes($exe)
$texts = @($bytes, [Text.Encoding]::Unicode.GetString($raw), [Text.Encoding]::Unicode.GetString($raw, 1, $raw.Length - 1))
foreach ($w in 'Nikko', 'Gonzales', 'github.com') {
  $hits = @($texts | % { [regex]::Matches($_, "[ -~]{0,30}$([regex]::Escape($w))[ -~]{0,30}", 'IgnoreCase').Value } | ? { $_ })
  Say "$w : $($hits.Count)"
  $hits | Select-Object -Unique -First 5 | % { Say "  $_" }
}

$ui = Join-Path $root 'tests\ui'
foreach ($t in 'preview_sync', 'notepad_fork', 'word_keys', 'session_draft', 'session_split', 'reopen_tab', 'save_guard', 'editing', 'smoke') {
  Say "== $t"
  $log = Join-Path $root "$t.log"
  $q = Start-Process pwsh -ArgumentList '-NoProfile', '-File', (Join-Path $ui "$t.ps1"), '-Exe', $exe -PassThru -RedirectStandardOutput $log -RedirectStandardError "$log.err"
  if (-not $q.WaitForExit(240000)) { $q.Kill($true); Say 'TIMED OUT' }
  $lines = @(Get-Content $log -ErrorAction SilentlyContinue)
  Say "passed $(@($lines -match '^PASS').Count), failed $(@($lines -match '^FAIL').Count), exit $($q.ExitCode)"
  $lines -match '^FAIL' | Select-Object -First 15 | % { Say $_ }
  Get-Content "$log.err" -ErrorAction SilentlyContinue | Select-Object -First 10 | % { Say $_ }
  Get-Process Notepaddy -ErrorAction SilentlyContinue | Stop-Process -Force
}

Say '== Installer'
Remove-Item HKCU:\Software\Notepaddy -Recurse -Force -ErrorAction SilentlyContinue
$q = Start-Process (Join-Path $root 'Notepaddy-setup.exe') -ArgumentList '/VERYSILENT' -PassThru
if (-not $q.WaitForExit(120000)) { $q.Kill($true); Say 'setup TIMED OUT' }
Say "setup exit $($q.ExitCode)"
$installed = "$env:LOCALAPPDATA\Programs\Notepaddy\Notepaddy.exe"
$lnk = "$env:APPDATA\Microsoft\Windows\Start Menu\Programs\Notepaddy.lnk"
Say "installed exe: $(Test-Path $installed), start menu shortcut: $(Test-Path $lnk)"
Start-Sleep 15
Say "listed in Start apps: $(@(Get-StartApps | ? Name -eq 'Notepaddy').Count)"
$c = 'HKCU:\Software\Classes'
Say "edit with: $((Get-ItemProperty -LiteralPath "$c\*\shell\Notepaddy" -ErrorAction SilentlyContinue).'(default)')"
Say "open with entry: $((Get-ItemProperty "$c\Applications\Notepaddy.exe" -ErrorAction SilentlyContinue).FriendlyAppName)"
Say "txt file icon: $((Get-ItemProperty "$c\Notepaddy.txt\DefaultIcon" -ErrorAction SilentlyContinue).'(default)')"
$q = Start-Process $installed -ArgumentList '/Uninstall', '/VERYSILENT' -PassThru
$q.WaitForExit(120000) | Out-Null
Say "uninstall exit $($q.ExitCode), shortcut left: $(Test-Path $lnk)"
