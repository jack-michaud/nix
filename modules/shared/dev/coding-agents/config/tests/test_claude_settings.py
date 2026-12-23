"""Exercise the exact jq filter Home Manager merges into ~/.claude/settings.json."""
import json
from pathlib import Path
import subprocess
import unittest

FILTER = Path(__file__).resolve().parents[1] / "merge-claude-settings.jq"
ENTRY = {"matcher": "Read", "hooks": [{"type": "command",
         "command": "python3 '/x/claude-hooks/global-rule-files.py'", "timeout": 10}]}
PRIVACY_ENV = {"DISABLE_TELEMETRY": "1",
               "CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC": "1"}
LEFTOVERS = ("Deleting rebuildable leftovers is allowed (Jack, 2026-12-20): rm -rf of a "
             "target/ or node_modules/ folder, or of a done or archived task's scratch "
             "folder, under ~/.local/state/jmos/worktrees/ or ~/.local/state/jmos/agents/, "
             "and cargo clean in such a worktree. Never ~/.microsandbox, never the main "
             "checkout's target/, never ~/.local/state/jmos/install-target, and never a "
             "glob in $TMPDIR or /tmp.")
AUTO_MODE = {"allow": ["$defaults", LEFTOVERS]}


def merge(settings):
    result = subprocess.run(
        ["jq", "--argjson", "entry", json.dumps([ENTRY]), "-f", str(FILTER)],
        input=json.dumps(settings), text=True, capture_output=True, check=True,
    )
    return json.loads(result.stdout)


class ClaudeSettingsTest(unittest.TestCase):
    def test_empty_file_gets_managed_keys_and_is_idempotent(self):
        result = merge({})
        self.assertEqual(result, {"hooks": {"PostToolUse": [ENTRY]},
                                  "cleanupPeriodDays": 36500,
                                  "env": PRIVACY_ENV,
                                  "autoMode": AUTO_MODE})
        self.assertEqual(merge(result), result)

    def test_keeps_other_keys(self):
        other_hook = {"matcher": "Bash", "hooks": [{"type": "command", "command": "lint"}]}
        settings = {"theme": "dark", "enabledPlugins": {"a@b": True},
                    "permissions": {"allow": ["Bash(ls:*)"]},
                    "hooks": {"PostToolUse": [other_hook], "Stop": [other_hook]}}
        result = merge(settings)
        self.assertEqual(result, settings | {
            "hooks": {"PostToolUse": [other_hook, ENTRY], "Stop": [other_hook]},
            "cleanupPeriodDays": 36500,
            "env": PRIVACY_ENV,
            "autoMode": AUTO_MODE})
        self.assertEqual(merge(result), result)

    def test_sets_privacy_env_and_keeps_other_env(self):
        for env in ({"FOO": "bar"}, {"FOO": "bar", "DISABLE_TELEMETRY": "0",
                     "CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC": "0"}):
            with self.subTest(env=env):
                self.assertEqual(merge({"env": env})["env"],
                                 {"FOO": "bar"} | PRIVACY_ENV)

    def test_replaces_short_or_zero_cleanup_period(self):
        for days in (0, 30):
            with self.subTest(days=days):
                self.assertEqual(merge({"cleanupPeriodDays": days})["cleanupPeriodDays"], 36500)

    def test_auto_mode_keeps_other_rules_and_replaces_old_wording(self):
        settings = {"autoMode": {
            "allow": ["Own rule", "$defaults",
                      "Deleting rebuildable leftovers is allowed (old wording)"],
            "soft_deny": ["$defaults", "Keep me"]}}
        result = merge(settings)["autoMode"]
        self.assertEqual(result, {"allow": ["$defaults", "Own rule", LEFTOVERS],
                                  "soft_deny": ["$defaults", "Keep me"]})


if __name__ == "__main__":
    unittest.main()
