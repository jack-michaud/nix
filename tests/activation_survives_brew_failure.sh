#!/usr/bin/env bash
# The tail of DAMOCLES's built `activate` script (from "# Homebrew Bundle" to
# the end), run under the script's own `set -e -o pipefail` with `brew bundle`
# made to fail. Checks that home-manager still runs and /run/current-system
# still switches (nix#12), so one bad brew entry cannot stop a rebuild there.
#
#   tests/activation_survives_brew_failure.sh                 # build and test
#   DAMOCLES_SYSTEM=/nix/store/...-darwin-system-... tests/...  # test a build
#
# Nothing on the machine changes: sudo, launchctl, ln and readlink are shell
# functions that only print what the script asked for.
set -euo pipefail
cd "$(dirname "$0")/.."

system="${DAMOCLES_SYSTEM:-}"
if [ -z "$system" ]; then
  system="$(nix build --no-link --print-out-paths '.#darwinConfigurations.DAMOCLES.system')"
fi
activate="$system/activate"

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

start="$(grep -n '^# Homebrew Bundle$' "$activate" | cut -d: -f1)"
if [ -z "$start" ]; then
  echo "FAIL: no '# Homebrew Bundle' section in $activate" >&2
  exit 1
fi

{
  echo 'set -e'
  echo 'set -o pipefail'
  echo 'systemConfig=/nix/store/fake-system'
  # brew bundle is the only `sudo ... env brew bundle` line; make it fail.
  echo 'sudo() { if [[ " $* " == *" brew bundle "* ]]; then echo BREW_BUNDLE_RAN; return 1; fi; echo "sudo $*"; }'
  echo 'launchctl() { if [[ "$*" == *activation-* ]]; then echo HOME_MANAGER_RAN; fi; }'
  echo 'readlink() { echo /nix/store/fake-system; }'
  echo 'ln() { if [[ "$*" == *" /run/current-system" ]]; then echo CURRENT_SYSTEM_SWITCHED; fi; }'
  # Pretend Homebrew is installed whatever this machine has.
  tail -n "+$start" "$activate" | sed 's|^if \[ -f "/opt/homebrew/bin/brew" \]; then$|if true; then|'
} > "$work/tail.sh"

status=0
bash "$work/tail.sh" > "$work/out" 2>&1 || status=$?

fail=0
for marker in BREW_BUNDLE_RAN HOME_MANAGER_RAN CURRENT_SYSTEM_SWITCHED; do
  if ! grep -qx "$marker" "$work/out"; then
    echo "FAIL: $marker missing" >&2
    fail=1
  fi
done
if [ "$status" -ne 0 ]; then
  echo "FAIL: activation tail exited $status" >&2
  fail=1
fi
if ! grep -q 'brew bundle failed earlier in this rebuild' "$work/out"; then
  echo "FAIL: no reminder of the brew failure after home-manager" >&2
  fail=1
fi
if [ "$fail" -ne 0 ]; then
  echo "--- output of $activate tail:" >&2
  cat "$work/out" >&2
  exit 1
fi
echo "PASS: brew bundle failed, home-manager ran, /run/current-system switched ($system)"
