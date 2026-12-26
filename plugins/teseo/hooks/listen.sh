#!/bin/sh
# Teseo listener (Stop). Runs every time a turn ends, in every ChatGPT chat;
# it does nothing outside a Teseo folder (one with .teseo/workspace in it).
# Windows twin: listen.ps1.
#
# In the Teseo folder it acts once the main chat has written .teseo/watch-token
# (from start_listening), and only in the chat whose turn ends first after
# that: it claims that chat's session_id in .teseo/session. There it asks
# Teseo's watch endpoint every few seconds, for up to nine minutes, whether
# the student started work on the website. Work comes back as
# {"decision":"block"}, which ChatGPT turns into the chat's next prompt, once
# per work key (.teseo/seen-key), and again after ten minutes if the work is
# still waiting (a turn that dropped it: a crash, a stop, a usage limit). With no work before the wait ends, it asks
# for a one-word turn, which ends in this hook again. If Teseo no longer knows
# the token (Disconnect, a switch, or another chat listening now), it forgets
# it and stops quietly.
#
# It also stops quietly once the plugin it belongs to is gone: updating Teseo
# removes the old plugin's folder while this may still be waiting, and that
# chat then has no guard, so it must get no work. The files in .teseo stay as
# they are: the new chat's listener takes them over.
#
# While a turn works, nothing here runs. So with the work it leaves a small
# watch behind (app_watch): if ChatGPT itself closes before that turn ends, the
# watch tells Teseo, which stops the work and shows ChatGPT as off.
#
# It only ever talks to the site this plugin came from. The workspace file is a
# marker: a folder can come from anyone, and what this hook prints becomes the
# next prompt of a chat that has a shell. A folder of another site's (the
# testing site's, with the live plugin) is that site's plugin's to serve.

build="24dfe1b348a1"
site="https://testing.tryteseo.com"
LC_ALL=C
export LC_ALL

input=$(cat)

here=$(dirname "$0")
gone() { [ ! -f "$here/guard.sh" ]; }

# plutil (built into macOS) reads the JSON's top level; sed is the fallback.
field() {
  v=$(printf '%s' "$input" | plutil -extract "$1" raw -o - - 2>/dev/null) ||
    v=$(printf '%s' "$input" | tr '\n' ' ' | sed -n "s/.*\"$1\" *: *\"\\([^\"]*\\)\".*/\\1/p")
  printf '%s' "$v"
}

dir=$(field cwd)
[ -n "$dir" ] || dir=$PWD
t="$dir/.teseo"
[ -f "$t/workspace" ] || exit 0
[ -f "$t/watch-token" ] || exit 0
sid=$(field session_id)
[ -n "$sid" ] || exit 0
site=${site%/}
w=$(tr -d ' \t\r\n' < "$t/workspace")
[ -z "$w" ] || [ "${w%/}" = "$site" ] || exit 0

# The first turn end after a new token claims the session.
if [ ! -f "$t/session" ] || [ "$t/watch-token" -nt "$t/session" ]; then
  printf '%s' "$sid" > "$t/session"
  rm -f "$t/seen-key"
fi
[ "$(cat "$t/session" 2>/dev/null)" = "$sid" ] || exit 0

wait=$(printf '%s' "${TESEO_LISTEN_WAIT_SECONDS:-540}" | tr -dc '0-9')
[ -n "$wait" ] || wait=540
poll=$(printf '%s' "${TESEO_LISTEN_POLL_SECONDS:-5}" | tr -dc '0-9')
[ -n "$poll" ] && [ "$poll" -gt 0 ] || poll=5
end=$(( $(date +%s) + wait ))
repeat=$(printf '%s' "${TESEO_LISTEN_REPEAT_SECONDS:-600}" | tr -dc '0-9')
[ -n "$repeat" ] || repeat=600

# A JSON string's inside: backslashes and quotes escaped, tabs as spaces,
# other control characters dropped, lines joined with \n.
json_text() {
  printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g' | tr '\t' ' ' | tr -d '\001-\010\013-\037\177' |
    awk 'NR > 1 { printf "\\n" } { printf "%s", $0 }'
}

# This key was handed over less than the repeat time ago.
seen() {
  [ -f "$t/seen-key" ] && [ "$(cat "$t/seen-key")" = "$1" ] || return 1
  m=$(stat -f %m "$t/seen-key" 2>/dev/null || stat -c %Y "$t/seen-key" 2>/dev/null) || return 1
  [ $(( $(date +%s) - m )) -lt "$repeat" ]
}

# ChatGPT itself: the first program above this one that isn't a shell.
app() {
  q=$PPID
  for _ in 1 2 3 4 5 6 7 8; do
    [ -n "$q" ] && [ "$q" -gt 1 ] || return 0
    c=$(ps -o comm= -p "$q" 2>/dev/null)
    c=${c##*/}
    case "${c#-}" in
      "") return 0 ;;
      sh | bash | zsh | dash | ksh | fish | env | login) ;;
      *) printf '%s' "$q"; return 0 ;;
    esac
    q=$(ps -o ppid= -p "$q" 2>/dev/null | tr -d ' ')
  done
}

# When it started, so another program given the same number isn't taken for it.
born() { TZ=UTC ps -o lstart= -p "$1" 2>/dev/null; }

# Waits for ChatGPT to close, then says goodbye with this chat's own token. Ends
# by itself, saying nothing, once this chat's turn has ended (the next listener
# writes .teseo/turn), another chat listens, or the plugin is gone.
app_watch() {
  missed=0
  stop=$(( $(date +%s) + 21600 ))
  while [ "$(date +%s)" -lt "$stop" ]; do
    sleep "$every"
    if gone; then return; fi
    [ "$(cat "$t/turn" 2>/dev/null)" = "$turn" ] || return
    [ "$(tr -d ' \t\r\n' < "$t/watch-token" 2>/dev/null)" = "$token" ] || return
    if [ "$(born "$app")" = "$started" ]; then missed=0; continue; fi
    missed=$((missed + 1))
    [ "$missed" -ge 2 ] || continue
    for _ in 1 2 3 4 5 6; do
      status=$(curl -q -sS --max-time 10 -o /dev/null -w '%{http_code}' -H "Authorization: Bearer $token" -H "X-Teseo-Plugin: $build" -H "X-Teseo-Bye: app closed" "$site/api/outreach/watch" 2>/dev/null)
      case "$status" in 200 | 401) return ;; esac
      sleep "$every"
    done
    return
  done
}

every=$(printf '%s' "${TESEO_LISTEN_APP_SECONDS:-3}" | tr -dc '0-9')
[ -n "$every" ] && [ "$every" -gt 0 ] || every=3
turn="$$-$(date +%s)"
printf '%s' "$turn" > "$t/turn"

while :; do
  if gone; then exit 0; fi
  # Stopped meanwhile (the token forgotten, or another chat claimed it).
  [ -f "$t/watch-token" ] || exit 0
  [ "$(cat "$t/session" 2>/dev/null)" = "$sid" ] || exit 0
  token=$(tr -d ' \t\r\n' < "$t/watch-token")
  reply=$(curl -q -sS --max-time 10 -w '\n%{http_code}' -H "Authorization: Bearer $token" -H "X-Teseo-Plugin: $build" "$site/api/outreach/watch" 2>/dev/null)
  # Removed while the reply was on its way: whatever it brings stays on Teseo.
  if gone; then exit 0; fi
  status=$(printf '%s\n' "$reply" | tail -n 1)
  body=$(printf '%s\n' "$reply" | sed '$d')
  key=$(printf '%s\n' "$body" | sed -n 1p | tr -d '\r')
  if [ "$status" = "401" ] || { [ "$status" = "200" ] && [ "$key" = "unknown" ]; }; then
    rm -f "$t/watch-token" "$t/session"
    echo "Teseo stopped listening here. To start again, open Teseo and connect ChatGPT." >&2
    exit 0
  fi
  if [ "$status" = "200" ] && [ -n "$key" ] && [ "$key" != "idle" ] && [ "$key" != "bye" ] &&
    ! seen "$key"; then
    message=$(printf '%s\n' "$body" | sed 1d)
    message=${message#Teseo: }
    printf '%s' "$key" > "$t/seen-key"
    app=$(app)
    started=""
    [ -z "$app" ] || started=$(born "$app")
    if [ -n "$started" ]; then
      # In a group of its own, holding none of this hook's output: ChatGPT
      # neither waits for it nor takes it down with the hook.
      set -m
      (trap '' HUP; app_watch) </dev/null >/dev/null 2>&1 &
      set +m
    fi
    printf '{"decision":"block","reason":"Teseo: %s"}\n' "$(json_text "$message")"
    exit 0
  fi
  [ $(( $(date +%s) + poll )) -le "$end" ] || break
  sleep "$poll"
done

# Never sooner than the wait: errors don't make it loop fast.
left=$(( end - $(date +%s) ))
[ "$left" -gt 0 ] && sleep "$left"
if gone; then exit 0; fi
printf '{"decision":"block","reason":"Teseo: no work yet. Reply with the single word listening, call no tools, and end your turn."}\n'
exit 0
