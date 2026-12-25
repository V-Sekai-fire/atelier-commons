#!/usr/bin/env bash
# wire_contract -- the AsyncAPI document of an island session, held in both directions to core.json and to what the codecs of the authority and the client do, with planted controls (the client's half needs WSL with Windows interop)
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

step "Fetch the program's Python" <<'STEP'
nix build '.#json_schema_validator' -o "$WORK/python"
STEP

GATE_SHELL="${WIRE_CONTRACT_SHELL-.#default}"
step "See what the authority's codecs do" <<'STEP'
"${CXX:-c++}" -std=c++20 -Wall -Wextra -O1 -I. gates/scripts/entity_wire_probe.cpp fdbserver/netphys/NetphysWire.cpp -o "$WORK/probe"
"$WORK/probe" >"$WORK/authority.txt"
STEP
GATE_SHELL=""

step "The document, core.json and the authority's codecs agree" <<'STEP'
"$WORK/python/bin/python3" -B gates/scripts/wire_contract.py layers/vsekaiCommons/design/{asyncapi.yaml,core.json} authority="$WORK/authority.txt"
STEP

# The client's engine is a Windows program (gates/client.sh), so it runs in a copy on the Windows side.
step "See what the client's codecs do, on its pinned engine" <<'STEP'
if ! command -v cmd.exe >/dev/null || ! (cd /mnt/c && cmd.exe /c exit 0); then
	echo "missing: WSL with Windows interop. The client's engine (.#client-engine-custom-windows) is built for Windows only."
	exit 1
fi
nix build '.#client-engine-custom-windows' -o "$WORK/engine"
local_data="$(cd /mnt/c && cmd.exe /c 'echo %LOCALAPPDATA%' 2>/dev/null | tr -d '\r\n')"
copy="$(mktemp -d "$(wslpath -u "$local_data")/Temp/wire-contract-gate.XXXXXX")"
trap 'rm -rf "$copy"' EXIT
cp -L "$WORK"/engine/*.exe "$copy/"
mkdir -p "$copy/client/cube_sandbox" "$copy/client/tests/cube_sandbox"
touch "$copy/client/project.godot"
cp client/cube_sandbox/{entity_packet,player_packets,command_packets,cube_hold}.gd "$copy/client/cube_sandbox/"
cp client/tests/cube_sandbox/wire_probe.gd "$copy/client/tests/cube_sandbox/"
see() { # where to write what was seen
	(cd "$copy/client" && timeout 300 ../godot.windows.editor.double.x86_64.console.exe --headless --path . \
		--script res://tests/cube_sandbox/wire_probe.gd) >"$WORK/probe.log" 2>&1 || { cat "$WORK/probe.log"; exit 1; }
	tr -d '\r' <"$WORK/probe.log" | sed -n 's/^WIRE //p' >"$1"
	if grep -q 'ERROR' "$WORK/probe.log"; then
		cat "$WORK/probe.log"
		exit 1
	fi
}
see "$WORK/client.txt"
# The controls below plant a defect in the authority's codec and read it again; this one does it in the client's.
sed -i -E 's/^(const OFFSET_ZONE := )76/\174/' "$copy/client/cube_sandbox/player_packets.gd"
see "$WORK/client_planted.txt"
STEP

step "The document and the client's codecs agree" <<'STEP'
"$WORK/python/bin/python3" -B gates/scripts/wire_contract.py layers/vsekaiCommons/design/{asyncapi.yaml,core.json} client="$WORK/client.txt"
STEP

step -a "Controls: a fault in the document is reported" <<'STEP'
document=layers/vsekaiCommons/design/asyncapi.yaml
plant() { # name, sed expression, what the check must say
	sed -E "$2" "$document" >"$WORK/planted.yaml"
	if cmp -s "$document" "$WORK/planted.yaml"; then
		echo "control: $1: the copy was not changed"
		exit 1
	fi
	if "$WORK/python/bin/python3" -B gates/scripts/wire_contract.py "$WORK/planted.yaml" layers/vsekaiCommons/design/core.json \
		authority="$WORK/authority.txt" >"$WORK/planted.log"; then
		echo "NOT CAUGHT  $1"
		exit 1
	fi
	grep -F "$3" "$WORK/planted.log" >"$WORK/named.log" || { echo "NOT NAMED  $1"; cat "$WORK/planted.log"; exit 1; }
	echo "caught  $1: $(head -1 "$WORK/named.log")"
}
plant "a dropped class" 's/tracked_part: 2, prop: 4/prop: 4/' "the codec takes class 2, and the document has no such number"
plant "a class that no codec takes" 's/node: 7,/node: 7, crowd: 8,/' "the document has class crowd, and the codec has not"
plant "a widened field" 's/^( *- \[parts, )u16\]/\1u32]/' "authority: avatar: parts is bytes 80-81, u16, in the codec, and bytes 80-83, u32, in the document"
plant "a field with another sign" 's/\[direction_x, Int16\]/[direction_x, u16]/' "authority: move: direction_x is bytes 20-21, Int16"
plant "a misspelt name of a field" 's/\[input_tick, u64\]/[input_tik, u64]/' "authority: avatar: the document has the field input_tik, and the codec has not"
plant "a misspelt name of a command" 's/\{ heartbeat: 1/{ heartbeet: 1/' "command_types: the document has heartbeet, 1, and core.json has not"
plant "a dropped operation" 's/take: 1, state: 2/state: 2/' "the codec takes operation 1, and the document has no such number"
plant "another byte order of a run" 's/run: \[\[4, 36\], \[56, 42\]\]/run: [[4, 30], [50, 48]]/' "authority: heartbeat: durable_tick is bytes 32-39"
plant "another constant" 's/part_layout: 1 \}/part_layout: 2 }/' "authority: clientPart: byte 80 is always 1 in the codec and 2 in the document"
plant "a part that a set can't name" 's/hips: 4, left: 15 \}/left: 15 }/' "the codec takes bit avatar 4, and the document has no such number"
STEP

GATE_SHELL="${WIRE_CONTRACT_SHELL-.#default}"
step "Build the authority's codecs with planted faults" <<'STEP'
mkdir -p "$WORK/planted/fdbserver/netphys"
plant() { # name, file, sed expression
	cp fdbserver/netphys/*.h fdbserver/netphys/NetphysWire.cpp "$WORK/planted/fdbserver/netphys/"
	sed -i -E "$3" "$WORK/planted/fdbserver/netphys/$2"
	if cmp -s "fdbserver/netphys/$2" "$WORK/planted/fdbserver/netphys/$2"; then
		echo "control: $1: the copy was not changed"
		exit 1
	fi
	cp gates/scripts/entity_wire_probe.cpp "$WORK/planted/"
	(cd "$WORK/planted" && "${CXX:-c++}" -std=c++20 -O1 -I. entity_wire_probe.cpp fdbserver/netphys/NetphysWire.cpp -o probe) 2>"$WORK/$1.build"
}
plant moved player_packets.h 's/PAYLOAD_ZONE = 76 - 62/PAYLOAD_ZONE = 74 - 62/'
"$WORK/planted/probe" >"$WORK/moved.txt"
plant retired NetphysWire.cpp 's/p_classByte <= 7 && p_classByte != 3/p_classByte <= 7/'
"$WORK/planted/probe" >"$WORK/retired.txt"
if plant added player_packets.h 's/^(\tuint16_t parts = 0; \/\/ bit n: .*)$/\1\n\tuint16_t speed = 0;/'; then
	echo "NOT CAUGHT  a field added to MOVE in the code and in nothing else"
	exit 1
fi
grep -F "has_members<player::Move, 11>" "$WORK/added.build" | head -1 >"$WORK/named.log"
test -s "$WORK/named.log" || { cat "$WORK/added.build"; exit 1; }
echo "caught  a field added to MOVE in the code and in nothing else: it does not build"
STEP
GATE_SHELL=""

step "Controls: a fault in a codec is reported" <<'STEP'
seen() { # name, the side, the file of what was seen, what the check must say
	if "$WORK/python/bin/python3" -B gates/scripts/wire_contract.py layers/vsekaiCommons/design/{asyncapi.yaml,core.json} "$2=$3" >"$WORK/planted.log"; then
		echo "NOT CAUGHT  $1"
		exit 1
	fi
	grep -F "$4" "$WORK/planted.log" >"$WORK/named.log" || { echo "NOT NAMED  $1"; cat "$WORK/planted.log"; exit 1; }
	echo "caught  $1: $(head -1 "$WORK/named.log")"
}
seen "a moved field in the authority" authority "$WORK/moved.txt" "authority: avatar: zone is bytes 74-77"
seen "a retired class taken by the authority" authority "$WORK/retired.txt" "authority: the codec takes class 3"
# A message that the codec does have is taken out of what was seen, so this holds when x-not-in-codec is empty.
sed -E '/^(message|field) avatar /d' "$WORK/authority.txt" >"$WORK/lacking.txt"
seen "something a codec lacks and nobody says so" authority "$WORK/lacking.txt" "authority: the document has message avatar, and the codec has not"
seen "a moved field in the client" client "$WORK/client_planted.txt" "client: avatar: zone is bytes 74-77"
STEP
