#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# role_desk_stop.sh -- stop what role_desk_start.sh started: its systemd user units, by name. With a unit name after
# the script name (bot or fdb), only that one.
set -euo pipefail
prefix="${ROLE_DESK_NAME:-atelier-role-desk}"
names=("$@")
[ "${#names[@]}" -gt 0 ] || names=(bot fdb)
for name in "${names[@]}"; do
	case "$name" in
	bot | fdb) ;;
	*) echo "role desk: no such unit: $name (bot or fdb)" >&2; exit 2 ;;
	esac
	unit="$prefix-$name.service"
	if systemctl --user is-active --quiet "$unit"; then
		systemctl --user stop "$unit"
		echo "role desk: stopped $name"
	else
		echo "role desk: $name was not running"
	fi
	systemctl --user reset-failed "$unit" 2> /dev/null || true
done
