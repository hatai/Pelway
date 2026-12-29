/** @jsxImportSource octane */
import { message, type Locale } from "@pelway/i18n";
import { Badge } from "@pelway/ui";
import { AiBadge, Avatar } from "./identity";
import type { MentionMember } from "./mention";

export interface InfoPanelProps {
  locale: Locale;
  members: readonly MentionMember[];
  /** AI Bot の状態。載っていない AI Bot と、どちらの数も 0 の AI Bot には、何も付けない。 */
  aiStatuses: readonly AiStatus[];
}

export interface AiStatus {
  memberId: string;
  /** 案か下書きを作っている依頼の数。 */
  working: number;
  /** 人の判断を待っているものの数。 */
  waiting: number;
}

/** 情報パネルの中身。参加者を、人と AI Bot に分けて並べる。 */
export function InfoPanel({ locale, members, aiStatuses }: InfoPanelProps) {
  const groups = [
    { isAi: false, label: message(locale, "info-people") },
    { isAi: true, label: message(locale, "ai-bot-label") },
  ].map((group) => ({ ...group, members: members.filter((member) => member.isAi === group.isAi) }));
  return (
    <>
      <h2 class="pw-conversation-title">{message(locale, "info-title")}</h2>
      {groups.map(({ isAi, label, members: people }) =>
        people.length === 0 ? null : (
          <section key={label} class="pw-info-group" aria-label={label}>
            <h3 class="pw-info-label">{label}</h3>
            <ul class="pw-members" aria-label={label}>
              {people.map(({ id, name }) => {
                const status = aiStatuses.find(({ memberId }) => memberId === id);
                return (
                  <li key={id}>
                    <div class="pw-member">
                      <Avatar name={name} isAi={isAi} locale={locale} />
                      <span class="pw-member-name">{name}</span>
                      {isAi ? <AiBadge locale={locale} /> : null}
                    </div>
                    {status !== undefined && status.working + status.waiting > 0 ? (
                      <div class="pw-member-status">
                        {status.working > 0 ? (
                          <Badge tone="info">{message(locale, "ai-presence-working")}</Badge>
                        ) : null}
                        {status.waiting > 0 ? (
                          <Badge tone="info">{`${message(locale, "ai-presence-waiting")} ${status.waiting}`}</Badge>
                        ) : null}
                      </div>
                    ) : null}
                  </li>
                );
              })}
            </ul>
          </section>
        ),
      )}
    </>
  );
}
