R=$DESKTOP/atelier-build; O=~/build-loop-out; mkdir -p $O/src/fdbserver/netphys $O/src/contrib/fz/src; CXX=/nix/store/2kc8y3acq22x2s36q52haxkagvvkj8ag-gcc-wrapper-16.2.0/bin/g++
sed "s/\r$//" $R/fdbserver/netphys/tools/build_golden.py > /tmp/bg.py; python3 /tmp/bg.py > $R/fdbserver/netphys/tools/build_golden.csv || { nix=/nix/var/nix/profiles/default/bin/nix; exit 1; }
# Compile a copy on the Linux side: reading headers across the Windows mount is slow.
rsync -a --delete $R/fdbserver/netphys/ $O/src/fdbserver/netphys/; rsync -a $R/contrib/fz/src/ $O/src/contrib/fz/src/; cd $O/src
F="-std=c++23 -O1 -g -Wall -Wextra -fsanitize=address,undefined -I. -Icontrib/fz/src/ca -Icontrib/fz/src/transport"
$CXX $F -c fdbserver/netphys/NetphysWire.cpp -o $O/wire.o & $CXX $F -c fdbserver/netphys/tools/build_proof.cpp -o $O/proof.o; r=$?; wait; [ $r = 0 ] || exit 1
$CXX -fsanitize=address,undefined $O/proof.o $O/wire.o -o $O/build_proof && time $O/build_proof <(sed 's/\r$//' fdbserver/netphys/tools/build_golden.csv)
