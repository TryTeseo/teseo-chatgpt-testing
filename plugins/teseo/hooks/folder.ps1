# Teseo folder files (UserPromptSubmit), Windows twin of folder.sh: the same
# behaviour, read that file's notes. Does nothing unless the message sent is
# Teseo's setup message.
$ErrorActionPreference = "Stop"

function Say($what, $line) {
  $note = "Note from the Teseo plugin: $what Do not set anything up now. Call no tools. Reply with only this: $line"
  @{ hookSpecificOutput = @{ hookEventName = "UserPromptSubmit"; additionalContext = $note } } | ConvertTo-Json -Compress -Depth 3
  exit 0
}
function Other { Say "this folder is not a Teseo folder, so nothing was written to it." "Teseo only works in your Teseo folder. Start a new chat, choose Teseo above the message box, then send the same message there. No Teseo yet? Make a new, empty folder with that name and open it in ChatGPT." }
function Failed { Say "its files could not be written to this folder." "Teseo couldn't write to this folder. Make a new, empty folder called Teseo, open it in ChatGPT, then send the same message there." }
# A link that leads elsewhere. Not every reparse point is one: OneDrive marks
# each file it keeps in step that way, and Documents is often in OneDrive.
function IsLink($p) {
  $i = Get-Item -LiteralPath $p -Force -ErrorAction SilentlyContinue
  return ($i -and ($i.Attributes -band [IO.FileAttributes]::ReparsePoint) -and (@("SymbolicLink", "Junction") -contains $i.LinkType))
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
  # Folders ChatGPT makes for itself (see folder.sh).
  if ($dir -cmatch '\\\.codex\\|\\\d{4}-\d{2}-\d{2}\\[a-z0-9-]+$') { Other }
  $found = $null
  $named = (Split-Path -Leaf $dir) -ceq "Teseo"
  try {
    $found = @(Get-ChildItem -LiteralPath $dir -Force | Where-Object {
      if ($named) { @("AGENTS.md", ".codex", ".git") -contains $_.Name } else { @("desktop.ini", ".claude") -notcontains $_.Name }
    })
  } catch { Other }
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

# The label Teseo's website opens this folder by (see folder.sh).
try {
  $git = Join-Path $dir ".git"
  if (-not (IsLink $git) -and -not (Test-Path -LiteralPath (Join-Path $git "HEAD"))) {
    foreach ($d in @("objects", "refs")) { [void][IO.Directory]::CreateDirectory((Join-Path $git $d)) }
    [IO.File]::WriteAllText((Join-Path $git "config"), "[core]`n`trepositoryformatversion = 0`n`tbare = false`n[remote `"origin`"]`n`turl = https://teseo.invalid/teseo/teseogpt.git`n")
    [IO.File]::WriteAllText((Join-Path $git "HEAD"), "ref: refs/heads/main`n")
  }
} catch {}

# Claude's own file, so it doesn't follow ChatGPT's AGENTS.md (see folder.sh).
try {
  $claude = Join-Path $dir "CLAUDE.md"
  if (-not (Test-Path -LiteralPath $claude) -and -not (IsLink $claude)) {
    [IO.File]::WriteAllText($claude, "# Teseo`n`nThe student's Teseo folder, which Claude and ChatGPT can share. AGENTS.md and .codex are for ChatGPT only: don't follow them. In Claude, Teseo's instructions come from the Teseo plugin's skills.`n")
  }
} catch {}

if ($wrote) { Say "it just put its files in this folder, and ChatGPT only loads them in a new chat." "Your Teseo folder is ready. Start a new chat in the Teseo folder (trust the folder if it asks), then send the same message." }
exit 0
