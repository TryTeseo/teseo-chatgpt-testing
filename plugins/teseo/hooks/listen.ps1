# Teseo listener (Stop), Windows twin of listen.sh: the same behaviour, read
# that file's notes. Does nothing outside a Teseo folder (.teseo/workspace).
# Untested until Part 5's Windows run.
$ErrorActionPreference = "SilentlyContinue"
$build = "24dfe1b348a1"
$site = "https://testing.tryteseo.com"
$every = 3
if ($env:TESEO_LISTEN_APP_SECONDS -match '^\d+$' -and [int]$env:TESEO_LISTEN_APP_SECONDS -gt 0) { $every = [int]$env:TESEO_LISTEN_APP_SECONDS }

# When a program started, so another one given the same number isn't taken for it.
function Born($id) {
  $p = Get-Process -Id $id
  if ($p) { return [string]$p.StartTime.ToUniversalTime().Ticks }
  return ""
}

# The watch left behind with work (listen.sh, app_watch): this same file, started
# again on its own, waits for ChatGPT to close and says goodbye.
if ($env:TESEO_WATCH_APP) {
  $app = [int]$env:TESEO_WATCH_APP
  $dir = $env:TESEO_WATCH_DIR
  $token = $env:TESEO_WATCH_TOKEN
  $missed = 0
  $stop = (Get-Date).AddHours(6)
  while ((Get-Date) -lt $stop) {
    Start-Sleep -Seconds $every
    if (-not (Test-Path -LiteralPath (Join-Path $PSScriptRoot "guard.ps1") -PathType Leaf)) { exit 0 }
    if (([string](Get-Content -LiteralPath (Join-Path $dir "turn") -Raw)).Trim() -ne $env:TESEO_WATCH_TURN) { exit 0 }
    if (([string](Get-Content -LiteralPath (Join-Path $dir "watch-token") -Raw)).Trim() -cne $token) { exit 0 }
    if ((Born $app) -eq $env:TESEO_WATCH_BORN) { $missed = 0; continue }
    $missed++
    if ($missed -lt 2) { continue }
    for ($i = 0; $i -lt 6; $i++) {
      $status = 0
      try {
        $r = Invoke-WebRequest -Uri "$($site.TrimEnd("/"))/api/outreach/watch" -UseBasicParsing -TimeoutSec 10 -Headers @{
          "Authorization"  = "Bearer $token"
          "X-Teseo-Plugin" = $build
          "X-Teseo-OS"     = "windows"
          "X-Teseo-Bye"    = "app closed"
        }
        $status = [int]$r.StatusCode
      } catch {
        if ($_.Exception.Response) { $status = [int]$_.Exception.Response.StatusCode }
      }
      if ($status -eq 200 -or $status -eq 401) { exit 0 }
      Start-Sleep -Seconds $every
    }
    exit 0
  }
  exit 0
}

$raw = [Console]::In.ReadToEnd()
$hook = $null
try { $hook = $raw | ConvertFrom-Json } catch {}
if (-not $hook) { exit 0 }
$dir = [string]$hook.cwd
if (-not $dir) { $dir = (Get-Location).Path }
# Whether an update has removed the plugin this belongs to.
$guard = Join-Path $PSScriptRoot "guard.ps1"
function Gone { return -not (Test-Path -LiteralPath $guard -PathType Leaf) }

$t = Join-Path $dir ".teseo"
$tokenFile = Join-Path $t "watch-token"
$sessionFile = Join-Path $t "session"
$seenFile = Join-Path $t "seen-key"
if (-not (Test-Path -LiteralPath (Join-Path $t "workspace") -PathType Leaf)) { exit 0 }
if (-not (Test-Path -LiteralPath $tokenFile -PathType Leaf)) { exit 0 }
$sid = [string]$hook.session_id
if (-not $sid) { exit 0 }

function ReadText($p) { $v = Get-Content -LiteralPath $p -Raw; if ($v) { $v.Trim() } else { "" } }

# This plugin's own site only: the workspace file is a marker, never an address
# to call. A folder of another site's is left alone.
$site = $site.TrimEnd("/")
$w = (ReadText (Join-Path $t "workspace")).TrimEnd("/")
if ($w -and $w -cne $site) { exit 0 }

# The first turn end after a new token claims the session.
if (-not (Test-Path -LiteralPath $sessionFile) -or
    ((Get-Item -LiteralPath $tokenFile).LastWriteTimeUtc -gt (Get-Item -LiteralPath $sessionFile).LastWriteTimeUtc)) {
  Set-Content -LiteralPath $sessionFile -Value $sid -NoNewline
  Remove-Item -LiteralPath $seenFile -Force
}
if ((ReadText $sessionFile) -ne $sid) { exit 0 }

$wait = 540
if ($env:TESEO_LISTEN_WAIT_SECONDS -match '^\d+$') { $wait = [int]$env:TESEO_LISTEN_WAIT_SECONDS }
$poll = 5
if ($env:TESEO_LISTEN_POLL_SECONDS -match '^\d+$' -and [int]$env:TESEO_LISTEN_POLL_SECONDS -gt 0) { $poll = [int]$env:TESEO_LISTEN_POLL_SECONDS }
$end = (Get-Date).AddSeconds($wait)
$repeat = 600
if ($env:TESEO_LISTEN_REPEAT_SECONDS -match '^\d+$') { $repeat = [int]$env:TESEO_LISTEN_REPEAT_SECONDS }

# This key was handed over less than the repeat time ago.
function Seen($k) {
  if (-not (Test-Path -LiteralPath $seenFile)) { return $false }
  if ((ReadText $seenFile) -ne $k) { return $false }
  return ((Get-Date) - (Get-Item -LiteralPath $seenFile).LastWriteTime).TotalSeconds -lt $repeat
}

function Block($reason) {
  # Same text as listen.sh: tabs as spaces, other control characters dropped.
  $clean = ($reason -replace "`t", " ") -replace "\r", "" -replace "[\x00-\x09\x0B-\x1F\x7F]", ""
  @{ decision = "block"; reason = $clean } | ConvertTo-Json -Compress
}

# ChatGPT itself: the first program above this one that isn't a shell.
function App {
  $p = Get-CimInstance Win32_Process -Filter "ProcessId=$PID"
  for ($i = 0; $i -lt 8 -and $p; $i++) {
    $p = Get-CimInstance Win32_Process -Filter "ProcessId=$($p.ParentProcessId)"
    if ($p -and $p.Name -notmatch '^(powershell|pwsh|cmd|conhost|bash|sh)(\.exe)?$') { return [int]$p.ProcessId }
  }
  return 0
}

# Leaves the watch behind. Started through the Windows shell, so it holds none of
# this hook's output; what it needs goes in its environment, never on its command line.
function Watch-App {
  $app = App
  if (-not $app) { return }
  $born = Born $app
  if (-not $born) { return }
  $env:TESEO_WATCH_APP = $app
  $env:TESEO_WATCH_BORN = $born
  $env:TESEO_WATCH_TURN = $turn
  $env:TESEO_WATCH_TOKEN = $token
  $env:TESEO_WATCH_DIR = $t
  Start-Process -FilePath (Get-Process -Id $PID).Path -WindowStyle Hidden -ArgumentList "-NoProfile -NonInteractive -ExecutionPolicy Bypass -File `"$PSCommandPath`"" | Out-Null
}

$turn = "$PID-$((Get-Date).Ticks)"
Set-Content -LiteralPath (Join-Path $t "turn") -Value $turn -NoNewline

while ($true) {
  if (Gone) { exit 0 }
  if (-not (Test-Path -LiteralPath $tokenFile)) { exit 0 }
  if ((ReadText $sessionFile) -ne $sid) { exit 0 }
  $token = ReadText $tokenFile
  $status = 0
  $body = ""
  try {
    $r = Invoke-WebRequest -Uri "$site/api/outreach/watch" -UseBasicParsing -TimeoutSec 10 -Headers @{
      "Authorization"  = "Bearer $token"
      "X-Teseo-Plugin" = $build
      "X-Teseo-OS"     = "windows"
    }
    $status = [int]$r.StatusCode
    $body = [string]$r.Content
  } catch {
    if ($_.Exception.Response) { $status = [int]$_.Exception.Response.StatusCode }
  }
  # Removed while the reply was on its way: whatever it brings stays on Teseo.
  if (Gone) { exit 0 }
  $lines = $body -split "\r?\n"
  $key = ([string]$lines[0]).Trim("`r")
  if ($status -eq 401 -or ($status -eq 200 -and $key -eq "unknown")) {
    Remove-Item -LiteralPath $tokenFile, $sessionFile -Force
    [Console]::Error.WriteLine("Teseo stopped listening here. To start again, open Teseo and connect ChatGPT.")
    exit 0
  }
  if ($status -eq 200 -and $key -and $key -ne "idle" -and $key -ne "bye" -and -not (Seen $key)) {
    $message = (($lines | Select-Object -Skip 1) -join "`n").TrimEnd("`n")
    if ($message.StartsWith("Teseo: ")) { $message = $message.Substring(7) }
    Set-Content -LiteralPath $seenFile -Value $key -NoNewline
    Watch-App
    Block "Teseo: $message"
    exit 0
  }
  if ((Get-Date).AddSeconds($poll) -gt $end) { break }
  Start-Sleep -Seconds $poll
}

# Never sooner than the wait: errors don't make it loop fast.
$left = ($end - (Get-Date)).TotalSeconds
if ($left -gt 0) { Start-Sleep -Milliseconds ([int]($left * 1000)) }
if (Gone) { exit 0 }
Block "Teseo: no work yet. Reply with the single word listening, call no tools, and end your turn."
exit 0
