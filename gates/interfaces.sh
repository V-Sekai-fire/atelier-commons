#!/usr/bin/env bash
# interfaces -- each number of the wire reserved once, in core.json and on one page, and the packets of a person on the tick held by a C++ reader to a reference's known answers, with planted controls
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

step -a "Each number reserved once, and the pages and the code agree with core.json" <<'STEP'
python3 -B gates/scripts/interfaces_check.py
STEP

# Each control changes a copy of the tree, and the check must name what was changed.
step -a "Controls: a number reserved twice, a retired number used again, a moved field, a second table, another constant" <<'STEP'
design=layers/vsekaiCommons/design
plant() { # name, file, sed expression, what the check must say
	rm -rf "$WORK/planted"
	mkdir -p "$WORK/planted/$design" "$WORK/planted/client/cube_sandbox" "$WORK/planted/fdbserver/netphys"
	cp "$design"/*.md "$design/core.json" "$WORK/planted/$design/"
	cp client/cube_sandbox/{entity_packet,player_packets,command_packets,cube_hold}.gd "$WORK/planted/client/cube_sandbox/"
	cp fdbserver/netphys/{NetphysWire,NetphysCore}.h "$WORK/planted/fdbserver/netphys/"
	sed -i -E "$3" "$WORK/planted/$2"
	if cmp -s "$2" "$WORK/planted/$2"; then
		echo "control: $1: the copy was not changed"
		exit 1
	fi
	if python3 -B gates/scripts/interfaces_check.py "$WORK/planted" >"$WORK/planted.log"; then
		echo "NOT CAUGHT  $1"
		exit 1
	fi
	grep -F "$4" "$WORK/planted.log" >"$WORK/named.log" || { echo "NOT NAMED  $1"; cat "$WORK/planted.log"; exit 1; }
	echo "caught  $1: $(head -1 "$WORK/named.log")"
}
plant "a number reserved twice" "$design/core.json" 's/"move": 3/"move": 2/' "command type 2 is reserved twice"
plant "a retired number used again" "$design/core.json" 's/"prop": 4,/"prop": 3,/' "packet class 3 is reserved twice"
plant "a name reserved twice" "$design/core.json" 's/^( *)"hips": 4/\1"hips": 5,\n\1"hips": 4/' "the name hips is written 2 times"
plant "a number twice in a page's table" "$design/commands.md" 's/^\| 3    \| `move`     /| 2    | `move`     /' "command type 2 is in the table twice"
plant "an answer numbered as another" "$design/core.json" 's/"pending": 6/"pending": 5/' "answer 5 is reserved twice"
plant "a widened field of a command" "$design/core.json" 's/\[16, 4, "player", "u32"\]/[16, 8, "player", "u64"]/' "commands.md, The Like"
plant "a command of the unreserved numbers" client/cube_sandbox/command_packets.gd 's/TYPE_HELLO := 7/TYPE_HELLO := 0x7f04/' "TYPE_HELLO is 0x7f04"
plant "a moved field" "$design/entity_packet.md" 's/^\| 80–81 \| `parts`/| 82–83 | `parts`/' "the reference has parts at 80"
plant "a moved root of a client's part" "$design/entity_packet.md" 's/^\| 90–97 \| `root_z`/| 88–95 | `root_z`/' "the reference has root_z at 90"
plant "a second table of numbers" "$design/presence.md" 's/^## Why rings.*/## Classes/' "a second table of numbers"
plant "another constant in the client" client/cube_sandbox/player_packets.gd 's/PART_REACH_UM := 3000000/PART_REACH_UM := 4000000/' "PART_REACH_UM is 4000000"
STEP

step -a "The known answers are what the reference writes, and a changed byte is reported" <<'STEP'
vectors=layers/vsekaiCommons/design/player_vectors.json
python3 -B gates/scripts/player_vectors.py check
sed '0,/"hex": "00/s//"hex": "01/' "$vectors" >"$WORK/changed.json"
if python3 -B gates/scripts/player_vectors.py check "$WORK/changed.json" >"$WORK/changed.log"; then
	echo "NOT CAUGHT  a changed byte, by the reference"
	exit 1
fi
echo "caught  a changed byte: $(head -1 "$WORK/changed.log")"
STEP

step -a "The same for the party, the Like, LAYER, the session, requests and answers" <<'STEP'
vectors=layers/vsekaiCommons/design/command_vectors.json
python3 -B gates/scripts/command_vectors.py check
sed '0,/"hex": "00/s//"hex": "01/' "$vectors" >"$WORK/changed.json"
if python3 -B gates/scripts/command_vectors.py check "$WORK/changed.json" >"$WORK/changed.log"; then
	echo "NOT CAUGHT  a changed byte, by the reference"
	exit 1
fi
echo "caught  a changed byte: $(head -1 "$WORK/changed.log")"
STEP

# The reader is C++ and shares no code with the reference. fdbserver's own build is not needed for it.
GATE_SHELL="${INTERFACES_SHELL-.#default}"
step "Build the C++ reader" <<'STEP'
"${CXX:-c++}" -std=c++20 -Wall -Wextra -O1 -I. gates/scripts/player_vectors_reader.cpp fdbserver/netphys/NetphysWire.cpp -o "$WORK/reader"
"${CXX:-c++}" -std=c++20 -Wall -Wextra -O1 -I. gates/scripts/command_vectors_reader.cpp fdbserver/netphys/NetphysWire.cpp -o "$WORK/command_reader"
STEP
GATE_SHELL=""

step "The C++ reader gives every known answer" <<'STEP'
"$WORK/reader" layers/vsekaiCommons/design/player_vectors.json
"$WORK/command_reader" layers/vsekaiCommons/design/command_vectors.json
sed '/"held by another"/s/1032547698badcfe/1132547698badcfe/' layers/vsekaiCommons/design/command_vectors.json >"$WORK/planted.json"
if "$WORK/command_reader" "$WORK/planted.json" >"$WORK/planted.log" || ! grep -F "redirect, held by another: a field is not the one written" "$WORK/planted.log"; then
	echo "NOT CAUGHT  a changed byte in a REDIRECT"
	exit 1
fi
STEP

step "Controls: a changed byte, a changed step and a packet that must be refused among the good are each reported" <<'STEP'
vectors=layers/vsekaiCommons/design/player_vectors.json
plant() { # name, sed expression, what the reader must say
	sed -E "$2" "$vectors" >"$WORK/planted.json"
	if cmp -s "$vectors" "$WORK/planted.json"; then
		echo "control: $1: the copy was not changed"
		exit 1
	fi
	if "$WORK/reader" "$WORK/planted.json" >"$WORK/planted.log"; then
		echo "NOT CAUGHT  $1"
		exit 1
	fi
	grep -F "$3" "$WORK/planted.log" >"$WORK/named.log" || { echo "NOT NAMED  $1"; cat "$WORK/planted.log"; exit 1; }
	echo "caught  $1: $(head -1 "$WORK/named.log" | cut -c1-120)"
}
plant "a changed byte in a MOVE" '/"ahead at full"/s/"hex": "00000000611e/"hex": "00000000621e/' "move, ahead at full: a field is not the one written"
plant "a changed byte in an avatar" '/"kind": "avatar", .*"walking"|"walking", "kind": "avatar"/s/"hex": "cb0000007929/"hex": "cb0000007829/' "avatar, walking: a field is not the one written"
plant "a changed step" 's/"1474996"/"1474997"/' "another root"
plant "a good packet listed as refused" '/"a MOVE of 22 bytes, as it was before"/s/80030016/80030040/' "taken, and it must be refused"
STEP
