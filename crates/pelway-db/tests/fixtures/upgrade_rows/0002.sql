INSERT INTO workspaces (id, name) VALUES ('ws-a', 'A 社'), ('ws-b', 'B 社');
INSERT INTO channels (workspace_id, id, name)
VALUES ('ws-a', 'general', '全体'), ('ws-b', 'general', '全体');
INSERT INTO messages (workspace_id, channel_id, id, seq, author, body)
VALUES ('ws-a', 'general', 'm1', 1, 'hana', 'こんにちは'),
       ('ws-b', 'general', 'm1', 1, 'taro', 'お疲れさまです');
