#!/usr/bin/env bash
# lazy-genius: decides what Claude may do without asking while it is the manager.
# Claude Code runs this before a tool call, only in chats where you typed /lazy-genius.
#
#   reading the notes folder               allowed without asking
#   writing .md files there                allowed without asking
#   turn.sh with plain arguments           allowed without asking
#   writing any other file                 blocked, that is Codex's job, scripts included
#   everything else                        Claude Code decides as usual
set -u

input=$(cat)

allow() {
  echo '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"allow","permissionDecisionReason":"lazy-genius"}}'
  exit 0
}

tool=$(printf '%s' "$input" | sed -nE 's/.*"tool_name": ?"([A-Za-z]+)".*/\1/p')

if [ "$tool" = Bash ]; then
  # The whole command has to match, so nothing can be chained to it.
  printf '%s' "$input" |
    grep -Eq '"command": ?"bash ~/\.claude/skills/lazy-genius/turn\.sh [A-Za-z0-9 ._/~-]+"' && allow
  exit 0
fi

path=$(printf '%s' "$input" | sed -nE 's/.*"(file|notebook)_path": ?"(([^"\\]|\\.)*)".*/\2/p' | sed -E 's|[\\/]+|/|g')
case $path in
  *..*) ;;
  "$HOME"/Desktop/engineering-manager/*)
    case $tool:$path in Read:* | *.md) allow ;; esac
    echo "Locked: Codex writes the scripts too. Put the cases in a task file and run it with turn.sh JOB N test." >&2
    exit 2
    ;;
  */Desktop/engineering-manager/*) exit 0 ;;
esac
[ "$tool" = Read ] && exit 0

echo "Locked: Codex edits project files, not you. Put this change in a Codex task." >&2
exit 2
