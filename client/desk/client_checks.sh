#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# client_checks.sh -- every check of the client that needs no OpenXR: no runtime, no pilot, no window. Run it from
# anywhere, with the engine named in GODOT (the editor binary client/README.md names):
#
#   GODOT=/path/to/godot client/desk/client_checks.sh            the checks that need no server
#   GODOT=... client/desk/client_checks.sh --live                 and those against the live desk (live_desk_start.sh)
#   GODOT=... GOLDEN=DIR client/desk/client_checks.sh             and the upstream tests, with the wire's golden vectors
#   VECTORS=DIR                                                 where party_vectors.json and featured_vectors.json are, when
#                                                               the project is not beside layers/vsekaiCommons/design
#
# A check fails when its script does, and the whole run fails when any line of any log names OpenXR: none of these
# may touch it. The one look through OpenXR is client/desk/headset_session.ps1, and it is not part of this.
set -uo pipefail
client="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
: "${GODOT:?name the engine binary in GODOT}"
port="${LIVE_DESK_PORT:-7483}"
server=(--gw="https://127.0.0.1:$port/zone" --disc="http://127.0.0.1:$((port + 1))/cert-hash" --zone="${LIVE_DESK_ZONE:-7777}")
logs="$(mktemp -d)"
failed=0

run() { # name, script, then its arguments
	local name="$1" script="$2"
	shift 2
	if (cd "$client" && timeout 900 "$GODOT" --headless --path . --script "res://tests/cube_sandbox/$script" -- "$@") \
		> "$logs/$name.log" 2>&1; then
		printf 'ok    %-18s %s\n' "$name" "$(grep -aE '_PASS|_SKIPPED|checks, 0 problems' "$logs/$name.log" | tail -1 | cut -c1-110)"
	else
		printf 'FAIL  %-18s %s\n' "$name" "$(grep -aE '_FAIL|problems|ERROR' "$logs/$name.log" | tail -1 | cut -c1-110)"
		failed=1
	fi
}

run drawing_oracle drawing_oracle_test.gd
run motion_predict motion_predict_test.gd
run dead_reckoning dead_reckoning_test.gd
run jitter_buffer jitter_buffer_test.gd
run round_trip round_trip_test.gd
run party_schedule party_schedule_test.gd ${VECTORS:+--vectors=$VECTORS}
run party_beacon party_beacon_test.gd
run featuring featuring_test.gd ${VECTORS:+--vectors=$VECTORS}
run arm_calibration arm_calibration_test.gd
run vrm_capsule vrm_capsule_test.gd
run tapered_capsule tapered_capsule_test.gd
run joint_display joint_display_test.gd
run desktop_source desktop_source_test.gd
run pointing pointing_test.gd
# The avatar checks need a .vrm, and none is in the tree: name one in AVATAR, or they say they are skipped.
run avatar avatar_test.gd ${AVATAR:+--avatar=$AVATAR}
run avatar_arms avatar_arms_test.gd ${AVATAR:+--avatar=$AVATAR}
run avatar_head avatar_head_test.gd ${AVATAR:+--avatar=$AVATAR}
run held_in_hand held_in_hand_test.gd ${AVATAR:+--avatar=$AVATAR}
run avatar_vrm1_ingest avatar_vrm1_ingest.gd
[ -n "${GOLDEN:-}" ] && run upstream cube_sandbox_test.gd --golden="$GOLDEN"
if [ "${1:-}" = "--live" ]; then
	run play_through play_through.gd "${server[@]}" --player=201 --watch=101:1
	run person_session person_session.gd "${server[@]}"
	run placement placement.gd "${server[@]}"
	run like_session like_session.gd "${server[@]}"
	run visibility_walk visibility_walk.gd "${server[@]}"
fi
if grep -ail 'openxr' "$logs"/*.log > /dev/null; then
	echo "FAIL  a check's log names OpenXR: $(grep -ail 'openxr' "$logs"/*.log | xargs -n1 basename | tr '\n' ' ')"
	failed=1
else
	echo "ok    no log names OpenXR"
fi
echo "logs: $logs"
[ "$failed" = 0 ] && echo CLIENT_CHECKS_PASS || { echo CLIENT_CHECKS_FAIL; exit 1; }
