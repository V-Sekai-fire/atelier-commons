#!/usr/bin/env bash
# people_sight -- people who walk on a live netphysd: everybody is shown to everybody, less often from afar
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

export SIGHT_FDB_PORT="${SIGHT_FDB_PORT:-4808}" SIGHT_PORT="${SIGHT_PORT:-7467}"

step "The judge passes a recording that is right, and catches each defect planted in it" <<'STEP'
python3 gates/scripts/people_sight_made.py "$WORK/made"
STEP

step "Build the server, the seeder, the guest and the recorder" <<'STEP'
for output in fdbserver fdbcli seed netphysd avbd-guest people-recorder; do
  nix build --print-build-logs ".#$output" -o "$WORK/$output"
done
cat > "$WORK/programs.sh" <<EOF
export FDBSERVER="$WORK/fdbserver/bin/fdbserver" FDBCLI="$WORK/fdbcli/bin/fdbcli" SEED="$WORK/seed/bin/seed"
export NETPHYSD="$WORK/netphysd/bin/netphysd" PEOPLE_RECORDER="$WORK/people-recorder/bin/people_recorder"
export GUEST_ELF="$WORK/avbd-guest/share/cube.elf" OLD_NETPHYSD="$WORK/other/netphysd"
EOF
mkdir "$WORK/other" && cp "$WORK/netphysd/bin/netphysd" "$WORK/other/netphysd"
chmod u+w "$WORK/other/netphysd" && printf '\0' >> "$WORK/other/netphysd" # it runs the same and is another file
STEP

step -t 600 "A server that is stopped, another or started again gives no result" <<'STEP'
. "$WORK/programs.sh"
WORK="$WORK/no_result" bash gates/scripts/people_sight_live.sh no_result
STEP

for part in cases pauses crowd crowd_far; do
	export part
	step -t 900 "Everybody is shown to everybody: $part" <<'STEP'
. "$WORK/programs.sh"
WORK="$WORK/$part" bash gates/scripts/people_sight_live.sh "$part"
STEP
done
