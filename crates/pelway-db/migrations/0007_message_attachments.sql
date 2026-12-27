-- 発言の添付（#459）。列の意味は docs/technical.md「添付の保存（提案）」にある。
SET LOCAL lock_timeout = '5s';

CREATE TABLE message_attachments (
    workspace_id   TEXT        NOT NULL,
    attachment_id  TEXT        NOT NULL,
    message_id     TEXT        NOT NULL,
    name           TEXT        NOT NULL,
    content_hash   TEXT        NOT NULL CHECK (content_hash ~ '^sha256:[0-9a-f]{64}$'),
    storage_key    TEXT        NOT NULL
        CHECK (starts_with(storage_key, 'workspaces/' || workspace_id || '/attachments/')),
    mime           TEXT        NOT NULL,
    size           BIGINT      NOT NULL CHECK (size >= 0),
    encryption     TEXT        NOT NULL CHECK (encryption IN ('plain', 'encrypted')),
    origin_kind    TEXT        NOT NULL
        CHECK (origin_kind IN ('human_upload', 'bot_forward', 'bot_new')),
    -- 元の行を消すと NULL になる。bot_forward で NULL の行は「元が無い」転送で、
    -- 読み出す側は添付が無いときと同じに扱う。
    origin_ref     TEXT        CHECK (origin_ref IS NULL OR origin_kind = 'bot_forward'),
    inspect_result TEXT        NOT NULL,
    created_at     TIMESTAMPTZ NOT NULL DEFAULT now(),
    PRIMARY KEY (workspace_id, attachment_id),
    UNIQUE (workspace_id, storage_key),
    -- 添付の行が残る発言は消せない。先に行が消えると、volume のファイルをたどれない。
    FOREIGN KEY (workspace_id, message_id) REFERENCES messages (workspace_id, id),
    -- 転送先が残っていても元の行を消せるように、origin_ref だけを NULL に戻す。
    FOREIGN KEY (workspace_id, origin_ref)
        REFERENCES message_attachments (workspace_id, attachment_id)
        ON DELETE SET NULL (origin_ref)
);
-- 発言の添付を引くときと、元の添付から転送先を引くときに使う。
CREATE INDEX message_attachments_message ON message_attachments (workspace_id, message_id);
CREATE INDEX message_attachments_origin ON message_attachments (workspace_id, origin_ref)
    WHERE origin_ref IS NOT NULL;
GRANT SELECT, INSERT, UPDATE, DELETE ON message_attachments TO pelway_app, pelway_admin;

ALTER TABLE message_attachments ENABLE ROW LEVEL SECURITY;
ALTER TABLE message_attachments FORCE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON message_attachments
    FOR ALL TO pelway_app
    USING (workspace_id = nullif(current_setting('app.workspace_id', true), ''))
    WITH CHECK (workspace_id = nullif(current_setting('app.workspace_id', true), ''));
