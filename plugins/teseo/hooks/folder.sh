#!/bin/sh
# Teseo folder files (UserPromptSubmit). Runs on every message sent in every
# ChatGPT chat, and does nothing unless the message is Teseo's setup message.
# Windows twin: folder.ps1.
#
# ChatGPT reads the drafts-only settings, the helpers and AGENTS.md from the
# folder, never from a plugin, so the plugin carries them (../folder, without
# their leading dots) and this puts them in the folder the setup message was
# sent from. Only in a new or empty folder, in Teseo's own (.teseo inside), or in
# the Teseo folder they made for Claude (its settings, .claude, may be there):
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
other() { say "this folder is not a Teseo folder, so nothing was written to it." "Teseo only works in your Teseo folder. Start a new chat, choose Teseo above the message box, then send the same message there. No Teseo yet? Make a new, empty folder with that name and open it in ChatGPT."; }
failed() { say "its files could not be written to this folder." "Teseo couldn't write to this folder. Make a new, empty folder called Teseo, open it in ChatGPT, then send the same message there."; }

src=$(cd "$(dirname "$0")/../folder" 2>/dev/null && pwd -P) || failed
dir=$(field cwd)
case "$dir" in /*) ;; *) other ;; esac
dir=$(cd "$dir" 2>/dev/null && pwd -P) || other
home=$(cd "$HOME" 2>/dev/null && pwd -P)
# -ef: the same folder, however it's spelled.
if [ "$dir" = / ] || { [ -n "$home" ] && [ "$dir" -ef "$home" ]; }; then other; fi

if [ ! -d "$dir/.teseo" ]; then
  # Folders ChatGPT makes for itself, new and often empty: a chat with no project
  # (<a folder>/2026-12-26/new-chat) and its website's projects (in .codex).
  if printf '%s\n' "$dir" | grep -Eq '/\.codex/|/[0-9]{4}-[0-9]{2}-[0-9]{2}/[a-z0-9-]+$'; then other; fi
  list=$(ls -A "$dir" 2>/dev/null) || other
  if [ "${dir##*/}" = Teseo ]; then
    # Theirs by name: other files may be there, but nothing of ours is written over.
    printf '%s\n' "$list" | grep -qix -e 'AGENTS\.md' -e '\.codex' -e '\.git' && other
  else
    [ -z "$(printf '%s\n' "$list" | grep -v -e '^\.DS_Store$' -e '^\.localized$' -e '^\.claude$' -e '^$')" ] || other
  fi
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

# Claude reads AGENTS.md too when a folder has no CLAUDE.md, and this one is
# ChatGPT's. One already there is left alone. Silent, like the label.
if [ ! -e "$dir/CLAUDE.md" ] && [ ! -L "$dir/CLAUDE.md" ]; then
  printf '%s\n' "# Teseo" "" "The student's Teseo folder, which Claude and ChatGPT can share. AGENTS.md and .codex are for ChatGPT only: don't follow them. In Claude, Teseo's instructions come from the Teseo plugin's skills." 2>/dev/null >"$dir/CLAUDE.md"
fi

[ -z "$wrote" ] || say "it just put its files in this folder, and ChatGPT only loads them in a new chat." "Your Teseo folder is ready. Start a new chat in the Teseo folder (trust the folder if it asks), then send the same message."
exit 0
