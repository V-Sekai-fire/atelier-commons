#!/usr/bin/env bash
# documentation_browser.sh: the one way gates/documentation.sh starts a browser. Sourced, it sets
# DOCUMENTATION_BROWSER to a headless Chromium with a throwaway profile under $WORK that cannot reach a
# keyring or the session bus, so the gate cannot put a prompt on anyone's screen. With --lint it fails if
# any file of gates/ starts a browser another way.
if [ "${1:-}" = "--lint" ]; then
	here="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
	# A launch line names a browser program and gives it a flag. Each must carry --password-store=basic.
	bad="$(grep -rnE '(chromium|chrome|msedge|electron|playwright|puppeteer)[^|;]* --[a-z]' "$here" --include='*.sh' --include='*.py' |
		grep -v -- '--password-store=basic' | grep -v 'documentation_browser.sh:.*grep' || true)"
	if [ -n "$bad" ]; then
		echo "a browser is started without --password-store=basic:"
		echo "$bad"
		exit 1
	fi
	echo "every browser launch line of gates/ carries --password-store=basic"
	exit 0
fi
profile="$(mktemp -d "${WORK:-${TMPDIR:-/tmp}}/browser-profile.XXXXXX")"
export DBUS_SESSION_BUS_ADDRESS=/dev/null
export DOCUMENTATION_BROWSER="chromium --headless --no-sandbox --disable-gpu --password-store=basic --use-mock-keychain --user-data-dir=$profile --no-first-run --no-default-browser-check --disable-sync"
