#!/bin/sh
# Teseo folder files (UserPromptSubmit). Runs on every message sent in every
# ChatGPT chat, and does nothing unless the message is Teseo's setup message.
# Windows twin: folder.ps1.
#
# ChatGPT reads the drafts-only settings, the helpers and AGENTS.md from the
# folder, never from a plugin, so the plugin carries them (../folder, without
# their leading dots) and this puts them in the folder the setup message was
# sent from. Only in a new or empty folder, or in Teseo's own (.teseo inside):
# any other folder is the student's and is never written to. What it prints
# reaches the chat as a note. Nothing to change prints nothing.

LC_ALL=C
export LC_ALL
input=$(cat)

# plutil (built into macOS) reads the JSON's top level; sed is the fallback.
field() {
  v=$(printf '%s' "$input" | plutil -extract "$1" raw -o - - 2>/dev/null) ||
    v=$(printf '%s' "$input" | tr '\n' ' ' | sed -n "s/.*\"$1\" *: *\"\\([^\"]*\\)\".*/\\1/p")
  printf '%s' "$v"
}

case "$(field prompt | tr '\n\t' '  ' | sed 's/^ *//')" in
  "Set up Teseo: call get_instructions with name setup"*) ;;
  *) exit 0 ;;
esac

say() {
  printf '{"hookSpecificOutput":{"hookEventName":"UserPromptSubmit","additionalContext":"Note from the Teseo plugin: %s Do not set anything up now. Call no tools. Reply with only this: %s"}}\n' "$1" "$2"
  exit 0
}
other() { say "this folder is not a Teseo folder, so nothing was written to it." "Teseo only works in your TeseoGPT folder. Start a new chat, choose TeseoGPT above the message box, then send the same message there. No TeseoGPT yet? Make a new, empty folder with that name and open it in ChatGPT."; }
failed() { say "its files could not be written to this folder." "Teseo couldn't write to this folder. Make a new, empty folder called TeseoGPT, open it in ChatGPT, then send the same message there."; }

src=$(cd "$(dirname "$0")/../folder" 2>/dev/null && pwd -P) || failed
dir=$(field cwd)
case "$dir" in /*) ;; *) other ;; esac
dir=$(cd "$dir" 2>/dev/null && pwd -P) || other
home=$(cd "$HOME" 2>/dev/null && pwd -P)
# -ef: the same folder, however it's spelled.
if [ "$dir" = / ] || { [ -n "$home" ] && [ "$dir" -ef "$home" ]; }; then other; fi

if [ ! -d "$dir/.teseo" ]; then
  list=$(ls -A "$dir" 2>/dev/null) || other
  [ -z "$(printf '%s\n' "$list" | grep -v -e '^\.DS_Store$' -e '^\.localized$' -e '^$')" ] || other
fi

# A link in place of one of these folders would lead the files elsewhere.
for d in .teseo .codex .codex/agents; do
  [ ! -L "$dir/$d" ] || failed
  # .teseo comes first: a write cut short is still recognised as Teseo's.
  mkdir -p "$dir/$d" 2>/dev/null || failed
done

wrote=
# Each file swapped in whole. The marker the other hooks look for goes last.
put() {
  [ -f "$src/$1" ] || failed
  [ ! -d "$dir/$2" ] || failed
  if [ ! -L "$dir/$2" ] && cmp -s "$src/$1" "$dir/$2"; then return 0; fi
  cp "$src/$1" "$dir/$2.new" 2>/dev/null && mv -f "$dir/$2.new" "$dir/$2" 2>/dev/null || failed
  wrote=1
}
put AGENTS.md AGENTS.md
put codex/config.toml .codex/config.toml
for f in "$src"/codex/agents/*.toml; do
  put "codex/agents/${f##*/}" ".codex/agents/${f##*/}"
done
put teseo/workspace .teseo/workspace

# The label Teseo's website opens this folder by: ChatGPT finds a project by its
# git origin (CHATGPT_FOLDER_ORIGIN in src/lib/pairing.ts). An empty repository,
# HEAD last as git goes by it; the address never exists, so nothing is contacted.
# A repository already there is left alone. Nothing depends on it, so a failure
# is silent, and it's no reason for a new chat.
git="$dir/.git"
if [ ! -L "$git" ] && [ ! -e "$git/HEAD" ] && [ ! -L "$git/HEAD" ]; then
  {
    mkdir -p "$git/objects" "$git/refs" &&
      printf '[core]\n\trepositoryformatversion = 0\n\tbare = false\n[remote "origin"]\n\turl = https://teseo.invalid/teseo/teseogpt.git\n' >"$git/config" &&
      printf 'ref: refs/heads/main\n' >"$git/HEAD"
  } 2>/dev/null
fi

[ -z "$wrote" ] || say "it just put its files in this folder, and ChatGPT only loads them in a new chat." "Your TeseoGPT folder is ready. Start a new chat in the TeseoGPT folder (trust the folder if it asks), then send the same message."
exit 0
