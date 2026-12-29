-- 会社が未設定・空白だけのときは、空の結果ではなくエラーにする（#495、ADR 0005）。
--
-- これまでのポリシーは、会社が未設定ならどの行にも一致しなかった。行が漏れない代わりに、
-- 設定し忘れた不具合が「データが無い」に見えて気づけない。
--
-- 設定は、一度も使っていない接続では NULL、トランザクションが終わった接続では空文字列に
-- なる。空白の範囲は 0008 の制約と同じにする。前後の空白は除かず、値をそのまま返す。
--
-- STABLE にするのは、索引の条件に使えるようにするため。VOLATILE だと、会社ごとの索引が
-- あっても全社の行を順に読む。
SET LOCAL lock_timeout = '5s';

CREATE FUNCTION current_workspace_id() RETURNS text
    LANGUAGE plpgsql STABLE PARALLEL SAFE
AS $$
DECLARE
    workspace text := current_setting('app.workspace_id', true);
BEGIN
    IF btrim(coalesce(workspace, ''), E'\u0009\u000a\u000b\u000c\u000d\u0020\u0085\u00a0\u1680\u2000\u2001\u2002\u2003\u2004\u2005\u2006\u2007\u2008\u2009\u200a\u2028\u2029\u202f\u205f\u3000') = '' THEN
        RAISE EXCEPTION 'app.workspace_id is not set'
            USING ERRCODE = 'object_not_in_prerequisite_state';
    END IF;
    RETURN workspace;
END
$$;

-- USING で会社を 2 つの式と比べるのは、行の無い表でもエラーにするため。片方だけだと、行を
-- 1 つずつ比べるときにしか関数が呼ばれず、使い回しの実行計画が空の結果を返す。両方あると、
-- PostgreSQL は 2 つの式どうしの比較を導き、表を読む前に 1 回評価する（One-Time Filter）。
-- 2 つの値は同じなので、見える行は変わらない。WITH CHECK は書く行があるときだけ動くので、
-- 1 つでよい。
ALTER POLICY tenant_isolation ON workspaces
    USING (id = current_workspace_id() AND id = current_setting('app.workspace_id', true))
    WITH CHECK (id = current_workspace_id());

ALTER POLICY tenant_isolation ON channels
    USING (workspace_id = current_workspace_id() AND workspace_id = current_setting('app.workspace_id', true))
    WITH CHECK (workspace_id = current_workspace_id());

ALTER POLICY tenant_isolation ON messages
    USING (workspace_id = current_workspace_id() AND workspace_id = current_setting('app.workspace_id', true))
    WITH CHECK (workspace_id = current_workspace_id());

ALTER POLICY tenant_isolation ON channel_members
    USING (workspace_id = current_workspace_id() AND workspace_id = current_setting('app.workspace_id', true))
    WITH CHECK (workspace_id = current_workspace_id());

ALTER POLICY tenant_isolation ON approval_cards
    USING (workspace_id = current_workspace_id() AND workspace_id = current_setting('app.workspace_id', true))
    WITH CHECK (workspace_id = current_workspace_id());

ALTER POLICY tenant_isolation ON message_attachments
    USING (workspace_id = current_workspace_id() AND workspace_id = current_setting('app.workspace_id', true))
    WITH CHECK (workspace_id = current_workspace_id());
