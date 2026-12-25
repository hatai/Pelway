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
| `ready-for-agent` | A daily decision-maker (`AGENTS.md` "Daily decisions"), after checking an `agent-task` issue. The conductor does not set it on its own judgment; for an improvement-loop candidate it asks a daily decision-maker (see `docs/agents/command-team-details.md` "候補への事前承認と割り当て") | `issue-closed-labels.yml`, when the issue closes; while the issue is open, daily decision-makers only — agents keep it after starting (it is also the board's auto-add condition; see `docs/agents/grokbot-runbook.md` "ボードと巡回") | Fully specified, ready for an agent |
| `agent:working` | Grok Bot, when it assigns the task (only if the label is absent); the implementer thread, when it claims the issue and the label is absent. The implementer thread also posts a claim comment saying who took it and when (JST). An issue that already has the label is not taken (see the `implement-issue` skill, step 2) | The implementer thread, with a release comment, when it stops or gives up the task; the implementer thread or Grok Bot, when the PR merges; Grok Bot, when `needs-human` is added; `issue-closed-labels.yml`, when the issue closes. No expiry for an idle claim is defined | An agent is working on it |
| `agent:devin` | Grok Bot, when it assigns the task to Devin CLI; the Devin CLI implementer thread, when it claims the issue and the label is absent | The implementer thread, when it stops or gives up the task, or another agent's thread, when it claims the issue; Grok Bot, when the PR merges, `needs-human` is added, or the task is reassigned to another agent | The task's implementer is Devin CLI (SWE-2) |
| `agent:claude` | Grok Bot, when it assigns the task to Claude; the Claude implementer thread, when it claims the issue and the label is absent | The implementer thread, when it stops or gives up the task, or another agent's thread, when it claims the issue; Grok Bot, when the PR merges, `needs-human` is added, or the task is reassigned to another agent | The task's implementer is Claude |
| `needs-decision` | The conductor, on an Issue or PR, when a workflow is blocked while waiting for a decision routed through the conductor | The conductor, when it records the decision; for an Issue, the conductor's patrol replaces the label with `needs-human` after checking the 15-minute escalation condition, and conductor-watch also replaces it with `needs-human` only when there is no active conductor after 15 minutes. A PR-only label is outside that escalation because conductor-watch scans the Issue list | A workflow decision is pending conductor routing. On a PR it records a conductor-owned merge or reviewer decision wait without automatic escalation. Ordinary implementer stops use `needs-human` until Issue #603 is implemented |
| `needs-human` | Grok Bot or an agent, when it stops; the conductor, on an Issue, when it escalates an overdue `needs-decision`; conductor-watch, on an Issue, when `needs-decision` stays 15 minutes and no conductor is running | A daily decision-maker, after deciding; hatai, when the decision is reserved for hatai (`AGENTS.md` "Reserved for hatai") | The agent stopped and needs a human decision |

`.github/workflows/issue-closed-labels.yml` removes `ready-for-agent` and `agent:working` whenever an issue closes, however it was closed. Reopening does not restore them: a daily decision-maker re-adds `ready-for-agent`, and `agent:working` is added again when the task is assigned.
