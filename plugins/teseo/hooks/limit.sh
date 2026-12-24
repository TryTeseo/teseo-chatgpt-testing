#!/bin/sh
# Teseo usage limit (PostModelRequest). Runs in the background after each
# request ChatGPT makes to its model, in every chat; it does nothing unless
# the request failed because the student's plan ran out of usage, in the chat
# that listens for Teseo (.teseo/session). Then it tells Teseo, with the time
# the limit ends, so the website can say so. The chat's listener can't: a turn
# the limit cuts off never reaches it. Windows twin: limit.ps1.

LC_ALL=C
export LC_ALL
input=$(cat)
case "$input" in *'"status":"failed"'* | *'"status": "failed"'*) ;; *) exit 0 ;; esac
case "$input" in *"usage limit"* | *"out of credits"* | *"spend cap"*) ;; *) exit 0 ;; esac

build="342106c37520"
site="https://testing.tryteseo.com"

field() {
  v=$(printf '%s' "$input" | plutil -extract "$1" raw -o - - 2>/dev/null) ||
    v=$(printf '%s' "$input" | tr '\n' ' ' | sed -n "s/.*\"$1\" *: *\"\\([^\"]*\\)\".*/\\1/p")
  printf '%s' "$v"
}

dir=$(field cwd)
[ -n "$dir" ] || dir=$PWD
t="$dir/.teseo"
[ -f "$t/workspace" ] && [ -f "$t/watch-token" ] || exit 0
sid=$(field session_id)
[ -n "$sid" ] && [ "$(cat "$t/session" 2>/dev/null)" = "$sid" ] || exit 0

w=$(tr -d ' \t\r\n' < "$t/workspace")
# Only a web address, as in listen.sh.
case "$w" in
  *@*) ;;
  https://* | http://127.0.0.1 | http://127.0.0.1[:/]* | http://localhost | http://localhost[:/]*) site=$w ;;
esac
site=${site%/}

# When it ends: the latest reset among the limits that are used up, from the
# chat's own record. 0 when it isn't there; Teseo then gives no time.
until=0
log=$(field transcript_path)
if [ -f "$log" ]; then
  until=$(tail -c 400000 "$log" | grep '"rate_limits"' | grep -E '"used_percent": *(100|99\.[5-9])' | tail -n 1 |
    grep -oE '"used_percent": *(100|99\.[5-9])[0-9.]*, *"window_minutes": *[0-9]+, *"resets_at": *[0-9]+' |
    sed 's/.*[^0-9]//' | sort -n | tail -n 1)
  [ -n "$until" ] || until=0
fi

token=$(tr -d ' \t\r\n' < "$t/watch-token")
curl -q -sS --max-time 10 -o /dev/null -H "Authorization: Bearer $token" -H "X-Teseo-Plugin: $build" -H "X-Teseo-Limit: $until" "$site/api/outreach/watch" 2>/dev/null
exit 0
