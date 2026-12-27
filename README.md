# lazy-genius

> Codex is a lazy genius. This skill is its manager.

A Claude Code skill that puts Claude in charge and Codex on the keyboard. Claude plans the work, hands it out in small pieces, checks every result itself, and sends it back until it is actually finished. Claude never touches the code.

```
/lazy-genius the orders and users pages are broken on mobile
```

## Why

Codex writes great code. It also likes to stop early. Ask it to fix five pages and you may get one fixed page, a TODO and a very confident "done".

lazy-genius treats "done" as a claim. Proof is a diff Claude has read, a test Claude has run, and a screen Claude has looked at.

## What keeps Codex working

- **Stopping early is not enough.** Every coding turn runs in Codex's own [goal mode](https://developers.openai.com/codex/use-cases/follow-goals/). If Codex stops while the goal is still open, it is sent straight back to work. A token budget keeps that from going on forever.
- **Its report is read last.** Claude first gets the facts from the logs: which commands really ran, how they ended, which files changed and how often Codex tried to quit.
- **Everything is counted.** "All pages" becomes a full list before the work starts, and the same search runs again afterwards.
- **Bad turns can be taken back.** One command returns the files to how they were before that turn, your uncommitted work included.
- **The manager cannot cheat either.** A hook blocks Claude from editing project files, so every fix goes through Codex and gets reviewed.

An example of what Claude sees after a turn:

```
TURN 1 FACTS (from the logs, not from Codex's report)
result:   ended normally after 14m 20s
goal:     marked complete by Codex
quit early: 2 time(s), sent back to work by the goal
commands Codex ran, with exit codes:
  [1] 'npm test -- orders'
  [0] 'npm test -- orders'
  [0] 'npx tsc --noEmit'
files changed in this turn:
  M  src/pages/orders.tsx
  M  src/pages/users.tsx
  A  src/pages/orders.test.tsx
```

## Shortcuts it looks for

- Only the first of several pages was fixed
- "Added" something that was already there
- "All tests pass" when no test ran, or the last run failed
- TODOs, empty functions, fake data, hard-coded values
- Deleted, skipped or weakened tests
- Hiding the symptom: swallowed errors, `!important`, `any`, `eslint-disable`

## Install

You need [Claude Code](https://code.claude.com/docs), a recent [Codex CLI](https://github.com/openai/codex) and a project in a git repository.

```bash
npm install -g @openai/codex
codex login
git clone https://github.com/yucOx/lazy-genius ~/.claude/skills/lazy-genius
```

Type `/lazy-genius` in Claude Code. If it is not in the list, run `/reload-skills`.

There is nothing else to set up. In chats where you type `/lazy-genius`, `guard.sh` approves Codex turns and Claude's own notes for you, so the work does not stop to ask. Your tests and other commands follow your normal Claude Code permissions. If auto mode still asks about Codex turns, add `Bash(bash ~/.claude/skills/lazy-genius/turn.sh *)` and `Edit(~/Desktop/engineering-manager/**)` to `permissions.allow` in `~/.claude/settings.json`.

To update:

```bash
git -C ~/.claude/skills/lazy-genius pull
```

## Usage

| You want to | Type |
| --- | --- |
| Start a job | `/lazy-genius fix the checkout page, the total is wrong` |
| Give it the next job | Just write it in the same chat |
| Allow commits | `/lazy-genius ... you may commit and push` |
| Pick up an unfinished job | `/lazy-genius continue where you left off` |
| Get a second opinion | "Talk to Codex about this and decide together" |
| Take back a bad turn | "Undo the last Codex turn" |

- **Long task?** Type `/lazy-genius` yourself, then paste the task after it. If you paste both together, Claude Code may treat the command as plain text. If it asks whether to use the skill, say yes.
- **Is it on?** Claude says so in the first line of its first reply. No such line means the skill did not start.
- **How long does it stay on?** For the whole chat. After `/clear`, in a new chat, or when you come back with `claude --resume`, type the command again.

Claude replies in the language you write in.

## Ground rules

- Claude does not edit project files, not even one line.
- Codex never commits, pushes or deploys. Claude does so only with your permission.
- Migrations, deleting data, force pushes and new paid services always need your OK.
- Your uncommitted work is left alone.
- Production is read-only.
- Codex runs in its sandbox, never with full access.

## What it can access

Read this before you install:

- To check pages behind a login, Claude uses your browser session or cookies without asking each time.
- Tokens, cookies and customer data are passed to Codex without asking when a task needs them. They must not be written into code, tests or commits.
- Tasks, reports and logs are saved in `~/Desktop/engineering-manager/`, one folder per job. They can contain that data too.
- The script reads Codex's own session log to see how a goal ended, and keeps snapshots of your project in your local `.git` folder. Nothing is committed.
- In those chats, `guard.sh` approves two things without asking: running `turn.sh`, and reading or writing the notes folder. It blocks Claude from editing any other file.

Want it stricter? Edit the "Your limits" section in `SKILL.md`.

## Good to know

- After you run `/lazy-genius`, Claude cannot edit project files in that chat. Start a new chat or use `/clear` to lift the lock.
- It uses both your Claude and your Codex limits, often a lot. For a one-line change or a blog post, skip it.
- Codex uses the reasoning effort from your Codex config. If you have not set one, it runs at `high`, because many models start at `low`.
- The lock covers Claude's edit tools. The other rules are instructions, so read the final diff before you ship.
- Tested on Linux with Claude Code 2.1.358 and Codex CLI 0.180.0. Reports from macOS and Windows (Git Bash) are welcome.

## Contributing

Caught Codex taking a shortcut that is not on the list? Open an issue and tell the story.

## License

MIT

Not affiliated with OpenAI or Anthropic.
