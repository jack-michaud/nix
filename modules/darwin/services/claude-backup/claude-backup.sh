# Nightly copy of the Claude Code transcripts and the CCSA database.
# Copies only: the originals are never moved, changed or deleted, and the
# archive keeps files Claude Code later deletes (rsync without --delete).
#
# Settings come from the environment (the launchd agent sets them):
#   CLAUDE_BACKUP_PROJECTS  transcripts folder, e.g. ~/.claude/projects
#   CLAUDE_BACKUP_CCSA_DB   ccsa.db path; empty or missing file = skip it
#   CLAUDE_BACKUP_DEST      local archive folder
#   CLAUDE_BACKUP_REMOTE    rsync target "host:path" for an off-machine copy;
#                           empty = local only

log() { printf '%s %s\n' "$(date '+%Y-%m-%dT%H:%M:%S%z')" "$*"; }

projects="${CLAUDE_BACKUP_PROJECTS:?}"
ccsa_db="${CLAUDE_BACKUP_CCSA_DB:-}"
dest="${CLAUDE_BACKUP_DEST:?}"
remote="${CLAUDE_BACKUP_REMOTE:-}"

mkdir -p "$dest"
status=0

# 1. ccsa.db: SQLite's online backup, never cp, so an open database (or one
# with a WAL) gives a consistent copy. Written to a temp file and checked,
# then renamed, so the previous good copy stays until the new one is whole.
if [ -n "$ccsa_db" ] && [ -f "$ccsa_db" ]; then
  tmp="$dest/.ccsa.db.partial"
  rm -f "$tmp"
  if sqlite3 "$ccsa_db" ".backup '$tmp'" \
     && [ "$(sqlite3 "$tmp" 'PRAGMA quick_check;')" = "ok" ]; then
    mv -f "$tmp" "$dest/ccsa.db"
    log "ccsa.db backed up ($(wc -c < "$dest/ccsa.db" | tr -d ' ') bytes)"
  else
    rm -f "$tmp"
    log "ERROR: ccsa.db backup failed; kept the previous copy"
    status=1
  fi
elif [ -n "$ccsa_db" ]; then
  log "ccsa.db not found at $ccsa_db; skipped"
fi

# 2. Transcripts: append-only mirror (no --delete).
if [ -d "$projects" ]; then
  if rsync -a "$projects/" "$dest/projects/"; then
    log "transcripts copied from $projects"
  else
    log "ERROR: transcript copy failed"
    status=1
  fi
else
  log "ERROR: $projects is not a folder"
  status=1
fi

# 3. Off-machine copy of the whole archive, also without --delete.
if [ -n "$remote" ]; then
  host="${remote%%:*}"
  path="${remote#*:}"
  # macOS's own ssh: nixpkgs' rejects UseKeychain in ~/.ssh/config.
  ssh_cmd="/usr/bin/ssh -o BatchMode=yes -o ConnectTimeout=20"
  if $ssh_cmd "$host" "mkdir -p '$path'" \
     && rsync -a -e "$ssh_cmd" --exclude=.ccsa.db.partial "$dest/" "$remote/"; then
    log "archive copied to $remote"
  else
    log "ERROR: copy to $remote failed"
    status=1
  fi
fi

exit "$status"
