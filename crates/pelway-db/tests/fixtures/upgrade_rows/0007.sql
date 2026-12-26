INSERT INTO message_attachments
    (workspace_id, attachment_id, message_id, name, content_hash, storage_key,
     mime, size, encryption, origin_kind, origin_ref, inspect_result)
SELECT ws, id, 'm1', '資料.pdf', 'sha256:' || repeat('a', 64),
       'workspaces/' || ws || '/attachments/' || id,
       'application/pdf', 10, 'plain', origin_kind, origin_ref, 'clean'
FROM (VALUES ('ws-a'), ('ws-b')) AS w (ws),
     (VALUES ('f1', 'human_upload', NULL), ('f2', 'bot_forward', 'f1'))
         AS f (id, origin_kind, origin_ref);
