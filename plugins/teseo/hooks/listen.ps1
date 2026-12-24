# Teseo listener (Stop), Windows twin of listen.sh: the same behaviour, read
# that file's notes. Does nothing outside a Teseo folder (.teseo/workspace).
# Untested until Part 5's Windows run.
$ErrorActionPreference = "SilentlyContinue"
$build = "342106c37520"
$site = "https://testing.tryteseo.com"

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

# The first turn end after a new token claims the session.
if (-not (Test-Path -LiteralPath $sessionFile) -or
    ((Get-Item -LiteralPath $tokenFile).LastWriteTimeUtc -gt (Get-Item -LiteralPath $sessionFile).LastWriteTimeUtc)) {
  Set-Content -LiteralPath $sessionFile -Value $sid -NoNewline
  Remove-Item -LiteralPath $seenFile -Force
}
if ((ReadText $sessionFile) -ne $sid) { exit 0 }

$w = ReadText (Join-Path $t "workspace")
# Only a web address: anything else is ignored. Plain http only for this
# computer itself, with nothing after its name but a port or a path.
if ($w -match '^(https://|http://(127\.0\.0\.1|localhost)([:/]|$))' -and $w -notmatch '@') { $site = $w }
$site = $site.TrimEnd("/")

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
