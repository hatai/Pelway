INSERT INTO admin_audit_events
    (workspace_id, at_ms, actor, subject, reason, kind, result,
     snapshot_hash, policy_version, prev_hash, hash, ref_id)
VALUES
    ('admin', 1, 'ops', 'ws-a', '調査', 'admin-op-intent', 'pending',
     decode(repeat('01', 32), 'hex'), 1, decode(repeat('00', 32), 'hex'),
     decode(repeat('02', 32), 'hex'), NULL);
INSERT INTO admin_audit_events
    (workspace_id, at_ms, actor, subject, reason, kind, result,
     snapshot_hash, policy_version, prev_hash, hash, ref_id)
SELECT 'admin', 2, 'ops', 'ws-a', '調査', 'admin-op-result', 'ok',
       decode(repeat('03', 32), 'hex'), 1, hash, decode(repeat('04', 32), 'hex'), id
FROM admin_audit_events;
