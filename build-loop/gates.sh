export PATH=/nix/var/nix/profiles/default/bin:$HOME/.nix-profile/bin:$PATH NIX_CONFIG="experimental-features = nix-command flakes"
while systemctl --user is-active -q atelier-land-muscles || systemctl --user list-units --no-legend 'Gates-group-*' | grep -q running; do sleep 5; done
cd ~/build-loop-light; W=$DESKTOP/atelier-build
git checkout -qf . ; git -c core.autocrlf=false fetch -q "$(wslpath -a "$(cat $W/.git | sed 's/gitdir: //;s/\/worktrees.*//')")" build-loop && git checkout -qf FETCH_HEAD; git log --oneline -1 | cat; date
nix run .#gates -- clang-format no_fnv desk documentation layers netphys-tools netphysd-seal clang-tidy feed-gate netphysd-flow web_socket web_transport_unreliable windows-cross 2>&1 | tail -40; date
