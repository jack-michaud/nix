#!/usr/bin/env bash
# End to end: the claude-backup script this flake builds for DAMOCLES, run
# against a throwaway WAL-mode SQLite database held open by a writer, a fake
# transcripts folder, and a throwaway folder on spark over real ssh.
#
#   tests/claude_backup_e2e.sh            # build from the flake and test
#   CLAUDE_BACKUP_BIN=/path tests/claude_backup_e2e.sh   # test another build
#   CLAUDE_BACKUP_E2E_REMOTE_HOST=""  ...                # skip the ssh part
#
# Checks: the db copy holds rows that are only in the WAL (a cp of the main
# file would miss them); the originals are unchanged; a transcript deleted
# at the source stays in the archive (local and remote); a second run
# appends new transcripts.
set -euo pipefail
cd "$(dirname "$0")/.."

bin="${CLAUDE_BACKUP_BIN:-}"
if [ -z "$bin" ]; then
  # Build the plist DAMOCLES installs and run exactly what it names.
  plist="$(nix build --no-link --print-out-paths \
    '.#darwinConfigurations.DAMOCLES.config.environment.userLaunchAgents."org.nixos.claude-backup.plist".source')"
  bin="$(plutil -extract ProgramArguments.0 raw "$plist")"
fi
remote_host="${CLAUDE_BACKUP_E2E_REMOTE_HOST-spark}"

work="$(mktemp -d)"
remote_dir="/tmp/claude-backup-e2e-$$"
writer_pid=""
cleanup() {
  [ -n "$writer_pid" ] && kill "$writer_pid" 2>/dev/null || true
  rm -rf "$work"
  [ -n "$remote_host" ] && ssh -o BatchMode=yes "$remote_host" "rm -rf '$remote_dir'" || true
}
trap cleanup EXIT

fail() { echo "FAIL: $*" >&2; exit 1; }
pass() { echo "ok: $*"; }

# Source data.
mkdir -p "$work/projects/-proj-a" "$work/projects/-proj-b"
echo '{"a":1}' > "$work/projects/-proj-a/s1.jsonl"
echo '{"b":1}' > "$work/projects/-proj-b/s2.jsonl"

# A WAL database with committed rows still only in the -wal file, kept open.
db="$work/ccsa.db"
python3 -I - "$db" "$work/ready" <<'PY' &
import sqlite3, sys, time, pathlib
c = sqlite3.connect(sys.argv[1])
c.execute("PRAGMA journal_mode=WAL")
c.execute("PRAGMA wal_autocheckpoint=0")
c.execute("CREATE TABLE s(id INTEGER PRIMARY KEY, v TEXT)")
c.executemany("INSERT INTO s(v) VALUES (?)", [(f"row{i}",) for i in range(1000)])
c.commit()
pathlib.Path(sys.argv[2]).touch()
time.sleep(600)
PY
writer_pid=$!
for _ in $(seq 50); do [ -f "$work/ready" ] && break; sleep 0.1; done
[ -f "$work/ready" ] || fail "writer did not start"
[ -s "$db-wal" ] || fail "expected a non-empty WAL"

before="$(cd "$work" && shasum -a 256 ccsa.db ccsa.db-wal projects/*/*)"

export CLAUDE_BACKUP_PROJECTS="$work/projects"
export CLAUDE_BACKUP_CCSA_DB="$db"
export CLAUDE_BACKUP_DEST="$work/archive"
export CLAUDE_BACKUP_REMOTE="${remote_host:+$remote_host:$remote_dir/DAMOCLES}"

"$bin"

after="$(cd "$work" && shasum -a 256 ccsa.db ccsa.db-wal projects/*/*)"
[ "$before" = "$after" ] || fail "originals changed"
pass "originals unchanged"

n="$(sqlite3 "$work/archive/ccsa.db" 'SELECT count(*) FROM s' 2>&1 || true)"
[ "$n" = 1000 ] || fail "db copy has $n rows, want 1000 (WAL rows lost)"
pass "db copy has all 1000 rows, though they were only in the WAL"
[ ! -e "$work/archive/.ccsa.db.partial" ] || fail "partial file left behind"

# Claude deletes one transcript, writes another; second run.
rm "$work/projects/-proj-a/s1.jsonl"
echo '{"c":1}' > "$work/projects/-proj-b/s3.jsonl"
"$bin"

for f in -proj-a/s1.jsonl -proj-b/s2.jsonl -proj-b/s3.jsonl; do
  [ -f "$work/archive/projects/$f" ] || fail "local archive misses $f"
done
pass "local archive keeps the deleted transcript and has the new one"

if [ -n "$remote_host" ]; then
  got="$(ssh -o BatchMode=yes "$remote_host" "cd '$remote_dir/DAMOCLES' && ls projects/-proj-a projects/-proj-b && sqlite3 ccsa.db 'SELECT count(*) FROM s' 2>/dev/null || python3 -c 'import sqlite3;print(sqlite3.connect(\"ccsa.db\").execute(\"select count(*) from s\").fetchone()[0])'")"
  for want in s1.jsonl s2.jsonl s3.jsonl 1000; do
    grep -qx "$want" <<<"$got" || fail "remote misses $want; got: $got"
  done
  pass "remote copy on $remote_host has all transcripts and the 1000-row db"
fi
echo "PASS"
