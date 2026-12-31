INSERT INTO channels (workspace_id, id, name, visibility, description)
SELECT ws, 'c-public', '全社', 'public', 'だれでも参加できる'
FROM (VALUES ('ws-a'), ('ws-b')) AS w (ws);
