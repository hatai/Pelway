-- tests/migration_lock.rs が使う。番号は本物の移行と重ならない値にする。
SET LOCAL lock_timeout = '200ms';
ALTER TABLE workspaces ADD COLUMN lock_probe TEXT;
