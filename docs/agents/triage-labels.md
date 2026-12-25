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
| `ready-for-agent` | Human, after checking an `agent-task` issue. As a narrow exception, the conductor may set it on an improvement-loop candidate that meets the preapproval conditions in `docs/agents/command-team-details.md` "候補への事前承認と割り当て". Such an automatically labeled issue body does not authorize departing from AGENTS.md defaults | `issue-closed-labels.yml`, when the issue closes; while the issue is open, human only — agents keep it after starting (it is also the board's auto-add condition; see `docs/agents/grokbot-runbook.md` "ボードと巡回") | Fully specified, ready for an agent |
| `agent:working` | Grok Bot, when it assigns the task (only if the label is absent); the implementer thread, when it claims the issue and the label is absent. The implementer thread also posts a claim comment saying who took it and when (JST). An issue that already has the label is not taken (see the `implement-issue` skill, step 2) | The implementer thread, with a release comment, when it stops or gives up the task; otherwise Grok Bot, when the PR merges or `needs-human` is added; `issue-closed-labels.yml`, when the issue closes. No expiry for an idle claim is defined | An agent is working on it |
| `agent:devin` | Grok Bot, when it assigns the task to Devin CLI | Grok Bot, when the PR merges or `needs-human` is added | The task's implementer is Devin CLI (SWE-2) |
| `needs-decision` | The conductor, on an Issue or PR, when a workflow is blocked while waiting for a decision routed through the conductor | The conductor, when it records the decision; for an Issue, the conductor's patrol replaces the label with `needs-human` after checking the 15-minute escalation condition, and conductor-watch also replaces it with `needs-human` only when there is no active conductor after 15 minutes. A PR-only label is outside that escalation because conductor-watch scans the Issue list | A workflow decision is pending conductor routing. On a PR it records a conductor-owned merge or reviewer decision wait without automatic escalation. Ordinary implementer stops use `needs-human` until Issue #603 is implemented |
| `needs-human` | Grok Bot or an agent, when it stops; the conductor, on an Issue, when it escalates an overdue `needs-decision`; conductor-watch, on an Issue, when `needs-decision` stays 15 minutes and no conductor is running | Human, after deciding | The agent stopped and needs a human decision |
| `automerge` | Nobody. Retired label of the former Kodiak merge queue; it does not put a PR in the queue. The conductor submits with a `/trunk merge` comment after verifying `pelway-review`'s approval, the required checks, a QA pass comment by `pelway-qa` for the same SHA as the PR's head (not needed for light-tier PRs that meet skill `command-team` "変更の段階"), and that the PR is not in the admin-merge category (see `docs/agents/qa-checklist.md`; the full conditions are in skill `command-team` "マージ") — implementers never submit | Human — deleting the label from GitHub is hatai's operation | None in the current workflow (see `docs/superpowers/specs/agent-team.md` "マージキュー") |

`.github/workflows/issue-closed-labels.yml` removes `ready-for-agent` and `agent:working` whenever an issue closes, however it was closed. Reopening does not restore them: a human re-adds `ready-for-agent`, and `agent:working` is added again when the task is assigned.
