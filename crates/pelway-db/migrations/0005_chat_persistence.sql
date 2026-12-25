-- チャンネルと発言を、契約型 Channel / StoredMessage のまま保存して読み戻せるようにする（#549）。

-- チャンネルの参加者。position は Channel::members の並び順。
CREATE TABLE channel_members (
    workspace_id TEXT    NOT NULL,
    channel_id   TEXT    NOT NULL,
    member_id    TEXT    NOT NULL,
    position     INTEGER NOT NULL,
    display_name TEXT    NOT NULL,
    member_kind  TEXT    NOT NULL
        CHECK (member_kind IN ('human', 'bot', 'external_agent', 'external_tool')),
    PRIMARY KEY (workspace_id, channel_id, member_id),
    FOREIGN KEY (workspace_id, channel_id) REFERENCES channels (workspace_id, id)
);
GRANT SELECT, INSERT, UPDATE, DELETE ON channel_members TO pelway_app, pelway_admin;

ALTER TABLE channel_members ENABLE ROW LEVEL SECURITY;
ALTER TABLE channel_members FORCE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON channel_members
    FOR ALL TO pelway_app
    USING (workspace_id = nullif(current_setting('app.workspace_id', true), ''))
    WITH CHECK (workspace_id = nullif(current_setting('app.workspace_id', true), ''));

-- member_kind と purpose_id は契約型では必須だが、前リリースの INSERT を壊さない
-- よう NULL 可で足す（MIGRATIONS.md）。NULL の行は読み込み時にエラーになる。
-- thread_root は投稿時に存在を確かめていない値なので、外部キーにしない。
ALTER TABLE messages
    ADD COLUMN member_kind TEXT
        CHECK (member_kind IN ('human', 'bot', 'external_agent', 'external_tool')),
    ADD COLUMN purpose_id TEXT
        CHECK (purpose_id IN ('P01', 'P02', 'P03', 'P04', 'P05', 'P06', 'P07', 'P08')),
    ADD COLUMN thread_root TEXT,
    ADD COLUMN client_msg_id TEXT,
    -- 冪等キー（04 §2）。client_msg_id が NULL の行どうしは衝突しない。
    ADD CONSTRAINT messages_client_msg_id_key UNIQUE (workspace_id, author, client_msg_id);
