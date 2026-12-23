# Merged into ~/.claude/settings.json on every rebuild. Claude Code writes to
# that file too, so only the keys below are touched; all others are kept.

# The global-rule-files PostToolUse hook: drop any entry that runs
# global-rule-files.py, then append the current definition ($entry[0]).
.hooks.PostToolUse = (
  ((.hooks.PostToolUse // [])
   | map(select(
       ((.hooks // []) | map(.command // "") | join(" "))
       | contains("global-rule-files.py") | not)))
  + [$entry[0]]
)
# Keep session transcripts (the agent trace store): Claude Code deletes them
# after cleanupPeriodDays. 100 years is "forever"; 0 is not.
| .cleanupPeriodDays = 36500
# Opt out of Claude Code usage telemetry and other nonessential network
# traffic. Other env vars are kept.
| .env.DISABLE_TELEMETRY = "1"
| .env.CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC = "1"
# Auto mode's own allow rules (it reads autoMode only from user settings, not
# a project's .claude/). "$defaults" keeps the built-in rules. The managed rule
# is found by its opening words, so rewording it replaces the old text; other
# allow entries and other autoMode keys are kept.
| ("Deleting rebuildable leftovers is allowed (Jack, 2026-12-20): rm -rf of a target/ or node_modules/ folder, or of a done or archived task's scratch folder, under ~/.local/state/jmos/worktrees/ or ~/.local/state/jmos/agents/, and cargo clean in such a worktree. Never ~/.microsandbox, never the main checkout's target/, never ~/.local/state/jmos/install-target, and never a glob in $TMPDIR or /tmp.") as $leftovers
| .autoMode.allow = (
    ["$defaults"]
    + ((.autoMode.allow // [])
       | map(select(. != "$defaults"
                    and ((type == "string"
                          and startswith("Deleting rebuildable leftovers is allowed"))
                         | not))))
    + [$leftovers]
  )
