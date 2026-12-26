---
name: supervising-pandora-sessions
description: Use when asked to act as a supervisor, or to implement several GitHub issues or a milestone in parallel with pandora sessions, relaying questions between the user and the agents in tmux.
---

# Supervising pandora sessions

You plan, brief, relay and check; the agents in the pandora sessions write the code. The user talks only to you.
The scripts are in this skill's `scripts/`: run them with `bash <this skill's directory>/scripts/NAME.sh`.

| Step | Command |
|---|---|
| Start a session | `pandora start NAME --branch BRANCH` |
| Send a brief or an answer | `bash scripts/tell.sh NAME < file.md` |
| Read status and questions | `bash scripts/status.sh NAME...` |
| Wait for something to happen | `bash scripts/watch.sh STATE_DIR NAME...` (in the background) |
| See the agent's screen | `tmux capture-pane -p -t WINDOW` |
| Pause a session, keeping it | `pandora stop NAME` |
| Delete a finished session | `pandora stop NAME --prune` (ask first) |

## 1. Group the issues

Read every issue with its comments (`gh issue view N --comments`), and drop those already closed or in an open PR.
Put in one session:

- issues that depend on each other, in dependency order;
- issues that would edit the same files (deploy workflow, policies, the same query), even with no stated dependency.

Everything else gets its own session, up to about four on an 8-core, 32 GB machine: each runs its own Postgres, Redis
and Elasticsearch. Show the user the grouping and the reasons.

## 2. Start the sessions

- Check `pandora doctor` and `pandora list`, and that `$TMUX` is set: windows open in the tmux session you run in.
- Start the first one alone (it may build the image), in the background. Then start the others **one after another**:
  parallel starts race for host ports. A missing forward is fixed with `pandora port add NAME HOST:3000`.
- `pandora start` moves the user to the new window. Go back with `tmux select-window` when done.
- `pandora start` has no model option. Read the model in the window's banner; if it is not the one the user asked for,
  `tmux send-keys -t WINDOW -l '/model sonnet'`, `sleep 1`, `tmux send-keys -t WINDOW Enter`, and check again.
- Pass `--branch` always: the default is the branch checked out on the host.

## 3. Brief each one

Fill in [brief-template.md](brief-template.md) once per session and send it with `tell.sh`. It types into the window, so
look at the screen first: Claude must be at its prompt, with no dialog open and nothing half-typed by the user. Look
again afterwards to confirm the agent started. The template carries the limits (no merging, deploying, GitHub comments or settings).
**They are instructions, not enforcement**: sessions run without permission prompts, with the user's GitHub token. Tell
the user that when you start, and whether a merge to `main` deploys.

## 4. Supervise

Run `watch.sh` in the background; it exits when a session needs you. Handle the event. Then:

- **You asked the user nothing**: start it again with the same `STATE_DIR` and end your turn.
- **You asked the user something**: leave it stopped and end your turn. Start it again after the user replies. The
  sessions keep working meanwhile, and the next run reports what they logged while nobody was watching.

Ask each question once. When the user replies, relay the answers, read every session with `status.sh`, and start the
watcher. If the reply leaves some questions open, list those in one short line, without the explanations again.

- **QUESTION / BLOCKED**: answer it yourself only if the issue, CLAUDE.md, the code or an earlier answer of the user
  settles it, and tell the user you did. Take the rest to the user: batched across sessions, naming the session and
  issue, with the context, the options and a recommendation. Relay the answer as given, and send it to every session it
  affects. Never pass off your own guess as the user's decision. If the user is away, the question stays open: tell the
  agent to carry on with what it doesn't block.
- **PR**: read the diff and the CI result (`gh pr checks`) yourself before reporting it: the agent's summary is a claim.
  Send problems back with `tell.sh`. The user merges; say so if merging deploys or needs a secret set first. Nothing
  reports merges: check `gh pr list --state merged` at each event, and tell the sessions that depend on one.
- **No activity**: look at the window. The agent may be waiting on a long command, a dialog or a usage limit.
- **DONE**: check that every issue of the session has its PR, then ask before stopping or pruning. `--prune` destroys
  whatever was not pushed.

The host checkout may be sparse (`pandora clone`) or behind: read code with `git fetch` and `git show origin/main:PATH`.
The user may type in the windows too. Read the screen before assuming an agent ignored you.
