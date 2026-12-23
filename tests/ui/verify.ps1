$ErrorActionPreference = 'Continue'
$root = $env:GITHUB_WORKSPACE
$exe = Join-Path $root 'Notepad.exe'
$out = Join-Path $root 'report.txt'
function Say($s) { $s | Tee-Object -FilePath $out -Append }
Say "sha256 $((Get-FileHash $exe).Hash)"

Say '== Defender scan'
$mp = "$env:ProgramFiles\Windows Defender\MpCmdRun.exe"
try { Set-MpPreference -DisableRealtimeMonitoring $false -ErrorAction Stop } catch {}
Say ((& $mp -SignatureUpdate 2>&1 | Out-String).Trim())
Say ((& $mp -Scan -ScanType 3 -File $exe -DisableRemediation 2>&1 | Out-String).Trim())
Say "scan exit code $LASTEXITCODE"

Say '== What a normal run leaves on the PC'
function Shot {
  @(Get-Service | % { "service $($_.Name)" }) + @(Get-ScheduledTask | % { "task $($_.TaskPath)$($_.TaskName)" }) +
  @(foreach ($k in 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run', 'HKLM:\Software\Microsoft\Windows\CurrentVersion\Run') { (Get-Item $k -ErrorAction SilentlyContinue).Property | % { "autostart $_" } }) +
  @(Get-ChildItem HKCU:\Software, HKCU:\Software\Classes, HKCU:\Software\Classes\Applications -ErrorAction SilentlyContinue | % { "key $($_.Name)" })
}
$before = Shot
$p = Start-Process $exe -PassThru; Start-Sleep 20
$p.CloseMainWindow() | Out-Null; $p.WaitForExit(10000) | Out-Null
Say "still running after close: $(-not $p.HasExited)"
Say "other processes of the app: $(@(Get-Process Notepad -ErrorAction SilentlyContinue).Count)"
Say (@(Compare-Object $before (Shot) | % { "$($_.SideIndicator) $($_.InputObject)" }) -join "`n")

# The project's own UI scripts, adjusted for the new names.
$ui = Join-Path $root 'tests\ui'
Get-ChildItem $ui -Filter *.ps1 | % {
  $t = Get-Content $_.FullName -Raw
  if ($_.Name -notin 'notepad_fork.ps1', 'verify.ps1') { Set-Content $_.FullName ($t -replace 'fAutosave', 'fKeepTabs' -replace "'RENotepadDialog' 'RENotepad'", "'RENotepadDialog' 'Notepad'" -replace ' - RENotepad', ' - Notepad') -Encoding utf8BOM }
}
Add-Content (Join-Path $ui 'lib.ps1') "`nNew-Item `$TestKey -Force | Out-Null; Set-ItemProperty `$TestKey fKeepTabs 0 -Type DWord"
foreach ($n in 'notepad_fork', 'word_keys', 'session_draft', 'session_split', 'reopen_tab', 'save_guard', 'editing', 'smoke') {
  Say "== $n"
  $log = Join-Path $root "$n.log"
  $q = Start-Process pwsh -ArgumentList '-NoProfile', '-File', (Join-Path $ui "$n.ps1"), '-Exe', $exe -PassThru -RedirectStandardOutput $log -RedirectStandardError "$log.err"
  if (-not $q.WaitForExit(240000)) { $q.Kill($true); Say 'TIMED OUT' }
  $lines = @(Get-Content $log -ErrorAction SilentlyContinue)
  Say "passed $(@($lines -match '^PASS').Count), failed $(@($lines -match '^FAIL').Count), exit $($q.ExitCode)"
  $lines -notmatch '^PASS' | Select-Object -First 25 | % { Say $_ }
  Get-Content "$log.err" -ErrorAction SilentlyContinue | Select-Object -First 15 | % { Say $_ }
  Get-Process Notepad -ErrorAction SilentlyContinue | Stop-Process -Force
}
