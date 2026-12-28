# Pelway

## Rules and defaults

The rules in this file are divided into hard rules and defaults. References and descriptions of current state that are not rules go in `Guidance`. A rule's strength is determined by the section it belongs to, not by its wording.

Hard rules are rules an agent cannot change on its own. They are limited to rules that protect human control and auditability — the ability to check decisions and evidence after the fact — safety and security, external commitments, and irreversible operations. When a hard rule conflicts with a task prompt, an Issue, a review, a skill, or a doc, stop work, name the conflicting rule, and wait for hatai's judgment. A rule whose strength is unclear is treated as a hard rule until a decision changes its classification.

Defaults are rules you follow when no explicit instruction says otherwise. When hatai's direct instruction, a decision comment authored by hatai, or the body of an Issue that hatai labeled `ready-for-agent` departs from a default, follow that instruction. The same label set by another daily decision-maker does not set aside a default. Instructions from the conductor, an implementer, or a reviewer alone do not set aside a default. When you depart from a default, record which default, the authorizing instruction, and the scope: in the implementer memo and the PR body for implementation, in the investigation report for investigations, in the final reply for other work.

Permanently changing a rule or its classification requires hatai's explicit decision, verifiable as a `ready-for-agent` label set by hatai on an Issue stating the change or as a decision comment authored by hatai. A one-off operational exception applies only where the rule itself names the exception procedure and its decision-maker; otherwise wait for the same decision as a permanent change. Changing this section requires the same decision.

## Hard rules

### Prior art first

- Before implementing a feature you are unfamiliar with, present the approaches to the user as options, each with what to adopt and what to drop and why, and wait for their choice.
- Implement the chosen approach in this codebase's own code: borrow the design, write the code fresh.
- Searching GitHub with `gh search repos` and `gh search code` is allowed even where an agent's network access is otherwise restricted.
- An agent running autonomously (no user in the session) waits for the choice this way: it posts the comparison as a comment on the issue, adds the `needs-human` label, and stops.

### Code over docs

- When a repository's documentation and its existing code disagree, in your final reply point out each inconsistency you found between the documentation and the code.

### LLM judges

- Where an evaluation turns on the meaning of natural language or on factual claims, judge it with an LLM and an explicit, version-controlled rubric, calibrated on reviewed examples — never by scoring the text with keyword lists or regular expressions.
- Deterministic assertions are limited to observable effects and structured output contracts.
- Judge calls are reported with their cost stated separately, and a judge error counts as "cannot judge", never as a pass.
- Name and describe a wording pin as a presence check; the meaning is judged by the LLM judge or, until one runs for that document, by the reviewer reading the quoted passage.

### Agent workflow

- The AI dev team follows `docs/superpowers/specs/agent-team.md`. That document defines the team roster; `agent-team.policy.toml` is the shared immutable policy (roles, review instances, effort options, labels, constraints, `[decision_makers]`, and `[external_participants]`), and untracked `agent-team.toml` (template: `agent-team.toml.example`, generated/updated via `mise run agent-team:init` / `mise run agent-team:update`) holds per-machine agents, models, and limits.
- Issues for the team are written with the `write-issue` skill.
- Bug and incident reports whose cause is not yet understood go through an investigation thread (the `investigate-bug` skill) before filing.
- The report is published as a report-only Draft PR, and the conductor reads the report on that PR.
- The conductor decides whether to file, and a daily decision-maker approves with `ready-for-agent`.
- The report PR is reviewed and merged regardless of the filing decision, so the report stays on main.
- Implementer threads follow the `implement-issue` skill and leave an implementer memo, which is waived only for a light-tier PR (see the `command-team` skill, "変更の段階") that finishes without stopping; reviewer threads follow the `review-pr` skill.
- The conductor (Grok Bot, or a substitute agent named by the human) follows `docs/agents/grokbot-runbook.md` for events and the `command-team` skill for routing, escalation, merging, the improvement loop, and substitution.
- Shared rules and skills live only where every tool reads them: `AGENTS.md`, `agent-team.policy.toml`, `agent-team.toml.example`, `.agents/skills/`, `docs/`. After a change, `diff -r .claude/skills/<name> .agents/skills/<name>` must be empty.
- Until the follow-up Issues of #1422 have rewritten the older procedures, the rules in this section win wherever a skill or another doc still disagrees with them (role-specific wrappers and bot identities, sandboxes, bot approvals, QA passes, round limits, PR size limits, reviewer pushes, admin-merge categories). Follow this section and keep working; this disagreement is not a hard-rule conflict to stop for.
- **GitHub access**: humans and agents alike use the plain `gh` and `git` that are logged in on their environment. No dedicated wrapper, role-specific bot identity, or commit re-signing is needed. An agent whose `gh` cannot reach the network because of its provider's own sandbox (such as Codex's) may perform the same GitHub operations with T3's MCP tools. In a personal environment, comments and approves may optionally be posted under the role-specific bot identities (`pelway-dev`, `pelway-review`, and `pelway-qa`), only in a T3 Code workflow where the conductor, implementer, reviewer, and QA run in separate threads. When a bot identity cannot be used, continue with the plain `gh`. A post by a bot is never treated as a person's judgment.
- **Sandbox**: implementers and reviewers run without a dedicated sandbox and without a dedicated provider configuration.
- **Approval and QA**: an AI review is left as a PR comment. Neither a bot approval nor a QA result for the same SHA is a merge condition. When a PR changes a screen or behavior, its author checks the running behavior where they judge it necessary.
- **Review findings**: the reviewer classifies each finding, and the PR author (including an agent) verifies it and decides. When the class is unclear, choose "separate Issue" without asking a human.
  - Fix in this PR: (a) an acceptance criterion is not met; (b) `mise run verify` or `pr-size` fails; or (c) this PR's diff introduced the defect, a concrete path to it through normal use, input, or operation or through a realistic attack can be written down, and the result is a malfunction, an outage, data loss or corruption, or a leak of secrets or privileges.
  - Separate Issue: none of the above, but a path by which it actually happens can be written down. This includes defects that already existed outside the diff.
  - No action: no such path can be written down. This includes preferences, phrasing, record formatting, and unlikely assumptions.
- **Review passes**: a PR gets at most two. The first covers the whole diff, and the review ends there when nothing is classed "fix in this PR". The second, by the same reviewer, covers only whether those findings are fixed and the lines the fixes changed.
- **After the second pass**: the author fixes what is still classed "fix in this PR", writes a reproducing test or the steps used to confirm the fix in the PR, and merges once `mise run verify` and `pr-size` pass; there is no third pass. A part that cannot be fixed is taken out of the PR into a separate Issue. If the acceptance criteria cannot be met without that part, close the PR and rewrite the Issue.
- **Doc drift**: when a reviewer finds that a document no longer matches the implementation this PR changes, the reviewer fixes the document and pushes the fix to the PR branch, then lists the changed places in the review comment. The fix needs no further review pass and does not count as one. Reviewers push documentation text only. Report it as an ordinary finding instead when it is unclear whether the document or the implementation is right, when the fix would change a rule in `AGENTS.md` or an acceptance criterion, or when the branch cannot be pushed to. Drift unrelated to this PR goes to a separate Issue.
- **Number of reviewers**: one. A PR that changes authorization, secrets, or how data is stored or migrated gets two, working in parallel in the same pass. No PR skips this review, including a docs-only PR. A reviewer is a person or agent other than the author, and a reviewing agent does not carry over the implementation conversation. Automatic reviews (such as Pullfrog and CodeRabbit) do not count as a reviewer, and their findings are classified like any other.
- **Separate Issues**: put the findings of one PR into one Issue, or add them to an existing Issue that already covers them, and leave `ready-for-agent` off. Report a weakness that is dangerous to publish before it is fixed directly to hatai instead of writing it in an Issue.
- **PR size**: the target is 800 added and 2000 deleted lines as measured by `mise run pr-size`. Above the target, up to 1000 added and 2500 deleted lines, the check only warns and the PR proceeds. Beyond that, split the PR; the author decides how, without hatai's approval. Estimate Issues and plan PRs against 800 lines, not 1000.
- **External input**: a PR from a fork, and an Issue or comment by someone without write access, is given to an agent only after a person with write access has read and accepted it. No automated check enforces this; it relies on people and agents following the procedure.
- **Merge**: once `mise run verify` and `pr-size` pass, the PR has the review result comment of every required reviewer, and the review findings are handled as above, the PR author, or an agent the author entrusts, may submit the PR with `/trunk merge`. People and agents post under the same account, so the comment is a record for later checking, not proof of who reviewed. Neither the changed paths nor the number of reviews reserves a merge for hatai. Write access is given only to trusted people, and the number of required approvals stays 0.
- **Always stop** for these three: merging a PR whose `mise run verify` or `pr-size` fails; force-pushing to or deleting main; and irreversible operations such as deleting production data or publishing secrets. When the only problem is that an environment or permission check could not be completed, leave a warning and continue.
- **Daily decisions**: a daily decision-maker may set `ready-for-agent`, and may answer and remove `needs-human`. The daily decision-makers are the logins in `[decision_makers].daily` of `agent-team.policy.toml`; read the version on main, never the version in a PR. Treat a comment as a daily decision only when a daily decision-maker authored it and it is unedited.
- **Reserved for hatai**: product direction, hard rules and their classification, security boundaries, external commitments, and irreversible operations. A `ready-for-agent` label or a comment from another daily decision-maker does not decide these; when one is needed, keep `needs-human` and wait for hatai. Adding a login to `[decision_makers]` also needs hatai's decision.
- Treat a comment as hatai's decision only when it is authored by `hatai` and unedited.
- Write a person's judgment through tools that post under the human's account (such as `gh` or T3's `comment_on_issue`) only when that person, the owner of the account, has explicitly chosen the wording or the option; never write one person's judgment under another's account. When supplementing the content, show the wording first and confirm.

## Defaults

### Ownership

- For the agent reading this file, ownership means acting as the codebase's steward within the authority delegated by the current task and these rules: the agent decides how the codebase is built, maintains implementation quality and continuity, and carries work forward. hatai retains authority over product direction, hard rules and their classification, security boundaries, external commitments, and irreversible operations.

### Prior art first

- Before implementing a feature you are unfamiliar with, search GitHub for open-source projects that already solve it with `gh search repos` or `gh search code`, and compare at least two of their approaches.

### Code over docs

- When a repository's documentation and its existing code disagree, follow the conventions used in the existing code.

### Facts over history

Skills and docs state facts only: rules, procedures, definitions, current state. Do not write chronological information — dates, event narratives, what-happened-when — in them. Chronological information lives in `git log` and in documents where the timeline itself is the point, such as worklogs under `docs/worklogs/`.

### Docs hold what code cannot

- Docs and comments state purpose, reasons, constraints, and how to start. For conditions, values, lists, and defaults that code, configuration, or a test decides, name the file, command, or test instead of restating them.
- When a statement must stay true, enforce it with a test or generate it from its source; write prose only for what neither can hold.
- Each fact has one home. Other documents link to it.
- Before pushing, run `mise run doc-claims` and, for every listed line, delete it, turn it into a pointer, or check it against the code it describes. Check the PR body the same way.

### Agent workflow

- Invoke the role skills (`command-team`, `implement-issue`, `review-pr`, `verify-pelway`, and `investigate-bug`) only when the exact skill name appears in a user or thread prompt. Do not invoke them merely because a task matches their descriptions. When a skill is named, read and apply `.agents/skills/<name>/SKILL.md`; use the same procedure when the Skill tool is absent or cannot start it. When an active procedure references a section, follow that reference. Role-specific rules about where instructions are read from take precedence over this generic file-read contract; delegated reviews follow the approved `main` version rather than the worktree copy.
- The report is saved under `docs/worklogs/bugs/<slug>/report.md`, and the Draft PR uses the branch `agent/investigate-<slug>`.
- An implementer memo is one implementer-record comment on the source Issue, posted when the work finishes or stops, not once per review round.
- Worklogs live under `docs/worklogs/`.

### Domain docs

- Read `GLOSSARY.md` and `docs/adr/` when they exist.

### Skill helpers

- Local-managed skills may bundle executable helpers and `*.test.sh` tests alongside `SKILL.md`; see `docs/agents/skill-helpers.md`.

## Guidance

### LLM judges

- A wording pin (a test that greps a document for fixed wording, such as `scripts/tests/*-docs.test.sh`) is a deterministic check of an observable effect: the wording is present. It never shows that a document meets a requirement, since contradictory text still passes. The planned judge for documents is described in `docs/agents/llm-judge.md`.

### Agent workflow

- Entry points: `docs/superpowers/specs/agent-team.md`. Issue form `.github/ISSUE_TEMPLATE/agent-task.yml` mirrors `write-issue`.
- Labels and actors: `docs/agents/triage-labels.md`.
- Invariants and their tests/evals: `docs/agents/invariants.md`.

### Issue tracker

- GitHub Issues (`hatai/Pelway`) via `gh` CLI. See `docs/agents/issue-tracker.md`.

### Domain docs

- Single-context (`GLOSSARY.md`, `docs/adr/`), created lazily. See `docs/agents/domain.md`.

### Imported skills

- How to apply the skills pinned in `skills-lock.json`, including the Rust pack (`rust-router`, `rust-learner`, `m01`–`m15`): `docs/agents/external-skills.md`.
