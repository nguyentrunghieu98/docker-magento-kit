# Decision log

`decisions.tsv`, tab-separated, header `ts	phase	decision	why	evidence	result`. One row per
decision point, not per action: a lane chosen, a fork taken, a task done with its check, a retry and
its trigger, a finding declined, a gate result, a blocker. Cells are one line; evidence is a pointer
(commit, `file:line`, `evidence/...` path), never prose. Write in the project's language.

Append only. A wrong row gets a new row that supersedes it. A new session first appends a row with
phase `start` naming the session. Before the report, walk this session's rows: each maps to a real
action and its evidence resolves; add a row for any unlogged pivot.

## Pause

Asked to stop, or about to: finish or back out of the current step, commit edits as one local
`wip:` commit (never pushed), rewrite `handoff.md` (intent, done and verified, state, next action,
key files, gotchas), release any `bin/wt` lease.
