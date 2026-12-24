"""Exercise the exact jq filter used by Home Manager, without user state."""
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import unittest

FILTER = Path(__file__).resolve().parents[1] / "merge-pi-packages.jq"
REPO = Path(__file__).resolve().parents[6]
# The patched compaction copy (jmos#405's fix); upstream git sources of the
# same repository are aliased to it, so a merge replaces them.
COMPACTION = "local/pi-openai-server-compaction"
UPSTREAM = "git:github.com/algal/pi-openai-server-compaction@8a3de2f3b0c178fdd6f73f2f94172dfc3943e466"
PINS = [
    COMPACTION,
    "npm:@langchain/langsmith-pi-extension@0.2.1",
    "git:git@github.com:jack-michaud/pi-nvim.git@reviewed",
    "git:github.com/kylesnowschwartz/pi-bionic-reading@reviewed",
]
LOCAL = "../../Code/github.com/kylesnowschwartz/pi-bionic-reading"


def merge(settings):
    result = subprocess.run(
        ["jq", "--argjson", "packages", json.dumps([PINS]),
         "--argjson", "aliases", json.dumps({
             LOCAL: PINS[3], "github.com/algal/pi-openai-server-compaction": COMPACTION}),
         "-f", str(FILTER)],
        input=json.dumps(settings), text=True, capture_output=True, check=True,
    )
    return json.loads(result.stdout)


class PiPackagesTest(unittest.TestCase):
    def test_empty_and_idempotent(self):
        result = merge({})
        self.assertEqual(result, {"packages": PINS})
        self.assertEqual(merge(result), result)

    def test_keeps_unrelated_settings_and_packages(self):
        other = ["git:github.com/algal/pi-openai-server-compaction-extra@dev",
                 "npm:@langchain/langsmith-pi-extension-extra@1",
                 "./private-local-extension", {"source": "npm:unmanaged", "skills": []}]
        settings = {"theme": "dark", "extensions": ["-builtin:mcp"],
                    "skills": ["-../skills/example"], "packages": other}
        result = merge(settings)
        self.assertEqual(result, settings | {"packages": other + PINS})

    def test_repins_without_enabling_filtered_resources(self):
        entry = {"source": "npm:@langchain/langsmith-pi-extension@0.1.0",
                 "extensions": [], "skills": [], "autoload": False}
        result = merge({"packages": [entry]})
        self.assertIn(entry | {"source": PINS[1]}, result["packages"])

    def test_adopts_local_path_and_keeps_object_over_duplicate_string(self):
        entry = {"source": LOCAL, "extensions": ["!index.ts"], "themes": []}
        result = merge({"packages": [PINS[3], entry]})
        self.assertEqual(len(result["packages"]), len(PINS))
        self.assertIn(entry | {"source": PINS[3]}, result["packages"])
        self.assertEqual(merge(result), result)

    def test_verified_github_source_forms(self):
        for source in ["git:github.com/jack-michaud/pi-nvim@old",
                       "git:git@github.com:jack-michaud/pi-nvim.git",
                       "git:ssh://git@github.com/jack-michaud/pi-nvim.git@old",
                       "https://github.com/jack-michaud/pi-nvim.git"]:
            with self.subTest(source=source):
                result = merge({"packages": [{"source": source, "extensions": []}]})
                self.assertEqual(len(result["packages"]), len(PINS))
                self.assertIn({"source": PINS[2], "extensions": []}, result["packages"])

    def test_slashed_git_refs_are_repinned(self):
        for index in [2, 3]:
            pin = PINS[index]
            repository = pin.rsplit("@", 1)[0]
            for ref in ["feature/review", "refs/tags/v1.0", "team/feature/review"]:
                for filtered in [False, True]:
                    with self.subTest(pin=pin, ref=ref, filtered=filtered):
                        source = repository + "@" + ref
                        entry = {"source": source, "extensions": []} if filtered else source
                        result = merge({"packages": [entry, pin]})
                        expected = {"source": pin, "extensions": []} if filtered else pin
                        self.assertEqual(len(result["packages"]), len(PINS))
                        self.assertIn(expected, result["packages"])
                        self.assertEqual(merge(result), result)

    def test_slashed_refs_in_all_verified_github_forms(self):
        for source in ["git:github.com/jack-michaud/pi-nvim@feature/review",
                       "git:git@github.com:jack-michaud/pi-nvim.git@feature/review",
                       "git:ssh://git@github.com/jack-michaud/pi-nvim.git@refs/tags/v1",
                       "https://github.com/jack-michaud/pi-nvim.git@feature/review"]:
            with self.subTest(source=source):
                result = merge({"packages": [{"source": source, "extensions": []}]})
                self.assertEqual(len(result["packages"]), len(PINS))
                self.assertIn({"source": PINS[2], "extensions": []}, result["packages"])

    def test_unrelated_ssh_sources_keep_their_identity(self):
        others = ["git:git@gitlab.com:algal/pi-openai-server-compaction@feature/review",
                  "git:git@github.com:algal/pi-openai-server-compaction-extra@feature/review"]
        result = merge({"packages": others})
        self.assertEqual(result["packages"], others + PINS)

    def test_unversioned_npm_and_missing_packages(self):
        self.assertEqual(merge({"packages": ["npm:@langchain/langsmith-pi-extension"]}),
                         {"packages": PINS})
        self.assertEqual(merge({"packages": None}), {"packages": PINS})


def compaction_sources(settings):
    sources = [p if isinstance(p, str) else p["source"] for p in settings["packages"]]
    return [s for s in sources if "pi-openai-server-compaction" in s]


class CompactionPackageTest(unittest.TestCase):
    """Pi must load only the patched compaction copy (nix#8, jmos#405)."""

    def test_upstream_git_entry_is_replaced_by_patched_copy(self):
        for upstream in [UPSTREAM, {"source": UPSTREAM, "extensions": []},
                         "git:github.com/algal/pi-openai-server-compaction@other",
                         "https://github.com/algal/pi-openai-server-compaction"]:
            with self.subTest(upstream=upstream):
                result = merge({"packages": [COMPACTION, upstream]})
                self.assertEqual(compaction_sources(result), [COMPACTION])
                self.assertEqual(merge(result), result)

    @unittest.skipUnless(shutil.which("nix"), "needs nix to build the activation")
    def test_damocles_activation_keeps_one_compaction_package(self):
        """Run the exact activation script DAMOCLES's rebuild runs."""
        expr = (f'let f = builtins.getFlake "path:{REPO}"; c = f.darwinConfigurations.DAMOCLES; '
                'in c.pkgs.writeText "pi-activation" '
                'c.config.home-manager.users.${c.config.user.name}.home.activation.piPackages.data')
        built = subprocess.run(
            ["nix", "build", "--no-link", "--print-out-paths", "--impure", "--expr", expr],
            text=True, capture_output=True, check=True).stdout.strip()
        script = re.search(r"/nix/store/\S+-merge-pi-packages", Path(built).read_text())[0]
        # Settings as they were on 2026-12-20: both copies listed.
        before = {"theme": "dark", "packages": [
            "../../Code/github.com/kylesnowschwartz/pi-bionic-reading",
            COMPACTION, "npm:@langchain/langsmith-pi-extension", UPSTREAM]}
        with tempfile.TemporaryDirectory() as home:
            settings = Path(home, ".pi/agent/settings.json")
            settings.parent.mkdir(parents=True)
            settings.write_text(json.dumps(before))
            subprocess.run([script], env=os.environ | {"HOME": home}, check=True)
            result = json.loads(settings.read_text())
        self.assertEqual(compaction_sources(result), [COMPACTION])
        self.assertEqual(result["theme"], "dark")


if __name__ == "__main__":
    unittest.main()
