#!/usr/bin/env bash
# spatial_fabric -- the spatial fabric codecs against fixed bytes, and the map rules and guest under the simulator, with planted controls (a cold build is long)
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

# The map host runs as coroutines on the one event loop. A thread primitive in these directories would be a
# second scheduler the simulator cannot see, so its name alone fails the gate. Needs no build: it runs first.
step "No thread primitive under the spatial fabric directories" <<'STEP'
names='std::thread|std::jthread|std::async|pthread_|IThreadPool|std::mutex|fdb_run_network'
scan() { grep -rnE "$names" --include='*.h' --include='*.cpp' --include='*.c' "$@"; }
mkdir -p "$WORK/planted"
printf '#include <thread>\nstd::thread planted;\n' > "$WORK/planted/planted.cpp"
if ! scan "$WORK/planted" > /dev/null; then
	echo "control: the scan did not see a planted std::thread"
	exit 1
fi
found=0
for directory in fdbserver/spatial_fabric fdbserver/web_origin fdbserver/edge guests/spatial_fabric; do
	if [ -d "$directory" ] && scan "$directory"; then
		found=1
	fi
done
[ "$found" = 0 ]
STEP

# design/asyncapi.yaml says what a client may send. It is held to the code both ways: an action the code serves
# and the document leaves out fails, and so does one the document names and the code does not serve.
step "The AsyncAPI document names the actions the code serves, and no others" <<'STEP'
bash gates/scripts/spatial_fabric_contract.sh
STEP

step "Control: a document with one action left out is seen to differ" <<'STEP'
sed '/event: RMPObject:name/d' fdbserver/spatial_fabric/design/asyncapi.yaml > "$WORK/planted.yaml"
if bash gates/scripts/spatial_fabric_contract.sh "$WORK/planted.yaml"; then
	echo "control: a document missing an action compared equal"
	exit 1
fi
STEP

# Each example in the document is held to the pattern or the constant of its own message.
step "Every example in the AsyncAPI document fits its own pattern" <<'STEP'
python3 gates/scripts/check_asyncapi_examples.py
STEP

step "Control: an answer's example with an event's digits is seen not to fit" <<'STEP'
sed "s|- payload: '436\[{|- payload: '426[{|" fdbserver/spatial_fabric/design/asyncapi.yaml > "$WORK/planted_example.yaml"
! cmp -s fdbserver/spatial_fabric/design/asyncapi.yaml "$WORK/planted_example.yaml"
if python3 gates/scripts/check_asyncapi_examples.py "$WORK/planted_example.yaml"; then
	echo "control: an example that does not fit its pattern passed"
	exit 1
fi
STEP

# The map prints numbers with the library the Godot engine prints them with. The copy in contrib/grisu2 must be
# the one in the Godot source this flake pins, file for file.
step "contrib/grisu2 is the copy in the pinned Godot source" <<'STEP'
godot=$(nix build --no-link --print-out-paths '.#godot-engine-source')
diff -r "$godot/thirdparty/grisu2" contrib/grisu2
STEP

step "Build the codec test (.#spatial_fabric_tools)" <<'STEP'
nix build --print-build-logs '.#spatial_fabric_tools' -o result-spatial-fabric
STEP

step "spatial_fabric_codec_test" <<'STEP'
result-spatial-fabric/bin/spatial_fabric_codec_test result-spatial-fabric/share/spatial_fabric/corpus result-spatial-fabric/share/spatial_fabric/stock | tee "$WORK/codec.log"
grep -F 'SPATIAL_FABRIC_CODEC_PASS' "$WORK/codec.log"
grep -E ' 0 failed; [1-9][0-9]* planted controls, 0 not caught' "$WORK/codec.log"
STEP

# The test's own controls run inside it. This one is from outside: with the provider's certificate in the
# root's place the stock file no longer chains to a trusted root, and the test must say FAIL and exit non-zero.
# A test that passed here would pass on anything.
step -a "Control: the test fails over a corpus whose root is the wrong certificate" <<'STEP'
cp -r result-spatial-fabric/share/spatial_fabric/corpus "$WORK/wrong-root"
chmod -R u+w "$WORK/wrong-root"
cp "$WORK/wrong-root/provider-cert.pem" "$WORK/wrong-root/ca-cert.pem"
status=0
result-spatial-fabric/bin/spatial_fabric_codec_test "$WORK/wrong-root" result-spatial-fabric/share/spatial_fabric/stock > "$WORK/wrong-root.log" || status=$?
cat "$WORK/wrong-root.log"
[ "$status" = 1 ]
grep -F 'SPATIAL_FABRIC_CODEC_FAIL' "$WORK/wrong-root.log"
grep -F 'its chain reaches the test root' "$WORK/wrong-root.log"
STEP

step "Build the simulation server (.#fdbserver)" <<'STEP'
nix build --print-build-logs '.#fdbserver' -o result-fdbserver
STEP

# The map's rules and the map guest run on the simulator's cluster, the storage a role would use: there is
# no second, in-memory version of either to test instead.
step -a "Suite rules: two runs a seed with one Unseed, then its planted controls" <<'STEP'
bash gates/scripts/spatial_fabric_sim.sh rules
STEP

step -a "Suite guest: two runs a seed with one Unseed, then its planted controls" <<'STEP'
bash gates/scripts/spatial_fabric_sim.sh guest
STEP
