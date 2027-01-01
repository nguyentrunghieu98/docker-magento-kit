# Review loop

One reviewer, the review model `AGENTS.md` names, started fresh each round (`delegate_task` with
`role: review` in T3; a native subagent elsewhere). Do not edit the scoped files while a round runs.
Wait for its notice; never poll. A timeout, an error or no reply is not approval: stop.

## Budget

3 rounds. 5 when the diff touches a surface `AGENTS.md` marks as stateful or risky (stock, orders,
payments, sync to another system, concurrency) and a blocker or should is still open with evidence.
Stop early when a round returns only nits. Budget end is not approval: a blocker or should still open
without refuting evidence goes to the user.

## Round 1 brief

```
Review only. Do not edit, commit, push, comment, or start subagents.
Repo: <checkout path> Base: <merge-base sha with the branch's base> Intent: <1-2 sentences>
Out of scope: <...> Checks: <gate lines> Blast radius: <verdict or N/A> Decisions: <path to decisions.tsv>
See: git diff <base>; git status --short (read untracked files).
Read the surrounding code. Find bugs, broken callers, mismatch with intent. Skip style unless it
hides a bug. Hold to the smallest change; flag code, guards or tests the intent does not need.
Ask for a test only when you name the realistic regression existing checks miss.
blocker = intended case wrong. should = real bug callers will hit. nit = the rest.
Reply:
VERDICT: APPROVE or CHANGES
S1 [blocker|should|nit] <file>:<line> <claim>. Fix: <suggestion>
```

## Answering

Check each finding and its severity yourself. Agree: smallest fix, with proof. On a plan run by
`plan-orchestrate`, do not edit: write the fix as a new task (`ready-for-agent`,
`Blocked by: None`), record the next round in `handoff.md`, and hand back to its task loop; the
next round starts once that task is `done`. Disagree: say why with `file:line`, a test or output. A
run refutes a finding only when it ran the way production does (same store or area, user, entry
point and data shape). That evidence refutes the finding: log a row in `decisions.tsv` and go on,
even if the reviewer keeps the claim. An opinion is not evidence. Nit or out of scope: decline in
one line, list as follow-up.
If review grew the diff, cut first. Never agree just to end the loop. Ledger in
`evidence/review.md`: id, severity, outcome, evidence.

## Later rounds

Only while budget remains and a blocker or should is open (a refuted one is not), or behavior changed after the last
approval. Send the round 1 brief, the ledger, and the change since the last round; ask for open ids
and changed code only.

## Done

Done: the current diff was reviewed, and the verdict is `APPROVE` or every blocker or should left is
refuted with evidence in the ledger and `decisions.tsv`. Stuck: a blocker or should neither fixed nor
refuted at budget end, or evidence that does not settle it: ask the user with both sides in 2-3
lines each.
Published text never names the review model or tool.
