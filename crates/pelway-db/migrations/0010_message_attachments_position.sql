-- 発言の中での添付の並び順（#1696）。ID は乱数なので、並び順は列に残さないと戻せない。
-- position を書かない前リリースの INSERT を壊さないよう、既定値を付ける（MIGRATIONS.md）。
SET LOCAL lock_timeout = '5s';

ALTER TABLE message_attachments ADD COLUMN position INTEGER NOT NULL DEFAULT 0;
