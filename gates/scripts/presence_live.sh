#!/usr/bin/env bash
# presence_live.sh CASE -- one run of gates/presence.sh on the desk that it started: two clients (201 and 202) walk about
# and watch each other for SECONDS, each records what it drew, and presence_judge.py holds the records to each other.
#
#   both         both clients and the judge must be content
#   swap-hands   202 draws the hands of 201 swapped. The judge must say so
#   swap-names   202 gives 201 its own name. The judge must say so
#   leaves       201 closes 4 s after it first saw 202. It is let go within about 3.5 s, or 0.3 s when the server says
#                that it left, and 202 must fail for the seconds without them
#   no-result    live_desk_run.sh must give no result for a server of another build, and for one that stops in between
#
# A control passes only by its own reason. NO RESULT exits 3 in every case, and is neither a pass nor a fault that was
# caught.
set -uo pipefail
. "$WORK/programs.sh"
SECONDS_WATCHED=14
SECONDS_STAYED=5 # after its verdict: a person who leaves is gone within a second, and the other still watches
STEPS_LOST_MOST=1 # in 100, of the authority's own count
case="$1"
run="$WORK/runs/$case"
mkdir -p "$run"

no_result() {
	echo "NO RESULT: $*"
	exit 3
}
fail() {
	echo "FAIL: $*"
	exit 1
}
client() { # its name, then its own arguments
	local name="$1"
	shift
	timeout 150 "$ENGINE" --headless --path "$(wslpath -w "$PROJECT")" \
		--script res://tests/cube_sandbox/presence_client.gd -- --gw="https://127.0.0.1:$PRESENCE_PORT/zone" \
		--disc="http://127.0.0.1:$((PRESENCE_PORT + 1))/cert-hash" --zone=7777 --seconds="$SECONDS_WATCHED" \
		--stay="$SECONDS_STAYED" \
		--record="$(wslpath -w "$run")\\$name.jsonl" "$@" > "$run/$name.out" 2>&1 < /dev/null
	grep -ao 'PRESENCE_CLIENT_.*' "$run/$name.out" | tr -d '\r' | tail -1 > "$run/$name"
	echo "$name: $(cat "$run/$name")"
}

if [ "$case" = pair ]; then # under live_desk_run.sh, from below. Its answer is in the files, and not in its status
	run="$WORK/runs/$2"
	walker=() watcher=()
	case "$2" in
	swap-hands | swap-names) watcher=(--plant="$2") ;;
	leaves) walker=(--stop-after=4) ;;
	esac
	client walker --player=201 --watch-person=202 --body=1,2,3 --poses=generator:walk_about "${walker[@]}" &
	client watcher --player=202 --watch-person=201 --body=4,5,6 --poses=generator:walk_about "${watcher[@]}" &
	wait
	python3 gates/scripts/presence_judge.py "$run/walker.jsonl" "$run/watcher.jsonl" > "$run/judge" 2>&1
	echo $? > "$run/judge_status"
	cat "$run/judge"
	exit 0
fi

held_to() { # a SHA-256, then the command
	local sha256="$1"
	shift
	bash client/desk/live_desk_run.sh --commit "$AUTHORITY_COMMIT" --sha256 "$sha256" --record "$run/record" "$@"
}

if [ "$case" = no-result ]; then
	held_to "$(printf 'another build' | sha256sum | cut -d' ' -f1)" -- true
	[ $? = 3 ] || fail "a server of another build was not told from the one that was named"
	held_to "$AUTHORITY_SHA256" -- true || fail "the server that was named was not taken for itself"
	held_to "$AUTHORITY_SHA256" -- bash client/desk/live_desk_stop.sh netphysd
	[ $? = 3 ] || fail "a run whose server was stopped had a result"
	echo "no result for another build, nor for a server that stopped"
	exit 0
fi

held_to "$AUTHORITY_SHA256" --steps-lost-most "$STEPS_LOST_MOST" -- bash "$0" pair "$case"
status=$?
[ "$status" = 0 ] || exit "$status" # it has said why
if grep -q '^PRESENCE_CLIENT_NO_RESULT' "$run/walker" "$run/watcher" || [ "$(cat "$run/judge_status")" = 3 ]; then
	no_result "a client or the server had no time to work"
fi
[ -s "$run/watcher" ] || {
	tail -20 "$run/watcher.out"
	fail "the watcher's client ended without a verdict"
}
case "$case" in
both)
	for name in walker watcher; do
		grep -q '^PRESENCE_CLIENT_PASS' "$run/$name" || {
			tail -20 "$run/$name.out"
			fail "the $name does not see the other as a walking body"
		}
	done
	[ "$(cat "$run/judge_status")" = 0 ] && grep -qx 'PRESENCE_PASS' "$run/judge" || fail "the judge says they were not there for each other"
	;;
swap-hands) grep -q '^FAIL 202 sees 201: the left hand is where the right hand is' "$run/judge" || fail "control: swapped hands were not caught" ;;
swap-names) grep -q '^FAIL 202 sees 201: named ' "$run/judge" || fail "control: another's name was not caught" ;;
leaves) grep -q '^PRESENCE_CLIENT_FAIL .*the body was missing' "$run/watcher" || fail "control: a person who had gone was still seen, or something else failed" ;;
*) fail "no such case: $case" ;;
esac
[ "$case" = both ] && echo "they see each other" || echo "control $case: caught"
