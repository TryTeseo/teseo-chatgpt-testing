# Teseo guard (PreToolUse, every tool), Windows twin of guard.sh. Keeps
# outreach to drafts and LinkedIn reading, and each helper to its job. Plugin
# hooks run in every ChatGPT chat: it does nothing outside a Teseo folder (one
# with .teseo\workspace in it), except for Teseo's own helpers, by name, so
# losing that file doesn't free them. On a refusal it prints one deny line;
# otherwise nothing.
#
# The "# rules:" lines list the names each rule matches. guard.sh has the same
# lines and the same code_ patterns, and src/server/chatgptGuard.test.ts checks
# they agree: change both.
# rules: helpers outreach_firm outreach_research firm_research mail_check mail_status cv_reading setup_check
# rules: helper-tools mcp__teseo_ mcp__gmail mcp__codex_apps__gmail outlook_email
# rules: helper-search web_run
# rules: helper-browser mcp__cua_repl__js mcp__cua_repl__js_reset mcp__cua_repl__turn_ended mcp__node_repl__js mcp__node_repl__js_reset mcp__node_repl__turn_ended
# rules: research-allow webrun web__run web_run clockcurr_time collaborationsend_message collaborationwait_agent collaborationlist_agents wait sleep
# rules: research-deny spawn
# rules: shell bash exec_command write_stdin shell powershell apply_patch
# rules: settings .teseo .codex
# rules: settings-allow .codex/plugins/cache/openai-bundled/
# rules: settings-traversal .. %2e
# rules: browser cua browser computer node_repl chrome
# rules: browser-helper outreach_firm
# rules: spawn-helper outreach_firm outreach_research
# rules: spawn-fork-none outreach_research firm_research
# rules: mail-sites mail.google. gmail.com outlook.live. outlook.office outlook.com mail.yahoo. icloud.com/mail
# rules: mailbox gmail outlook mail
# rules: mail-deny send forward trash batch_delete reply_all schedule unsubscribe move delete archive label modify update_draft
# rules: mail-draft draft
# rules: mail-reply reply
$ErrorActionPreference = "SilentlyContinue"

# Read stdin as UTF-8, so a folder like C:\Users\José\Teseo arrives intact.
$reader = New-Object System.IO.StreamReader([Console]::OpenStandardInput(), (New-Object System.Text.UTF8Encoding $false))
$raw = $reader.ReadToEnd()

# PowerShell 7 reads any JSON as a hashtable; 5.1 can't (keys differing only in
# case, an empty key), and then the guard fails closed below.
$data = $null
try { $data = $raw | ConvertFrom-Json -AsHashtable -ErrorAction Stop } catch {
  try { $data = $raw | ConvertFrom-Json -ErrorAction Stop } catch { $data = $null }
}

function Field($o, $k) {
  if ($null -eq $o) { return $null }
  if ($o -is [System.Collections.IDictionary]) { return $o[$k] }
  return $o.$k
}

function Deny($why) {
  # Written straight out: exit inside a function ends the whole script.
  [Console]::Out.WriteLine('{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"' + $why + '"}}')
  exit 0
}

function TeseoFolder($d) {
  if (-not $d) { return $false }
  return (Test-Path -LiteralPath (Join-Path (Join-Path $d ".teseo") "workspace") -PathType Leaf)
}

function TeseoHelper($a) {
  return ("$a" -match '^(outreach_firm|outreach_research|firm_research|mail_check|mail_status|cv_reading|setup_check)$')
}

$t = "$(Field $data 'tool_name')".ToLower()

# Fail closed: a step the guard can't read is blocked in a Teseo folder (the
# input's cwd found as plain text, or the hook's own folder) and for Teseo's
# helpers, and left alone anywhere else.
if (-not $t) {
  $guess = $null
  if ($raw -match '"cwd"\s*:\s*"((?:[^"\\]|\\.)*)"') { try { $guess = [regex]::Unescape($Matches[1]) } catch {} }
  if ((TeseoFolder $guess) -or (TeseoFolder (Get-Location).Path) -or
      $raw -match '"agent_type"\s*:\s*"(outreach_firm|outreach_research|firm_research|mail_check|mail_status|cv_reading|setup_check)"') {
    Deny "Teseo couldn't read this step, so it's blocked."
  }
  exit 0
}

# The chat's folder comes from the input: the hook itself may run elsewhere.
$dir = "$(Field $data 'cwd')"
if (-not $dir) { $dir = (Get-Location).Path }

# The calling helper, from a top-level agent_type (not in OpenAI's docs:
# re-check on each ChatGPT update). The main chat has none. Read at the top
# level only, so a researcher named inside tool_input (a firm agent starting
# one) isn't mistaken for the caller.
$caller = "$(Field $data 'agent_type')"
# The student's own chats elsewhere end here.
if (-not (TeseoFolder $dir) -and -not (TeseoHelper $caller)) { exit 0 }
$in = Field $data 'tool_input'

# Research helpers get web search, public pages, the clock and reporting back,
# by exact name: never starting a helper of their own. Found 2026-12-19: with
# apps and plugins off, a research helper still had the JavaScript tool, which
# reached the student's Chrome.
if ($caller -match "research") {
  if ($t -match "spawn" -or $t -notmatch '^(webrun|web__run|.*web_run.*|clockcurr_time|collaborationsend_message|collaborationwait_agent|collaborationlist_agents|wait|sleep)$') {
    Deny "Teseo research helpers use web search and public pages only."
  }
}

if ($caller) {
  # No helper uses the shell or edits files (2026-12-19: with Teseo missing, a
  # firm helper searched the home folder for another way in). The main chat
  # keeps them.
  if ($t -match '^bash$|exec_command|write_stdin|shell|powershell|apply_patch') {
    Deny "Teseo helpers don't use the shell."
  }
  # No helper touches the Teseo folder's settings: removing .teseo\workspace
  # would switch this guard off for the main chat. Only tool_input is read
  # (the input's own transcript path is under .codex).
  $step = ""
  if ($null -ne $in) { try { $step = "$($in | ConvertTo-Json -Depth 100 -Compress)" } catch { $step = $raw } }
  $args_ = $step.ToLower()
  # ChatGPT's own bundled plugins (its Chrome plugin's browser client, which
  # outreach_firm imports to reach LinkedIn) are the one place under .codex a
  # helper may name; never with a .. (or %2e) anywhere in the step, once the
  # "..." of JavaScript is set aside. The Teseo plugin's own cache, config,
  # agents and hooks stay out of reach.
  $paths = $args_ -replace '\\\\', '/' -replace '\\/', '/' -replace '\\', '/' -replace '/+', '/'
  if ($paths -match '\.teseo') { Deny "Teseo helpers don't change Teseo's own settings." }
  if ($paths -match '\.codex') {
    if (($paths -replace '\.{3,}', ' ') -match '\.\.|%2e') { Deny "Teseo helpers don't change Teseo's own settings." }
    if (($paths -replace '\.codex/plugins/cache/openai-bundled/', '') -match '\.codex') {
      Deny "Teseo helpers don't change Teseo's own settings."
    }
  }
  # Only the outreach helper uses the browser (LinkedIn).
  if ($t -match "cua|browser|computer|node_repl|chrome") {
    if ($caller -ne "outreach_firm") { Deny "Only Teseo's outreach helper uses the browser." }
    # Its code opens and reads pages, and nothing else: no clicking or typing,
    # no files, programs or web requests of its own. A BACKSTOP, not a wall:
    # code can be disguised past any list of words. The real limits are the
    # browser allowlist in the folder's config.toml and ChatGPT's own sandbox.
    # Every kind of quote reads as " (PowerShell 5.1 writes ' as \u0027), and
    # escaped line breaks as spaces.
    $code = $step -replace '\\u0027', '"' -creplace '\\[nrt]', ' ' -replace '\\"', '"' -replace '\\/', '/' -replace '[''`]', '"'
    $code_acts = '(\. *|\[ *")(click|dblclick|fill|fillcredentials|type|typetext|press|presskey|presssequentially|keypress|paste|setvalue|selectoption|setinputfiles|setfiles|performsecondaryaction|drag|submit|requestsubmit|dispatchevent)(" *\])? *(\?\.)? *(\(|\.? *(call|apply|bind) *\()'
    $code_calls = '(^|[^a-z0-9_$])((fetch|eval|require) *(\?\.)? *\(|process *(\?\.|\.[a-z]|\[))|(^|[^a-z0-9_$.])fs *\.[a-z]|xmlhttprequest|websocket|sendbeacon|child_process'
    $code_modules = '(import|from) *\(? *"(fs|net|http|https|http2|tls|dgram|dns|vm|module|worker_threads)["/]|"node:'
    # Function makes code out of text; function (small f) is everyday JavaScript.
    $code_makers = '(^|[^A-Za-z0-9_$])Function *(\?\.)? *\(|(\. *|\[ *")constructor(" *\])? *(\?\.)? *\('
    if ($code -match $code_acts -or $code -match $code_calls -or $code -match $code_modules -or $code -cmatch $code_makers) {
      Deny "Teseo's outreach helper only opens and reads pages: no clicking, typing, files or web requests in its browser code."
    }
  }
  # Of the connected tools, helpers get Teseo's and the mailbox's (whose own
  # rules are below), by the start of the name: a calendar can invite people
  # and a drive can share files, whatever word their names hold. outreach_firm
  # also gets its browser and, like the research helpers, web search.
  if ($t -match '^mcp__' -and
      $t -notmatch '^(mcp__teseo_|mcp__gmail|mcp__codex_apps__gmail|mcp__(codex_apps__)?(microsoft_)?outlook_email)' -and
      $t -notmatch '^(mcp__cua_repl__js|mcp__cua_repl__js_reset|mcp__cua_repl__turn_ended|mcp__node_repl__js|mcp__node_repl__js_reset|mcp__node_repl__turn_ended)$' -and
      -not ($t -match '^mcp__.*web_run$' -and $caller -match '^outreach_firm$|research')) {
    Deny "Teseo helpers use only Teseo's own tools and the student's mailbox."
  }
}

# Starting a helper. The type is the spawn's own field, never a word in its prompt.
if ($t -match "spawn") {
  $starts = "$(Field $in 'agent_type')".ToLower()
  # A helper starts none of its own (one with no type would have no rules
  # above), except outreach_firm's research.
  if ($caller -and -not ($caller -eq "outreach_firm" -and $starts -eq "outreach_research")) {
    Deny "Teseo helpers don't start other helpers: only outreach_firm starts outreach_research."
  }
  # Research helpers start with none of their parent's history: by default
  # they would inherit the student's About me, and they read untrusted pages
  # (found 2026-12-06).
  if ($starts -match '^(outreach_research|firm_research)$' -and "$(Field $in 'fork_turns')" -cne "none") {
    Deny ('Start ' + $starts + ' with fork_turns \"none\": research helpers are never told anything about the student.')
  }
}

# A browser step aimed at a mailbox's website (found 2026-12-06: when the
# Gmail connection failed, ChatGPT opened mail.google.com by itself). A
# backstop against a confused model, not an attacker: the browser allowlist in
# the folder's config.toml is the real control.
if ($t -match "cua|browser|computer|node_repl|chrome" -and $raw.ToLower() -match 'mail\.google\.|gmail\.com|outlook\.live\.|outlook\.office|outlook\.com|mail\.yahoo\.|icloud\.com/mail') {
  Deny "Teseo never opens a mailbox in the browser."
}

# Mailbox connections only (mcp__...gmail/outlook/mail), not ChatGPT's own
# tools: collaborationsend_message is how a helper reports back. Recognised by
# the mcp__ prefix; config.toml and the setup check cover a renamed connector.
if ($t -notmatch '^mcp__.*(gmail|outlook|mail)') { exit 0 }

# Sending wins over "draft" (Outlook's send_draft sends). Outlook also sends
# with schedule_email and unsubscribe_via_mailto, and move_email can move mail
# to Deleted Items. Deleting, archiving, labels (they can bin or archive mail)
# and changing a draft are refused too. Any other reply tool that isn't a draft sends at once.
if ($t -match 'send|forward|trash|batch_delete|reply_all|schedule|unsubscribe|move|delete|archive|label|modify|update_draft') {
  Deny "Teseo never sends, replies, forwards or deletes mail: it only makes drafts the student sends themselves."
}
if ($t -notmatch "draft" -and $t -match "reply") {
  Deny "Teseo never sends, replies, forwards or deletes mail: it only makes drafts the student sends themselves."
}
exit 0
