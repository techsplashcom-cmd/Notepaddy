param([string]$Exe)
. "$PSScriptRoot\lib.ps1"
. "$PSScriptRoot\viewer_lib.ps1"
$script:failed = $false
Remove-Item $TestKey -Recurse -Force -ErrorAction SilentlyContinue
Remove-Item $SessionRoot -Recurse -Force -ErrorAction SilentlyContinue
function Msg($h, $m, $w = 0, $l = 0) { [int64][Q]::SendMessageW($h, $m, [IntPtr]$w, [IntPtr]$l) }
function Hook($what, $arg = 0) { Msg $m 0x804A $what $arg }
try {
  New-Item $Dir -ItemType Directory -Force | Out-Null
  $md = Join-Path $Dir 'sync.md'
  $text = "# Title`r`n`r`nSome **bold** words and a [link](http://example.com/page) here.`r`n`r`n| Id | Configuration | Notes |`r`n| --- | --- | --- |`r`n| 1 | Authentication | a very long description with many short words that wrap over several lines in a narrow preview without trouble |`r`n`r`nThe last paragraph mentions giraffes.`r`n"
  [IO.File]::WriteAllText($md, $text)
  $script:p = Start-Process $Exe -ArgumentList "`"$md`"" -WindowStyle Hidden -PassThru
  $m = Wait-Top $p.Id 'Notepaddy' ([NullString]::Value); Start-Sleep 1; Show-Ghost $m 1300 700
  Cmd $m 80; Start-Sleep 2
  $e = [Q]::VisibleEdit($m)
  $view = [IntPtr](Hook 7)
  Check 'the live preview is open' ($view.ToInt64() -gt 0) $true
  foreach ($word in 'bold', 'link', 'Authentication', 'giraffes') {
    $at = (Text $e).IndexOf($word) + 2
    Msg $e 0xB1 $at $at | Out-Null; Start-Sleep -Milliseconds 500
    $cp = Hook 4
    Check "the preview marks the caret in '$word'" ($cp -ge 0) $true
    Check "the mark is on the same place as the caret in '$word'" (Hook 5 $cp) $at
    Msg $e 0xB1 0 0 | Out-Null; Start-Sleep -Milliseconds 300
    $xy = Hook 6 $cp
    $point = ((($xy -shr 16) -band 0xFFFF) + 4) * 65536 + ($xy -band 0xFFFF) + 1
    [Q]::PostMessageW($view, 0x203, [IntPtr]1, [IntPtr]$point) | Out-Null
    [Q]::PostMessageW($view, 0x202, [IntPtr]0, [IntPtr]$point) | Out-Null
    Start-Sleep -Milliseconds 600
    $got = Sel $e
    $note = if ($got -eq "$at-$at") { '' } else { $dump = -join (20..80 | % { $c = Hook 9 $_; if ($c -lt 0) { '' } elseif ($c -ge 32 -and $c -lt 127) { [string][char]$c } else { '<{0:X}>' -f $c } }); " (mark $cp, point $xy, hit $(Hook 8 $point), hit gives $(Hook 5 (Hook 8 $point))) text20=[$dump]" }
    Check "double-click on '$word' moves the caret there$note" $got "$at-$at"
  }
  Snap $m (Join-Path $env:GITHUB_WORKSPACE 'preview.png')
} finally { Get-Process -Id $p.Id -ErrorAction SilentlyContinue | Stop-Process -Force }
if ($script:failed) { exit 1 }
