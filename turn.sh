#!/usr/bin/env bash
# lazy-genius: runs one Codex turn, then prints what really happened.
#
#   turn.sh JOB TURN write [options]
#   turn.sh JOB TURN read  [options]
#   turn.sh JOB TURN undo
#
# Options: --after TURN, --budget TOKENS, --effort LEVEL, --image PATH, --model NAME, --network
# Run it from the project root. Write the task to JOB/task-TURN.md first.
set -u

die() { echo "turn.sh: $*" >&2; exit 2; }

[ $# -ge 3 ] || die "usage: turn.sh JOB TURN write|read|undo [options]"
job=$1 turn=$2 mode=$3
shift 3
case $job in '' | .* | *[!A-Za-z0-9._-]*) die "job name may only use letters, digits, dot, dash and underscore" ;; esac
case $turn in '' | *[!0-9]*) die "TURN must be a number" ;; esac
git rev-parse --is-inside-work-tree >/dev/null 2>&1 || die "not a git repository, run git init first"

dir="$HOME/Desktop/engineering-manager/$job"
mkdir -p "$dir" || die "cannot create $dir"

# Records every file in the project, uncommitted and untracked ones included.
# Works on a copy of the index, so git status stays exactly as it was.
snapshot() {
  local index="$dir/index-$turn" tree
  cp "$(git rev-parse --git-path index)" "$index" 2>/dev/null || rm -f "$index"
  if ! GIT_INDEX_FILE="$index" git add -A 2>"$dir/git-$turn.log"; then
    rm -f "$index"
    die "could not record the project, see $dir/git-$turn.log"
  fi
  tree=$(GIT_INDEX_FILE="$index" git write-tree) || exit 2
  rm -f "$index" "$dir/git-$turn.log"
  echo "$tree"
}

if [ "$mode" = undo ]; then
  export GIT_LITERAL_PATHSPECS=1 # routes such as app/[id]/page.tsx are names, not patterns
  [ -s "$dir/before-$turn.txt" ] || die "turn $turn has nothing recorded to undo"
  now=$(snapshot) || exit 2
  before=$(cat "$dir/before-$turn.txt") after=$now
  [ ! -s "$dir/after-$turn.txt" ] || after=$(cat "$dir/after-$turn.txt")
  cd "$(git rev-parse --show-toplevel)" || exit 2
  while IFS= read -r -d '' file; do
    git diff --quiet "$after" "$now" -- "$file" || die "$file changed again after turn $turn, nothing was undone"
  done < <(git diff -z --no-renames --name-only "$before" "$after")
  while IFS= read -r -d '' file; do
    if git cat-file -e "$before:$file" 2>/dev/null; then
      git restore --source="$before" -- "$file" && echo "restored $file"
    else
      rm -f -- "$file" && echo "removed  $file"
    fi
  done < <(git diff -z --no-renames --name-only "$before" "$after")
  exit 0
fi

# Only these options reach Codex. Anything else could open its sandbox.
previous="" budget=500000 options=()
while [ $# -gt 0 ]; do
  if [ "$1" = --network ]; then
    options+=(-c sandbox_workspace_write.network_access=true)
    shift
    continue
  fi
  case ${2:-} in '' | -*) die "unknown option or missing value: $1" ;; esac
  case $1 in
    --after) previous=$2 ;;
    --budget) budget=$2 ;;
    --effort | --model) options+=("$1" "$2") ;;
    --image) [ -f "$2" ] || die "no such image: $2"; options+=(-i "$2") ;;
    *) die "unknown option: $1" ;;
  esac
  shift 2
done
case $budget$previous in *[!0-9]*) die "--budget and --after take numbers" ;; esac
# Keep the effort from the user's Codex config. Without one, many models start at low.
case "${options[*]-}" in
  *--effort*) ;;
  *) sed '/^[[:space:]]*\[/q' "${CODEX_HOME:-$HOME/.codex}/config.toml" 2>/dev/null |
    grep -q '^[[:space:]]*model_reasoning_effort' || options+=(--effort high) ;;
esac

task="$dir/task-$turn.md" prompt="$dir/prompt-$turn.md" events="$dir/events-$turn.jsonl"
report="$dir/report-$turn.md" errors="$dir/errors-$turn.log"
[ -s "$task" ] || die "write the task to $task first"
[ ! -e "$events" ] || die "turn $turn already ran, use the next number"

case $mode in
  write)
    sandbox=workspace-write
    cat >"$prompt" <<EOF
FIRST STEP, before anything else: open a goal with create_goal from the goals namespace. If you do not see that tool, it is deferred: look in ALL_TOOLS, where it is called goals__create_goal.
- objective: "Every acceptance criterion in this task is met and proven, and every command under CHECKS passes." Add the numbered criteria. At most 4000 characters.
- token_budget: $budget
If the call fails, or the tool is not in ALL_TOOLS either, stop and reply only: GOAL NOT STARTED, plus the error.
Close the goal with update_goal when everything is proven, and only then. Write the final report after that.

RULES
- Finish the whole list, not a sample of it. No TODOs, stubs, fake data, temporary workarounds or "the rest is similar".
- Look before you change. If an item is already in place, leave it and report ALREADY EXISTED with file and line.
- Fix causes, not symptoms. Do not delete, skip or loosen tests, and do not hide errors to make a check pass.
- Run every command under CHECKS yourself. If one fails, fix the cause and run it again.
- If a check cannot run here because the sandbox blocks a network, port or browser, report it as NOT RUN and go on. The reviewer will run it.
- Stay inside the files the task allows. Do not commit, push or revert changes you did not make.
- Never write tokens, cookies or customer data into code, tests or logs.

FINAL REPORT
One line per criterion: number, DONE / ALREADY EXISTED / NOT DONE / NOT SURE, file and line, proof.
Then list everything you did not do, did not run or are not sure about.

THE TASK

EOF
    ;;
  read)
    sandbox=read-only
    cat >"$prompt" <<EOF
This is a read-only turn. Do not change files. Give file and line for every finding, and say what you did not check.

EOF
    ;;
  *) die "mode must be write, read or undo" ;;
esac
cat "$task" >>"$prompt"

resume=()
if [ -n "$previous" ]; then
  [ -s "$dir/session-$previous.txt" ] || die "turn $previous has no session to continue"
  resume=(resume "$(cat "$dir/session-$previous.txt")")
fi

if [ "$mode" = write ]; then
  before=$(snapshot) || exit 2
  echo "$before" >"$dir/before-$turn.txt"
  [ -s "$dir/start.txt" ] || echo "$before" >"$dir/start.txt"
fi

# Codex keeps its own log of the session. It is the only place that shows how a goal ended.
session_log() {
  [ -n "$1" ] && find "${CODEX_HOME:-$HOME/.codex}/sessions" -name "*$1.jsonl" 2>/dev/null | head -1
}
seen=0
if [ -n "$previous" ]; then
  log=$(session_log "${resume[1]}")
  [ -z "$log" ] || seen=$(wc -l <"$log")
fi

cut=""
codex exec --sandbox "$sandbox" ${options[@]+"${options[@]}"} --json -o "$report" \
  ${resume[@]+"${resume[@]}"} - <"$prompt" >"$events" 2>"$errors" &
pid=$!
trap 'cut=1; kill "$pid" 2>/dev/null' TERM INT HUP
wait "$pid"
code=$?
[ -z "$cut" ] || wait "$pid" 2>/dev/null
trap '' TERM INT HUP # finish the summary even if the signal comes twice

session=$(grep -o '"thread_id":"[^"]*"' "$events" | head -1 | cut -d'"' -f4)
echo "$session" >"$dir/session-$turn.txt"

took="$((SECONDS / 60))m $((SECONDS % 60))s"
echo "TURN $turn FACTS (from the logs, not from Codex's report)"
if [ -n "$cut" ]; then
  echo "result:   CUT OFF after $took, the work may be half done"
elif [ $code -ne 0 ]; then
  echo "result:   FAILED, exit code $code"
  sed -nE 's/.*"type":"turn\.failed".*"message":"(([^"\\]|\\.)*)".*/reason:   \1/p' "$events" | tail -1
  grep -v '^WARNING' "$errors" | grep -i 'error' | tail -2
else
  echo "result:   ended normally after $took"
fi

if [ "$mode" = write ] && { [ $code -eq 0 ] || [ -n "$cut" ]; }; then
  # Follow the goal calls in order: opened, refused, closed.
  log=$(session_log "$session") goal=unknown
  [ -z "$log" ] || goal=$(tail -n "+$((seen + 1))" "$log" | awk '
    /"type":"(function|custom_tool)_call"/ {
      if (/"name":"create_goal"/ || /create_goal[^a-z(]*\(/) state = "open"
      if (/update_goal[^}]*complete/) state = "complete"
      if (/update_goal[^}]*blocked/) state = "blocked"
    }
    /"type":"(function|custom_tool)_call_output"/ && /cannot create a new goal/ { state = "" }
    END { print state ? state : "none" }')
  if grep -q '^GOAL NOT STARTED' "$report"; then goal=none; fi
  case $goal in
    complete) echo "goal:     marked complete by Codex" ;;
    blocked) echo "goal:     BLOCKED, the report says why. Use a fresh session next." ;;
    none) echo "goal:     NOT STARTED, so nothing kept Codex working. Use a fresh session next." ;;
    unknown) echo "goal:     UNKNOWN, Codex's session log was not found. Rely on your own checks." ;;
    *) echo "goal:     NOT FINISHED, budget spent or cut off. Use a fresh session next." ;;
  esac
  turns=$(grep -c '"type":"turn.started"' "$events")
  [ "$turns" -le 1 ] || echo "quit early: $((turns - 1)) time(s), sent back to work by the goal"
fi

echo "commands Codex ran, with exit codes:"
sed -nE 's/.*"type":"item\.completed".*"type":"command_execution","command":"(([^"\\]|\\.)*)".*"exit_code":(-?[0-9]+|null).*/  [\3] \1/p' "$events" |
  awk '{ gsub(/\\\\/, "\001"); gsub(/\\[nt]/, " "); gsub(/\\"/, "\""); gsub(/\001/, "\\"); print }' |
  sed -E 's|^(  \[[^]]*\] )[^ ]*sh -lc |\1|' | cut -c1-300 | tail -40

if [ "$mode" = write ]; then
  after=$(snapshot) || exit 2
  echo "$after" >"$dir/after-$turn.txt"
  echo "files changed in this turn:"
  if [ "$before" = "$after" ]; then
    echo "  NONE"
  else
    git -c core.quotePath=false diff --no-renames --name-status "$before" "$after" | sed 's/^/  /'
  fi
  echo "this turn: git diff $before $after"
  echo "whole job: git diff $(cat "$dir/start.txt") $after"
fi
echo "report, read it last: $report"
[ $code -eq 0 ] || exit 1
