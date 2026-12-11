import json, os, re, secrets, sys

qdir, repo, branch, reason, expected, actual = sys.argv[1:]
try:
    dfd = os.open(qdir, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW)
    token = os.environ.get("PELWAY_RESIGN_ALERT_TEST_TOKEN") or secrets.token_hex(8)
    if not re.fullmatch(r"[A-Za-z0-9_-]{1,64}", token): sys.exit(1)
    name = "resign-alert-" + token + ".json"; tmp = "." + name + ".tmp"
    fd = os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW, 0o600, dir_fd=dfd)
    with os.fdopen(fd, "w") as f: json.dump({"kind": "resign-alert", "repo": repo, "branch": branch, "reason": reason, "expected": expected, "actual": actual}, f, ensure_ascii=False)
    os.replace(tmp, name, src_dir_fd=dfd, dst_dir_fd=dfd); print(name)
except (OSError, ValueError):
    sys.exit(1)
