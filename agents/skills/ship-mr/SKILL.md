---
name: ship-mr
description: Take a finished change on a worktree branch to open merge requests without a human in the loop - prove it, check its blast radius, review it with the review model in a bounded loop, rerun the gates, push and open the merge requests, then stop. Use after the last code edit in either lane, from plan-orchestrate, or when the user says ship it or open the MR.
---

# ship-mr

Runs from the last code edit to open merge requests. A human merges and deploys. Project policy
(review model, push permission, merge request commands, published-text rules, surfaces that need a
blast radius) comes from `AGENTS.md` and its references. This skill never overrides a hard
boundary there.

## Grant

Invoking this skill on an approved change is the permission to: run every test, gate, browser
check and screenshot the proof needs; take the served stack with `bin/wt claim` and give it back;
commit on the task branch. Push and open the merge requests only when `AGENTS.md` says the agent
pushes on its own; otherwise stop before the push and ask. It never grants: merging, deploying,
production access, deleting data, force-pushing, or touching another branch.

## Files

In `.scratch/<feature>/` (quick lane: `.scratch/<branch slug>/`), never committed:

- `handoff.md`: current step, next action, open questions, merge request links. Rewrite it at the
  end of every step and before any stop.
- `decisions.tsv`: the decision log, format in `references/decision-log.md`.
- `evidence/`: `gates.md`, `review.md` (the review ledger), `ui.md`, screenshots.

## Steps

0. **Pickup.** If `handoff.md` exists, read it and the last rows of `decisions.tsv`, nothing else,
   and resume at its next action. The trail is authoritative: do not redo finished steps. Check
   only the claim you build on next, on the real artifact. If every merge request `handoff.md`
   links is merged, the work is over: delete `spec.md`, `critique.md` and `issues/`, keep
   `evidence/`, report and stop.
1. **Proof.** Every change in the diff has evidence you observed in this session: reproduce the
   failure, apply the change, watch the same reproduction pass; run the tests the project testing
   reference names. When a check fails, suspect the observation first (stale cache or build, the
   wrong checkout served, fake data from a mock) and only then the code. Script a check you will
   run twice. No way to prove a change: ask.
2. **Blast radius.** Only when the diff touches a surface `AGENTS.md` lists as needing it: run the
   `blast-radius` skill on the diff. A risk it proves real is a finding for step 3.
3. **Comments, then review loop.** First run the comments gate when `AGENTS.md` turns it on, so the
   reviewer reads the code that ships. After a review fix, run it on the lines the fix added, before
   the next round. Then `references/review-loop.md`. The review model is the one `AGENTS.md` names
   for review. If it errors or times out on every account `AGENTS.md` lists, stop: write
   `handoff.md`, report, do not review with another model. On a plan run by `plan-orchestrate`, a
   fix the review needs is a task there, not an edit here: see the review loop.
4. **Gate.** Run every other gate of the project testing reference for the touched surfaces, once,
   on the final revision. Gates that need the served stack run under a lease: `bin/wt claim <name>
   --wait` as a background command, wait for it with the harness wait tool (never poll), check
   `bin/wt status`, run the served gates in one batch saving each output to a file, then
   `bin/wt release <name>`. Read the outputs after the release and write one line per gate in
   `evidence/gates.md`.
   An edit after this step makes stale every gate it can affect: rerun those, not the rest. When
   unsure, or on a surface `AGENTS.md` marks as risky, rerun the gate.
5. **Ready gate.** All true on the final revision:
   - proof covers every change in the diff;
   - every required gate passed after the last edit that can affect it;
   - the review model reviewed the current diff, and no blocker or should is open: each is fixed or
     refuted with evidence (`references/review-loop.md`);
   - the branch holds only its own commits against its base, and against every other merge request
     target only its own commits plus commits already on its base (`git log`, commands in
     `AGENTS.md`);
   - the commit, the merge request body and their links pass the project's published-text rules.
   One fails and you cannot fix it yourself: ask.
6. **Ship.** Commit with the project format. Build the merge request body from the project
   template; its decisions section lists the main rows of `decisions.tsv` as
   decision and reason, with no word about who made them, and every refuted blocker or should as
   the concern and the evidence against it. Push and open every merge request with
   the commands in `AGENTS.md`, then run its post-open checks.
7. **Stop.** Write the merge request links into `handoff.md`, report, end the session. A later
   review comment, or the cleanup after the merge (step 0), starts a new session from `handoff.md`.

## When to ask

Use the harness question tool, with the context, the options and your recommendation first. Ask
only when:

- you cannot prove a change;
- the ready gate fails and you cannot fix it;
- a disputed blocker or should has no evidence that settles it;
- the next step is outside the grant;
- the goal is ambiguous in a way that changes the result, or the change grew a heavy trigger the
  lane rules send back to the user;
- a value `AGENTS.md` requires before the push is unknown (a task code, a target).

Everything else is reversible: decide with a sensible default, log the row, keep going.

## Report

Merge request links, final commit, gate lines, review rounds and outcome, blast radius verdict,
the decisions logged, remaining risks.
