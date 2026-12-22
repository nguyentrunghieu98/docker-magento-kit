---
name: plan-orchestrate
description: Execute an approved plan from .scratch/<feature>/ - run its tasks in dependency order with tdd-worker and ui-worker agents, then hand the branch to ship-mr up to open merge requests. Use when the user says to run, execute or implement a plan.
---

# plan-orchestrate

Runs a plan that `plan-create` produced and the user approved. The task format is in
`../plan-create/references/task-format.md`. Commands and gates come from the project references
`AGENTS.md` names. Git rules come from `AGENTS.md`.

## 0. Session and context

- One session runs one plan to its merge requests. Start a fresh session for the next plan.
- Keep `.scratch/<feature>/handoff.md` current: the step you are on, the tasks done and in
  progress, the next action, open questions. Rewrite it at the end of every step and before you
  stop. A new session or a session after compaction reads `handoff.md`, `spec.md` and the open
  task files, nothing else, before it acts.
- Keep your context for coordination: mostly task files, worker reports and gate output. Settle a
  code question yourself when a few reads answer it. Send `code-researcher` when it spans many
  files, and use its conclusion without repeating its search.
- Wait for a background worker with its completion notice or the harness wait tool. Never poll
  with `sleep`, `until` loops or repeated status calls. Look up the harness model list once per
  session.
- When the harness has a user-typed `/goal` command, show the user once at the start, ready to
  paste: `/goal Stop when ship-mr prints both merge request URLs or plan-orchestrate prints
  TASKS_BLOCKED`. A skill cannot start `/goal` itself. The condition names both ends so a blocked
  run ends the goal instead of demanding progress that cannot happen.

## 1. Check

- `spec.md` says `Status: approved` and has a `Branch:` line. No open Critical question.
- The checkout of that branch exists (use the command `AGENTS.md` names). Do not switch the
  served checkout unless a gate needs it.
- Run the project's test runner in its info or dry-run mode when it has one, and keep the output
  for the workers.

## 2. Task loop

A task is **ready** when its `Status` is `ready-for-agent`, every `Blocked by` task is `done`,
and its `Files` do not overlap a task in progress. The approved plan is the approval for every task in it,
`Serial: yes` included.

Repeat until no task is ready and none is in progress:

- Set each ready task to `in-progress` and start one `tdd-worker` per task. Run them in parallel
  when the harness has background agents, otherwise one after another. Schedule on each report,
  not in rounds: when a worker reports, update its task, then start every task that just became
  ready while the other workers keep running. A task retried after `TASK_FAILED` is ready again
  at once. A `Serial: yes` task runs alone. Start a role by its agent type when the harness has one (Claude Code, `.claude/agents`),
  otherwise read `.agents/agents/<role>.md`, drop the frontmatter, and pass the body plus the task
  details to the subagent tool.
- A task with `ui:` requirements goes to `ui-worker` instead, and runs alone: wait until no task
  is in progress. Do not claim the served stack for it: the worker claims it only around its
  served batches and releases it after each. When the task ends, done or failed, run
  `bin/wt lease`; if the checkout still holds it, `bin/wt release <name>`. Never ask before
  switching.
- Give each worker everything it needs, it does not see this conversation: the Docker root, the
  checkout name and path, the task file path, the test-runner output, and the full text of the
  project references the task needs. A `ui-worker` also gets the plan's `evidence/` path, the UI
  testing reference and the UI rules file.
- On `TASK_COMPLETE`: check the task file has every requirement ticked with a real result line,
  then set `Status: done`. For a `ui:` requirement check the screenshot exists and its line in
  `evidence/ui.md` says PASS. Open the image only when the line is missing, FAIL or does not match
  the requirement.
- On `TASK_FAILED: <reason>`: add the reason under `## Comments`, increment `Retry`, log a row in
  `decisions.tsv`, set it back to `ready-for-agent` and start a fresh worker with the original
  brief, the earlier reports and what to change. There is no retry cap. When two retries fail the
  same check on one premise, test that premise directly (send `code-researcher`) before the next.
- `TASK_FAILED: prerequisite <message>` is not a failed attempt: a test run that exits 2 (for
  example a lockfile mismatch), a checkout that is not served, a page that needs a login nobody
  gave. Stop that task and report it to the user, do not count a retry.

When nothing is ready and tasks remain: print `TASKS_BLOCKED` with each blocked task and its
reason, and stop.

## 3. Standards (optional)

Only when `AGENTS.md` turns `standards-enforcer` on: run it once on the whole diff.

## 4. Ship

When every task is `done`, run the `ship-mr` skill on the branch: proof, blast radius, review loop,
comments gate, final gates, commit, push and merge requests, stop. A review fix it needs is a new
task (`ready-for-agent`, `Blocked by: None`) run through step 2, then `ship-mr` resumes from
`handoff.md` at the next review round. The session stops at open merge requests; the cleanup after
the merge is `ship-mr` step 0 in a later session.
