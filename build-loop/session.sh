S=$HOME/build-loop-tools; cd $DESKTOP/atelier-build/client
R="set MSYS_NO_PATHCONV=1&& wsl -d Ubuntu-24.04 -- bash $HOME/build-loop-tools/world.sh restart"
mkdir -p "$S/film"; rm -f $S/film/*
G="$LOCALAPPDATA/atelier-client/engine/v0.0.0-20261208040009-1437b1cd6e5a/godot.windows.editor.double.x86_64.console.exe"
timeout ${T:-90} "$G" --path . --resolution 640x360 --position 4000,3000 --script res://tests/cube_sandbox/build_session.gd -- --gw=https://127.0.0.1:7690/zone --disc=http://127.0.0.1:7691/cert-hash --zone=7801 "--restart=$R" --capture="$(cygpath -m $S/film)" > $S/session.log 2>&1
grep -E "^BUILD" $S/session.log; echo "errors: $(grep -c 'SCRIPT ERROR' $S/session.log)"; grep -A8 "SCRIPT ERROR" $S/session.log | head -14; ls $S/film
