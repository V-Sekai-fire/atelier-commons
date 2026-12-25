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
#   VRM1=DIR                                                    the directory of the two VRM 1.0 samples: the avatar checks
#                                                               run on each of them too
#   RENDERED=1                                                  and the check of what the wearer's eyes are drawn, in a
#                                                               window kept off the screen (it needs a renderer)
#
#   ONLY=NAME                                                   that check alone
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

# How a check is shown: with no window, or, for the one that needs a renderer, in a window kept off the screen.
window=(--headless)

run() { # name, script, then its arguments
	local name="$1" script="$2"
	shift 2
	[ -z "${ONLY:-}" ] || [ "$ONLY" = "$name" ] || return 0
	if (cd "$client" && timeout 900 "$GODOT" "${window[@]}" --path . --script "res://tests/cube_sandbox/$script" -- "$@") \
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
run session_hello session_hello_test.gd
run party_schedule party_schedule_test.gd ${VECTORS:+--vectors=$VECTORS}
run party_beacon party_beacon_test.gd
run featuring featuring_test.gd ${VECTORS:+--vectors=$VECTORS}
run arm_calibration arm_calibration_test.gd
run vrm_capsule vrm_capsule_test.gd
run tapered_capsule tapered_capsule_test.gd
run joint_display joint_display_test.gd
run desktop_source desktop_source_test.gd
run pointing pointing_test.gd
run player_packets player_packets_test.gd ${VECTORS:+--vectors=$VECTORS}
run command_packets command_packets_test.gd ${VECTORS:+--vectors=$VECTORS}
run people_session people_session_test.gd
run peer_markers peer_bodies_test.gd --avatar=none
# The avatar checks need a .vrm, and none is in the tree: name one in AVATAR, or they say they are skipped.
run avatar avatar_test.gd ${AVATAR:+--avatar=$AVATAR}
run peer_bodies peer_bodies_test.gd ${AVATAR:+--avatar=$AVATAR}
run people_in_sight people_in_sight_test.gd --avatar="${AVATAR:-none}"
run peer_springs peer_springs_test.gd ${AVATAR:+--avatar=$AVATAR}
run people_step people_step_test.gd
run people_far people_far_test.gd
run person_states person_states_test.gd
run avatar_arms avatar_arms_test.gd ${AVATAR:+--avatar=$AVATAR}
run calm_springs calm_springs_test.gd ${AVATAR:+--avatar=$AVATAR}
run twist_constraints twist_constraints_test.gd
run skirt skirt_test.gd ${AVATAR:+--avatar=$AVATAR}
run avatar_head avatar_head_test.gd ${AVATAR:+--avatar=$AVATAR}
run held_in_hand held_in_hand_test.gd ${AVATAR:+--avatar=$AVATAR}
# A VRM 1.0 avatar is held to the same checks: name the directory of the consortium's two samples in VRM1
# (tools/fetch_vrm1_samples.gd fetches them outside the tree and prints it).
vrm1=()
if [ -n "${VRM1:-}" ]; then
	for sample in Seed-san VRM1_Constraint_Twist_Sample; do
		[ -f "$VRM1/$sample.vrm" ] && vrm1+=("$sample")
	done
fi
if [ "${#vrm1[@]}" -eq 0 ]; then
	echo "skip  VRM 1.0 avatars: no sample named in VRM1"
fi
for sample in "${vrm1[@]}"; do
	short="${sample%%_*}"
	run "ingest $short" avatar_vrm1_ingest.gd --avatar="$VRM1/$sample.vrm"
	run "avatar $short" avatar_test.gd --avatar="$VRM1/$sample.vrm"
	run "arms $short" avatar_arms_test.gd --avatar="$VRM1/$sample.vrm"
	run "head $short" avatar_head_test.gd --avatar="$VRM1/$sample.vrm"
	run "held $short" held_in_hand_test.gd --avatar="$VRM1/$sample.vrm"
done
# What the wearer's eyes are actually drawn: it needs a renderer, so RENDERED=1 asks for it where there is one.
if [ -n "${RENDERED:-}" ]; then
	window=(--position 4000,3000 --resolution 640x640)
	[ -n "${AVATAR:-}" ] && run "head rendered" avatar_head_render.gd --avatar="$AVATAR"
	for sample in "${vrm1[@]}"; do
		run "rendered ${sample%%_*}" avatar_head_render.gd --avatar="$VRM1/$sample.vrm"
	done
	window=(--headless)
fi
[ -n "${GOLDEN:-}" ] && run upstream cube_sandbox_test.gd --golden="$GOLDEN"
if [ "${1:-}" = "--live" ]; then
	run play_through play_through.gd "${server[@]}" --player=201 --watch=101:1
	run person_session person_session.gd "${server[@]}"
	run placement placement.gd "${server[@]}"
	run like_session like_session.gd "${server[@]}"
	run flat_person flat_person.gd "${server[@]}" --party-seed=7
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
