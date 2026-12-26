export PATH=/nix/var/nix/profiles/default/bin:$HOME/.nix-profile/bin:$PATH NIX_CONFIG="experimental-features = nix-command flakes"
cd ~/build-loop-light; W=$DESKTOP/atelier-build
for f in $(git diff --name-only); do cp $f $W/$f; done
nix shell nixpkgs#python3 -c bash -c 'python3 gates/scripts/check_netphys_key_inventory.py; echo exit $?'
sed -n 1,3p fdbserver/netphys/key_inventory.tsv; grep scene fdbserver/netphys/key_inventory.tsv; sed -n 20,40p fdbserver/netphys/key_inventory.md
systemctl --user is-active atelier-land-muscles; uptime
