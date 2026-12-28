{
  # Built from source, not an overrideAttrs of nixpkgs' foundationdb: nixpkgs has no foundationdb_8, and
  # 8.0 dropped the mono actor compiler (Flow actors are C++20 coroutines), so this is a plain gcc-16
  # derivation. A one-line description is what `nix flake show` and FlakeHub display.
  description = "V-Sekai-fire's from-source FoundationDB 8.0 fork: the libfdb_c client, the fdbserver, the Flow runtime and fdbserver as reusable C++ libraries, and the netphysd authority server and its tools";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
  # The release the editor (./editor) builds and is tested on. FoundationDB needs gcc 16 from unstable.
  inputs.nixpkgs-editor.url = "github:NixOS/nixpkgs/nixos-25.05";

  outputs =
    { self, nixpkgs, nixpkgs-editor }:
    let
      system = "x86_64-linux";
      pkgs = nixpkgs.legacyPackages.${system};

      # 8.0's cmake fetches these three over the network (CompileBoost ExternalProject, GetFmt
      # FetchContent, GetMsgpack ExternalProject). A sandboxed build has no network, so each is pinned
      # as a fixed-output source and the cmake URL is rewritten to a local file:// path in postPatch.
      # boost is exactly nixpkgs' already-fetched boost_1_89_0 tarball (1.89.0 matches 8.0's pin).
      boostTar = pkgs.boost189.src;
      fmtTar = pkgs.fetchurl {
        url = "https://github.com/fmtlib/fmt/archive/11.1.4.tar.gz";
        hash = "sha256-rDZre0wunw3eY6WbP+te5Ztnl0sU7l3J6orXiqLB7h4=";
      };
      msgpackTar = pkgs.fetchurl {
        url = "https://github.com/msgpack/msgpack-c/releases/download/cpp-3.3.0/msgpack-3.3.0.tar.gz";
        hash = "sha256-bhFNEqXduMsR9mn4PzIkbkhKit3QzpPydJlvGUHB8Hs=";
      };
      # toml11 3.8.1 EXACT — nixpkgs' toml11 isn't that version, so 8.0's FDBComponents.cmake falls
      # back to a FetchContent download; pin it (sha256 is the cmake's own URL_HASH).
      toml11Tar = pkgs.fetchurl {
        url = "https://github.com/ToruNiina/toml11/archive/v3.8.1.tar.gz";
        sha256 = "6a3d20080ecca5ea42102c078d3415bef80920f6c4ea2258e87572876af77849";
      };
      # RocksDB for the ssd-rocksdb-v1 storage engine (fdbserver only; memory/ssd are blocklisted for the
      # gate). WITH_ROCKSDB's ExternalProject fetches this at build time from GitHub; the build sandbox has no
      # network, so the pinned v11.1.2 tarball (version + sha from cmake/RocksDBVersion.cmake) is vendored here
      # and the download URL rewritten to it, the same tactic the boost/fmt/msgpack pins use.
      rocksdbTar = pkgs.fetchurl {
        url = "https://github.com/facebook/rocksdb/archive/refs/tags/v11.1.2.tar.gz";
        sha256 = "3aba946031d27734eeea68ced7dd6f46629ba23a7b49945eb29aea68d1595311";
      };

      # Shared by the hermetic derivation AND the `nix develop` shell so a shell-driven build
      # configures with byte-identical flags — same Release build, no -ffast-math/-ffp-contract=fast —
      # keeping a dev-built fdbserver determinism-equivalent to the `nix build` gate binary.
      # Boost as FoundationDB's CompileBoost.cmake builds it (the same release, libraries, options and flags), once
      # for every output instead of again inside each. sccache can't cover it: b2 doesn't take a launcher. The
      # sanitizer builds don't use it, because CompileBoost compiles Boost with the sanitizer for them.
      boostStatic = pkgs.stdenv.mkDerivation {
        pname = "boost-static";
        version = "1.89.0";
        src = boostTar;
        nativeBuildInputs = [ pkgs.which ];
        buildInputs = [ pkgs.zlib ];
        # bootstrap.sh calls build.sh, whose shebang is /usr/bin/env sh; the sandbox has none.
        postPatch = ''
          find . -name "*.sh" -exec sed -i "1s|/usr/bin/env sh|/bin/sh|" {} +
        '';
        dontConfigure = true;
        buildPhase = ''
          runHook preBuild
          ./bootstrap.sh --with-toolset=gcc \
            --with-libraries=context,filesystem,iostreams,serialization,program_options,url
          echo "using gcc : : $CXX : <cxxflags>-fvisibility=hidden <cxxflags>-fPIC <cxxflags>-std=c++17 <cxxflags>--no-warnings ;" > user-config.jam
          ./b2 -j"$NIX_BUILD_CORES" link=static -s NO_BZIP2=1 -s NO_LZMA=1 -s NO_ZSTD=1 --disable-icu \
            --prefix="$out" --user-config=user-config.jam install
          runHook postBuild
        '';
        dontInstall = true; # b2 installs in buildPhase
      };
      fdbCmakeFlags = [
        "-DCMAKE_BUILD_TYPE=Release"
        "-DBOOST_ROOT=${boostStatic}"
        "-DWITH_ROCKSDB=OFF" # avoids the rocksdb 11.1.2 ExternalProject; unused by libfdb_c
        "-DWITH_SWIFT=OFF"
        "-DBUILD_TESTING=OFF"
        "-DWITH_PYTHON_BINDING=OFF"
        "-DWITH_JAVA_BINDING=OFF"
        "-DWITH_GO_BINDING=OFF"
        "-DWITH_RUBY_BINDING=OFF"
        "-DWITH_TLS=ON"
        # nixpkgs splits openssl (dev=headers, out=libs); FindOpenSSL finds the version but not
        # libcrypto, so point it at both outputs explicitly.
        "-DOPENSSL_ROOT_DIR=${pkgs.openssl.dev}"
        "-DOPENSSL_INCLUDE_DIR=${pkgs.openssl.dev}/include"
        "-DOPENSSL_CRYPTO_LIBRARY=${pkgs.lib.getLib pkgs.openssl}/lib/libcrypto.so"
        "-DOPENSSL_SSL_LIBRARY=${pkgs.lib.getLib pkgs.openssl}/lib/libssl.so"
        "-Ddotnet_EXECUTABLE=${pkgs.dotnet-sdk_9}/bin/dotnet"
        # the bench/ dirs call find_package(benchmark); point it at nixpkgs gbenchmark so configure
        # doesn't git-clone google/benchmark (no network in the sandbox). The bench targets aren't in
        # libfdb_c's dep graph, so they configure but never build.
        "-Dbenchmark_ROOT=${pkgs.gbenchmark}"
      ];

      # Files no build step reads stay out of src, so gate-, flake- and docs-only changes keep every
      # derivation hash (and so its binary-cache entry). packaging/fdb-runtime and packaging/fdbserver-lib
      # reach only the derivations that name them.
      fdbFileset = pkgs.lib.fileset.difference ./. (
        pkgs.lib.fileset.unions (map pkgs.lib.fileset.maybeMissing [
          ./gates
          ./desk
          ./flake.nix
          ./flake.lock
          ./design
          ./AGENTS.md
          ./nix-dev.md
          ./CHANGELOG.md
          # The Nix-in-Docker build driver reads no source at build time (it clones the
          # tree inside the container and calls `nix build`), so keep it out of src to
          # hold every derivation hash — and so its Cachix entry — steady.
          ./packaging/nix-docker
          ./packaging/fdb-runtime
          # The repairs of Apple's tree: mkFdbSource applies them, by path.
          ./packaging/foundationdb
          ./packaging/fdbserver-lib
          ./packaging/netphys-flow
          # The Windows port, its installer and its toolchain file: only the Windows outputs read them, by path.
          ./packaging/windows
          ./cmake/llvm-mingw.cmake
          # Docs, the freestanding guests and folded-in deploy config: no build step reads them, so
          # keeping them out of src holds every derivation hash (and its Cachix entry) steady against
          # the base repo. The assembled engine is fetched at .#godot-engine-source, the cube sandbox
          # client is ./client below, and the FDB-layer siblings under ./layers build apart from
          # the tree against .#fdb-runtime.
          ./guests
          ./layers
          ./packaging/fly
          # The Atelier editor and its companion: a web application. Only the editor outputs below
          # read it, by path; no FoundationDB build step does.
          ./editor
          # The cube sandbox client: a Godot project and its desk scripts. No build step reads it; the engine it
          # runs on is fetched at .#client-engine-windows.
          ./client
        ])
      );
      # Apple's tree at 8.0.1, the release this fork is based on and the base of every source below.
      # This repository carries only the V-Sekai overlay: the 2,608 files byte-identical to upstream are
      # fetched rather than committed, so moving to a newer upstream release is a hash change here and
      # not a re-commit of the whole tree.
      upstreamFdbSource = pkgs.fetchgit {
        url = "https://github.com/apple/foundationdb.git";
        rev = "9aaa93799b2b897c518ce6ffc91d8ed129c9a6d4"; # the 8.0.1 tag
        hash = "sha256-3Kifr9kslQ3XGiVOBZIm1KAGvQ3Tej9bUsv6Yz6pmtM=";
      };

      # The overlay laid over that tree. It is this repository's files, including the upstream files the fork
      # modifies, whose copies here take upstream's. gates/scripts/upstream_overlay.tsv lists them, and the gate
      # upstream_overlay holds that list to the tree.
      overlaySource = pkgs.lib.fileset.toSource {
        root = ./.;
        fileset = fdbFileset;
      };

      # Repairs of upstream files that this repository doesn't otherwise change: a patch each, not a copy of the
      # file. They go on after the overlay, so an overlay copy of the same file can't silently undo one, and
      # --fuzz=0 stops every build if an upstream bump moves the lines.
      upstreamRepairs = [ ];

      mkFdbSource = overlay:
        pkgs.runCommand "fdb-source" { } ''
          cp -a ${upstreamFdbSource} "$out"
          chmod -R u+w "$out"
          cp -a ${overlay}/. "$out"/
          chmod -R u+w "$out"
          for repair in ${pkgs.lib.escapeShellArgs upstreamRepairs}; do
            patch -p1 --fuzz=0 --no-backup-if-mismatch -d "$out" < "$repair"
          done
        '';

      fdbSource = mkFdbSource overlaySource;

      # What .#netphysd compiles from: the tree without the netphys tools and notes, which it does not use. An edit to
      # one of those must not rebuild it, still less .#fdbserver, whose ~1000 translation units are one derivation.
      netphysNotes = pkgs.lib.fileset.fileFilter (
        file: file.hasExt "md" || file.hasExt "sh" || file.hasExt "tsv"
      ) ./fdbserver/netphys;
      # The spatial fabric tests, their corpus and notes: only .#spatial_fabric_tools reads them.
      spatialFabricTests = pkgs.lib.fileset.unions [
        ./fdbserver/spatial_fabric/tools
        ./fdbserver/spatial_fabric/corpus
        ./fdbserver/spatial_fabric/guest
        ./fdbserver/spatial_fabric/lean
        ./fdbserver/spatial_fabric/gdscript
        (pkgs.lib.fileset.fileFilter (file: file.hasExt "md" || file.hasExt "yaml") ./fdbserver/spatial_fabric)
      ];
      netphysdSource = mkFdbSource (pkgs.lib.fileset.toSource {
        root = ./.;
        fileset = pkgs.lib.fileset.difference fdbFileset (
          pkgs.lib.fileset.unions [ ./fdbserver/netphys/tools netphysNotes spatialFabricTests ]
        );
      });
      # What .#fdbserver compiles from: the same without the files that only netphysd compiles.
      fdbServerSource = mkFdbSource (pkgs.lib.fileset.toSource {
        root = ./.;
        fileset = pkgs.lib.fileset.difference fdbFileset (
          pkgs.lib.fileset.unions [
            ./fdbserver/netphys/tools
            netphysNotes
            spatialFabricTests
            ./fdbserver/netphys/netphysd_main.cpp
            ./fdbserver/netphys/netphys_wtclient.cpp
            ./fdbserver/netphys/NetphysInterest.h
          ]
        );
      });

      # The tree without the hidama code (hidamaPaths, below). No step of the library build reads that code, so
      # .#libfdb_c, the runtime exports and .#fdbserver-lib build from this source: an edit to hidama code keeps
      # their derivation hashes, and the binary cache keeps serving them. The root CMakeLists guards the
      # add_subdirectory of fdbserver/netphys, and withoutHidamaPostPatch removes the two lines that name the rest.
      hidamaFreeSource = mkFdbSource (pkgs.lib.fileset.toSource {
        root = ./.;
        fileset = pkgs.lib.fileset.difference fdbFileset (pkgs.lib.fileset.unions hidamaPaths);
      });

      # The two lines of the tree that name the hidama code; after them the build is upstream's. --replace-fail
      # stops the build if either line changes or moves, so an output built from hidamaFreeSource can never link
      # hidama code unnoticed.
      withoutHidamaPostPatch = ''
        substituteInPlace CMakeLists.txt --replace-fail \
          'add_subdirectory(contrib/fz)  # fz WebTransport/QUIC libs for the netphys workloads' ""
        substituteInPlace fdbserver/workloads/CMakeLists.txt --replace-fail \
          $'  fdbserver_mocks3\n  fz_ca    # NetphysServer in-sim CA + QUIC (headers propagate PUBLIC from these targets)\n  fz_quic\n  netphys) # Plan I Stage 2: the ONE sanctioned place libnetphys meets fdbserver internals (the gate)' \
          '  fdbserver_mocks3)'
      '';

      # sccache for the builds of FoundationDB's tree, when the machine shares the store of .#sccache-store with
      # the sandbox (nix-dev.md says how). Without it a build compiles everything, as it always did.
      # The store is a server on a socket and not a directory, because builds run as different users and sccache
      # can't use a file that another user wrote. The flags that nixpkgs' compiler wrapper takes from the
      # environment are in the key, because sccache doesn't see them and would return an object compiled with
      # others.
      compilerCache = ''
        export SCCACHE_REDIS_ENDPOINT=redis+unix://localhost${sccacheStoreSocket}
        export SCCACHE_REDIS_TTL=5184000 # 60 days
        export SCCACHE_DIRECT=false
        export SCCACHE_IDLE_TIMEOUT=0
        export SCCACHE_IGNORE_SERVER_IO_ERROR=1
        export SCCACHE_SERVER_UDS="$TMPDIR/sccache.sock"
        export SCCACHE_C_CUSTOM_CACHE_BUSTER="$(env | grep -E '^NIX_(CFLAGS|CXX|HARDENING|CC_WRAPPER|ENFORCE)' \
          | sed -E 's/-frandom-seed=[^ ]*//g' | LC_ALL=C sort | sha256sum | cut -c1-64)"
        if [ -w ${sccacheStoreSocket} ] && sccache --start-server > sccache.log 2>&1; then
          compilerCacheOn=1
          export CMAKE_C_COMPILER_LAUNCHER=sccache CMAKE_CXX_COMPILER_LAUNCHER=sccache
        else
          # No shared store: fall back to sccache's local disk cache instead
          # of a dead redis endpoint (FDB's CMake auto-detects sccache in
          # PATH and would otherwise fail every compile on the socket).
          echo "compiler cache: local only, no store answers at ${sccacheStoreSocket}"
          unset SCCACHE_REDIS_ENDPOINT SCCACHE_REDIS_TTL
          export SCCACHE_DIRECT=true SCCACHE_CACHE_SIZE="10G"
          export CMAKE_C_COMPILER_LAUNCHER=sccache CMAKE_CXX_COMPILER_LAUNCHER=sccache
        fi
      '';
      sccacheStoreSocket = "/var/cache/sccache-nix/store.sock";
      # The same store for the dev shell, when this user may open it. The key holds the wrapper's flags here too. Each
      # set of flags has a server of its own, since a server keeps the settings it was started with.
      compilerCacheOfShell = ''
        if [ -w ${sccacheStoreSocket} ]; then
          export SCCACHE_REDIS_ENDPOINT=redis+unix://localhost${sccacheStoreSocket}
          export SCCACHE_REDIS_TTL=5184000 # 60 days
          export SCCACHE_DIRECT=false
          export SCCACHE_IGNORE_SERVER_IO_ERROR=1
          export SCCACHE_C_CUSTOM_CACHE_BUSTER="$(env | grep -E '^NIX_(CFLAGS|CXX|HARDENING|CC_WRAPPER|ENFORCE)' \
            | sed -E 's/-frandom-seed=[^ ]*//g' | LC_ALL=C sort | sha256sum | cut -c1-64)"
          # A server counts as idle while its compilers run, and one file can take longer than the 600 s it waits by
          # default. Four hours is longer than any file, and a server whose shell is gone still ends by itself.
          export SCCACHE_IDLE_TIMEOUT=14400
          # The server compiles in its own mount namespace, so a tree bound to a path of its own needs its own server.
          export SCCACHE_SERVER_UDS="''${XDG_RUNTIME_DIR:-$TMPDIR}/sccache-''${SCCACHE_C_CUSTOM_CACHE_BUSTER:0:16}-$(readlink /proc/self/ns/mnt | tr -cd 0-9).sock"
        fi
      '';
      # .#sccache-store: the store, run by one service on the machine. It speaks sccache's Redis protocol and keeps
      # its data on disk. At 80 GB it refuses new entries, which costs a build its hits and nothing else; an entry
      # goes 60 days after it was written (SCCACHE_REDIS_TTL above).
      sccacheStoreConfig = pkgs.writeText "sccache-store.conf" ''
        bind 127.0.0.1
        port 46666
        unixsocket ${sccacheStoreSocket}
        unixsocketperm 660
        daemonize no
        log-dir stdout
        workers 8
        max-db-size 80
        rocksdb.block_cache_size 1024
      '';
      sccacheStore = pkgs.writeShellScriptBin "sccache-store" ''
        exec ${pkgs.kvrocks}/bin/kvrocks -c ${sccacheStoreConfig} --dir "''${STATE_DIRECTORY:?}"
      '';
      compilerCacheReport = ''
        if [ -n "''${compilerCacheOn:-}" ]; then
          sccache --show-stats || true
          sccache --stop-server > /dev/null || true
        fi
      '';

      # The default nixos-unstable stdenv is already gcc 16.2.0, which has the -fcoroutines FindCoroutines
      # needs (clang 21 dropped the flag); no stdenv override required.
      # The whole tree. Every output that builds netphys code or fdbserver derives from this one.
      fdbTree = pkgs.stdenv.mkDerivation {
        pname = "foundationdb-vsekai";
        version = "8.0.1";
        src = fdbSource;

        nativeBuildInputs = with pkgs; [
          cmake
          ninja
          sccache # see compilerCache
          pkg-config
          git # FDB stamps the build version via git at configure (required find_package(Git))
          which # boost's bootstrap.sh calls `which` to locate the compiler when building b2
          dotnet-sdk_9 # vexillographer (net9.0; its .csproj has no PackageReference, so dotnet builds offline)
          # jinja2/markupsafe: FDB's code generation. build/wheel/setuptools: so bindings/python's
          # `python -m build --version` probe succeeds and configure skips its network venv+pip path
          # (the wheel target itself is never built — only lib/libfdb_c.so is).
          (python3.withPackages (ps: [ ps.jinja2 ps.markupsafe ps.build ps.wheel ps.setuptools ]))
        ];
        # No fmt/msgpack here on purpose: letting find_package fail routes each to the patched local-tarball
        # fetch, so versions match 8.0's exact pins (fmt 11.1.4 / msgpack 3.3.0). Boost 1.89.0 is boostStatic.
        buildInputs = with pkgs; [ openssl lz4 zlib jemalloc ];

        # dotnet, offline + writable home (vexillographer runs during the build)
        DOTNET_CLI_TELEMETRY_OPTOUT = "1";
        DOTNET_NOLOGO = "1";
        DOTNET_SKIP_FIRST_TIME_EXPERIENCE = "1";

        postPatch = ''
          substituteInPlace cmake/CompileBoost.cmake \
            --replace-fail 'https://archives.boost.io/release/1.89.0/source/boost_1_89_0.tar.bz2' 'file://${boostTar}'
          substituteInPlace cmake/GetFmt.cmake \
            --replace-fail 'https://github.com/fmtlib/fmt/archive/11.1.4.tar.gz' 'file://${fmtTar}'
          substituteInPlace cmake/GetMsgpack.cmake \
            --replace-fail 'https://github.com/msgpack/msgpack-c/releases/download/cpp-3.3.0/msgpack-3.3.0.tar.gz' 'file://${msgpackTar}'
          substituteInPlace cmake/FDBComponents.cmake \
            --replace-fail 'https://github.com/ToruNiina/toml11/archive/v3.8.1.tar.gz' 'file://${toml11Tar}'
          # FDBComponents sets WITH_DOCUMENTATION ON unconditionally (plain set(), overrides -D), and its
          # CMake does a sphinx venv + pip install (network). Gate the subdir out; docs aren't built here.
          substituteInPlace CMakeLists.txt \
            --replace-fail 'if(WITH_DOCUMENTATION)' 'if(FALSE)'
          # Boost's package asks for zlib with its streams, and CompileBoost's own target doesn't. Nothing here
          # reads zlib through Boost, so without this every program would load libz for nothing.
          substituteInPlace cmake/CompileBoost.cmake \
            --replace-fail 'message(STATUS "Found Boost: ''${Boost_DIR}")' 'message(STATUS "Found Boost: ''${Boost_DIR}")
            get_target_property(iostreams_links Boost::iostreams INTERFACE_LINK_LIBRARIES)
            list(REMOVE_ITEM iostreams_links z)
            set_target_properties(Boost::iostreams PROPERTIES INTERFACE_LINK_LIBRARIES "''${iostreams_links}")'
          # boost's bootstrap calls ./tools/build/src/engine/build.sh, whose shebang is
          # `#!/usr/bin/env sh`; the nix sandbox has no /usr/bin/env, so the kernel reports "not found".
          # Add an ExternalProject PATCH_COMMAND that rewrites the extracted scripts' shebangs to /bin/sh.
          substituteInPlace cmake/CompileBoost.cmake \
            --replace-fail 'URL_HASH           ''${BOOST_SRC_SHA}' 'URL_HASH           ''${BOOST_SRC_SHA}
      PATCH_COMMAND      find . -name "*.sh" -exec sed -i "1s|/usr/bin/env sh|/bin/sh|" {} +'
        '';

        preConfigure = ''
          export HOME="$TMPDIR/home"; mkdir -p "$HOME"
          export DOTNET_CLI_HOME="$HOME"
        '' + compilerCache;
        preInstall = compilerCacheReport;

        cmakeFlags = fdbCmakeFlags;

        # Client library first: the dependency the cube-sandbox / VR-client session links.
        ninjaFlags = [ "lib/libfdb_c.so" ];

        installPhase = ''
          runHook preInstall
          mkdir -p "$out/lib" "$out/include"
          cp lib/libfdb_c.so "$out/lib/"
          cp "$src/bindings/c/foundationdb/fdb_c.h" "$out/include/" 2>/dev/null || true
          cp fdbclient/include/fdbclient/fdb_c_options.g.h "$out/include/" 2>/dev/null || true
          # The layout netphysd's imported target reads: <foundationdb/fdb_c.h> with the headers it includes.
          mkdir -p "$out/include/foundationdb"
          cp "$src/bindings/c/foundationdb/fdb_c.h" "$src/bindings/c/foundationdb/fdb_c_types.h" "$out/include/foundationdb/"
          cp bindings/c/foundationdb/fdb_c_options.g.h bindings/c/foundationdb/fdb_c_apiversion.g.h "$out/include/foundationdb/"
          runHook postInstall
        '';

        dontStrip = false;
      };

      # .#libfdb_c: the same build over the hidama-free source.
      fdb = fdbTree.overrideAttrs (old: {
        src = hidamaFreeSource;
        postPatch = old.postPatch + withoutHidamaPostPatch;
      });

      # The simulation server: the same from-scratch 8.0 derivation, but built to the `fdbserver` binary
      # (which compiles the FlowRVStore/RelEngine/Netphys/fz workloads) so the BUGGIFY determinism gate
      # can run `fdbserver -r simulation -b on`. ROCKSDB stays off — simulation uses the memory/ssd
      # engines, not rocksdb — so this avoids the heavy rocksdb ExternalProject.
      fdbserverDrv = fdbTree.overrideAttrs (old: {
        pname = "foundationdb-vsekai-fdbserver";
        ninjaFlags = [ "fdbserver" ];
        installPhase = ''
          runHook preInstall
          mkdir -p "$out/bin"
          cp "$(find . -name fdbserver -type f -executable | head -1)" "$out/bin/fdbserver"
          runHook postInstall
        '';
      });

      # The shipped server and CLI together, from one compile of the tree. fdbserver and fdbcli share flow,
      # fdbrpc and fdbclient byte-for-byte (hidama only touches fdbserver/workloads and contrib/fz, which the
      # fdbcli target never compiles), so building them as two derivations recompiled that ~1000-TU tree
      # twice. One ninja invocation builds both. fdbserver still compiles the FlowRV/hidama workloads for the
      # determinism gate; fdbcli links none of that, so its binary matches a hidama-free build -- it only now
      # shares this source, so a hidama edit rebuilds it too (fdbcli is not on libfdb_c's cache-stable path).
      fdbToolsDrv = fdbTree.overrideAttrs (old: {
        pname = "foundationdb-vsekai-fdbtools";
        src = fdbServerSource;
        ninjaFlags = [ "fdbserver" "fdbcli" ];
        # Unlike libfdb_c, this server carries the RocksDB engine (the gate configures ssd-rocksdb-v1; the
        # memory and ssd engines are blocklisted). FindRocksDB sees no system copy — none is in buildInputs —
        # so CompileRocksDB's ExternalProject builds the vendored, pinned v11.1.2 tarball (lz4 is already a
        # buildInput; WITH_GFLAGS/ZSTD/SNAPPY/ZLIB are off in RocksDB_CMAKE_ARGS, so nothing else is fetched).
        cmakeFlags = (builtins.filter (flag: flag != "-DWITH_ROCKSDB=OFF") old.cmakeFlags) ++ [ "-DWITH_ROCKSDB=ON" ];
        postPatch = old.postPatch + ''
          substituteInPlace cmake/CompileRocksDB.cmake \
            --replace-fail 'https://github.com/facebook/rocksdb/archive/refs/tags/v''${ROCKSDB_VERSION}.tar.gz' 'file://${rocksdbTar}'
        '';
        installPhase = ''
          runHook preInstall
          mkdir -p "$out/bin"
          cp "$(find . -name fdbserver -type f -executable | head -1)" "$out/bin/fdbserver"
          cp "$(find . -name fdbcli -type f -executable | head -1)" "$out/bin/fdbcli"
          runHook postInstall
        '';
      });

      # .#fdb-runtime — the Flow runtime for C++ programs built outside this tree: the flow, fdbrpc and
      # fdbclient archives with every archive and header they need, and lib/cmake/FdbRuntime, whose IMPORTED
      # target fdb::client carries the flags and defines the archives were compiled with. The build adds
      # packaging/fdb-runtime/export, a main() that links fdbclient, and export_runtime.py copies what
      # ninja's commands for it name. Same hidama-free source as .#libfdb_c.
      fdbRuntimeExport = ./packaging/fdb-runtime/export;
      fdbRuntime = fdb.overrideAttrs (old: {
        pname = "foundationdb-vsekai-fdb-runtime";
        postPatch = old.postPatch + ''
          echo 'add_subdirectory(${fdbRuntimeExport} fdb-runtime-export)' >> CMakeLists.txt
        '';
        ninjaFlags = [ "fdb_runtime_contract" ];
        # The archives include openssl's headers and link its libraries.
        propagatedBuildInputs = [ pkgs.openssl ];
        installPhase = ''
          runHook preInstall
          python3 ${fdbRuntimeExport}/export_runtime.py --prefix "$out" \
            --package FdbRuntime --target-name fdb::client \
            --compile-object fdb-runtime-export/CMakeFiles/fdb_runtime_contract.dir/contract.cpp.o \
            --link-output bin/fdb_runtime_contract \
            --template ${fdbRuntimeExport}/package-config.cmake.in
          runHook postInstall
        '';
      });

      # .#fdb-runtime-asan — .#fdb-runtime compiled with AddressSanitizer (FDB's USE_ASAN). Under
      # ADDRESS_SANITIZER FastAllocator hands its blocks to aligned_alloc and free, so ASan sees a freed
      # coroutine frame, and fdb::client carries -fsanitize=address and the ASan defines to the consumer.
      fdbRuntimeAsan = fdbRuntime.overrideAttrs (old: {
        pname = "foundationdb-vsekai-fdb-runtime-asan";
        cmakeFlags = old.cmakeFlags ++ [ "-DUSE_ASAN=ON" ];
      });

      # The hidama code in this tree, named once: fz, netphys, and the workloads, test files and guests of
      # FlowRVStore, NetphysServer and RelEngine, with the Flow adapter that
      # NetPhysServer uses. The cut moves it to the hidama-* repositories. Until then
      # the outputs built from hidamaFreeSource leave it out.
      hidamaPaths = [
        ./contrib/blake3
        ./contrib/fz
        ./fdbserver/netphys
        ./fdbserver/workloads/guests
        ./fdbserver/workloads/flowrvstore_guest.h
        ./fdbserver/workloads/FlowRVStore.cpp
        ./fdbserver/workloads/FlowRVStore-netphys.toml
        ./fdbserver/workloads/FlowRVStoreByteSmoke.toml
        ./fdbserver/workloads/FlowRVStoreCtype.toml
        ./fdbserver/workloads/FlowRVStoreElf.toml
        ./fdbserver/workloads/FlowRVStoreFloat.toml
        ./fdbserver/workloads/FlowRVStoreQuery.toml
        ./fdbserver/workloads/FlowRVStoreRebac.toml
        ./fdbserver/workloads/NetphysFlowTxn.h
        ./fdbserver/workloads/NetphysFlowEdge.h
        ./fdbserver/workloads/NetphysServer.cpp
        ./fdbserver/workloads/NetphysServer.toml
        ./fdbserver/workloads/RelEngine.cpp
        ./fdbserver/workloads/RelEngine.h
        # The V-Sekai commons role registration. These three are carried copies of Apple's core files with the
        # nine commons roles added; only the full .#fdbserver needs them. Listed here so the library builds
        # (.#libfdb_c, .#fdb-runtime, .#fdbserver-lib) take Apple's untouched copies and keep their hashes.
        ./fdbserver/core/WorkerSupport.cpp
        ./fdbserver/core/include/fdbserver/core/WorkerInterface.h
        ./fdbserver/core/include/fdbserver/core/ProcessClassRecruitment.h
        # The IslandAuthority singleton role: its own files plus the carried Apple files that wire its
        # recruitment. All-or-nothing — every file the role touches is listed so the library builds keep
        # taking Apple's untouched copies (and so their hashes), and only the full .#fdbserver carries it.
        ./fdbserver/core/include/fdbserver/core/IslandAuthorityInterface.h
        ./fdbserver/islandauthority
        # The spatial fabric codecs and map rules, added from the carried fdbserver/CMakeLists.txt below.
        ./fdbserver/spatial_fabric
        ./fdbserver/workloads/spatial_fabric_gate.cpp
        ./fdbserver/workloads/spatial_fabric_listen.cpp
        ./fdbserver/workloads/IslandAuthorityGate.cpp
        ./fdbserver/workloads/IslandAuthorityGate.toml
        ./fdbserver/workloads/IslandAuthorityGate-control.toml
        ./fdbserver/workloads/island_physics.cpp
        (pkgs.lib.fileset.fileFilter (file: pkgs.lib.hasPrefix "island_physics" file.name && file.hasExt "toml") ./fdbserver/workloads)
        ./fdbserver/workloads/island_relay.cpp
        (pkgs.lib.fileset.fileFilter (file: pkgs.lib.hasPrefix "island_relay" file.name && file.hasExt "toml") ./fdbserver/workloads)
        ./fdbserver/workloads/island_players.cpp
        (pkgs.lib.fileset.fileFilter (file: pkgs.lib.hasPrefix "island_players" file.name && file.hasExt "toml") ./fdbserver/workloads)
        ./fdbserver/core/include/fdbserver/core/ServerDBInfo.h
        ./fdbserver/core/include/fdbserver/core/Knobs.h
        ./fdbserver/core/ServerKnobs.cpp
        ./fdbserver/core/ProcessClassRecruitment.cpp
        ./fdbserver/clustercontroller/SingletonRoles.h
        ./fdbserver/clustercontroller/ClusterController.h
        ./fdbserver/clustercontroller/ClusterController.cpp
        ./fdbserver/worker/worker.cpp
        ./fdbserver/worker/CMakeLists.txt
        ./fdbserver/CMakeLists.txt
      ]
      # Paths and not a fileset, because lib.hidamaPaths gives them to a script.
      ++ map (name: ./fdbserver/workloads + "/${name}") (
        builtins.filter (name: pkgs.lib.hasPrefix "spatial_fabric_" name && pkgs.lib.hasSuffix ".toml" name) (
          builtins.attrNames (builtins.readDir ./fdbserver/workloads)
        )
      );

      # .#fdbserver-lib — fdbserver as a static library, for simulation programs built outside this tree:
      # libfdbserver_main.a (the objects of the fdbserver executable, main() included), every archive the
      # fdbserver link names, the headers a workload compiles with, and lib/cmake/FdbServer, whose IMPORTED
      # target fdb::server carries that compile and link. It is the .#fdbserver build over the tree without
      # hidamaPaths. The tree does not change: export_runtime.py reads ninja's commands for one upstream
      # workload and for the fdbserver link.
      fdbServerLibGate = ./packaging/fdbserver-lib/gate;
      fdbServerLib = fdbserverDrv.overrideAttrs (old: {
        pname = "foundationdb-vsekai-fdbserver-lib";
        src = hidamaFreeSource;
        postPatch = old.postPatch + withoutHidamaPostPatch;
        # The archives include openssl's headers, and the link names openssl's and jemalloc's libraries.
        propagatedBuildInputs = [ pkgs.openssl pkgs.jemalloc ];
        installPhase = ''
          runHook preInstall
          python3 ${fdbRuntimeExport}/export_runtime.py --prefix "$out" \
            --package FdbServer --target-name fdb::server \
            --compile-object fdbserver/workloads/CMakeFiles/fdbserver_workloads.dir/Cycle.cpp.o \
            --link-output bin/fdbserver --main-archive libfdbserver_main.a \
            --template ${fdbRuntimeExport}/package-config.cmake.in
          runHook postInstall
        '';
        # The nm gate runs over the archives as fixup left them. Its planted control runs first: the same check
        # over an archive that holds netphys::plantedSymbol() must catch it, or a pass would prove nothing.
        doInstallCheck = true;
        installCheckPhase = ''
          runHook preInstallCheck
          $CXX -c ${fdbServerLibGate}/planted_hidama_symbol.cpp -o planted_hidama_symbol.o
          $AR rcs libplanted_hidama_symbol.a planted_hidama_symbol.o
          status=0
          bash ${fdbServerLibGate}/check_no_hidama_symbols.sh libplanted_hidama_symbol.a > planted.log 2>&1 || status=$?
          if [ "$status" -ne 1 ] || ! grep -qF 'netphys::plantedSymbol()' planted.log; then
            cat planted.log
            echo "planted control: the gate did not catch netphys::plantedSymbol() (exit status $status)"
            exit 1
          fi
          echo "planted control: the gate caught netphys::plantedSymbol() in libplanted_hidama_symbol.a"
          bash ${fdbServerLibGate}/check_no_hidama_symbols.sh "$out"/lib/*.a
          runHook postInstallCheck
        '';
      });

      # .#fdb-runtime-probe — a NativeAPI and Net2 program built apart from the tree, the way another
      # repository builds against .#fdb-runtime: its own CMake project, find_package(FdbRuntime CONFIG)
      # and fdb::client. gates/fdb-runtime.sh runs it; it needs no cluster.
      fdbRuntimeProbe = pkgs.stdenv.mkDerivation {
        pname = "fdb-runtime-probe";
        version = "8.0.1";
        src = ./packaging/fdb-runtime/probe;
        nativeBuildInputs = [ pkgs.cmake pkgs.ninja ];
        buildInputs = [ self.packages.${system}.fdb-runtime ];
      };

      # .#tidepool-fire — the MMO server challenge's game (Tidepool) as a FoundationDB layer of single-threaded Flow
      # processes, built apart from the tree against .#fdb-runtime. Source now lives at ./layers/tidecaller;
      # this path tracks the tidecaller tree as its sources are lifted into sibling FDB layers.
      tidepoolFire = pkgs.stdenv.mkDerivation {
        pname = "tidepool-fire";
        version = "0.1.0";
        # One layer: the rows in FoundationDB (fdb/), the Morton key space (morton/) and the game on them
        # (game/). The contract's documents (design/) and the documents' tooling (documentation/) are not a
        # source of the build: no CMake file reads them, so a change to a page does not rebuild the game.
        src = pkgs.lib.fileset.toSource {
          root = ./.;
          fileset = pkgs.lib.fileset.difference ./layers/vsekaiCommons (pkgs.lib.fileset.unions [
            ./layers/vsekaiCommons/morton/lean
            ./layers/vsekaiCommons/design
            ./layers/vsekaiCommons/documentation
          ]);
        };
        cmakeDir = "../layers/vsekaiCommons/game";
        nativeBuildInputs = [ pkgs.cmake pkgs.ninja ];
        buildInputs = [ self.packages.${system}.fdb-runtime ];
      };

      # .#store-tuple-fdbclient-match — the store v1 tuple codec (fdbserver/netphys/StoreTuple.h) against
      # fdbclient's Tuple, byte for byte, linked through .#fdb-runtime. Its source is the program plus that one
      # header from the tree, not a copy, so a codec change rebuilds it and the runtime stays netphys-free.
      storeTupleFdbclientMatch = pkgs.stdenv.mkDerivation {
        pname = "store-tuple-fdbclient-match";
        version = "8.0.1";
        src = pkgs.lib.fileset.toSource {
          root = ./.;
          fileset = pkgs.lib.fileset.unions [
            ./packaging/fdb-runtime/tuple-match
            ./fdbserver/netphys/StoreTuple.h
          ];
        };
        cmakeDir = "../packaging/fdb-runtime/tuple-match";
        nativeBuildInputs = [ pkgs.cmake pkgs.ninja ];
        buildInputs = [ self.packages.${system}.fdb-runtime ];
      };

      # .#fdb-runtime-asan-probe — the same probe against .#fdb-runtime-asan. Its gate also runs it with
      # --touch-freed-memory, which AddressSanitizer must stop.
      fdbRuntimeAsanProbe = fdbRuntimeProbe.overrideAttrs (old: {
        pname = "fdb-runtime-asan-probe";
        buildInputs = [ self.packages.${system}.fdb-runtime-asan ];
      });

      # .#fdbserver-lib-probe — a simulation program built apart from the tree, the way hidama-netphysd
      # builds against .#fdbserver-lib: find_package(FdbServer CONFIG), fdb::server, and a workload of its
      # own. Its main() is fdbserver's. gates/fdbserver-lib.sh runs the workload under the simulator.
      fdbServerLibProbe = pkgs.stdenv.mkDerivation {
        pname = "fdbserver-lib-probe";
        version = "8.0.1";
        src = ./packaging/fdbserver-lib/probe;
        nativeBuildInputs = [ pkgs.cmake pkgs.ninja ];
        buildInputs = [ self.packages.${system}.fdbserver-lib ];
      };

      # stage 1a: netphysd on FoundationDB's own runtime, built apart from the fork against the cached exports,
      # with no recompile of FoundationDB. No export carries the netphys layer headers or the shared Flow
      # adapter (.#fdbserver-lib subtracts the hidama paths), so they come from the source tree through
      # NETPHYS_INCLUDE_ROOT.
      netphysFlowHeaders = pkgs.lib.fileset.toSource {
        root = ./.;
        fileset = pkgs.lib.fileset.unions [
          ./fdbserver/netphys
          ./fdbserver/workloads/NetphysFlowTxn.h
          ./fdbserver/workloads/NetphysFlowEdge.h
        ];
      };

      netphysFlowFz = pkgs.lib.fileset.toSource {
        root = ./contrib/fz;
        fileset = ./contrib/fz;
      };

      # .#netphysd-flow — the NativeAPI and Net2 programs of the port, built against .#fdb-runtime
      # (find_package(FdbRuntime CONFIG), fdb::client, no fdbserver): netphysd_flow, the server, whose
      # WebTransport edge (fz and libnetphys) compiles from the tree, and the bug-A twin.
      netphysFlow = pkgs.stdenv.mkDerivation {
        pname = "netphysd-flow";
        version = "8.0.1";
        src = pkgs.lib.fileset.toSource {
          root = ./packaging/netphys-flow;
          fileset = pkgs.lib.fileset.difference ./packaging/netphys-flow ./packaging/netphys-flow/sim;
        };
        nativeBuildInputs = [ pkgs.cmake pkgs.ninja ];
        buildInputs = [ self.packages.${system}.fdb-runtime ];
        cmakeFlags = [
          "-DNETPHYS_INCLUDE_ROOT=${netphysFlowHeaders}"
          "-DNETPHYS_FZ_ROOT=${netphysFlowFz}"
          # fz links OpenSSL for QUIC crypto and this project finds OpenSSL itself, so point it at both
          # nixpkgs outputs the way the root build does: FindOpenSSL finds the version but not libcrypto.
          "-DOPENSSL_ROOT_DIR=${pkgs.openssl.dev}"
          "-DOPENSSL_INCLUDE_DIR=${pkgs.openssl.dev}/include"
          "-DOPENSSL_CRYPTO_LIBRARY=${pkgs.lib.getLib pkgs.openssl}/lib/libcrypto.so"
          "-DOPENSSL_SSL_LIBRARY=${pkgs.lib.getLib pkgs.openssl}/lib/libssl.so"
        ];
      };

      # .#netphysd-flow-asan — the same programs against .#fdb-runtime-asan, so they run under AddressSanitizer.
      netphysFlowAsan = netphysFlow.overrideAttrs (old: {
        pname = "netphysd-flow-asan";
        buildInputs = [ self.packages.${system}.fdb-runtime-asan ];
      });

      # .#netphysd-flow-sim — the owner loop's simulation twin: an fdbserver simulation program with a workload
      # of its own, built against .#fdbserver-lib (find_package(FdbServer CONFIG), fdb::server).
      netphysFlowSim = pkgs.stdenv.mkDerivation {
        pname = "netphysd-flow-sim";
        version = "8.0.1";
        src = pkgs.lib.fileset.toSource {
          root = ./packaging/netphys-flow;
          fileset = ./packaging/netphys-flow/sim;
        };
        cmakeDir = "../sim";
        nativeBuildInputs = [ pkgs.cmake pkgs.ninja ];
        buildInputs = [ self.packages.${system}.fdbserver-lib ];
        cmakeFlags = [ "-DNETPHYS_INCLUDE_ROOT=${netphysFlowHeaders}" ];
      };

      # ================================================================================================
      # Plan I Stage 7 (sketch) — the layer-seal outputs. The CLOSURES are the machine-checked proof the
      # sidecar never links fdbserver internals (see `checks` below). Bodies fill in once the carve lands
      # + the box frees; the ninja target names match fdbserver/netphys/CMakeLists.txt.
      # ================================================================================================

      # .#godot-engine-source — the assembled engine the cube-sandbox guests are built against. It was
      # vendored at guests/godot (14,438 files, 7.9 M lines); it is a git-subrepo assembly of pinned
      # commits of V-Sekai-fire/godot-4-8-stable, so the tree lives as one pinned commit there and is
      # fetched. guests/README.md records the seven pins, and why replaying assembly.txt no longer
      # gives this tree.
      godotEngineSource = pkgs.fetchgit {
        url = "https://github.com/V-Sekai-fire/godot-4-8-stable.git";
        rev = "780382cd0c1f1ab873a8af5a150882c0aba754ee";
        hash = "sha256-oYo+zfOx/h6B2wCokUokWrGW+FLzy7Jag6nnv+wdmuA=";
      };

      # .#client-engine-windows — the engine build client/ runs on: the Windows editor and export template of the
      # V-Sekai-fire/entities-godot release (MIT) the cube sandbox client is exported with, double precision,
      # with WebTransportPeer and HTTP3Client. The editor has every default module, OpenXR among them; the
      # template has not, so a headset session runs the project on the editor binary. Each console wrapper
      # starts the program named as itself without ".console", so the four keep their names.
      clientEngineRelease = "v0.0.0-20261208040009-1437b1cd6e5a";
      clientEngineFile =
        name: hash:
        pkgs.fetchurl {
          url = "https://github.com/V-Sekai-fire/entities-godot/releases/download/${clientEngineRelease}/${name}";
          inherit hash;
        };
      # .#client-engine-custom-windows — the editor build the client prefers: 4.8-stable with the speech, HTTP/3 and
      # lasso modules, order-independent transparency and tapered capsules. Its build note, checksums and licences
      # are on the same release.
      customEngineRelease = "v0.0.0-20261224041238-2f0795f5b226";
      customEngineFile =
        name: hash: {
          inherit name;
          path = pkgs.fetchurl {
            url = "https://github.com/V-Sekai-fire/godot-4-8-stable/releases/download/${customEngineRelease}/${name}";
            inherit hash;
          };
        };
      customEngineWindows = pkgs.linkFarm "client-engine-custom-windows-${customEngineRelease}" [
        (customEngineFile "godot.windows.editor.double.x86_64.exe" "sha256-wNMj7pywCQNeYYFfCdd+ErlqeBsLvIVSkyxTTLmYZe8=")
        (customEngineFile "godot.windows.editor.double.x86_64.console.exe" "sha256-slwggMxN3iYfa+36VVtGBOs9wPREHIEOHX0tNf1Y94E=")
        (customEngineFile "windows-editor-double.licences.tar.gz" "sha256-rl0n0iX53YFuMqRPbhCvbXgZ1DAxDG9qJMBZWAP8jqc=")
      ];
      clientEngineWindows = pkgs.linkFarm "client-engine-windows-${clientEngineRelease}" [
        {
          name = "godot.windows.editor.double.x86_64.exe";
          path = clientEngineFile "godot.windows.editor.double.x86_64.exe" "sha256-WmGOB5oOYKRc5OoG+l/8pHuLMVdDQu5dWv0xvUEMrUg=";
        }
        {
          name = "godot.windows.editor.double.x86_64.console.exe";
          path = clientEngineFile "godot.windows.editor.double.x86_64.console.exe" "sha256-oXVxxSoR8Jyrxu90FJFqWck+oLS5J9xIchqSdcDe+RI=";
        }
        {
          name = "godot.windows.template_release.double.x86_64.exe";
          path = clientEngineFile "godot.windows.template_release.double.x86_64.exe" "sha256-NpbJjgPMprJNtDEEHR5ZG1ZfF5LIE5qUbyjlWoNg4bg=";
        }
        {
          name = "godot.windows.template_release.double.x86_64.console.exe";
          path = clientEngineFile "godot.windows.template_release.double.x86_64.console.exe" "sha256-tFVW93E7Apwl9JkX4hnA3OD2cWF3tl4zrE+j422drkA=";
        }
      ];

      # .#logic_language_tools — the logic language's own compiler and kernel (V-Sekai-fire/hidama-logic-language,
      # relations/): gdrel_to_json reads a program in its GDScript surface, vkrc compiles it, vkr_native runs it on
      # the microKanren kernel. gates/spatial_fabric_model.sh runs the map's rules on it, as the Lean model prints
      # them, and compares its answers with the model's. The kernel's C++ is generated from Slang and includes
      # Slang's C++ prelude, so the release the logic language's own checks pin is fetched for its headers.
      logicLanguageSource = pkgs.fetchgit {
        url = "https://github.com/V-Sekai-fire/hidama-logic-language.git";
        rev = "e54717f71784169fad272a09ed5a27f752d31e90";
        hash = "sha256-OY6nzzSju0GaRBprxcpTRTtbMfFXWQxQ+UWneC2b6Co=";
      };
      slangRelease = pkgs.fetchurl {
        url = "https://github.com/shader-slang/slang/releases/download/v2026.21/slang-2026.21-linux-x86_64.tar.gz";
        sha256 = "691f9341e5bec099eec97ee30a83bcbef541cee7fe3b4de68a821d42f9506c2f";
      };
      logicLanguageTools = pkgs.stdenv.mkDerivation {
        pname = "logic-language-tools";
        version = "e54717f";
        src = logicLanguageSource;
        dontConfigure = true;
        buildPhase = ''
          mkdir slang
          tar -xzf ${slangRelease} -C slang
          g++ -std=c++17 -O2 -fno-exceptions -fno-rtti -DGDREL_MAIN relations/compiler/gdrel.cpp -o gdrel_to_json
          g++ -std=c++17 -O2 relations/compiler/vkrc.cpp -o vkrc
          g++ -std=c++17 -O2 -w -fno-exceptions -fno-rtti -Islang/include -DVKR_NATIVE \
            relations/runtime/vkr_runtime.cpp -o vkr_native
        '';
        installPhase = ''
          install -Dm755 -t $out/bin gdrel_to_json vkrc vkr_native
        '';
      };

      # .#blake3_known_answers — contrib/blake3/blake3.h against the BLAKE3 reference repository's known answers
      # (contrib/blake3/test/test_vectors.json), for gates/no_fnv.sh to run. The build also links the header as a
      # freestanding rv64imac guest, with the map guest's compiler, to show it needs no C++ standard library.
      blake3KnownAnswers = pkgs.stdenv.mkDerivation {
        pname = "blake3-known-answers";
        version = "9ffd906";
        src = pkgs.lib.fileset.toSource {
          root = ./.;
          fileset = ./contrib/blake3;
        };
        nativeBuildInputs = [ pkgs.llvmPackages_21.clang-unwrapped pkgs.llvmPackages_21.lld ];
        dontConfigure = true;
        buildPhase = ''
          g++ -std=c++20 -O2 -Wall -Wextra -Werror -I . contrib/blake3/test/blake3_known_answers.cpp \
            -o blake3_known_answers
          clang --target=riscv64 -march=rv64imac -mabi=lp64 -ffreestanding -fno-builtin -nostdlib -nostartfiles \
            -static -fuse-ld=lld -O2 -Wall -Wextra -Werror -x c++ -std=c++20 -fno-exceptions -fno-rtti -nostdinc++ \
            -I . contrib/blake3/test/freestanding_guest.cpp -o blake3_freestanding_guest.elf
        '';
        installPhase = ''
          install -Dm755 -t $out/bin blake3_known_answers
          install -Dm644 -t $out/share/blake3 contrib/blake3/test/test_vectors.json blake3_freestanding_guest.elf
        '';
      };

      # .#logic_language_diagrams — the logic language's own runner of a KHR_interactivity graph, from the same
      # pin as .#logic_language_tools: gdrel_diagrams starts a graph, selects nodes in order (--select) and says
      # which variables and glTF properties it ends with. It reads the gdrel text and the glTF file alike, so
      # gates/four_forms.sh asks both forms the same questions with it. The compile line is the logic language's own.
      logicLanguageDiagrams = pkgs.stdenv.mkDerivation {
        pname = "logic-language-diagrams";
        version = "e54717f";
        src = logicLanguageSource;
        dontConfigure = true;
        buildPhase = ''
          g++ -std=c++17 -O2 -w -Irelations/compiler relations/tools/gdrel_diagrams.cpp -o gdrel_diagrams
        '';
        installPhase = ''
          install -Dm755 -t $out/bin gdrel_diagrams
        '';
      };

      # .#khronos_interactivity_schema — the JSON schemas of KHR_interactivity and of glTF 2.0 that they refer to,
      # from KhronosGroup/glTF's draft-2.1 branch at the commit the plan pins. Test input only, not carried in
      # the tree: gates/four_forms.sh validates the committed graph against them.
      khronosInteractivitySchema = pkgs.fetchgit {
        url = "https://github.com/KhronosGroup/glTF.git";
        rev = "8f63bfc62dd12d242f7c77944191725e4086785f";
        sparseCheckout = [
          "extensions/2.0/Khronos/KHR_interactivity/schema"
          "specification/2.0/schema"
        ];
        hash = "sha256-R0TzSXo0hQJrQlq3vVFaII0XVlBbEnhrvP2FGWbBWmI=";
      };
      # .#json_schema_validator — a Python with jsonschema, for gates/scripts/check_interactivity_schema.py.
      jsonSchemaValidator = pkgs.python3.withPackages (python: [ python.jsonschema ]);

      # .#thorvg_tools — ThorVG 1.1.4, the reference renderer of the documents' figures, with the two programs
      # gates/documentation.sh runs: tvg-svg2png and tvg-lottie2gif. nixpkgs has no ThorVG. The website plays a
      # stepped figure with the web canvas of the same release, kept under layers/vsekaiCommons/documentation/standard/vendor.
      thorvgTools = pkgs.stdenv.mkDerivation {
        pname = "thorvg-tools";
        version = "1.1.4";
        src = pkgs.fetchFromGitHub {
          owner = "thorvg";
          repo = "thorvg";
          rev = "v1.1.4";
          hash = "sha256-ddj4HnZS2VSWXEmbQpvTBjILKOV9FBmKLRg7QWktZJw=";
        };
        nativeBuildInputs = [ pkgs.meson pkgs.ninja pkgs.pkg-config ];
        mesonFlags = [
          "-Dtools=svg2png,lottie2gif"
          "-Dsavers=gif"
          "-Dloaders=svg,lottie,png"
          "-Dengines=cpu"
          "-Dthreads=false"
        ];
      };

      # A document set as a website, an EPUB and a PDF, built by layers/vsekaiCommons/documentation/standard/render.sh in the
      # sandbox, so the render provably reads no network. The source is exactly the project, the standard, and
      # the files the project's sources.json lists: that list is what a page can read, and a change to one of
      # those files rebuilds the documents. The root licence is upstream's, as for every other source here.
      # The edition line is the date of the commit, so two builds of one commit are the same bytes.
      documentationEdition =
        let stamp = self.lastModifiedDate or "19700101000000";
        in "${builtins.substring 0 4 stamp}-${builtins.substring 4 2 stamp}-${builtins.substring 6 2 stamp}";
      documentationSet = { pname, project, extraFiles ? [ ] }:
        let
          listed = builtins.attrValues (builtins.fromJSON (builtins.readFile (./. + "/${project}/sources.json")));
        in
        pkgs.stdenv.mkDerivation {
          inherit pname;
          version = "1.0.0";
          src = pkgs.lib.fileset.toSource {
            root = ./.;
            fileset = pkgs.lib.fileset.unions (
              [ (./. + "/${project}") ./layers/vsekaiCommons/documentation/standard ./layers/vsekaiCommons/documentation/LICENSE ]
              ++ map (path: ./. + "/${path}") listed
              ++ extraFiles
            );
          };
          nativeBuildInputs = [ pkgs.quarto ];
          dontConfigure = true;
          buildPhase = ''
            export HOME=$TMPDIR XDG_CACHE_HOME=$TMPDIR/cache XDG_DATA_HOME=$TMPDIR/data
            # The date in the PDF and the EPUB is the commit's, and the EPUB's identifier is fixed, so a
            # second build gives the same bytes.
            export SOURCE_DATE_EPOCH=${toString (self.lastModified or 0)}
            ROOT_LICENSE=${upstreamFdbSource}/LICENSE bash layers/vsekaiCommons/documentation/standard/render.sh . ${project} $out \
              -M edition:"Edition of ${documentationEdition}" -M identifier:"${pname}-${documentationEdition}"
          '';
          dontInstall = true;
          dontFixup = true;
          passthru.rootLicence = "${upstreamFdbSource}/LICENSE";
        };
      documentationSample = documentationSet {
        pname = "documentation-sample";
        project = "layers/vsekaiCommons/documentation/sample";
      };
      documentationGuide = documentationSet {
        pname = "documentation-guide";
        project = "layers/vsekaiCommons/documentation/guide";
      };
      # The contract's Markdown pages as they are on main, made a book by the directory's prepare.sh.
      documentationCommons = documentationSet {
        pname = "documentation-commons";
        project = "layers/vsekaiCommons/design";
      };
      # The glossary: one card for one term of the layers, from layers/vsekaiCommons/documentation/glossary/terms.json.
      documentationGlossary = documentationSet {
        pname = "documentation-glossary";
        project = "layers/vsekaiCommons/documentation/glossary";
      };
      # .#documentation_site — what the one deploy adds to the web editor's site: the style guide under
      # style-guide/, the contract under commons/, each with its EPUB and PDF beside it, and a landing page, the
      # glossary and the licence files under documents/. The glossary is under documents/glossary/, so the editor's
      # server, which lists the three top paths, needs no change. Real files only: the editor's server answers no link. The manifest
      # lists every file with its hash, so gates/documentation.sh can tell a file that was added later.
      documentationSite =
        let
          parts = pkgs.lib.fileset.toSource {
            root = ./layers/vsekaiCommons/documentation;
            fileset = pkgs.lib.fileset.unions [
              ./layers/vsekaiCommons/documentation/LICENSE
              ./layers/vsekaiCommons/documentation/site
              ./layers/vsekaiCommons/documentation/standard/vendor
            ];
          };
        in
        pkgs.runCommand "documentation-site" { } ''
          mkdir -p $out/style-guide $out/commons $out/documents/licences $out/documents/design $out/documents/glossary
          cp -rL --no-preserve=mode ${documentationGuide}/. $out/style-guide/
          cp -rL --no-preserve=mode ${documentationCommons}/. $out/commons/
          cp -rL --no-preserve=mode ${documentationGlossary}/. $out/documents/glossary/
          rm -rf $out/style-guide/figures-generated.checks $out/commons/figures-generated.checks $out/documents/glossary/figures-generated.checks
          rm -rf $out/style-guide/typst-source.checks $out/commons/typst-source.checks $out/documents/glossary/typst-source.checks
          vendor=${parts}/standard/vendor
          cp -r --no-preserve=mode $vendor/design/dist $vendor/design/fonts $out/documents/design/
          rm -f $out/documents/design/dist/*.json $out/documents/design/fonts/*.txt
          cp ${parts}/LICENSE $out/documents/licences/Apache-2.0.txt
          cp ${upstreamFdbSource}/LICENSE $out/documents/licences/Apache-2.0-upstream.txt
          cp $vendor/design/LICENSE $out/documents/licences/design-system-MIT.txt
          cp $vendor/design/LICENSES/atelier-editor.txt $out/documents/licences/atelier-editor-MIT.txt
          cp $vendor/design/LICENSES/NixieFX.txt $out/documents/licences/NixieFX-MIT.txt
          cp $vendor/design/icons/LICENSE $out/documents/licences/icons-ISC.txt
          cp $vendor/design/fonts/OFL-IBM-Plex.txt $vendor/design/fonts/OFL-JetBrains-Mono.txt $out/documents/licences/
          cp $vendor/thorvg/LICENSE $out/documents/licences/thorvg-MIT.txt
          # The project's fox, as a Lottie loop and as its still picture.
          mkdir -p $out/documents/mascot
          cp $vendor/mascot/fox.json $vendor/mascot/fox.svg $out/documents/mascot/
          cp $vendor/mascot/LICENSE $out/documents/licences/mascot-MIT.txt
          {
            echo '<!doctype html><html lang="en"><meta charset="utf-8"><title>Licences</title>'
            echo '<link rel="stylesheet" href="../design/dist/css/tokens.css"><link rel="stylesheet" href="../design/dist/css/paper-and-ink.css">'
            echo '<main class="workspace"><section class="panel" style="flex: 1"><div class="head"><h1>Licences</h1></div><div class="pad">'
            for licence in $out/documents/licences/*.txt; do
              echo "<p><a href=\"$(basename $licence)\">$(basename $licence)</a></p>"
            done
            echo '<p><a href="../index.html">Documents</a></p></div></section></main></html>'
          } > $out/documents/licences/index.html
          sed "s/@EDITION@/Edition of ${documentationEdition}/" ${parts}/site/index.html > $out/documents/index.html
          # The page the server gives for a path under a set that names no file.
          for set in style-guide commons documents; do
            {
              echo '<!doctype html><html lang="en"><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1"><title>No such page</title>'
              echo '<link rel="stylesheet" href="/documents/design/dist/css/tokens.css"><link rel="stylesheet" href="/documents/design/dist/css/paper-and-ink.css">'
              echo '<main class="workspace"><section class="panel" style="flex: 1"><div class="head"><h1>No such page</h1></div><div class="pad">'
              echo "<p class=\"lede\">This address names no page of these documents.</p><p><a class=\"btn primary\" href=\"/$set/index.html\">The first page</a> <a class=\"btn\" href=\"/documents/index.html\">All documents</a></p>"
              echo '</div></section></main></html>'
            } > $out/$set/404.html
          done
          (cd $out && find . -type f | sort | xargs sha256sum) > manifest.txt
          mv manifest.txt $out/documents/manifest.txt
        '';
      # What the steps of gates/documentation.sh run in: the renderer and the programs of the checks.
      documentationShell = pkgs.mkShell {
        packages = [ pkgs.quarto pkgs.poppler-utils pkgs.epubcheck pkgs.chromium pkgs.python3 pkgs.nodejs thorvgTools ];
      };

      # .#avbd-guest — the resident physics guest ELF (cube.elf, V-Sekai-fire/interactor-avbd-guest) that netphysd,
      # resident_proof and flowrv_differential drive, pinned to a release asset by its sha256.
      avbdGuestElf = pkgs.fetchurl {
        url = "https://github.com/V-Sekai-fire/interactor-avbd-guest/releases/download/v0.0.0-20261215204909-16ebee14b824/cube.elf";
        hash = "sha256-5KQxZC4ip6ZUhlzTBXs3v3KlK70yVmwbuWI0ygtxW/Y=";
      };
      avbdGuestDrv = pkgs.runCommand "avbd-guest-16ebee1" { } ''
        install -Dm644 ${avbdGuestElf} "$out/share/cube.elf"
      '';

      # .#libnetphys — the runtime-neutral layer static archive. buildInputs = contrib/fz (+ the guest
      # ELF data); EXCLUDES fdbclient/flow/fdbserver internals (templated-core). Proof: checks.sealLibnetphys.
      libnetphysDrv = fdbTree.overrideAttrs (old: {
        pname = "foundationdb-vsekai-libnetphys";
        ninjaFlags = [ "netphys" ]; # the add_library(netphys STATIC ...) target -> libnetphys.a
        installPhase = ''
          runHook preInstall
          mkdir -p "$out/lib"
          cp "$(find . -name 'libnetphys.a' -type f | head -1)" "$out/lib/"
          runHook postInstall
        '';
      });

      # The executables built from fdbTree and run outside the fdbserver build: one builder for all of them.
      # `linksFdbC` binaries link the prebuilt .#libfdb_c instead of compiling another one, so a netphys-only
      # change builds the binary alone; the RUNPATH names the libfdb_c store path. CMake's build-tree entries
      # must go here, not in postFixup: the fixup audit that rejects build-directory references runs first.
      # `src` is netphysdSource for a binary that needs nothing of tools/, so that an edit to a tool leaves it alone.
      mkNetphysBinary = { pname, target, linksFdbC, src ? fdbSource }:
      let
        fdbRunpath = pkgs.lib.optionalString linksFdbC "${fdb}/lib";
        fdbRunpathJoin = pkgs.lib.optionalString linksFdbC ":";
      in fdbTree.overrideAttrs (old: {
        inherit pname src;
        ninjaFlags = [ target ]; # EXCLUDE_FROM_ALL target; built explicitly
        cmakeFlags = old.cmakeFlags ++ pkgs.lib.optional linksFdbC "-DNETPHYS_LIBFDB_C_PREFIX=${fdb}";
        installPhase = ''
          runHook preInstall
          mkdir -p "$out/bin"
          cp "$(find . -name ${target} -type f -executable | head -1)" "$out/bin/${target}"
          storeRunpath=$(patchelf --print-rpath "$out/bin/${target}" | tr ':' '\n' | { grep "^$NIX_STORE/" || true; } | paste -sd: -)
          patchelf --set-rpath "${fdbRunpath}''${storeRunpath:+${fdbRunpathJoin}$storeRunpath}" "$out/bin/${target}"
          runHook postInstall
        '';
      });

      # .#netphysd — the sealed sidecar binary. buildInputs = .#libnetphys + .#libfdb_c + fz, NOTHING
      # from fdbserver internals. Plain add_executable (no add_flow_target) so no flow leaks.
      netphysdDrv = mkNetphysBinary { pname = "foundationdb-vsekai-netphysd"; target = "netphysd"; linksFdbC = true; src = netphysdSource; };

      # .#atelierd — the generic document and blob store for the editor's
      # node graph. Links the prebuilt .#libfdb_c like netphysd.
      atelierdDrv = mkNetphysBinary { pname = "foundationdb-vsekai-atelierd"; target = "atelierd"; linksFdbC = true; src = netphysdSource; };

      # .#seed — the local-cluster seeder; links the prebuilt .#libfdb_c like netphysd.
      seedDrv = mkNetphysBinary { pname = "foundationdb-vsekai-seed"; target = "seed"; linksFdbC = true; };

      # .#netphys-wtclient — the headless two-session WebTransport client; links libnetphys only, no fdb_c.
      netphysWtclientDrv = mkNetphysBinary { pname = "foundationdb-vsekai-netphys-wtclient"; target = "netphys_wtclient"; linksFdbC = false; src = netphysdSource; };

      # .#netphys-loadclient — N bot sessions that grab cubes and stream STATE at a set rate; links libnetphys only.
      netphysLoadclientDrv = mkNetphysBinary { pname = "foundationdb-vsekai-netphys-loadclient"; target = "netphys_loadclient"; linksFdbC = false; };

      # .#netphys-tools — the header-only netphys gates (differential checks against the Lean oracles and
      # the determinism proofs). No FDB, no network; built with netphysd's cmake flags; gates/netphys-tools.sh runs each.
      netphysToolTargets = [
        "lease_differential"
        "rebac_differential"
        # rebac_property is the property-based generalization of rebac_differential (witness-cpp over
        # generated inputs); the two plant_* targets build the clock-guard mutants, run by the gate as expected
        # failures (the witness-cpp planted-build discipline) -- never on the green proof path.
        "rebac_property"
        "rebac_property_plant_noguard"
        "rebac_property_plant_blind"
        "hold_differential"
        "merge_differential"
        "route_differential"
        "proximity_differential"
        "interest_differential"
        "people_on_tick_proof"
        "people_delivery_proof"
        "sight_rings_proof"
        "vischeck_differential"
        "scaling_differential"
        "visgate_differential"
        "scene_rows_proof"
        "silent_island_proof"
        "tick_catch_up_proof"
        "ghost_differential"
        "throw_across_proof"
        "ghost_replay_proof"
        "resident_proof"
        "space_feed_proof"
        "predict_differential"
        "store_tuple_differential"
        "store_catalog_differential"
        "casync_programs_differential"
        "flowrv_differential"
        "flowrv_kanren_differential"
        "drive_spin_proof"
        "netphysd_steps_differential"
        "role_step_differential"
        "carried_cube_proof"
        "island_machine_proof"
        "server_gauges_proof"
        "build_differential"
      ];
      netphysToolsDrv = fdbTree.overrideAttrs (old: {
        pname = "foundationdb-vsekai-netphys-tools";
        # The rebac_property planted mutants (rebac_property_plant_*) are gated OFF by default so an
        # ordinary `ninja fdbserver` configure never runs their FATAL_ERROR pattern check; this is the
        # one build that exercises them, so turn the gate on here.
        cmakeFlags = old.cmakeFlags ++ [ "-DNETPHYS_PLANT_REBAC=ON" ];
        ninjaFlags = netphysToolTargets;
        installPhase = ''
          runHook preInstall
          mkdir -p "$out/bin"
          for tool in ${toString netphysToolTargets}; do cp "bin/$tool" "$out/bin/"; done
          runHook postInstall
        '';
      });

      # A stock deployment's fabric and the module it pins, as its operator serves them. They are test
      # input only, fetched at these hashes and not carried in the tree; nothing fetches them at run time.
      # If the operator replaces either file the hash stops matching and this output stops building, which
      # is the notice to look at what changed.
      stockArtemisFabric = pkgs.fetchurl {
        url = "https://cdn.rp1.com/fabric/artemis.msf.json";
        sha256 = "92b614afabf6e1cf79e6570f9f3f1a25609d3fa37099927733b4238011d9f5f0";
      };
      stockMapModule = pkgs.fetchurl {
        url = "https://cdn.rp1.com/fabric/wasm/map.wasm";
        sha256 = "a7b9b03a6bf7e88a3cd3dd65fff6dae263f7c8ad61864dbd6aedcadfbcf66718";
      };
      # .#spatial_fabric_tools — the spatial fabric codec test, the map guest's ELF, and the corpus
      # and stock files the gates read. Built from the one tree, like .#netphys-tools; the spatial fabric gates
      # take the ELF and the files from it, and run the map itself in .#fdbserver under the simulator.
      spatialFabricToolTargets = [ "spatial_fabric_codec_test" ];
      # The map guest's compile line (fdbserver/spatial_fabric/guest/map_guest.c names it too). The unwrapped
      # clang and lld of LLVM 21, as the dev shell's guest toolchain is: only on PATH, so cmake still takes
      # the gcc the tree builds with.
      mapGuestCompile = "clang --target=riscv64 -march=rv64imac -mabi=lp64 -ffreestanding -fno-builtin -nostdlib -nostartfiles -static -fuse-ld=lld -O2 -Wall -Wextra -Werror";
      spatialFabricToolsDrv = fdbTree.overrideAttrs (old: {
        pname = "foundationdb-vsekai-spatial-fabric-tools";
        nativeBuildInputs = old.nativeBuildInputs ++ [ pkgs.llvmPackages_21.clang-unwrapped pkgs.llvmPackages_21.lld ];
        ninjaFlags = spatialFabricToolTargets;
        installPhase = ''
          runHook preInstall
          mkdir -p "$out/bin" "$out/share/spatial_fabric"
          for tool in ${toString spatialFabricToolTargets}; do
            cp "$(find . -name "$tool" -type f -executable | head -1)" "$out/bin/"
          done
          cp -r "$src/fdbserver/spatial_fabric/corpus" "$out/share/spatial_fabric/corpus"
          install -Dm644 ${stockArtemisFabric} "$out/share/spatial_fabric/stock/artemis.msf.json"
          install -Dm644 ${stockMapModule} "$out/share/spatial_fabric/stock/map.wasm"
          # The map guest, for the simulator gates to hand to the workload.
          mkdir -p "$out/share/spatial_fabric/guest"
          ${mapGuestCompile} "$src/fdbserver/spatial_fabric/guest/map_guest.c" \
            -o "$out/share/spatial_fabric/guest/map_guest.elf"
          runHook postInstall
        '';
      });

      # .#netphys-gate — the ONE sanctioned meeting point: libnetphys linked into an fdbserver TEST
      # build (the WorkloadFactory gate, Stage 2). This closure LEGITIMATELY contains both netphys and
      # fdbserver internals; it is the only output allowed to.
      netphysGateDrv = fdbserverDrv.overrideAttrs (old: {
        pname = "foundationdb-vsekai-netphys-gate";
        # Stage 2 wires `netphys` into fdbserver_workloads' link list; the gate is then the fdbserver
        # binary that runs `-r simulation -b on` over the reworked NetphysServer workload.
      });
      # ================================================================================================
      # Windows outputs: fdb_c.dll, fdbserver.exe, fdbcli.exe, netphysd.exe and seed.exe, cross-built here on Linux
      # with llvm-mingw. No Windows machine and no MSVC takes part. They run beside the Linux outputs above, which
      # they do not change.
      #
      # Upstream's flow and fdbclient have Windows code but take MSVC for granted (flow/Platform.h stops any other
      # compiler). packaging/windows/llvm-mingw.patch is the port. It is a patch and not overlay copies of the files
      # because only these outputs apply it: the source hash of each Linux output, and so its cache entry, stays as it
      # is. An upstream bump that moves the patched lines stops the Windows build with a rejected hunk.
      # The port of the V-Sekai code (fdbserver/netphys, contrib/fz) is in those files themselves.
      # ================================================================================================

      # The real mstorsjo/llvm-mingw prebuilt toolchain (ucrt sysroot + clang/lld/libc++ + a working
      # windres). nixpkgs' own pkgsCross.mingw-ucrt-x86_64-llvm cannot build the .rc files its dep
      # closure needs (llvm-windres can't find winver.h; nixpkgs doesn't wrap windres) and drags a
      # second boost into the cross closure — the 7.3 attempt died exactly there. This release ships a
      # complete sysroot, and the from-scratch 8.0 tree has no .rc of its own, so the path is clean.
      llvmMingw = pkgs.stdenv.mkDerivation {
        pname = "llvm-mingw";
        version = "20261117";
        src = pkgs.fetchurl {
          url = "https://github.com/mstorsjo/llvm-mingw/releases/download/20261117/llvm-mingw-20261117-ucrt-ubuntu-22.04-x86_64.tar.xz";
          sha256 = "00dp9fv2g32svracqxs7zc84nah5wnmwzl59v3ryk5gal94mm8g7";
        };
        nativeBuildInputs = [ pkgs.autoPatchelfHook ];
        # The deps clang/lld/windres actually dlopen at runtime; autoPatchelf rewrites their rpath to
        # these so the toolchain runs inside the sandbox. Unused binaries (lldb-server, …) want old
        # ABIs we don't provide — ignore those misses.
        buildInputs = [
          pkgs.stdenv.cc.cc.lib
          pkgs.zlib
          pkgs.zstd
          pkgs.ncurses
          pkgs.libxml2
        ];
        autoPatchelfIgnoreMissingDeps = true;
        dontConfigure = true;
        dontBuild = true;
        installPhase = ''
          mkdir -p "$out"
          cp -a . "$out/"
        '';
      };

      # .#client_motion_matching: what walks the legs of the client's avatars (client/nix/motion_matching.nix), as an
      # engine extension for Windows and Linux with its clips. .#client_live_muscles is made from it.
      clientMotionMatching = pkgs.callPackage ./client/nix/motion_matching.nix { inherit llvmMingw; };

      # .#client_live_muscles: what computes the wearer's muscles (client/nix/live_muscles.nix), for Windows and Linux.
      # gates/live_muscles.sh holds it.
      clientLiveMuscles = pkgs.callPackage ./client/nix/live_muscles.nix { inherit llvmMingw clientMotionMatching; };

      # A content-addressed copy of the cross toolchain file, so editing unrelated tracked files does
      # not change its store path and force the cross deps (boost/openssl/…) to rebuild.
      winToolchainFile = ./cmake/llvm-mingw.cmake;

      winPrefix = "${llvmMingw}/bin/x86_64-w64-mingw32";
      winCXX = "${winPrefix}-clang++";
      winCC = "${winPrefix}-clang";

      # zlib for Windows (static), built with llvm-mingw. FDB's FDBComponents.cmake does
      # find_package(ZLIB REQUIRED); we hand it this via -DZLIB_LIBRARY/-DZLIB_INCLUDE_DIR so no
      # Windows zlib has to live in the sysroot.
      zlibWin = pkgs.stdenv.mkDerivation {
        pname = "zlib-mingw";
        version = "1.3";
        src = pkgs.zlib.src;
        nativeBuildInputs = [ pkgs.cmake pkgs.ninja ];
        dontStrip = true;
        LLVM_MINGW = "${llvmMingw}";
        cmakeFlags = [
          "-DCMAKE_TOOLCHAIN_FILE=${winToolchainFile}"
          "-DCMAKE_BUILD_TYPE=Release"
        ];
        # zlib's cmake names the static archive libzs.a (older trees: libzlibstatic.a) on mingw and the
        # import lib libz.dll.a; FDB wants a static libz.a, so publish the real static archive as libz.a.
        postInstall = ''
          for n in libzs.a libzlibstatic.a; do
            if [ -f "$out/lib/$n" ]; then cp "$out/lib/$n" "$out/lib/libz.a"; break; fi
          done
          test -f "$out/lib/libz.a" || { echo "zlib: no static archive found"; exit 1; }
        '';
      };

      # lz4 for Windows (static), built with llvm-mingw via lz4's build/cmake project.
      lz4Win = pkgs.stdenv.mkDerivation {
        pname = "lz4-mingw";
        version = "1.9";
        src = pkgs.lz4.src;
        nativeBuildInputs = [ pkgs.cmake pkgs.ninja ];
        dontStrip = true;
        LLVM_MINGW = "${llvmMingw}";
        configurePhase = ''
          runHook preConfigure
          cmake -G Ninja -S build/cmake -B build-win \
            -DCMAKE_TOOLCHAIN_FILE=${winToolchainFile} \
            -DCMAKE_BUILD_TYPE=Release \
            -DBUILD_SHARED_LIBS=OFF -DBUILD_STATIC_LIBS=ON -DLZ4_BUILD_CLI=OFF \
            -DCMAKE_INSTALL_PREFIX="$out"
          runHook postConfigure
        '';
        buildPhase = ''ninja -C build-win'';
        installPhase = ''ninja -C build-win install'';
      };

      # OpenSSL (static) for Windows, built with llvm-mingw. FDB's FDBComponents.cmake does
      # find_package(OpenSSL REQUIRED) UNCONDITIONALLY -- WITH_TLS=OFF only drops the TLS transport
      # plugin, not the dependency: openssl is woven into flow core (StreamCipher, flow.cpp, md5) and
      # contrib/fz's picotls, so it cannot be gated out. Cross-build it and hand FDB the root.
      opensslWin = pkgs.stdenv.mkDerivation {
        pname = "openssl-mingw";
        version = "3";
        src = pkgs.openssl.src;
        nativeBuildInputs = [ pkgs.perl ];
        LLVM_MINGW = "${llvmMingw}";
        configurePhase = ''
          runHook preConfigure
          patchShebangs . || true
          # Pass the tools as full paths (no --cross-compile-prefix: it would be prepended to CC and
          # double the path). CC alone makes openssl's mingw64 target emit Windows objects.
          export CC=${winCC} CXX=${winCXX}
          export AR=${llvmMingw}/bin/llvm-ar RANLIB=${llvmMingw}/bin/llvm-ranlib
          export RC=${winPrefix}-windres
          perl ./Configure mingw64 no-shared no-tests no-docs no-apps \
            --prefix="$out" --openssldir="$out/etc/ssl"
          runHook postConfigure
        '';
        buildPhase = ''make -j$NIX_BUILD_CORES'';
        installPhase = ''make install_sw'';
        dontStrip = true;
      };

      # Boost 1.89.0 for Windows. CRUX: for WIN32, FDB's CompileBoost.cmake does NOT build boost from
      # source — it does find_package(Boost CONFIG) and expects a PREBUILT boost with BoostConfig.cmake.
      # So we cross-build boost here with b2 (bootstrapped with the host gcc, then the clang-mingw
      # toolset for the target) and hand FDB the result via -DBOOST_ROOT. Same six components FDB links.
      boostWin = pkgs.stdenv.mkDerivation {
        pname = "boost-mingw";
        version = "1.89.0";
        src = pkgs.boost189.src; # boost_1_89_0.tar.bz2 — mkDerivation unpacks it
        nativeBuildInputs = [ pkgs.which ];
        dontStrip = true;
        # bootstrap.sh / build.sh shebang is /usr/bin/env sh; the sandbox has none.
        postPatch = ''
          patchShebangs . || true
          find . -name "*.sh" -exec sed -i "1s|/usr/bin/env sh|/bin/sh|" {} + || true
        '';
        buildPhase = ''
          runHook preBuild
          # b2 itself is a host tool; bootstrap it with the sandbox gcc.
          ./bootstrap.sh --with-toolset=gcc \
            --with-libraries=context,filesystem,iostreams,serialization,program_options,url
          # Declare the cross toolset: `using clang : mingw : <compiler> : <tool overrides> ;` makes a
          # b2 toolset named clang-mingw targeting Windows via the mingw clang++ wrapper.
          cat > user-config.jam <<EOF
using clang : mingw : ${winCXX} :
  <archiver>${llvmMingw}/bin/llvm-ar
  <ranlib>${llvmMingw}/bin/llvm-ranlib
  <rc>${winPrefix}-windres
  <cxxflags>-ffp-contract=off <cxxflags>-fno-fast-math ;
EOF
          ./b2 --user-config=user-config.jam \
            toolset=clang-mingw target-os=windows \
            address-model=64 architecture=x86 binary-format=pe abi=ms \
            threading=multi link=static runtime-link=shared variant=release \
            --layout=system \
            -s NO_BZIP2=1 -s NO_LZMA=1 -s NO_ZSTD=1 -s NO_ZLIB=1 --disable-icu \
            --with-context --with-filesystem --with-iostreams \
            --with-serialization --with-program_options --with-url \
            --prefix="$out" install
          runHook postBuild
        '';
        dontConfigure = true;
        dontInstall = true; # b2 ... install runs in buildPhase
      };

      # The Windows cross of a from-scratch 8.0 derivation. overrideAttrs keeps `base`'s source, postPatch
      # (fmt/msgpack/toml11 local-tarball rewrites + the docs gate), preConfigure and host codegen
      # tools (dotnet/python/git); swaps the compiler (toolchain file), the deps (prebuilt boost/zlib/
      # lz4 via -D, jemalloc off, msgpack boostless), the ninja targets and the install.
      mkFdbWindows =
        { base, pname, ninjaTargets, installCmds }:
        base.overrideAttrs (old: {
          inherit pname;
          buildInputs = [ ]; # no Linux openssl/lz4/zlib/jemalloc; Windows deps come in via -D below
          LLVM_MINGW = "${llvmMingw}";
          postPatch = ''
            patch -p1 --fuzz=0 < ${./packaging/windows/llvm-mingw.patch}
          '' + old.postPatch;
          cmakeFlags = [
            "-DCMAKE_TOOLCHAIN_FILE=${winToolchainFile}"
            "-DCMAKE_BUILD_TYPE=Release"
            "-DUSE_JEMALLOC=OFF" # jemalloc also auto-off on Windows in ConfigureCompiler, belt+braces
            "-DMSGPACK_USE_BOOST=OFF" # boostless msgpack — FDB only uses packer/sbuffer/unpack
            "-DWITH_ROCKSDB=OFF"
            "-DBUILD_TESTING=OFF"
            "-DWITH_SWIFT=OFF"
            "-DWITH_PYTHON_BINDING=OFF"
            "-DWITH_JAVA_BINDING=OFF"
            "-DWITH_GO_BINDING=OFF"
            "-DWITH_RUBY_BINDING=OFF"
            "-DWITH_DOCUMENTATION=OFF"
            "-DBOOST_ROOT=${boostWin}"
            "-DOPENSSL_ROOT_DIR=${opensslWin}"
            "-DOPENSSL_INCLUDE_DIR=${opensslWin}/include"
            "-DOPENSSL_CRYPTO_LIBRARY=${opensslWin}/lib/libcrypto.a"
            "-DOPENSSL_SSL_LIBRARY=${opensslWin}/lib/libssl.a"
            "-DZLIB_INCLUDE_DIR=${zlibWin}/include"
            "-DZLIB_LIBRARY=${zlibWin}/lib/libz.a"
            "-DLZ4_ROOT=${lz4Win}"
            "-DLZ4_INCLUDE_DIR=${lz4Win}/include"
            "-DLZ4_LIBRARY=${lz4Win}/lib/liblz4.a"
            "-Ddotnet_EXECUTABLE=${pkgs.dotnet-sdk_9}/bin/dotnet"
            "-Dbenchmark_ROOT=${pkgs.gbenchmark}"
          ];
          # fmt 11.1.4 calls bare malloc/free, and libc++ does not pull <cstdlib> in as libstdc++ does. In
          # cmakeFlagsArray because a cmakeFlags element is split at spaces.
          preConfigure = old.preConfigure + ''
            cmakeFlagsArray+=("-DCMAKE_CXX_FLAGS=-include cstdlib")
          '';
          ninjaFlags = ninjaTargets;
          installPhase = ''
            runHook preInstall
            ${installCmds}
            # The host's strip does not read PE files.
            find "$out" -name '*.exe' -o -name '*.dll' | xargs ${llvmMingw}/bin/llvm-strip --strip-debug
            runHook postInstall
          '';
          dontStrip = true;
          dontPatchELF = true;
        });

      # The client DLL, from the hidama-free source that .#libfdb_c builds from.
      libfdbcWindows = mkFdbWindows {
        base = fdb;
        pname = "foundationdb-vsekai-libfdb_c-windows";
        ninjaTargets = [ "fdb_c" ];
        installCmds = ''
          mkdir -p "$out/lib" "$out/include/foundationdb"
          cp lib/fdb_c.dll lib/libfdb_c.dll.a "$out/lib/"
          cp "$src/bindings/c/foundationdb/fdb_c.h" "$src/bindings/c/foundationdb/fdb_c_types.h" "$out/include/foundationdb/"
          cp bindings/c/foundationdb/fdb_c_options.g.h bindings/c/foundationdb/fdb_c_apiversion.g.h "$out/include/foundationdb/"
        '';
      };

      # Every Windows program from one compile of the tree, with the DLL that netphysd.exe and seed.exe load beside
      # them. flow_test.exe and drive_spin_proof.exe are for gates/windows-cross.sh.
      fdbWindows = mkFdbWindows {
        base = fdbTree;
        pname = "foundationdb-vsekai-windows";
        ninjaTargets = [ "fdbserver" "fdbcli" "netphysd" "seed" "flow_test" "drive_spin_proof" ];
        installCmds = ''
          mkdir -p "$out/bin" "$out/libexec"
          cp bin/fdbserver.exe bin/fdbcli.exe bin/netphysd.exe bin/seed.exe lib/fdb_c.dll "$out/bin/"
          cp bin/flow_test.exe bin/drive_spin_proof.exe "$out/libexec/"
        '';
      };

      # The one program and the DLL it needs, without the rest of .#fdb-windows.
      windowsProgram = name: files:
        pkgs.runCommand "foundationdb-vsekai-${name}-windows-8.0.1" { } ''
          mkdir -p "$out/bin"
          for file in ${toString files}; do cp "${fdbWindows}/bin/$file" "$out/bin/"; done
        '';
      fdbserverWindows = windowsProgram "fdbserver" [ "fdbserver.exe" ];
      netphysdWindows = windowsProgram "netphysd" [ "netphysd.exe" "fdb_c.dll" ];

      # clang-format pinned at 19, the major the tree is formatted with, under the name the prek hook calls, so
      # the dev shell's LLVM 21 clang-format (earlier on its PATH) never formats the tree.
      clangFormat19 = pkgs.writeShellScriptBin "clang-format-19" ''
        exec ${pkgs.llvmPackages_19.clang-tools}/bin/clang-format "$@"
      '';

      # ONNX to StableHLO 1.22.0, the front door for tensor work (guests/microcKernel/ACCELERATOR.md):
      # jaxonnxruntime turns an ONNX graph into a JAX function and the pinned jax 0.12.0.1 lowers it; onnxruntime
      # 1.27.1 is the reference its outputs must match. nixpkgs has no jaxonnxruntime, so it is pinned here at main
      # on 2026-11-07 (its last tag, v0.3.0, predates the jax this nixpkgs carries).
      jaxonnxruntime = pkgs.python3Packages.buildPythonPackage {
        pname = "jaxonnxruntime";
        version = "0.3.0-unstable-2026-11-07";
        pyproject = true;
        src = pkgs.fetchFromGitHub {
          owner = "google";
          repo = "jaxonnxruntime";
          rev = "631a949abeb6e11d82e4a020e1df1f7fd6302339";
          hash = "sha256-sKODe7FxQLS3J9jojRhgUl4ooWY5gMr/3yCVQFo1j/s=";
        };
        env.SETUPTOOLS_SCM_PRETEND_VERSION = "0.3.0";
        build-system = with pkgs.python3Packages; [
          setuptools
          setuptools-scm
        ];
        dependencies = with pkgs.python3Packages; [
          numpy
          jax
          jaxlib
          absl-py
          jaxtyping
          chex
          onnx
        ];
        pythonImportsCheck = [ "jaxonnxruntime.core.call_onnx" ];
      };
      onnxToStablehloPython = pkgs.python3.withPackages (ps: [
        jaxonnxruntime
        ps.onnxruntime
      ]);
      # nix run .#onnx-to-stablehlo -- <model.onnx> <out-prefix>   (or --self-test <dir>)
      onnxToStablehlo = pkgs.writeShellApplication {
        name = "onnx-to-stablehlo";
        text = ''
          JAX_PLATFORMS=cpu exec ${onnxToStablehloPython}/bin/python3 \
            ${./guests/microcKernel/frontend/onnx_to_stablehlo.py} "$@"
        '';
      };

      # The prek hooks of .pre-commit-config.yaml with their system tools; gates/clang-format.sh runs through it:
      #   nix develop .#format --command prek run --all-files
      formatShell = pkgs.mkShell {
        name = "fdb-format";
        packages = [
          pkgs.prek
          pkgs.git
          clangFormat19
        ];
      };

      # nix develop .#morton-lean — elan (Lean toolchain, pinned by layers/morton/lean/lean-toolchain) and
      # git for lake's dependency fetch. gates/morton-regen.sh runs the Morton Lean specs
      # through it to regenerate the committed C (morton2d_gen/scan_run_gen/row_gen) and fails on drift from
      # the spec. elan and lake download the toolchain and the mathlib/TrustLean closure at run time
      # into ~/.elan and .lake, so a warm run downloads nothing.
      mortonLeanShell = pkgs.mkShell {
        name = "morton-lean";
        packages = [
          pkgs.elan
          pkgs.git
        ];
      };

      # clang-tidy's gate (gates/clang-tidy.sh): configures the tree with clang 21 for a compile database
      # and runs clang-tidy 21 on the changed files. gRPC/protobuf and a JDK let configure generate the .pb.h
      # headers and the Java binding targets that the database refers to.
      tidyShell = (pkgs.mkShell.override { stdenv = pkgs.llvmPackages_21.stdenv; }) {
        name = "fdb-tidy";
        inputsFrom = [ fdb ];
        packages = [
          pkgs.llvmPackages_21.clang-tools
          pkgs.llvmPackages_21.lld
          pkgs.grpc
          pkgs.protobuf
          pkgs.abseil-cpp
          pkgs.jdk
        ];
        DOTNET_CLI_TELEMETRY_OPTOUT = "1";
        DOTNET_NOLOGO = "1";
        # gates/clang-tidy.sh points CompileBoost at it, so a run does not download Boost.
        BOOST_TARBALL = boostTar;
        # The OpenSSL and benchmark paths from fdbCmakeFlags; the rest of them would turn off targets the job
        # generates.
        FDB_DEPENDENCY_CMAKE_FLAGS = toString (
          builtins.filter (
            flag: pkgs.lib.hasPrefix "-DOPENSSL_" flag || pkgs.lib.hasPrefix "-Dbenchmark_ROOT=" flag
          ) fdbCmakeFlags
        );
      };

      # nix develop .#netphys-flow — iterate on packaging/netphys-flow, the standalone project another
      # repository builds against .#fdb-runtime. It configures the same way its gate does, with the include root,
      # the fz root and the two nixpkgs OpenSSL outputs already set, so `cmake`/`ninja` here reproduce the
      # .#netphysd-flow build without restating its flags.
      netphysFlowShell = pkgs.mkShell {
        name = "fdb-netphys-flow";
        inputsFrom = [ fdbRuntime ];
        NETPHYS_INCLUDE_ROOT = toString ./.;
        # The .#fdb-runtime the programs link, so CMAKE_PREFIX_PATH is a variable and not a store path
        # the dev has to look up.
        FDB_RUNTIME_PREFIX = fdbRuntime;
        NETPHYS_FZ_ROOT = "${contrib/fz}";
        NETPHYS_FLOW_OPENSSL_FLAGS = toString [
          "-DOPENSSL_ROOT_DIR=${pkgs.openssl.dev}"
          "-DOPENSSL_INCLUDE_DIR=${pkgs.openssl.dev}/include"
          "-DOPENSSL_CRYPTO_LIBRARY=${pkgs.lib.getLib pkgs.openssl}/lib/libcrypto.so"
          "-DOPENSSL_SSL_LIBRARY=${pkgs.lib.getLib pkgs.openssl}/lib/libssl.so"
        ];
        shellHook = ''
          # The flake's ./., a frozen source snapshot, is the right root for a build of the flake itself
          # and the wrong one for iterating: a dev in the checkout wants the files they are editing. Point
          # both roots at the checkout when the shell was started inside one.
          if [ -d packaging/netphys-flow ] && [ -d contrib/fz ]; then
            export NETPHYS_INCLUDE_ROOT="$PWD"
            export NETPHYS_FZ_ROOT="$PWD/contrib/fz"
          fi
          echo "NETPHYS_INCLUDE_ROOT=$NETPHYS_INCLUDE_ROOT"
          echo "NETPHYS_FZ_ROOT=$NETPHYS_FZ_ROOT"
          cat <<'FLOW'
          ── netphys-flow dev shell ─────────────────────────────────────────────────────
          The standalone netphysd: packaging/netphys-flow, configured the way another repo
          configures it — find_package(FdbRuntime), no fdbserver.

            cmake -G Ninja -B build-flow -S packaging/netphys-flow \
              -DCMAKE_PREFIX_PATH="$FDB_RUNTIME_PREFIX" $NETPHYS_FLOW_OPENSSL_FLAGS
            ninja -C build-flow

          $NETPHYS_INCLUDE_ROOT and $NETPHYS_FZ_ROOT are already exported, so a bare
          `cmake -B build-flow -S packaging/netphys-flow` finds both, and $FDB_RUNTIME_PREFIX
          names the .#fdb-runtime they link. For the ASan twin, point it at .#fdb-runtime-asan's
          store path instead: fdb::client then carries AddressSanitizer to these programs.
          ───────────────────────────────────────────────────────────────────────────────
          FLOW
        '';
      };

      # Fast incremental dev loop. Same toolchain and inputs as `fdb` (inputsFrom pulls in its
      # stdenv gcc-16, cmake/ninja/pkg-config/git/which/dotnet-sdk_9/python-with-jinja2, and
      # openssl/lz4/zlib/jemalloc with their NIX_CFLAGS_COMPILE), so a `ninja` build in the shell
      # sees the same -I/-L as the hermetic build — bare `ninja` otherwise fails on openssl/evp.h,
      # because the gcc-wrapper ignores /usr/include and only the shell's NIX_CFLAGS carries the -I.
      #
      # Split: this shell is for iteration; the determinism gate still uses `nix build .#fdbserver`
      # (hermetic, sandboxed, reproducible). Both share fdbCmakeFlags, so a dev binary is built with
      # identical flags (Release, no fast-math) and stays functionally equivalent.
      devShell = pkgs.mkShell {
        name = "fdb-dev";
        inputsFrom = [ fdb ];

        # The guest ELF toolchain (freestanding rv64imac): the unwrapped RISC-V clang + lld from LLVM 21,
        # matching the engine's build and the interactor-*-guest flakes. Unwrapped, not the nix stdenv
        # wrapper, because the wrapper chokes on guest flags such as -fzero-call-used-regs and would set a
        # CC/CXX hook that fights the gcc-16 the fdbserver build needs. Pinned by the flake's nixpkgs, so a
        # guest built here is hermetic and reproducible on the traveling drive rather than using a system clang.
        packages = [
          pkgs.llvmPackages_21.clang-unwrapped
          pkgs.llvmPackages_21.lld
          pkgs.llvmPackages_21.bintools-unwrapped
          pkgs.prek
          pkgs.sccache
          pkgs.mold
          clangFormat19
        ];

        # CMake reads these at configure time, so a `cmake -B build` in this shell compiles through
        # sccache: the objects of an untouched translation unit come from the cache instead of being
        # compiled again. The hermetic build does not see them, so its derivation and hashes are unchanged.
        CMAKE_C_COMPILER_LAUNCHER = "sccache";
        CMAKE_CXX_COMPILER_LAUNCHER = "sccache";
        # A Release build still emits -g1 compressed DWARF, which is most of the cost of compiling a
        # thousand-odd translation units and is not what a simulation run reads. The shell's configure
        # drops it; the hermetic build keeps it, because its CPack debuginfo rpm depends on it.
        FDB_CMAKE_FLAGS_NO_DEBUG = toString (
          builtins.filter (flag: !(builtins.stringLength flag > 0 && builtins.match ".*DEBUG.*" flag != null)) fdbCmakeFlags
        );
        # mold links fdbserver, the largest link in the tree, in a fraction of the time lld takes. It
        # ships as ld.mold, which is what -fuse-ld looks for, and the shell puts its directory on PATH.
        FDB_CMAKE_LINK_FLAGS = "-fuse-ld=mold -DCMAKE_SHARED_LINKER_FLAGS=-fuse-ld=mold";

        DOTNET_CLI_TELEMETRY_OPTOUT = "1";
        DOTNET_NOLOGO = "1";
        DOTNET_SKIP_FIRST_TIME_EXPERIENCE = "1";

        # The exact pins the hermetic build routes in via postPatch, as local store paths, so a dev
        # configure can be pointed at them for an offline/cache-free resolve (see `fdb-use-local-deps`
        # in the shellHook). Without it, cmake fetches the identical versions from the same URLs.
        BOOST_TARBALL = boostTar;
        FMT_TARBALL = fmtTar;
        MSGPACK_TARBALL = msgpackTar;
        TOML11_TARBALL = toml11Tar;

        # Same flags the derivation configures with, for the one-time `cmake` below.
        FDB_CMAKE_FLAGS = toString fdbCmakeFlags;

        shellHook = ''
          # Put the pinned guest toolchain ahead of any system clang/lld on PATH.
          export PATH=${pkgs.mold}/bin:${pkgs.llvmPackages_21.clang-unwrapped}/bin:${pkgs.llvmPackages_21.lld}/bin:${pkgs.llvmPackages_21.bintools-unwrapped}/bin:$PATH
          # The nix bintools wrapper exports WINDRES=RC=windres for the boost-windows cross build.
          # On the Linux fdbserver/libfdb_c path that makes Boost's b2 bootstrap emit a Windows PE
          # resource that cannot link into the Linux b2, failing the ninja loop below. fdbserver is a
          # pure gcc-16 build and needs neither, so clear them.
          unset WINDRES RC
          ${compilerCacheOfShell}
          cat <<'LOOP'
          ── datasource-foundationdb nix dev shell ─────────────────────────────────────
          Incremental fdbserver loop (recompiles only changed TUs; ~seconds, not ~40 min):

            1. Configure ONCE into a persistent, gitignored build/ dir (outside the nix store):
                 cmake -G Ninja -B build -S . $FDB_CMAKE_FLAGS
            2. Build (repeat after each edit):
                 ninja -C build fdbserver
               libfdb_c instead:  ninja -C build lib/libfdb_c.so

          build/ persists across shells, branches and rebases, so only touched TUs rebuild.

          netphysd and the proofs under fdbserver/netphys/tools are EXCLUDE_FROM_ALL targets of the
          same build/, so name them:  ninja -C build netphysd   |   ninja -C build resident_proof
          The STANDALONE netphysd (packaging/netphys-flow, against .#fdb-runtime) has its own shell:
          nix develop .#netphys-flow

          This checkout is the V-Sekai overlay: Apple's tree is fetched by the flake, so run
          `fdb-use-upstream` before step 1 to merge it in (existing files are never overwritten).

          Dep sources: step 1 fetches boost/fmt/msgpack/toml11 (the exact pinned versions) over
          the network. For an offline/store-backed configure, run `fdb-use-local-deps` FIRST — it
          rewrites the 4 cmake URLs to the $*_TARBALL store paths (same as the hermetic postPatch;
          it edits tracked cmake files — revert with `git checkout cmake/ CMakeLists.txt`).

          This shell is for fast iteration. The BUGGIFY determinism gate still runs the hermetic
          build:  nix build .#fdbserver   (same flags, sandboxed, reproducible).
          ──────────────────────────────────────────────────────────────────────────────
          LOOP

          fdb-use-upstream() {
            # This checkout carries only the V-Sekai overlay, so the directories the root
            # CMakeLists.txt adds -- flow, fdbrpc, fdbclient, fdbserver's core subsystems, tests --
            # are not in it and `cmake -S .` cannot configure. Merge the flake's combined tree
            # (Apple's pinned release with this checkout's files over it) into the checkout.
            # Existing files are never overwritten, so the overlay keeps its copies of the upstream
            # files the fork modifies. Re-run after switching branches: the merge follows the tree.
            local combined path
            combined=$(nix build --extra-experimental-features 'nix-command flakes' \
              --no-link --print-out-paths .#fdb-source) || return 1
            cp -rn "$combined/." . || return 1
            # The merged paths come from the store, so they arrive read-only and untracked. Make them
            # writable, and keep them out of git status without editing the tracked .gitignore. What
            # git reports is the whole set: a directory the overlay already carries partly (fdbserver,
            # .github) lists its untracked members individually.
            local exclude=.git/info/exclude path
            while IFS= read -r path; do
              chmod -R u+w "$path"
              grep -qxF "/$path" "$exclude" || echo "/$path" >> "$exclude"
            done < <(git status --porcelain | sed -n 's/^?? //p')
            echo "Merged Apple's tree into the checkout from $combined."
          }

          fdb-use-local-deps() {
            sed -i "s|https://archives.boost.io/release/1.89.0/source/boost_1_89_0.tar.bz2|file://$BOOST_TARBALL|" cmake/CompileBoost.cmake
            sed -i "s|https://github.com/fmtlib/fmt/archive/11.1.4.tar.gz|file://$FMT_TARBALL|" cmake/GetFmt.cmake
            sed -i "s|https://github.com/msgpack/msgpack-c/releases/download/cpp-3.3.0/msgpack-3.3.0.tar.gz|file://$MSGPACK_TARBALL|" cmake/GetMsgpack.cmake
            sed -i "s|https://github.com/ToruNiina/toml11/archive/v3.8.1.tar.gz|file://$TOML11_TARBALL|" cmake/FDBComponents.cmake
            echo "cmake dep URLs now point at the pinned store tarballs (reconfigure build/ to take effect)."
          }
        '';
      };

      # nix run .#gates — every check of this repository, on the desk; it has no hosted CI. It runs the checkout's
      # gates/, not a store copy: some gates evaluate this flake, enter its dev shells or fetch Lean's dependencies,
      # which a sandboxed `checks` derivation cannot. Nix itself comes from the caller's PATH.
      gatesProgram = pkgs.writers.writePython3Bin "gates" {
        flakeIgnore = [ "E501" ];
        makeWrapperArgs = [
          "--prefix"
          "PATH"
          ":"
          (pkgs.lib.makeBinPath [
            pkgs.bash
            pkgs.binutils
            pkgs.cachix
            pkgs.coreutils
            pkgs.file
            pkgs.findutils
            pkgs.git
            pkgs.gnugrep
            pkgs.gnused
            pkgs.gnutar
            pkgs.procps
            pkgs.python3
          ])
        ];
      } (builtins.readFile ./gates/run.py);

      # nix run .#desk -- list: the procedures of a desk as commands (desk/README.md). PATH has only programs of this
      # nixpkgs; the caller's is kept in DESK_CALLER_PATH for nix, sudo and the desk's own token programs.
      deskProgram = pkgs.runCommandLocal "desk" { nativeBuildInputs = [ pkgs.makeWrapper ]; } ''
        makeWrapper ${pkgs.python3}/bin/python3 "$out/bin/desk" \
          --run 'export DESK_CALLER_PATH="''${DESK_CALLER_PATH:-$PATH}"' \
          --set PATH ${pkgs.lib.makeBinPath (with pkgs; [
            bash bpftrace coreutils findutils git gnugrep gnused gnutar gzip poppler-utils prek procps sccache
            systemd valkey nixpkgs-editor.legacyPackages.${system}.flyctl
          ])} \
          --set DESK_COMPILER ${pkgs.stdenv.cc}/bin \
          --set DESK_HOOK_PATH ${pkgs.lib.makeBinPath (with pkgs; [ bash clangFormat19 coreutils git prek python311 uv ])} \
          --set SSL_CERT_FILE ${pkgs.cacert}/etc/ssl/certs/ca-bundle.crt \
          --set GIT_SSL_CAINFO ${pkgs.cacert}/etc/ssl/certs/ca-bundle.crt \
          --set PYTHONDONTWRITEBYTECODE 1 \
          --add-flags "-s ${./desk}/desk.py"
      '';
      # The Atelier editor and its Companion (./editor): a dev shell, the static editor and the
      # Companion as one package, a NixOS module that runs both as services, and the Companion install
      # checks. They build on nixpkgs-editor, for every system the editor supports; the rest of this flake
      # is x86_64-linux only. Node.js matches the version the editor is tested on; its README only promises
      # 22.12 or newer, so the shell stays ahead of that floor.
      editorLib = nixpkgs-editor.lib;
      editorSystems = [ "x86_64-linux" "aarch64-linux" "x86_64-darwin" "aarch64-darwin" ];
      forEditorSystems = f: editorLib.genAttrs editorSystems (
        editorSystem: f nixpkgs-editor.legacyPackages.${editorSystem}
      );
      # All of ./editor, minus what a build regenerates or a checkout carries: the web build writes
      # output/, npm writes node_modules/, and the QA scripts' scratch dirs are not inputs. The build
      # stages files by name (AUTHORS, LICENSES.md, the package notices), so a hand-picked list of
      # directories drops more than it keeps.
      editorSource = editorLib.cleanSourceWith {
        src = ./editor;
        filter = path: _type:
          let base = baseNameOf path;
          in !(editorLib.hasSuffix "/.git" path || editorLib.hasSuffix "/node_modules" path ||
               editorLib.hasSuffix "/output" path || editorLib.hasSuffix "/dist" path ||
               editorLib.hasSuffix "/tmp" path || base == "output" || base == "node_modules");
      };
      editorOutputs = {
        packages = forEditorSystems (editorPkgs: {
          atelier = editorPkgs.callPackage ./editor/nix/package.nix { source = editorSource; };
        });

        devShells = forEditorSystems (editorPkgs: {
          atelier = editorPkgs.mkShell {
            packages = [
              editorPkgs.nodejs_24
              editorPkgs.git
              # FoundationDB's pair for Python: black formats, flake8 judges.
              editorPkgs.python3
              editorPkgs.python3Packages.black
              editorPkgs.python3Packages.flake8
            ];

            # The banner goes to stderr: `nix develop --command cmd` captures stdout, and a greeting there
            # would end up inside the command's own output.
            shellHook = ''
              if [ -z "''${CI:-}" ]; then
                {
                  echo "Atelier dev shell: $(node --version), npm $(npm --version)"
                  echo "Run these in editor/:"
                  echo "  npm ci            install dependencies"
                  echo "  npm run dev       editor at localhost:5848/editor"
                  echo "  npm run test:public, npm run build:web, npm run packages:audit"
                  echo "The Playwright QA scripts drive Chrome through its channel, so"
                  echo "they need a Chrome installed on the host; nixpkgs Chromium is"
                  echo "not in the paths Playwright probes."
                } >&2
              fi
            '';
          };
        });

        nixosModules.atelier = import ./editor/nix/module.nix;

        # Sealed, offline end-to-end coverage for the Companion install/restart flow. It runs the
        # exhaustive feature-by-feature suite (GOLD/control/invariant/fuzz) against the real
        # companion/install.mjs in throwaway HOMEs, serving the ZIP and the Node runtime over loopback so
        # nothing leaves the sandbox. PowerShell is on PATH so the Windows base-directory expression is
        # executed for real, not just asserted as text.
        checks = forEditorSystems (editorPkgs: {
          companion-linux = editorPkgs.buildNpmPackage {
            pname = "atelier-companion-e2e";
            version = "0.1.0";
            src = editorSource;
            npmDepsHash = "sha256-4DMLFPhPg60904QdVtFNvKWh/3BBeHHEJ9G14HUrW7A=";
            nodejs = editorPkgs.nodejs_24;
            dontNpmBuild = true;
            nativeBuildInputs = [
              editorPkgs.powershell
              editorPkgs.unzip
              editorPkgs.gnutar
              editorPkgs.curl
              editorPkgs.coreutils
            ];
            doCheck = true;
            checkPhase = ''
              runHook preCheck
              export HOME="$TMPDIR"
              node --test tests/companion/install-flow.test.mjs
              runHook postCheck
            '';
            installPhase = ''
              runHook preInstall
              touch "$out"
              runHook postInstall
            '';
          };
        });

        # Genuine-Windows check through Nix: runs companion/install.mjs under a real Windows node.exe (via
        # Wine) to confirm the installer resolves its release root under %LOCALAPPDATA% on win32 — the
        # location the editor's command must match. The command's PowerShell itself is executed in the
        # sealed `companion-linux` check under pwsh.
        #   nix run .#companion-windows-test
        apps = editorLib.recursiveUpdate
          (forEditorSystems (editorPkgs: {
            # Builds the web editor from this checkout and deploys it to anime-atelier.fly.dev. The image
            # (editor/deploy/Dockerfile.web) only serves the prebuilt output/web, so the bundle is built
            # here first and flyctl ships it on Fly's remote builder. Nothing runs this on a push: it is
            # the desk's deploy, run by hand after `nix run .#gates -- editor` passes.
            #   GH_TOKEN=<a token that reads the library-v1 release> nix run .#atelier-deploy
            atelier-deploy = {
              type = "app";
              meta.description = "Build the Atelier web editor and the documents and deploy them to anime-atelier.fly.dev";
              program = "${editorPkgs.writeShellApplication {
                name = "atelier-deploy";
                runtimeInputs = [ editorPkgs.nodejs_24 editorPkgs.git editorPkgs.flyctl ];
                text = ''
                  cd "$(git rev-parse --show-toplevel)/editor"
                  if [ -n "$(git status --porcelain -- .)" ]; then
                    echo "not deploying: editor/ has uncommitted changes" >&2
                    exit 1
                  fi
                  if [ -z "''${GH_TOKEN:-''${GITHUB_TOKEN:-}}" ]; then
                    echo "not deploying: set GH_TOKEN to a token that reads the library-v1 release" >&2
                    exit 1
                  fi
                  # Fly credentials: a token in the environment wins. Without one, use this desk's
                  # deploy-only token for the app from the local Bao, when the desk has the helper.
                  if [ -z "''${FLY_API_TOKEN:-''${FLY_ACCESS_TOKEN:-}}" ] && command -v bao-fly-token >/dev/null; then
                    FLY_API_TOKEN=$(bao-fly-token --app anime-atelier)
                    export FLY_API_TOKEN
                  fi
                  # The Companion trusts only this origin, so it is baked into the build: it must be the
                  # host that users open.
                  export ANIME_ATELIER_EDITOR_ORIGIN=https://anime-atelier.fly.dev
                  npm ci
                  npm run build:web
                  # Bake the content library (the library-v1 release) into the image, so the static
                  # deploy serves /library/<sha> from disk with no bucket signer.
                  node scripts/bake-library.mjs
                  # The documents ship in this one deployment, beside the editor and under their own
                  # paths (style-guide/, commons/, documents/), so no deploy can leave either half out.
                  ${if editorPkgs.stdenv.hostPlatform.system == system then ''
                    for path in style-guide commons documents; do
                      if [ -e "output/web/$path" ]; then
                        echo "not deploying: the editor's build already has $path" >&2
                        exit 1
                      fi
                    done
                    cp -rL --no-preserve=mode ${documentationSite}/. output/web/
                  '' else ''
                    echo "not deploying: the documents are built on ${system}; deploy from there" >&2
                    exit 1
                  ''}
                  flyctl deploy --remote-only "$@"
                '';
              }}/bin/atelier-deploy";
            };
          }))
          {
            x86_64-linux.companion-windows-test = {
              type = "app";
              program = "${(import ./editor/nix/windows-test.nix {
                pkgs = nixpkgs-editor.legacyPackages.x86_64-linux;
                atelier = self.packages.x86_64-linux.atelier;
              }).runner}/bin/companion-windows-test";
            };
          };
      };
    in
    # No output name is in both, so this is a union: the editor adds packages.*.atelier, devShells.*.atelier,
    # nixosModules.atelier, checks.*.companion-linux, apps.*.atelier-deploy and
    # apps.x86_64-linux.companion-windows-test.
    pkgs.lib.recursiveUpdate editorOutputs {
      packages.${system} = {
        default = fdb;
        foundationdb = fdb;
        sccache-store = sccacheStore;
        libfdb_c = fdb;
        # The combined source tree the builds use: Apple's pinned tree with this repository's files
        # over it. Exposed so a checkout can lay the same tree into itself (see `fdb-use-upstream`).
        fdb-source = fdbSource;
        # Apple's tree alone, for the gate that lists what the overlay replaces in it.
        fdb-upstream-source = upstreamFdbSource;
        # Both come from the single combined build (bin/fdbserver + bin/fdbcli), so asking for the pair
        # compiles the shared tree once.
        fdb-tools = fdbToolsDrv;
        fdbserver = fdbToolsDrv;
        fdbcli = fdbToolsDrv;
        fdb-runtime = fdbRuntime;
        fdb-runtime-asan = fdbRuntimeAsan;
        fdb-runtime-probe = fdbRuntimeProbe;
        tidepool-fire = tidepoolFire;
        fdb-runtime-asan-probe = fdbRuntimeAsanProbe;
        store-tuple-fdbclient-match = storeTupleFdbclientMatch;
        fdbserver-lib = fdbServerLib;
        fdbserver-lib-probe = fdbServerLibProbe;
        netphysd-flow = netphysFlow;
        netphysd-flow-asan = netphysFlowAsan;
        netphysd-flow-sim = netphysFlowSim;
        # Plan I layer outputs (sketch; see the derivations in the let block).
        godot-engine-source = godotEngineSource;
        client-engine-windows = clientEngineWindows;
        client-engine-custom-windows = customEngineWindows;
        client-engine-custom-build = import ./desk/engine.nix { inherit pkgs; };
        client_motion_matching = clientMotionMatching;
        client_live_muscles = clientLiveMuscles;
        logic_language_tools = logicLanguageTools;
        blake3_known_answers = blake3KnownAnswers;
        logic_language_diagrams = logicLanguageDiagrams;
        khronos_interactivity_schema = khronosInteractivitySchema;
        json_schema_validator = jsonSchemaValidator;

        thorvg_tools = thorvgTools;
        documentation_sample = documentationSample;
        documentation_guide = documentationGuide;
        documentation_commons = documentationCommons;
        documentation_glossary = documentationGlossary;
        documentation_site = documentationSite;
        avbd-guest = avbdGuestDrv;
        libnetphys = libnetphysDrv;
        netphysd = netphysdDrv;
        atelierd = atelierdDrv;
        seed = seedDrv;
        netphys-wtclient = netphysWtclientDrv;
        netphys-loadclient = netphysLoadclientDrv;
        netphys-tools = netphysToolsDrv;
        spatial_fabric_tools = spatialFabricToolsDrv;
        netphys-gate = netphysGateDrv;
        jaxonnxruntime = jaxonnxruntime;
        onnx-to-stablehlo = onnxToStablehlo;

        # The Windows outputs (llvm-mingw). The toolchain and its cross deps are exposed too, so each can be
        # validated on its own. wine runs the programs in gates/windows-cross.sh.
        wine = pkgs.wineWow64Packages.minimal;
        llvm-mingw = llvmMingw;
        zlib-windows = zlibWin;
        lz4-windows = lz4Win;
        boost-windows = boostWin;
        openssl-windows = opensslWin;
        libfdb_c-windows = libfdbcWindows;
        fdb-windows = fdbWindows;
        fdbserver-windows = fdbserverWindows;
        netphysd-windows = netphysdWindows;
      };

      # The Nix closures ARE the layer seal (Plan I Stage 7/8). These assertions are the
      # machine-checked proof that the sidecar never links fdbserver internals.
      # TODO enable once the carve builds: each check fails the flake if the seal is broken.
      checks.${system} = {
        # The converter's self-test: small models against onnxruntime, then its controls, which must be refused.
        onnxToStablehlo = pkgs.runCommand "onnx-to-stablehlo-self-test" { } ''
          HOME=$TMPDIR ${onnxToStablehlo}/bin/onnx-to-stablehlo --self-test "$out"
        '';
        # `nix why-depends .#netphysd .#fdbserver` must be EMPTY: the sidecar shares no store path with
        # the fdbserver primitive.
        sealNetphysd = pkgs.runCommand "seal-netphysd" { } ''
          if ${pkgs.nix}/bin/nix --extra-experimental-features nix-command why-depends \
               ${netphysdDrv} ${fdbToolsDrv} 2>/dev/null | grep -q .; then
            echo "SEAL BROKEN: netphysd depends on fdbserver"; exit 1
          fi
          # The .#netphysd / .#libnetphys closures must exclude flow / fdbclient internals.
          if ${pkgs.nix}/bin/nix --extra-experimental-features nix-command path-info -r \
               ${netphysdDrv} ${libnetphysDrv} 2>/dev/null | grep -Eiq 'fdbserver'; then
            echo "SEAL BROKEN: fdbserver internals in the netphysd/libnetphys closure"; exit 1
          fi
          touch "$out"
        '';
      };

      apps.${system} = {
        # Puts the muscles' files where the client loads it from: run it in the repository.
        client_live_muscles_write = {
          type = "app";
          program = "${pkgs.writeShellApplication {
            name = "client_live_muscles_write";
            text = ''
              to="$(git rev-parse --show-toplevel)/client/live_muscles/built"
              mkdir -p "$to"
              cp -rL --no-preserve=mode ${clientLiveMuscles}/client/. "$to/"
              echo "written: $to"
            '';
          }}/bin/client_live_muscles_write";
        };
        gates = {
          type = "app";
          program = "${gatesProgram}/bin/gates";
          meta.description = "Run this repository's gates and print a table of the results";
        };
        desk = {
          type = "app";
          program = "${deskProgram}/bin/desk";
          meta.description = "Run a procedure of the desk: set a machine up, run gates, land a branch, publish";
        };
        client_motion_matching_write = {
          type = "app";
          program = "${pkgs.writeShellScript "client_motion_matching_write" ''
            to="$(${pkgs.git}/bin/git rev-parse --show-toplevel)/client/motion_matching/built"
            ${pkgs.coreutils}/bin/mkdir -p "$to"
            ${pkgs.coreutils}/bin/cp -r --no-preserve=mode,ownership ${clientMotionMatching}/client/. "$to/"
            echo "wrote $to"
          ''}";
          meta.description = "Put the motion matcher's libraries and clips where the client loads them from";
        };
      };

      devShells.${system} = {
        default = devShell;
        format = formatShell;
        tidy = tidyShell;
        morton-lean = mortonLeanShell;
        netphys-flow = netphysFlowShell;
        documentation = documentationShell;
      };

      # What `nix run .#gates -- --push` uploads: programs and libraries, never a source tree. The cache is public.
      # .#netphysd-flow-asan is not here: its debug information refers to our source in the store.
      lib.publishedOutputs = [
        "libfdb_c"
        "fdb-runtime"
        "fdb-runtime-asan"
        "fdbserver"
        "netphysd"
        "netphys-tools"
        "netphysd-flow"
        "netphysd-flow-sim"
        "seed"
        "netphys-wtclient"
        "netphys-loadclient"
        "avbd-guest"
        "tidepool-fire"
      ];

      # hidamaPaths as paths relative to the root, for gates/scripts/check_library_leaves_out_hidama.py.
      lib.hidamaPaths = map (path: pkgs.lib.path.removePrefix ./. path) hidamaPaths;
    };
}
