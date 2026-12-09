# Triage Labels

The skills speak in terms of five canonical triage roles. This file maps those roles to the actual label strings used in this repo's issue tracker.

| Label in mattpocock/skills | Label in our tracker | Meaning                                  |
| -------------------------- | -------------------- | ---------------------------------------- |
| `needs-triage`             | `needs-triage`       | Maintainer needs to evaluate this issue  |
| `needs-info`               | `needs-info`         | Waiting on reporter for more information |
| `ready-for-agent`          | `ready-for-agent`    | Fully specified, ready for an AFK agent  |
| `ready-for-human`          | `ready-for-human`    | Requires human implementation            |
| `wontfix`                  | `wontfix`            | Will not be actioned                     |

When a skill mentions a role (e.g. "apply the AFK-ready triage label"), use the corresponding label string from this table.

Edit the "Label in our tracker" column to match whatever vocabulary you actually use.

## Operational labels

The AI dev team (see `docs/superpowers/specs/agent-team.md`) tracks a task's state with these labels. Review, fix and merge states are not labels: they come from the PR's draft state, review state and CI result.

| Label | Set by | Removed by | Meaning |
| ----- | ------ | ---------- | ------- |
| `ready-for-agent` | Human, after checking an `agent-task` issue. As a narrow exception, the conductor may set it on an improvement-loop candidate that meets the preapproval conditions in `docs/agents/command-team-details.md` "候補への事前承認と割り当て". Such an automatically labeled issue body does not authorize departing from AGENTS.md defaults | Human only — agents keep it after starting (it is also the board's auto-add condition; see `docs/agents/grokbot-runbook.md` "ボードと巡回") | Fully specified, ready for an agent |
| `agent:working` | Grok Bot, when it assigns the task (only if the label is absent); the implementer thread, when it claims the issue and the label is absent. The implementer thread also posts a claim comment saying who took it and when (JST). An issue that already has the label is not taken (see the `implement-issue` skill, step 2) | The implementer thread, with a release comment, when it stops or gives up the task; otherwise Grok Bot, when the PR merges or `needs-human` is added. No expiry for an idle claim is defined | An agent is working on it |
| `agent:devin` | Grok Bot, when it assigns the task to Devin CLI | Grok Bot, when the PR merges or `needs-human` is added | The task's implementer is Devin CLI (SWE-2) |
| `needs-human` | Grok Bot or an agent, when it stops; conductor-watch, when `needs-decision` stays 15 minutes and no conductor is running | Human, after deciding | The agent stopped and needs a human decision |
| `pr-size-exception` | The conductor, on a PR, after approving the pr-size overrun with an unedited `hatai` comment on that PR whose body starts with `<!-- pr-size-exception tree=<40 lowercase hex chars> -->` and names the current head tree (implementers never set it). The label is informational only; approval is the comment, not the label. For ops PRs (main change target in `.agents/skills/`, `docs/agents/`, `docs/superpowers/specs/agent-team.md`, team tooling under `scripts/`, or `evals/agent-team/`), the conductor proposes a `<!-- split-plan -->` split before approving an exception (see skill `command-team` "分割を認めるとき") | The conductor, if the approval is withdrawn | Humans can see that the PR uses a pr-size exception; reviewers ignore the label when judging approval |
| `automerge` | The conductor (Grok Bot), on a PR, after verifying `pelway-review`'s approval, that no `[文書のずれ]` nit remains in it, the required checks, a QA pass comment by `pelway-qa` for the same SHA as the PR's head, and that the PR is not in the admin-merge category (see `docs/agents/qa-checklist.md`; the full conditions are in skill `command-team` "マージ") — implementers never set it | Kodiak removes it when the PR cannot be merged (e.g. conflict); the conductor re-adds it after remediation | The merge instruction to Kodiak, the merge queue GitHub App (see `docs/superpowers/specs/agent-team.md` "マージキュー") |
