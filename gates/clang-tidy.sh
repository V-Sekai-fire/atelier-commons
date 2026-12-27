#!/usr/bin/env bash
# clang-tidy -- clang-tidy 21 on the files HEAD changes against $BASE (origin/main by default)
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
export BASE="${BASE:-origin/main}"

# Configuring the tree takes minutes, so do it only for a change that has something to check.
if [ -z "$(git -C "$ROOT" diff --name-only --diff-filter=d "$BASE..." -- '*.c' '*.h' '*.cpp' '*.hpp')" ]; then
	step "No C or C++ file differs from $BASE: nothing to check" <<<true
	exit
fi
use_scratch_tree

# The repository carries only the fork's overlay; Apple's tree is fetched by the flake. clang-tidy configures cmake
# from the checkout, so lay Apple's tree around it first, with the fork's own files kept.
step "Lay Apple's tree around the checkout" <<'STEP'
# On a line of its own, so a failed build ends the step. Inside the cp it was ignored, and cp -a ""/. copied the whole disk.
source=$(nix build --no-link --print-out-paths .#fdb-source)
[ -f "$source/flow/Error.cpp" ]
cp -a "$source"/. .
chmod -R u+w .
git checkout --quiet -- . # every tracked file is the fork's again
STEP

GATE_SHELL=.#tidy
step "Configure build" <<'STEP'
sed -i "s|https://archives.boost.io/release/1.89.0/source/boost_1_89_0.tar.bz2|file://$BOOST_TARBALL|" \
  cmake/CompileBoost.cmake
grep -qF "file://$BOOST_TARBALL" cmake/CompileBoost.cmake
mkdir -v build_output
cd       build_output

# CXXFLAGS to work-around "fdb_c_options.g.h not found" by clang-tidy. The shell's clang uses
# libstdc++; USE_LIBCXX would add -stdlib=libc++ against it and break every parse.
USE_LD=LLD CXXFLAGS=-I${PWD}/fdbclient/include/fdbclient \
  cmake -S .. -G Ninja $FDB_DEPENDENCY_CMAKE_FLAGS -D USE_LD=LLD -D USE_LIBCXX=OFF \
    -D BUILD_AWS_BACKUP=ON -D BUILD_MAKO=ON -D CMAKE_EXPORT_COMPILE_COMMANDS=ON

# Source-built Boost installs its headers during the external-project build.
if ninja -t query boost_targetProject >/dev/null 2>&1; then
  ninja -v boost_targetProject
fi

# RocksDB headers
ninja fdbserver/rocksdb-prefix/src/rocksdb-stamp/rocksdb-download

ninja -v                      \
  processed_compile_commands  \
  fdboptions                  \
  ProtocolVersion             \
  fdb_c_generated             \
  fdb_c_options               \
  fdb-java

# all protobuf headers
PB_HEADERS=$(
  ninja -t targets all | grep -v /build_output/ | grep '\.pb\.h:' | cut -d: -f1
)
ninja -v $PB_HEADERS
STEP

step "clang-tidy" <<'STEP'
CHANGED=$(git diff --name-only --diff-filter=d "$BASE...")
printf "Files changed:\n%s\n" "$CHANGED"
echo
PASSED=true

while read FILE; do
  # EXCEPTIONS
  case "$FILE" in
    contrib/* ) continue ;;

    # Vendored subrepo trees (git-subrepo); kept as upstream snapshots.
    client/* ) continue ;;
    guests/* ) continue ;;
    hidama-design/* ) continue ;;
    tools/* ) continue ;;
    engine/* ) continue ;;

    # The Atelier editor: not part of the FoundationDB build, so it has no compile database.
    editor/* ) continue ;;

    # Vendored witness-cpp + its bundled doctest (header-only), kept as upstream snapshots.
    fdbserver/netphys/tools/third_party/* ) continue ;;
    # rebac_property.cpp is a doctest TU: DOCTEST_CONFIG_IMPLEMENT_WITH_MAIN expands the test
    # registry and main() in-file, which is not clean as a standalone clang-tidy translation unit.
    fdbserver/netphys/tools/rebac_property.cpp ) continue ;;

    # Carried pristine-Apple files overlaid for the IslandAuthority role. Their membership checks
    # (readability-container-contains) are Apple's pre-.contains() style; kept faithful to upstream
    # for future merges rather than rewritten for a soft lint. The other carried files pass clean.
    fdbserver/clustercontroller/ClusterController.cpp ) continue ;;
    fdbserver/clustercontroller/ClusterController.h   ) continue ;;
    fdbserver/worker/worker.cpp                       ) continue ;;

    # hidama role files that are NOT parseable as standalone TUs in THIS workflow: it lays the
    # hidama-free source (.#libfdb_c.src), which omits the islandauthority/ tree and the
    # ServerDBInfo islandAuthority member these depend on, so clang-tidy cannot resolve their own
    # includes here. They are compiled and gated in the real fdbserver build instead.
    fdbserver/islandauthority/IslandAuthority.cpp                         ) continue ;;
    fdbserver/islandauthority/include/fdbserver/islandauthority/IslandAuthority.h ) continue ;;
    fdbserver/workloads/IslandAuthorityGate.cpp                          ) continue ;;

    # internal implementation header
    flow/include/flow/Coroutines.h     ) continue ;;
    flow/include/flow/CoroutinesImpl.h ) continue ;;
    flow/include/flow/FlowThread.h     ) continue ;;

    # Keep vendored external dependencies as upstream snapshots.
    fdbclient/include/fdbclient/ConvertUTF.h  ) continue ;;
    fdbclient/include/fdbclient/SimpleIni.h   ) continue ;;
    fdbclient/include/fdbclient/json_spirit/* ) continue ;;
    fdbclient/sha1/*                          ) continue ;;
    fdbrpc/libcoroutine/*                     ) continue ;;
    fdbrpc/libeio/*                           ) continue ;;
    flow/include/flow/sse2neon.h              ) continue ;;
    flow/include/flow/xxhash.h                ) continue ;;

    # These inputs are not parseable as standalone clang-tidy translation units in this workflow:
    # the public C headers require C consumer setup and intentionally use C typedefs,
    # AWS headers are not generated here
    bindings/c/foundationdb/fdb_c*.h ) continue ;;
    fdbclient/S3BlobStore.cpp        ) continue ;;

    # included inside VersionedBTree's class definition
    fdbserver/kvstore/ArtMutationBuffer.h ) continue ;;

    fdbrpc/AsyncFileKAIO.h ) continue ;;

    # RISC-V sandbox guest sources: freestanding / cross-compiled translation units (raw
    # a0/a7 ecall asm, or riscv64-only MuJoCo headers), not parseable as standalone host
    # clang-tidy TUs -- they are built by their own clang cross-compile, not this build.
    fdbserver/workloads/guests/* ) continue ;;

    # The spatial fabric map guest: freestanding RISC-V C with raw ecall assembly, as the guests above.
    fdbserver/spatial_fabric/guest/* ) continue ;;

    # The spatial fabric headers that include Flow. This directory's one entry in the compile database is its
    # codec test, which is built without Flow, so clang-tidy takes that command for them and cannot resolve
    # their includes. They are compiled, with warnings as errors, as part of fdbserver's workloads. The
    # directory's other headers include no Flow and are checked here.
    fdbserver/spatial_fabric/state_machine.h | fdbserver/spatial_fabric/map_client.h ) continue ;;
    fdbserver/spatial_fabric/map_host.h | fdbserver/spatial_fabric/map_dispatch.h ) continue ;;
    fdbserver/spatial_fabric/map_connection.h | fdbserver/spatial_fabric/map_listener.h ) continue ;;
    fdbserver/spatial_fabric/upstream_origin.h | fdbserver/spatial_fabric/datagram_carrier.h ) continue ;;
    fdbserver/spatial_fabric/suites/* ) continue ;;

    # Built by their own CMake projects against the exported runtime (.#fdb-runtime) or fdbserver
    # (.#fdbserver-lib), or added to the build only by that export, so this build's compile
    # database has no entry for them.
    packaging/fdb-runtime/* | packaging/fdbserver-lib/* | packaging/netphys-flow/* ) continue ;;

  # The Tidepool game layer is built by its own CMake project against the exported runtime
  # (.#fdb-runtime, the tidepool-fire derivation), so this fdbserver build's compile database has no
  # entry for its files and clang-tidy cannot resolve their fdbclient includes here. It is compiled
  # and gated in that build instead.
  layers/vsekaiCommons/game/* ) continue ;;
  esac

  # only c++ source files
  if [[ $FILE =~ \.[ch](pp)?$ ]] ; then
    echo "Checking $FILE ..."
    if ! clang-tidy -p build_output --warnings-as-errors='*' "$FILE"; then
      PASSED=false
    fi
    echo
  fi
done <<<"$CHANGED"

if ! $PASSED; then
  echo "FAILED !!"
  echo "This check is not required to pass, because a few files in this repo are "
  echo "problematic, but please fix all warnings/errors that are practical to fix."
  exit 1
fi
STEP
