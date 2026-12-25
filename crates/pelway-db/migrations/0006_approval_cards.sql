-- 承認カードを、契約型 ApprovalCard の JSON のまま保存する（#1481）。
-- 送信の記録と人の確定もカードの中にある。
CREATE TABLE approval_cards (
    workspace_id TEXT  NOT NULL REFERENCES workspaces (id),
    card_id      TEXT  NOT NULL,
    card         JSONB NOT NULL,
    PRIMARY KEY (workspace_id, card_id)
);
GRANT SELECT, INSERT, UPDATE, DELETE ON approval_cards TO pelway_app, pelway_admin;

ALTER TABLE approval_cards ENABLE ROW LEVEL SECURITY;
ALTER TABLE approval_cards FORCE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON approval_cards
    FOR ALL TO pelway_app
    USING (workspace_id = nullif(current_setting('app.workspace_id', true), ''))
    WITH CHECK (workspace_id = nullif(current_setting('app.workspace_id', true), ''));
