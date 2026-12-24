$ErrorActionPreference = 'Continue'
$root = $env:GITHUB_WORKSPACE
$exe = Join-Path $root 'Notepaddy.exe'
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
Say "other processes of the app: $(@(Get-Process Notepaddy -ErrorAction SilentlyContinue).Count)"
Say (@(Compare-Object $before (Shot) | % { "$($_.SideIndicator) $($_.InputObject)" }) -join "`n")

# The project's own UI scripts, adjusted for the new names.
$ui = Join-Path $root 'tests\ui'
Get-ChildItem $ui -Filter *.ps1 | % {
  $t = Get-Content $_.FullName -Raw
  if ($_.Name -notin 'notepad_fork.ps1', 'verify.ps1') { Set-Content $_.FullName ($t -replace 'fAutosave', 'fKeepTabs' -replace "'RENotepadDialog' 'RENotepad'", "'RENotepadDialog' 'Notepaddy'" -replace ' - RENotepad', ' - Notepaddy') -Encoding utf8BOM }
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
  Get-Process Notepaddy -ErrorAction SilentlyContinue | Stop-Process -Force
}

Say '== Installer'
Remove-Item HKCU:\Software\RENotepad -Recurse -Force -ErrorAction SilentlyContinue
$q = Start-Process (Join-Path $root 'Notepaddy-setup.exe') -ArgumentList '/VERYSILENT' -PassThru
if (-not $q.WaitForExit(120000)) { $q.Kill($true); Say 'setup TIMED OUT' }
Say "setup exit $($q.ExitCode)"
$installed = "$env:LOCALAPPDATA\Programs\Notepaddy\Notepaddy.exe"
Say "installed exe: $(Test-Path $installed)"
$lnk = "$env:APPDATA\Microsoft\Windows\Start Menu\Programs\Notepaddy.lnk"
Say "start menu shortcut: $(Test-Path $lnk)"
if (Test-Path $lnk) { $s = (New-Object -ComObject WScript.Shell).CreateShortcut($lnk); Say "target $($s.TargetPath) icon $($s.IconLocation)" }
$c = 'HKCU:\Software\Classes'
Say "edit with: $((Get-ItemProperty -LiteralPath "$c\*\shell\RENotepad" -ErrorAction SilentlyContinue).'(default)')"
Say "open with entry: $((Get-ItemProperty "$c\Applications\Notepaddy.exe" -ErrorAction SilentlyContinue).FriendlyAppName)"
Say "txt open-with progid: $((Get-Item "$c\.txt\OpenWithProgids" -ErrorAction SilentlyContinue).Property -join ',')"
Say "registered app: $((Get-ItemProperty HKCU:\Software\RegisteredApplications -ErrorAction SilentlyContinue).RENotepad)"
$q = Start-Process $installed -ArgumentList '/Uninstall', '/VERYSILENT' -PassThru
$q.WaitForExit(120000) | Out-Null
Say "uninstall exit $($q.ExitCode), shortcut left: $(Test-Path $lnk)"
