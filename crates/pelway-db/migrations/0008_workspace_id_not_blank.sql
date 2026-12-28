-- 会社 ID が空・空白だけの行を拒否する（#493）。
--
-- 空白は Unicode の White_Space 全部で、Rust の str::trim が除く文字と同じ。
-- 正規表現の [[:space:]] は照合順序で範囲が変わるため、文字を並べて btrim で判定する。
-- admin_audit_events は 0004 の CHECK が固定値だけを許すので、ここには含めない。
-- message_attachments は messages への外部キーがあり、空白の会社 ID の発言が無ければ
-- 行を作れないので、これも含めない。
--
-- 既存の行に空・空白の会社 ID があると、ADD CONSTRAINT が違反した表と制約の名前を
-- 示して失敗し、この移行の変更は 1 つも残らず、サーバーは起動しない。どの会社の行か
-- をこの移行では決められないため、行を消したり書き換えたりはしない。運用の作業として
-- 移行の外で行を調べて直し、起動し直す。
SET LOCAL lock_timeout = '5s';

ALTER TABLE workspaces ADD CONSTRAINT workspaces_id_not_blank
    CHECK (btrim(id, E'\u0009\u000a\u000b\u000c\u000d\u0020\u0085\u00a0\u1680\u2000\u2001\u2002\u2003\u2004\u2005\u2006\u2007\u2008\u2009\u200a\u2028\u2029\u202f\u205f\u3000') <> '');

ALTER TABLE channels ADD CONSTRAINT channels_workspace_id_not_blank
    CHECK (btrim(workspace_id, E'\u0009\u000a\u000b\u000c\u000d\u0020\u0085\u00a0\u1680\u2000\u2001\u2002\u2003\u2004\u2005\u2006\u2007\u2008\u2009\u200a\u2028\u2029\u202f\u205f\u3000') <> '');

ALTER TABLE messages ADD CONSTRAINT messages_workspace_id_not_blank
    CHECK (btrim(workspace_id, E'\u0009\u000a\u000b\u000c\u000d\u0020\u0085\u00a0\u1680\u2000\u2001\u2002\u2003\u2004\u2005\u2006\u2007\u2008\u2009\u200a\u2028\u2029\u202f\u205f\u3000') <> '');

ALTER TABLE channel_members ADD CONSTRAINT channel_members_workspace_id_not_blank
    CHECK (btrim(workspace_id, E'\u0009\u000a\u000b\u000c\u000d\u0020\u0085\u00a0\u1680\u2000\u2001\u2002\u2003\u2004\u2005\u2006\u2007\u2008\u2009\u200a\u2028\u2029\u202f\u205f\u3000') <> '');

ALTER TABLE approval_cards ADD CONSTRAINT approval_cards_workspace_id_not_blank
    CHECK (btrim(workspace_id, E'\u0009\u000a\u000b\u000c\u000d\u0020\u0085\u00a0\u1680\u2000\u2001\u2002\u2003\u2004\u2005\u2006\u2007\u2008\u2009\u200a\u2028\u2029\u202f\u205f\u3000') <> '');
