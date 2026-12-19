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
