#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# live_desk_stop.sh -- stop what live_desk_start.sh started: its three systemd user units, by name. With a unit
# name after the script name (bot, netphysd or fdb), only that one: stopping netphysd alone is the control of the
# client's play-through.
set -euo pipefail
names=("$@")
[ "${#names[@]}" -gt 0 ] || names=(bot netphysd fdb)
for name in "${names[@]}"; do
	case "$name" in
	bot | netphysd | fdb) ;;
	*) echo "live desk: no such unit: $name (bot, netphysd or fdb)" >&2; exit 2 ;;
	esac
	unit="${LIVE_DESK_UNITS:-atelier-live-desk}-$name.service"
	if systemctl --user is-active --quiet "$unit"; then
		systemctl --user stop "$unit"
		echo "live desk: stopped $name"
	else
		echo "live desk: $name was not running"
	fi
	systemctl --user reset-failed "$unit" 2>/dev/null || true
done
