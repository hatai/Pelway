import type {
  ChannelId,
  CreateDecisionError,
  CreateDecisionRequest,
  DecideRequest,
  DecisionCard,
  DecisionError,
  DecisionId,
  DecisionListItem,
  DecisionOutcome,
  MemberId,
  OptionId,
  WorkspaceId,
} from "@pelway/contracts";
import { err, ok, type Result, type TsMs } from "./contract";
import { isRustWhitespaceOnly } from "./rust-whitespace";

function validateNewDecision(question: string, options: CreateDecisionRequest["options"]): CreateDecisionError | null {
  if (isRustWhitespaceOnly(question)) return { code: "empty_question" };
  if (options.length < 2) return { code: "too_few_options", options: options.length };
  for (const [index, option] of options.entries()) {
    if (
      option.option_id.length === 0 ||
      options.slice(0, index).some((prior) => prior.option_id === option.option_id)
    ) {
      return { code: "invalid_option_id", option_id: option.option_id };
    }
    if (isRustWhitespaceOnly(option.body)) return { code: "empty_option_body", option_id: option.option_id };
  }
  return null;
}

const copyOutcome = (outcome: DecisionOutcome): DecisionOutcome => ({ ...outcome, selected: { ...outcome.selected } });
const copyCard = (card: DecisionCard): DecisionCard => ({
  ...card,
  options: card.options.map((option) => ({ ...option })),
  outcome: card.outcome ? copyOutcome(card.outcome) : null,
});

export class DecisionBoard {
  private readonly decisions = new Map<DecisionId, DecisionCard>();
  private nextDecision = 0;
  private lastRequest: DecideRequest | undefined;
  private requestCount = 0;

  constructor(
    private readonly workspace: WorkspaceId,
    private readonly actor: MemberId,
  ) {}

  seed(req: CreateDecisionRequest, now: TsMs): Result<DecisionCard, CreateDecisionError> {
    const invalid = validateNewDecision(req.question, req.options);
    if (invalid) return err(invalid);
    this.nextDecision += 1;
    const decisionId = `dec-${String(this.nextDecision).padStart(8, "0")}`;
    const card: DecisionCard = {
      workspace_id: this.workspace,
      channel_id: req.channel_id,
      decision_id: decisionId,
      version: 1,
      question: req.question,
      options: req.options.map((option) => ({ ...option })),
      request_message_id: req.request_message_id,
      requester: req.requester,
      decider: req.decider,
      waiting_since: now,
      outcome: null,
    };
    this.decisions.set(decisionId, card);
    return ok(copyCard(card));
  }

  pending(now: TsMs): DecisionListItem[] {
    return [...this.decisions.values()]
      .filter((card) => card.workspace_id === this.workspace && card.decider === this.actor && card.outcome === null)
      .sort((a, b) => a.waiting_since - b.waiting_since || a.decision_id.localeCompare(b.decision_id))
      .map((card) => ({
        decision_id: card.decision_id,
        channel_id: card.channel_id,
        request_message_id: card.request_message_id,
        question: card.question,
        options: card.options.map((option) => ({ ...option })),
        requester: card.requester,
        decider: card.decider,
        waiting_since: card.waiting_since,
        wait_ms: Math.max(0, now - card.waiting_since),
        version: card.version,
      }));
  }

  card(decisionId: DecisionId): DecisionCard | undefined {
    const card = this.decisions.get(decisionId);
    return card ? copyCard(card) : undefined;
  }
  channelOf(decisionId: DecisionId): ChannelId | undefined {
    return this.card(decisionId)?.channel_id;
  }

  decide(
    decisionId: DecisionId,
    optionId: OptionId,
    version: number,
    now: TsMs,
  ): Result<DecisionOutcome, DecisionError> {
    const request: DecideRequest = { decision_id: decisionId, version, option_id: optionId };
    this.lastRequest = request;
    this.requestCount += 1;
    const card = this.decisions.get(decisionId);
    if (!card) return err({ code: "decision_not_found" });
    if (card.decider !== this.actor) return err({ code: "not_decider" });
    if (card.outcome) {
      if (card.outcome.selected.option_id === optionId) return ok(copyOutcome(card.outcome));
      return err({ code: "already_decided" });
    }
    if (version !== card.version) return err({ code: "version_conflict", current_version: card.version });
    const selected = card.options.find((option) => option.option_id === optionId);
    if (!selected) return err({ code: "unknown_option", option_id: optionId });
    card.version += 1;
    const outcome: DecisionOutcome = {
      decision_id: card.decision_id,
      version: card.version,
      selected: { ...selected },
      decider: this.actor,
      decided_at: now,
    };
    card.outcome = outcome;
    return ok(copyOutcome(outcome));
  }

  lastDecideRequest(): DecideRequest | undefined {
    return this.lastRequest ? { ...this.lastRequest } : undefined;
  }
  decideRequestCount(): number {
    return this.requestCount;
  }
}
