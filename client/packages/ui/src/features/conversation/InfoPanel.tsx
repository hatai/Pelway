/** @jsxImportSource octane */
import { message, type Locale } from "@pelway/i18n";
import { Badge } from "@pelway/ui";
import { AiBadge, Avatar } from "./identity";
import type { MentionMember } from "./mention";

export interface InfoPanelProps {
  locale: Locale;
  members: readonly MentionMember[];
  /** AI Bot が待っている判断のうち、表示ユーザーに見えるものの数。どの AI Bot が待っているかは、サーバーが返さない。 */
  aiWaiting: number;
}

/** 情報パネルの中身。参加者を、人と AI Bot に分けて並べる。 */
export function InfoPanel({ locale, members, aiWaiting }: InfoPanelProps) {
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
            {isAi && aiWaiting > 0 ? (
              <div>
                <Badge tone="info">{`${message(locale, "ai-presence-waiting")} ${aiWaiting}`}</Badge>
              </div>
            ) : null}
            <ul class="pw-members" aria-label={label}>
              {people.map(({ id, name }) => (
                <li key={id} class="pw-member">
                  <Avatar name={name} isAi={isAi} locale={locale} />
                  <span class="pw-member-name">{name}</span>
                  {isAi ? <AiBadge locale={locale} /> : null}
                </li>
              ))}
            </ul>
          </section>
        ),
      )}
    </>
  );
}
