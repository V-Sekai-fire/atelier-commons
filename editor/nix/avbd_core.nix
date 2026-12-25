# SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
# SPDX-License-Identifier: MIT
# The arithmetic of the solver (../src/physics/core), from its one Slang
# source: as WebAssembly for the page, in avbd_core.js; as C++ for a program of
# ours, in include/; as WGSL in single precision, for measuring a graphics
# card. The build plays one tape through the page's core and through that C++
# from two compilers, and stops unless every bit agrees.
{ lib, stdenv, shader-slang, emscripten, clang, nodejs }:
stdenv.mkDerivation {
  name = "avbd_core";
  src = lib.fileset.toSource {
    root = ../.;
    fileset = lib.fileset.unions [ ../src/physics ../tests/physics/core_tape.mjs ../tests/physics/hang_tape.mjs ];
  };
  nativeBuildInputs = [ shader-slang emscripten nodejs ];
  dontConfigure = true;
  hardeningDisable = [ "all" ];
  buildPhase = ''
    cp src/physics/core/* .
    slangc avbd.slang -target cpp -entry run -stage compute -line-directive-mode none -o avbd.cpp
    slangc avbd.slang -DREAL=float -target wgsl -entry run -stage compute -o avbd.wgsl

    export EM_CACHE=$TMPDIR/emscripten_cache
    cp -r ${emscripten}/share/emscripten/cache "$EM_CACHE"
    chmod -R u+w "$EM_CACHE"
    # _Float16 is in Slang's prelude and not in WebAssembly; the core has none.
    flags="-std=c++20 -w -ffp-contract=off -fno-exceptions -fno-rtti
      -DSLANG_PLATFORM -DSLANG_LINUX=1 -DSLANG_PRELUDE_EXPORT=static"
    em++ $flags -D_Float16=float -O3 -mllvm -inline-threshold=20000 entry.cpp --no-entry \
      -sSTANDALONE_WASM -sIMPORTED_MEMORY -sALLOW_MEMORY_GROWTH=1 -sFILESYSTEM=0 \
      -sSTACK_SIZE=65536 -sINITIAL_MEMORY=131072 -sEXPORTED_FUNCTIONS=_avbd_run,___heap_base -o avbd.wasm
    {
      sed -n '/^\/\//p' src/physics/avbd_core.js
      echo "export const core="
      echo "'$(base64 -w0 avbd.wasm)'"
    } > avbd_core.js
    cp avbd_core.js src/physics/avbd_core.js
  '';
  doCheck = true;
  checkPhase = ''
    g++ $flags -O3 replay.cpp -o gcc_O3
    g++ $flags -O0 replay.cpp -o gcc_O0
    g++ $flags -O3 -march=x86-64-v3 replay.cpp -o gcc_O3_wide
    ${clang}/bin/clang++ $flags -O3 -march=x86-64-v3 replay.cpp -o clang_O3_wide
    g++ $flags -O1 -g -fsanitize=address,undefined -fno-sanitize-recover=all replay.cpp -o gcc_sanitized
    g++ $flags -O3 -march=x86-64-v3 -ffp-contract=fast replay.cpp -o fused_multiply_add
    # Newton's step taken 1e-15 too long.
    sed 's|D\[o\]+=x;|D[o]+=x*real(1.000000000000001lf);|' avbd.slang > changed.slang
    ! cmp -s changed.slang avbd.slang
    slangc changed.slang -target cpp -entry run -stage compute -line-directive-mode none -o changed.cpp
    sed 's|"avbd.cpp"|"changed.cpp"|' entry.cpp > changed_entry.cpp
    sed 's|"entry.cpp"|"changed_entry.cpp"|' replay.cpp > changed_replay.cpp
    g++ $flags -O3 changed_replay.cpp -o changed_step
    node tests/physics/core_tape.mjs same ./gcc_O3 ./gcc_O0 ./gcc_O3_wide ./clang_O3_wide ./gcc_sanitized \
      different ./fused_multiply_add ./changed_step | tee checks.txt
  '';
  installPhase = ''
    install -Dm644 -t $out avbd_core.js avbd.wasm avbd.wgsl checks.txt
    install -Dm644 -t $out/include avbd.cpp entry.cpp
    install -Dm755 gcc_O3 $out/bin/avbd_core_replay
  '';
}
