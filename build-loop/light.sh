export PATH=/nix/var/nix/profiles/default/bin:$HOME/.nix-profile/bin:$PATH NIX_CONFIG="experimental-features = nix-command flakes"
C=~/build-loop-light; W=$DESKTOP/atelier-build
[ -d $C ] || git clone -q --no-checkout ~/build-loop-tree $C 2>/dev/null || true
cd $C && git -c core.autocrlf=false fetch -q "$(wslpath -a "$(cat $W/.git | sed 's/gitdir: //;s/\/worktrees.*//')")" build-loop && git checkout -qf FETCH_HEAD && git log --oneline -1 | cat
CF=$(nix build --no-link --print-out-paths nixpkgs#clang-tools_19 2>/dev/null || true); [ -n "$CF" ] || CF=$(ls -d /nix/store/*clang-tools-19* | grep -v drv | head -1); echo "cf $CF"
F=$(git diff --name-only 3704121a HEAD -- fdbserver | grep -E '\.(cpp|h)$'); $CF/bin/clang-format -i $F; git diff --stat | cat; git diff > /tmp/fmt.patch
nix shell nixpkgs#python3 -c bash -c 'python3 gates/scripts/check_no_fnv.py | tail -3'
