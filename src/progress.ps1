#region progress display
# The logo and the live line. src/update.rs puts this region into the updater
# script as it is, so it needs nothing from the rest of this file. ASCII only:
# Windows PowerShell 5.1 reads a file without a BOM in the old code page. The
# blocks and the bar are spaces with a background color, so any font shows them.

function New-Progress([string]$Version) {
  $ui = @{
    On = $false; Ended = $false; Logo = $true; Esc = [string][char]27; Mark = 'ok'
    Clock = [Diagnostics.Stopwatch]::StartNew(); Last = -1000.0
    # Lines from the live line up to the top of the logo.
    Up = 13; Width = 0; Height = 0
    Version = $Version; Step = ''; Detail = ''; Part = -1.0; Blocks = @()
  }
  try {
    $style = Get-Variable PSStyle -ValueOnly -ErrorAction Ignore
    $ui.Width = [Console]::WindowWidth
    $ui.Height = [Console]::WindowHeight
    $ui.On = [bool]$Host.UI.SupportsVirtualTerminal -and -not [Console]::IsOutputRedirected -and
      $ui.Width -ge 72 -and $ui.Height -ge 18 -and $env:NOTEPADDY_NO_ANIMATION -ne '1' -and
      -not $env:CI -and -not $env:TF_BUILD -and -not $env:NO_COLOR -and
      -not ($style -and $style.OutputRendering -eq 'PlainText')
  } catch { $ui.On = $false }
  if (-not $ui.On) { return $ui }

  # The East Asian code pages draw the check mark two columns wide.
  $enc = [Console]::OutputEncoding
  $mark = [string][char]0x221A
  if (($env:WT_SESSION -or (932, 936, 949, 950 -notcontains $enc.CodePage)) -and $enc.GetString($enc.GetBytes($mark)) -eq $mark) { $ui.Mark = $mark }

  $rows = '####. #### ..', '#...# #... ##', '#...# #... ##', '####. ###. ..', '#.#.. #... ##', '#..#. #... ##', '#...# #### ..'
  $ui.Blocks = @(for ($r = 0; $r -lt 7; $r++) {
    for ($c = 0; $c -lt 13; $c++) {
      if ($rows[$r][$c] -ne '#') { continue }
      # The bottom rows fall first, the colon last.
      $at = (6 - $r) * 105 + (($c * 7 + $r * 3) % 5) * 28
      if ($c -ge 11) { $at += 120 }
      @{ Row = $r + 1; Col = $c + 2; At = $at; Colon = $c -ge 11 }
    }
  })
  $Host.UI.Write("$($ui.Esc)[?25l" + ("`r`n" * 14))
  return $ui
}

# "r;g;b" between two colors.
function Get-MixedColor([double]$Part, [int[]]$From, [int[]]$To) {
  '{0};{1};{2}' -f [int]($From[0] + ($To[0] - $From[0]) * $Part), [int]($From[1] + ($To[1] - $From[1]) * $Part), [int]($From[2] + ($To[2] - $From[2]) * $Part)
}

# The logo and the two lines below it, $Ms after the start (complete at 1500).
function Get-LogoText($Ui, [double]$Ms) {
  $e = $Ui.Esc
  $flash = if ($Ms -gt 1180 -and $Ms -lt 1500) { [Math]::Sin(($Ms - 1180) / 320 * [Math]::PI) } else { 0 }
  $light = 236, 242, 250
  $blue = 56, 176, 255
  $cells = @{}
  foreach ($b in $Ui.Blocks) {
    $t = [Math]::Min(1.0, ($Ms - $b.At) / 380)
    if ($t -lt 0) { continue }
    $own = if ($b.Colon) { $blue } else { $light }
    $row = [int][Math]::Floor($b.Row * $t * $t)
    $cells[$row * 17 + $b.Col] = if ($t -lt 1) { Get-MixedColor $t $blue $own } else { Get-MixedColor $flash $own (255, 255, 255) }
  }
  $out = New-Object Text.StringBuilder
  [void]$out.Append("$e[$($Ui.Up)A")
  for ($r = 0; $r -lt 9; $r++) {
    $tile = Get-MixedColor (0.6 * $flash) (48 - 3 * $r), (70 - 4 * $r), (106 - 6 * $r) (120, 165, 220)
    $last = ''
    [void]$out.Append("`r  ")
    for ($c = 0; $c -lt 17; $c++) {
      $color = $cells[$r * 17 + $c]
      if (-not $color) { $color = $tile }
      if (($r -eq 0 -or $r -eq 8) -and ($c -eq 0 -or $c -eq 16)) { $color = 'none' }
      if ($color -ne $last) {
        [void]$out.Append($(if ($color -eq 'none') { "$e[0m" } else { "$e[48;2;${color}m" }))
        $last = $color
      }
      [void]$out.Append('  ')
    }
    [void]$out.Append("$e[0m$e[K$e[1B")
  }
  $ver = if ($Ui.Version) { " v$($Ui.Version)" } else { '' }
  [void]$out.Append("$e[1B`r  $e[1mNotepaddy$e[0m$ver$e[K$e[1B`r  $e[90mThe classic Notepad with the Windows 11 look.$e[0m$e[K$e[1B")
  [void]$out.Append("$e[$($Ui.Up - 12)B`r")
  return $out.ToString()
}

# Draw the next frame. It returns at once when the last one is under 30 ms old.
function Update-Progress($Ui) {
  if (-not $Ui.On) { return }
  $ms = $Ui.Clock.Elapsed.TotalMilliseconds
  if ($ms - $Ui.Last -lt 30) { return }
  $Ui.Last = $ms
  $e = $Ui.Esc
  $out = New-Object Text.StringBuilder
  if ($Ui.Logo) {
    [void]$out.Append((Get-LogoText $Ui $ms))
    if ($ms -ge 1500) { $Ui.Logo = $false }
  }
  if ($Ui.Step) {
    [void]$out.Append("`r  ")
    $cells = 24
    for ($i = 0; $i -lt $cells; $i++) {
      if ($Ui.Part -ge 0) {
        $on = $i -lt [int]($Ui.Part * $cells)
        $glow = 0.5 + 0.5 * [Math]::Sin($ms / 160 - $i * 0.45)
      } else {
        # No amount known: a comet runs through the bar.
        $behind = ($ms / 40) % ($cells + 9) - $i
        $on = $behind -ge 0 -and $behind -lt 9
        $glow = 1 - $behind / 9
      }
      $color = if ($on) { Get-MixedColor $glow (38, 100, 190) (90, 205, 255) } else { '62;74;94' }
      [void]$out.Append("$e[48;2;${color}m ")
    }
    $text = "$($Ui.Step)  $($Ui.Detail)"
    $room = $Ui.Width - 32
    if ($text.Length -gt $room) { $text = $text.Substring(0, $room) }
    [void]$out.Append("$e[0m  $text$e[K")
  }
  $Host.UI.Write($out.ToString())
}

# The step in progress becomes a line with a check mark.
function Complete-Step($Ui) {
  if (-not $Ui.On -or -not $Ui.Step) { return }
  $e = $Ui.Esc
  if ($Ui.Logo -and $Ui.Up + 2 -ge $Ui.Height) {
    # Its top leaves the window: complete it now.
    $Host.UI.Write((Get-LogoText $Ui 1500))
    $Ui.Logo = $false
  }
  $Host.UI.Write("`r  $e[92m$($Ui.Mark)$e[0m $($Ui.Step)  $e[90m$($Ui.Detail)$e[0m$e[K`r`n")
  $Ui.Up++
  $Ui.Step = ''
}

# Start a step. Without the animation: print the line $Plain instead.
function Set-Step($Ui, [string]$Step, [string]$Plain, [string]$Color = 'Cyan') {
  if (-not $Ui.On) {
    if ($Plain) { Write-Host "[Notepaddy] $Plain" -ForegroundColor $Color }
    return
  }
  if ($Ui.Step -eq $Step) { return }
  Complete-Step $Ui
  $Ui.Step = $Step
  $Ui.Detail = ''
  $Ui.Part = -1.0
  $Ui.Last = -1000.0
  Update-Progress $Ui
}

# The end: complete the logo and the last step, or show $Failure in red.
function Stop-Progress($Ui, [string]$Failure) {
  if (-not $Ui.On -or $Ui.Ended) { return }
  $e = $Ui.Esc
  if ($Ui.Logo) {
    $Host.UI.Write((Get-LogoText $Ui 1500))
    $Ui.Logo = $false
  }
  if ($Failure) {
    $what = if ($Ui.Step) { "$($Ui.Step): " } else { '' }
    $Host.UI.Write("`r$e[K  $e[91mx $what$Failure$e[0m`r`n")
  } else {
    Complete-Step $Ui
  }
  $Ui.Step = ''
  $Host.UI.Write("$e[?25h")
  $Ui.Ended = $true
}

# For a finally block, also after Ctrl+C: no half bar, and the cursor is back.
function Restore-Console($Ui) {
  if (-not $Ui.On -or $Ui.Ended) { return }
  $Ui.Ended = $true
  [Console]::Write("`r$($Ui.Esc)[K$($Ui.Esc)[0m$($Ui.Esc)[?25h")
  try { [Console]::CursorVisible = $true } catch {}
}

function Set-Amount($Ui, [double]$Done, [double]$Total) {
  if ($Total -gt 0) {
    $Ui.Part = $Done / $Total
    $Ui.Detail = '{0:N1} of {1:N1} MB, {2:N0}%' -f ($Done / 1MB), ($Total / 1MB), (100 * $Done / $Total)
  } else {
    $Ui.Detail = '{0:N1} MB' -f ($Done / 1MB)
  }
}

# Wait for a .NET task and draw. The work runs beside this loop, so a frame
# never delays it. $File: a stream that the task fills, for the amount.
function Wait-Work($Ui, $Task, $Request, $File, [double]$Total) {
  $quiet = [Diagnostics.Stopwatch]::StartNew()
  $done = 0
  while (-not $Task.IsCompleted) {
    if ($File -and $File.Position -ne $done) {
      $done = $File.Position
      $quiet.Restart()
      Set-Amount $Ui $done $Total
    }
    if ($quiet.Elapsed.TotalSeconds -gt 100) {
      $Request.Abort()
      throw 'The server did not answer for 100 seconds.'
    }
    Update-Progress $Ui
    try { [void]$Task.Wait(20) } catch {} # a failed task: below
  }
  if ($Task.IsFaulted) { throw $Task.Exception.InnerException }
  if ($Task.IsCanceled) { throw 'The connection was cancelled.' }
}

function Save-Download($Ui, [string]$Url, [string]$Path, [switch]$ShowAmount) {
  $request = [Net.WebRequest]::Create($Url)
  $request.UserAgent = 'Notepaddy-Installer/1.0'
  $response = $null
  $file = $null
  try {
    $task = $request.GetResponseAsync()
    Wait-Work $Ui $task $request
    $response = $task.Result
    $file = [IO.File]::Create($Path)
    $copy = $response.GetResponseStream().CopyToAsync($file, 81920)
    if ($ShowAmount) {
      Wait-Work $Ui $copy $request $file $response.ContentLength
      $Ui.Detail = '{0:N1} MB' -f ($file.Position / 1MB)
    } else {
      Wait-Work $Ui $copy $request
    }
  } finally {
    if ($file) { $file.Dispose() }
    if ($response) { $response.Dispose() }
  }
}

# Run a setup exe and draw until it ends. Returns its exit code.
function Invoke-Setup($Ui, [hashtable]$Start) {
  $process = Start-Process @Start -PassThru
  $null = $process.Handle # without it, ExitCode stays empty in 5.1
  try {
    while (-not $process.WaitForExit(20)) { Update-Progress $Ui }
  } finally {
    # After Ctrl+C Setup runs on: let it finish, and then its temp folder can go.
    if (-not $process.HasExited) { [void]$process.WaitForExit(15000) }
  }
  return $process.ExitCode
}
#endregion progress display
