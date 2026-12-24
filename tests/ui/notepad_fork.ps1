param([string]$Exe)
. "$PSScriptRoot\lib.ps1"
. "$PSScriptRoot\viewer_lib.ps1"
$script:failed = $false
Remove-Item $TestKey -Recurse -Force -ErrorAction SilentlyContinue   # default settings
Remove-Item $SessionRoot -Recurse -Force -ErrorAction SilentlyContinue
Add-Type -Name N -Namespace F -MemberDefinition @'
[DllImport("user32.dll")] public static extern IntPtr SendMessageTimeoutW(IntPtr h, uint m, IntPtr w, IntPtr l, uint f, uint t, out IntPtr r);
[DllImport("user32.dll", EntryPoint="GetClassLongPtrW")] public static extern IntPtr ClassLong(IntPtr h, int i);
'@
function Msg($h, $m, $w = 0, $l = 0) { [int64][Q]::SendMessageW($h, $m, [IntPtr]$w, [IntPtr]$l) }
function Tabs($m) { Msg $m 0x8047 3 }
function Ed($m, $i) { [IntPtr](Msg $m 0x8047 4 $i) }
function Quit($m) { [Q]::PostMessageW($m, 0x10, [IntPtr]0, [IntPtr]0) | Out-Null; $script:p.WaitForExit(8000) }
try {
  New-Item $Dir -ItemType Directory -Force | Out-Null
  $a = Join-Path $Dir 'a.txt'; $b = Join-Path $Dir 'b.txt'
  [IO.File]::WriteAllText($a, ((1..300 | % { "line number $_" }) -join "`r`n")); [IO.File]::WriteAllText($b, 'bee')
  $v = (Get-Item $Exe).VersionInfo
  Check 'file description' $v.FileDescription 'Notepaddy'
  Check 'product name' $v.ProductName 'Notepaddy'
  $script:p = Start-Process $Exe -ArgumentList "`"$a`" `"$b`"" -WindowStyle Hidden -PassThru
  $m = Wait-Top $p.Id 'RENotepad' ([NullString]::Value); Start-Sleep 1; Show-Ghost $m
  Check 'the window has an icon' ([F.N]::ClassLong($m, -14) -ne [IntPtr]::Zero) $true
  Type-Text (Ed $m 1) 'edited '
  Cmd $m 1; Type-Text ([Q]::VisibleEdit($m)) 'never saved anywhere'
  [Q]::SendMessageW($m, 0x111, [IntPtr]12, [IntPtr]0) | Out-Null; Start-Sleep -Milliseconds 500
  $e = [Q]::VisibleEdit($m); Check 'next tab goes to a.txt' ((Title $m) -like '*a.txt*') $true
  Msg $e 0xB6 0 120 | Out-Null; Msg $e 0xB1 2000 2005 | Out-Null
  $top = Msg $e 0xCE; $sel = Sel $e
  Check 'title ends in Notepaddy' ((Title $m) -like '* - Notepaddy') $true
  Snap $m (Join-Path $env:GITHUB_WORKSPACE 'screenshot.png')
  Check 'closing the app asks nothing and exits' (Quit $m) $true; Close-App
  Check 'b.txt on disk is unchanged' ([IO.File]::ReadAllText($b)) 'bee'

  $m = Open $null; Start-Sleep 1; Show-Ghost $m
  Check 'all three tabs come back' (Tabs $m) 3
  Check 'the edited file keeps its edit' (Text (Ed $m 1)) 'edited bee'
  Check 'the edited file is still marked unsaved' (Msg (Ed $m 1) 0xB8) 1
  Check 'the never-saved tab comes back' (Text (Ed $m 2)) 'never saved anywhere'
  $e = [Q]::VisibleEdit($m)
  Check 'the active tab is the same' ((Title $m) -like '*a.txt*') $true
  Check 'the selection is the same' (Sel $e) $sel
  Check 'the scroll position is the same' (Msg $e 0xCE) $top

  [Q]::PostMessageW($m, 0x8047, [IntPtr]1, [IntPtr]2) | Out-Null
  $d = Dialog 30; Check 'closing one unsaved tab asks' ($d -ne [IntPtr]::Zero) $true; Answer $d 2
  Check 'Cancel keeps the tab' (Tabs $m) 3

  $r = [IntPtr]::Zero
  $ok = [F.N]::SendMessageTimeoutW($m, 0x11, [IntPtr]0, [IntPtr]0, 2, 8000, [ref]$r)
  Check 'sign-out or restart is not blocked' "$($ok -ne [IntPtr]::Zero) $($r -ne [IntPtr]::Zero)" 'True True'

  Type-Text (Ed $m 2) ' and more'; Start-Sleep 5
  Close-App   # kill it, as a crash or power cut would
  $m = Open $null; Start-Sleep 1
  Check 'after a forced kill the tabs are back' (Tabs $m) 3
  Check 'text typed before the kill is back' ((Text (Ed $m 2)) -like '*and more*') $true
  # An empty new tab has nothing to save: type, delete it all, close.
  Cmd $m 1; $e = [Q]::VisibleEdit($m); Type-Text $e 'abc'
  Msg $e 0xB1 0 -1 | Out-Null; Msg $e 0x102 8 | Out-Null; Start-Sleep -Milliseconds 500
  Check 'the new tab is empty' (Text $e) ''
  $n = Tabs $m
  [Q]::PostMessageW($m, 0x8047, [IntPtr]1, [IntPtr]($n - 1)) | Out-Null
  Check 'closing an emptied new tab asks nothing' ((Dialog 10) -eq [IntPtr]::Zero) $true
  Check 'and the tab is gone' (Tabs $m) ($n - 1)
} finally { Clean-Up }
if ($script:failed) { exit 1 }
