INSERT INTO channel_members
    (workspace_id, channel_id, member_id, position, display_name, member_kind)
VALUES ('ws-a', 'general', 'hana', 0, 'はな', 'human'),
       ('ws-b', 'general', 'helper', 0, '手伝い', 'bot');
INSERT INTO messages
    (workspace_id, channel_id, id, seq, author, body,
     member_kind, purpose_id, thread_root, client_msg_id)
VALUES ('ws-a', 'general', 'm2', 2, 'hana', '返信です', 'human', 'P01', 'm1', 'c1'),
       ('ws-b', 'general', 'm2', 2, 'helper', '承知しました', 'bot', 'P02', 'm1', 'c1');
