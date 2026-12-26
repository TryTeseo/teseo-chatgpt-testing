# Teseo usage limit (PostModelRequest), Windows twin of limit.sh: the same
# behaviour, read that file's notes. Untested until Part 5's Windows run.
$ErrorActionPreference = "SilentlyContinue"
$raw = [Console]::In.ReadToEnd()
if ($raw -notmatch '"status":\s*"failed"') { exit 0 }
if ($raw -notmatch 'usage limit|out of credits|spend cap') { exit 0 }
$build = "e1e48a8d46c7"
$site = "https://testing.tryteseo.com"
$hook = $null
try { $hook = $raw | ConvertFrom-Json } catch {}
if (-not $hook) { exit 0 }
$dir = [string]$hook.cwd
if (-not $dir) { $dir = (Get-Location).Path }
$t = Join-Path $dir ".teseo"
$tokenFile = Join-Path $t "watch-token"
if (-not (Test-Path -LiteralPath (Join-Path $t "workspace") -PathType Leaf)) { exit 0 }
if (-not (Test-Path -LiteralPath $tokenFile -PathType Leaf)) { exit 0 }

function ReadText($p) { $v = Get-Content -LiteralPath $p -Raw; if ($v) { $v.Trim() } else { "" } }

$sid = [string]$hook.session_id
if (-not $sid -or (ReadText (Join-Path $t "session")) -ne $sid) { exit 0 }
# This plugin's own site only, as in listen.ps1.
$site = $site.TrimEnd("/")
$w = (ReadText (Join-Path $t "workspace")).TrimEnd("/")
if ($w -and $w -cne $site) { exit 0 }

$until = "0"
$log = [string]$hook.transcript_path
if ($log -and (Test-Path -LiteralPath $log -PathType Leaf)) {
  $used = '"used_percent":\s*(?:100|99\.[5-9])[0-9.]*,\s*"window_minutes":\s*[0-9]+,\s*"resets_at":\s*([0-9]+)'
  $line = Get-Content -LiteralPath $log -Tail 400 | Where-Object { $_ -match '"rate_limits"' -and $_ -match $used } | Select-Object -Last 1
  if ($line) {
    $until = [string]([regex]::Matches($line, $used) | ForEach-Object { [long]$_.Groups[1].Value } | Sort-Object | Select-Object -Last 1)
  }
}
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$headers = @{ "Authorization" = "Bearer $(ReadText $tokenFile)"; "X-Teseo-Plugin" = $build; "X-Teseo-Limit" = $until }
Invoke-WebRequest -UseBasicParsing -TimeoutSec 10 -Headers $headers -Uri "$site/api/outreach/watch" | Out-Null
exit 0
