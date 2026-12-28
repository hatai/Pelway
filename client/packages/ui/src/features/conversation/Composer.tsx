/** @jsxImportSource octane */
import { message, type Locale } from "@pelway/i18n";
import { Banner, Button } from "@pelway/ui";
import { useId, useLayoutEffect, useRef, useState } from "octane";
import type { KeyboardEvent } from "octane";
import { AiBadge, Avatar } from "./identity";
import { filterMembers, findMentionToken, insertMention, type MentionMember, type MentionToken } from "./mention";

export interface ComposerKeyInput {
  key: "enter" | "escape";
  isComposing: boolean;
  isMentionListOpen: boolean;
  ctrlOrCmd: boolean;
  shift: boolean;
}
/** `null` は入力欄の既定の動き（改行など）に任せる。 */
export type ComposerAction = "send" | "accept-mention" | "dismiss-mention-list" | null;

export interface ComposerProps {
  locale: Locale;
  channelName: string;
  /** メンションの候補に出す、このチャンネルの参加者。 */
  members: readonly MentionMember[];
  /** 送信・候補の確定・候補を閉じる、のどれにするかを決める。 */
  decideKey: (input: ComposerKeyInput) => ComposerAction;
  /** 投稿がサーバーに保存されたら true。false なら入力を残す。 */
  onPost: (body: string) => Promise<boolean>;
  /** 投稿できなかった文が残っているかを、変わったときに伝える。 */
  onFailedChange?: (failed: boolean) => void;
  /** 会話への発言か、スレッドへの返信か。 */
  purpose?: "channel" | "thread";
  /** 押すと入力欄に入る、依頼文の候補。 */
  suggestions?: readonly string[];
}

export function Composer(props: ComposerProps) {
  const { locale, channelName, members, decideKey, onPost, onFailedChange, purpose = "channel" } = props;
  const { suggestions = [] } = props;
  const inputId = useId();
  const listId = `${inputId}-mentions`;
  const optionId = (member: MentionMember) => `${listId}-${member.id}`;
  const [draft, setDraft] = useState("");
  const [posting, setPosting] = useState(false);
  const [failed, setFailedState] = useState(false);
  const setFailed = (next: boolean) => {
    setFailedState(next);
    onFailedChange?.(next);
  };
  const [token, setToken] = useState<MentionToken | null>(null);
  const [activeIndex, setActiveIndex] = useState(0);
  const inputRef = useRef<HTMLTextAreaElement | null>(null);
  // 次の描画を待たずに見る値。描画の前に届いた 2 回目の Enter やクリックを、同じ投稿として止める。
  const isPosting = useRef(false);
  const isComposing = useRef(false);
  /** Esc で閉じた `@` の位置。同じ `@` を打ち続けている間は候補を出し直さない。 */
  const dismissedStart = useRef<number | null>(null);
  const nextCaret = useRef<number | null>(null);

  const candidates = token === null ? [] : filterMembers(members, token.query);
  const active = candidates[Math.min(activeIndex, candidates.length - 1)];

  useLayoutEffect(() => {
    if (nextCaret.current === null) return;
    inputRef.current?.setSelectionRange(nextCaret.current, nextCaret.current);
    nextCaret.current = null;
  }, [draft]);

  // 低い窓では候補の一覧がスクロールする。矢印で選んだ候補を見える位置に出す。
  useLayoutEffect(() => {
    if (active !== undefined) document.getElementById(optionId(active))?.scrollIntoView({ block: "nearest" });
  }, [active?.id]);

  // 変換中は候補をそのまま残し、確定した文字で絞り込む（変換前の読みは表示名に一致しない）。
  const syncMention = () => {
    const input = inputRef.current;
    if (input === null || isComposing.current) return;
    const found = findMentionToken(input.value, input.selectionStart);
    if (found === null) dismissedStart.current = null;
    const next = found?.start === dismissedStart.current ? null : found;
    if (next?.start === token?.start && next?.query === token?.query) return;
    setToken(next);
    setActiveIndex(0);
  };

  const accept = (member: MentionMember) => {
    const input = inputRef.current;
    if (input === null || token === null) return;
    const next = insertMention(input.value, input.selectionStart, token, member, members);
    // 変換中に候補を押すと、本文の置き換えで変換が終わり、compositionend が届かないことがある。
    isComposing.current = false;
    if (next.text === draft) {
      // 入れ終えた名前をもう一度確定したとき。本文が変わらず描画の後の処理が走らないので、ここで動かす。
      input.setSelectionRange(next.caret, next.caret);
    } else {
      nextCaret.current = next.caret;
      setDraft(next.text);
    }
    setToken(null);
    input.focus();
  };

  const canSuggest = !posting && draft.trim() === "";
  /** 候補を入力欄に入れる。直してから投稿できるように、ここでは投稿しない。 */
  const fill = (text: string) => {
    if (canSuggest) {
      nextCaret.current = text.length;
      setDraft(text);
    }
    // ダブルクリックの 2 打目でも、続けて Enter で投稿できるように、フォーカスを入力欄に戻す。
    inputRef.current?.focus();
  };

  const submit = async () => {
    if (isPosting.current || draft.trim() === "") return;
    isPosting.current = true;
    setPosting(true);
    const saved = await onPost(draft);
    isPosting.current = false;
    setPosting(false);
    setFailed(!saved);
    if (!saved) return;
    setDraft("");
    setToken(null);
    dismissedStart.current = null;
  };

  const onKeyDown = (event: KeyboardEvent<HTMLTextAreaElement>) => {
    // 変換を確定する Enter は、Chromium では isComposing が真のまま届き、WebKit では compositionend の後に
    // keyCode 229 で届く。どちらも IME のキーなので、画面は何もしない。
    const composing = isComposing.current || event.isComposing || event.keyCode === 229;
    const isMentionListOpen = active !== undefined && !composing;
    if (isMentionListOpen && (event.key === "ArrowDown" || event.key === "ArrowUp")) {
      event.preventDefault();
      const delta = event.key === "ArrowDown" ? 1 : -1;
      setActiveIndex((candidates.indexOf(active) + delta + candidates.length) % candidates.length);
      return;
    }
    if (event.key !== "Enter" && event.key !== "Escape") return;
    const action = decideKey({
      key: event.key === "Enter" ? "enter" : "escape",
      isComposing: composing,
      isMentionListOpen,
      ctrlOrCmd: event.ctrlKey || event.metaKey,
      shift: event.shiftKey,
    });
    if (action === null) return;
    event.preventDefault();
    // ほかのボタンを押したままの Enter がフォーカスと一緒に移ってきても、書きかけの文を送らない。
    if (action === "send" && !event.repeat) void submit();
    if (action === "accept-mention" && active !== undefined) accept(active);
    if (action === "dismiss-mention-list") {
      dismissedStart.current = token?.start ?? null;
      setToken(null);
    }
  };

  return (
    <form
      class="pw-composer"
      onSubmit={(event) => {
        event.preventDefault();
        void submit();
      }}
    >
      {failed ? <Banner tone="danger">{message(locale, "channel.post-failed")}</Banner> : null}
      {active === undefined ? null : (
        <div class="pw-mentions">
          <div class="pw-mentions-label" aria-hidden="true">
            {message(locale, "mention-candidates-label")}
          </div>
          <ul id={listId} class="pw-list" role="listbox" aria-label={message(locale, "mention-candidates-label")}>
            {candidates.map((member) => (
              <li
                key={member.id}
                id={optionId(member)}
                class="pw-mention-option"
                role="option"
                aria-selected={member === active}
                onMouseDown={(event) => event.preventDefault()}
                onClick={() => accept(member)}
              >
                <Avatar name={member.name} isAi={member.isAi} locale={locale} />
                <span>{member.name}</span>
                {member.isAi ? <AiBadge locale={locale} /> : null}
              </li>
            ))}
          </ul>
        </div>
      )}
      <div class="pw-composer-row">
        <textarea
          ref={inputRef}
          id={inputId}
          class="pw-input pw-composer-input"
          rows={1}
          aria-label={message(locale, purpose === "thread" ? "thread-input-placeholder" : "channel.compose")}
          placeholder={
            purpose === "thread"
              ? message(locale, "thread-input-placeholder")
              : message(locale, "composer-placeholder", { channel: channelName })
          }
          aria-autocomplete="list"
          aria-controls={active === undefined ? undefined : listId}
          aria-activedescendant={active === undefined ? undefined : optionId(active)}
          value={draft}
          readOnly={posting}
          onInput={(event: InputEvent) => {
            const { value } = event.currentTarget as HTMLTextAreaElement;
            setDraft(value);
            // 投稿できなかった文を消したら、送るのをやめたとみなす。
            if (failed && value.trim() === "") setFailed(false);
            syncMention();
          }}
          onKeyDown={onKeyDown}
          onKeyUp={syncMention}
          onClick={syncMention}
          onBlur={() => setToken(null)}
          onCompositionStart={() => {
            isComposing.current = true;
          }}
          onCompositionEnd={() => {
            isComposing.current = false;
            syncMention();
          }}
        />
        <Button type="submit" disabled={posting || draft.trim() === ""}>
          {message(locale, posting ? "channel.posting" : "channel.post")}
        </Button>
      </div>
      {suggestions.length === 0 ? null : (
        // 書き始めても消さずに、使えない見た目にする。消すと上のカードが動き、ダブルクリックの 2 打目がカードのボタンに当たりうる。
        <div class="pw-suggestions" role="group" aria-label={message(locale, "request-suggestions-label")}>
          {suggestions.map((text) => (
            <Button key={text} variant="secondary" ariaDisabled={!canSuggest} onClick={() => fill(text)}>
              {text}
            </Button>
          ))}
        </div>
      )}
    </form>
  );
}
