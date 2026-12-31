-- チャンネルの公開・非公開の別と説明（#1935）。今ある行は、招待された人だけのチャンネルとして残す。
-- どちらの列も書かない前リリースの INSERT を壊さないよう、既定値を付ける（MIGRATIONS.md）。
SET LOCAL lock_timeout = '5s';

ALTER TABLE channels
    ADD COLUMN visibility TEXT NOT NULL DEFAULT 'private'
        CONSTRAINT channels_visibility_known CHECK (visibility IN ('public', 'private')),
    ADD COLUMN description TEXT NOT NULL DEFAULT '';
