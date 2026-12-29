INSERT INTO message_attachments
    (workspace_id, attachment_id, message_id, name, content_hash, storage_key,
     mime, size, encryption, origin_kind, inspect_result, position)
SELECT ws, 'f3', 'm1', '資料2.pdf', 'sha256:' || repeat('b', 64),
       'workspaces/' || ws || '/attachments/f3',
       'application/pdf', 10, 'plain', 'human_upload', 'not_inspected', 1
FROM (VALUES ('ws-a'), ('ws-b')) AS w (ws);
