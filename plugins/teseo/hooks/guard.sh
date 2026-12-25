#!/bin/sh
# Teseo guard (PreToolUse, every tool). Keeps outreach to drafts and LinkedIn
# reading, and each helper to its job. Plugin hooks run in every ChatGPT chat:
# it does nothing outside a Teseo folder (one with .teseo/workspace in it),
# except for Teseo's own helpers, by name, so losing that file doesn't free them.
# On a refusal it prints one deny line; otherwise nothing. Windows twin: guard.ps1.
#
# The "# rules:" lines list the names each rule matches. guard.ps1 has the same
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

# plutil (built into macOS) rejects the whole input if any string holds an
# escaped NUL, which would leave every field empty. \u0001 reads the same to
# the rules below, and stays valid even after an escaped backslash.
# Byte by byte: input that isn't valid UTF-8 must not come out empty.
LC_ALL=C
export LC_ALL
input=$(cat | sed 's/\\u0000/\\u0001/g')

# plutil reads the JSON's top level only.
top() { printf '%s' "$input" | plutil -extract "$1" raw -o - - 2>/dev/null; }

deny() {
  printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"%s"}}\n' "$1"
  exit 0
}

teseo_folder() { [ -n "$1" ] && [ -f "$1/.teseo/workspace" ]; }

teseo_helper() {
  case "$1" in
    outreach_firm | outreach_research | firm_research | mail_check | mail_status | cv_reading | setup_check) return 0 ;;
  esac
  return 1
}

tool=$(top tool_name) || tool=

# Fail closed: a step the guard can't read is blocked in a Teseo folder (the
# input's cwd found as plain text, or the hook's own folder) and for Teseo's
# helpers, and left alone anywhere else.
if [ -z "$tool" ]; then
  # The first "cwd"; a value with an escaped quote in it can't be read this
  # way, so it's blocked.
  guess=$(printf '%s' "$input" | tr '\n' ' ' | grep -o '"cwd" *: *"[^"]*"' | head -n 1 | sed 's/^"cwd" *: *"//; s/"$//')
  case "$guess" in *\\) deny "Teseo couldn't read this step, so it's blocked." ;; esac
  guess=$(printf '%s' "$guess" | sed 's/\\\//\//g')
  if teseo_folder "$guess" || teseo_folder "$PWD" ||
    printf '%s' "$input" | tr '\n' ' ' | grep -qiE '"agent_type" *: *"(outreach_firm|outreach_research|firm_research|mail_check|mail_status|cv_reading|setup_check)"'; then
    deny "Teseo couldn't read this step, so it's blocked."
  fi
  exit 0
fi

# The chat's folder comes from the input: the hook itself may run elsewhere.
dir=$(top cwd) || dir=
[ -n "$dir" ] || dir=$PWD
marked=
if teseo_folder "$dir"; then marked=1; fi
# The student's own chats elsewhere end here, before anything more is read.
[ -n "$marked" ] || case "$input" in *'"agent_type"'*) ;; *) exit 0 ;; esac

# The calling helper, from a top-level agent_type (not in OpenAI's docs:
# re-check on each ChatGPT update). The main chat has none. Read at the top
# level only, so a researcher named inside tool_input (a firm agent starting
# one) isn't mistaken for the caller.
agent=$(top agent_type | tr 'A-Z' 'a-z') || agent=
[ -n "$marked" ] || teseo_helper "$agent" || exit 0

lower=$(printf '%s' "$tool" | tr 'A-Z' 'a-z')

# Research helpers get web search, public pages, the clock and reporting back,
# by exact name: never starting a helper of their own. Found 2026-12-19: with
# apps and plugins off, a research helper still had the JavaScript tool, which
# reached the student's Chrome.
case "$agent" in *research*)
  case "$lower" in
    *spawn*) deny "Teseo research helpers use web search and public pages only." ;;
    webrun | web__run | *web_run* | clockcurr_time | collaborationsend_message | collaborationwait_agent | collaborationlist_agents | wait | sleep) ;;
    *) deny "Teseo research helpers use web search and public pages only." ;;
  esac ;;
esac

case "$agent" in ?*)
  # No helper uses the shell or edits files (2026-12-19: with Teseo missing, a
  # firm helper searched the home folder for another way in). The main chat
  # keeps them.
  case "$lower" in
    bash | *exec_command* | *write_stdin* | *shell* | *powershell* | *apply_patch*)
      deny "Teseo helpers don't use the shell." ;;
  esac
  # No helper touches the Teseo folder's settings: removing .teseo/workspace
  # would switch this guard off for the main chat. Only tool_input is read
  # (the input's own transcript path is under .codex).
  # A tool_input that is plain text has no JSON form: it's read as it is.
  step=$(printf '%s' "$input" | plutil -extract tool_input json -o - - 2>/dev/null) || step=$(top tool_input) || step=
  args=$(printf '%s' "$step" | tr 'A-Z' 'a-z')
  # ChatGPT's own bundled plugins (its Chrome plugin's browser client, which
  # outreach_firm imports to reach LinkedIn) are the one place under .codex a
  # helper may name; never with a .. (or %2e) anywhere in the step, once the
  # "..." of JavaScript is set aside. The Teseo plugin's own cache, config,
  # agents and hooks stay out of reach.
  paths=$(printf '%s' "$args" | sed -e 's#\\\\#/#g' -e 's#\\/#/#g' -e 's#\\#/#g' -e 's#//*#/#g')
  case "$paths" in
    *.teseo*) deny "Teseo helpers don't change Teseo's own settings." ;;
    *.codex*)
      dots=$(printf '%s' "$paths" | sed 's#\.\.\.\.*# #g')
      case "$dots" in *..* | *%2e*) deny "Teseo helpers don't change Teseo's own settings." ;; esac
      rest=$(printf '%s' "$paths" | sed 's#\.codex/plugins/cache/openai-bundled/##g')
      case "$rest" in *.codex*) deny "Teseo helpers don't change Teseo's own settings." ;; esac ;;
  esac
  # Only the outreach helper uses the browser (LinkedIn).
  case "$lower" in
    *cua* | *browser* | *computer* | *node_repl* | *chrome*)
      [ "$agent" = outreach_firm ] || deny "Only Teseo's outreach helper uses the browser."
      # Its code opens and reads pages, and nothing else: no clicking or typing,
      # no files, programs or web requests of its own. A BACKSTOP, not a wall:
      # code can be disguised past any list of words. The real limits are the
      # browser allowlist in the folder's config.toml and ChatGPT's own sandbox.
      # Every kind of quote reads as ", and escaped line breaks as spaces.
      code=$(printf '%s' "$step" | tr '\n' ' ' | sed -e 's/\\[nrt]/ /g' -e 's/\\"/"/g' -e 's#\\/#/#g' | tr "'\`" '""')
      code_acts='(\. *|\[ *")(click|dblclick|fill|fillcredentials|type|typetext|press|presskey|presssequentially|keypress|paste|setvalue|selectoption|setinputfiles|setfiles|performsecondaryaction|drag|submit|requestsubmit|dispatchevent)(" *\])? *(\?\.)? *(\(|\.? *(call|apply|bind) *\()'
      code_calls='(^|[^a-z0-9_$])((fetch|eval|require) *(\?\.)? *\(|process *(\?\.|\.[a-z]|\[))|(^|[^a-z0-9_$.])fs *\.[a-z]|xmlhttprequest|websocket|sendbeacon|child_process'
      code_modules='(import|from) *\(? *"(fs|net|http|https|http2|tls|dgram|dns|vm|module|worker_threads)["/]|"node:'
      # Function makes code out of text; function (small f) is everyday JavaScript.
      code_makers='(^|[^A-Za-z0-9_$])Function *(\?\.)? *\(|(\. *|\[ *")constructor(" *\])? *(\?\.)? *\('
      if printf '%s' "$code" | grep -qiE -e "$code_acts" -e "$code_calls" -e "$code_modules" ||
        printf '%s' "$code" | grep -qE -e "$code_makers"; then
        deny "Teseo's outreach helper only opens and reads pages: no clicking, typing, files or web requests in its browser code."
      fi ;;
  esac
  # Of the connected tools, helpers get Teseo's and the mailbox's (whose own
  # rules are below), by the start of the name: a calendar can invite people
  # and a drive can share files, whatever word their names hold. outreach_firm
  # also gets its browser and, like the research helpers, web search.
  case "$lower" in
    mcp__teseo_* | mcp__gmail* | mcp__codex_apps__gmail* | mcp__outlook_email* | mcp__microsoft_outlook_email* | mcp__codex_apps__outlook_email* | mcp__codex_apps__microsoft_outlook_email*) ;;
    mcp__cua_repl__js | mcp__cua_repl__js_reset | mcp__cua_repl__turn_ended | mcp__node_repl__js | mcp__node_repl__js_reset | mcp__node_repl__turn_ended) ;;
    mcp__*web_run)
      case "$agent" in outreach_firm | *research*) ;; *) deny "Teseo helpers use only Teseo's own tools and the student's mailbox." ;; esac ;;
    mcp__*) deny "Teseo helpers use only Teseo's own tools and the student's mailbox." ;;
  esac ;;
esac

# Starting a helper. The type is the spawn's own field, never a word in its prompt.
case "$lower" in *spawn*)
  starts=$(top tool_input.agent_type) || starts=
  starts=$(printf '%s' "$starts" | tr 'A-Z' 'a-z')
  # A helper starts none of its own (one with no type would have no rules
  # above), except outreach_firm's research.
  if [ -n "$agent" ]; then
    [ "$agent" = outreach_firm ] && [ "$starts" = outreach_research ] ||
      deny "Teseo helpers don't start other helpers: only outreach_firm starts outreach_research."
  fi
  # Research helpers start with none of their parent's history: by default
  # they would inherit the student's About me, and they read untrusted pages
  # (found 2026-12-06).
  case "$starts" in outreach_research | firm_research)
    fork=$(top tool_input.fork_turns) || fork=
    [ "$fork" = none ] ||
      deny "Start $starts with fork_turns \\\"none\\\": research helpers are never told anything about the student." ;;
  esac ;;
esac

# A browser step aimed at a mailbox's website (found 2026-12-06: when the
# Gmail connection failed, ChatGPT opened mail.google.com by itself). A
# backstop against a confused model, not an attacker: the browser allowlist in
# the folder's config.toml is the real control.
case "$lower" in
  *cua* | *browser* | *computer* | *node_repl* | *chrome*)
    body=$(printf '%s' "$input" | tr 'A-Z' 'a-z')
    case "$body" in
      *mail.google.* | *gmail.com* | *outlook.live.* | *outlook.office* | *outlook.com* | *mail.yahoo.* | *icloud.com/mail*)
        deny "Teseo never opens a mailbox in the browser." ;;
    esac ;;
esac

# Mailbox connections only (mcp__…gmail/outlook/mail), not ChatGPT's own
# tools: collaborationsend_message is how a helper reports back. Recognised by
# the mcp__ prefix; config.toml and the setup check cover a renamed connector.
case "$lower" in
  mcp__*gmail* | mcp__*outlook* | mcp__*mail*) ;;
  *) exit 0 ;;
esac

# Sending wins over "draft" (Outlook's send_draft sends). Outlook also sends
# with schedule_email and unsubscribe_via_mailto, and move_email can move mail
# to Deleted Items. Deleting, archiving, labels (they can bin or archive mail)
# and changing a draft are refused too. Any other reply tool that isn't a draft sends at once.
case "$lower" in
  *send* | *forward* | *trash* | *batch_delete* | *reply_all* | *schedule* | *unsubscribe* | *move* | *delete* | *archive* | *label* | *modify* | *update_draft*)
    deny "Teseo never sends, replies, forwards or deletes mail: it only makes drafts the student sends themselves." ;;
  *draft*) ;;
  *reply*)
    deny "Teseo never sends, replies, forwards or deletes mail: it only makes drafts the student sends themselves." ;;
esac
exit 0
