# Teseo folder files (UserPromptSubmit), Windows twin of folder.sh: the same
# behaviour, read that file's notes. Does nothing unless the message sent is
# Teseo's setup message.
$ErrorActionPreference = "Stop"

function Say($what, $line) {
  $note = "Note from the Teseo plugin: $what Do not set anything up now. Call no tools. Reply with only this: $line"
  @{ hookSpecificOutput = @{ hookEventName = "UserPromptSubmit"; additionalContext = $note } } | ConvertTo-Json -Compress -Depth 3
  exit 0
}
function Other { Say "this folder is not a Teseo folder, so nothing was written to it." "Teseo needs a folder of its own. Make a new, empty folder called Teseo, open it in ChatGPT, then send the same message there." }
function Failed { Say "its files could not be written to this folder." "Teseo couldn't write to this folder. Make a new, empty folder called Teseo, open it in ChatGPT, then send the same message there." }
function IsLink($p) {
  $i = Get-Item -LiteralPath $p -Force -ErrorAction SilentlyContinue
  return ($i -and ($i.Attributes -band [IO.FileAttributes]::ReparsePoint))
}

$hook = $null
try {
  # UTF-8 whatever the console's own encoding is: names may have accents.
  $reader = New-Object IO.StreamReader([Console]::OpenStandardInput(), (New-Object Text.UTF8Encoding($false)))
  $hook = $reader.ReadToEnd() | ConvertFrom-Json
} catch {}
if (-not $hook) { exit 0 }
$prompt = (([string]$hook.prompt) -replace "\s", " ").TrimStart()
if (-not $prompt.StartsWith("Set up Teseo: call get_instructions with name setup", [StringComparison]::Ordinal)) { exit 0 }

$dir = [string]$hook.cwd
if (-not $dir -or -not [IO.Path]::IsPathRooted($dir) -or -not (Test-Path -LiteralPath $dir -PathType Container)) { Other }
$dir = [IO.Path]::GetFullPath($dir).TrimEnd("\", "/")
$homeDir = [IO.Path]::GetFullPath($env:USERPROFILE).TrimEnd("\", "/")
if ($dir -match "^[A-Za-z]:$" -or $dir -ieq $homeDir) { Other }

if (-not (Test-Path -LiteralPath (Join-Path $dir ".teseo") -PathType Container)) {
  $found = $null
  try { $found = @(Get-ChildItem -LiteralPath $dir -Force | Where-Object { $_.Name -ne "desktop.ini" }) } catch { Other }
  if ($found.Count -gt 0) { Other }
}

$wrote = $false
try {
  $src = Join-Path (Split-Path -Parent $PSScriptRoot) "folder"
  foreach ($d in @(".teseo", ".codex", ".codex\agents")) {
    $p = Join-Path $dir $d
    if (IsLink $p) { throw "link" }
    [void][IO.Directory]::CreateDirectory($p)
  }
  $files = @(@("AGENTS.md", "AGENTS.md"), @("codex\config.toml", ".codex\config.toml"))
  foreach ($a in @(Get-ChildItem -LiteralPath (Join-Path $src "codex\agents") -Filter "*.toml")) {
    $files += , @("codex\agents\$($a.Name)", ".codex\agents\$($a.Name)")
  }
  # The marker the other hooks look for goes last.
  $files += , @("teseo\workspace", ".teseo\workspace")
  foreach ($f in $files) {
    $from = Join-Path $src $f[0]
    $to = Join-Path $dir $f[1]
    if (Test-Path -LiteralPath $to -PathType Container) { throw "folder" }
    if ((Test-Path -LiteralPath $to -PathType Leaf) -and -not (IsLink $to)) {
      if ([Convert]::ToBase64String([IO.File]::ReadAllBytes($from)) -ceq [Convert]::ToBase64String([IO.File]::ReadAllBytes($to))) { continue }
    }
    Copy-Item -LiteralPath $from -Destination "$to.new" -Force
    Move-Item -LiteralPath "$to.new" -Destination $to -Force
    $wrote = $true
  }
} catch { Failed }

if ($wrote) { Say "it just put its files in this folder, and ChatGPT only loads them after a restart." "Your Teseo folder is ready. Quit ChatGPT and open it again, start a new chat in the Teseo folder (trust the folder if it asks), then send the same message." }
exit 0
