# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
# The editor's solver as an engine extension, for Linux and Windows, from the C++ that .#avbd_core has compared with the
# page's WebAssembly. The files go into client/avbd_hair/native. avbd_core_replay.exe plays that comparison's tapes on
# Windows, whose compiler is another.
{ stdenv, fetchurl, avbdCore, llvmMingw }:
let
  # The engine's own C interface, as godot-cpp 4.5 carries it (MIT). Later engines keep every function of it.
  engineInterface = fetchurl {
    url = "https://raw.githubusercontent.com/godotengine/godot-cpp/e83fd0904c13356ed1d4c3d09f8bb9132bdc6b77/gdextension/gdextension_interface.h";
    hash = "sha256-pArE/KD1JpEL0OavxtpsFp9QgByE1OKcTOKJHK3HtVA=";
  };
in
stdenv.mkDerivation {
  name = "avbd_hair";
  src = ../avbd_hair/native;
  dontConfigure = true;
  hardeningDisable = [ "all" ];
  buildPhase = ''
    cp ${engineInterface} gdextension_interface.h
    cp ${avbdCore}/include/*.cpp ${../../editor/src/physics/core/replay.cpp} .
    for file in *-replay.cpp; do mv "$file" replay.cpp; done
    # No fused multiply-add, so that the bits are those of the page.
    flags="-std=c++20 -O3 -w -ffp-contract=off -fno-exceptions -fno-rtti -DSLANG_PLATFORM -DSLANG_PRELUDE_EXPORT=static"
    $CXX $flags -DSLANG_LINUX=1 -fPIC -shared -fvisibility=hidden -static-libstdc++ -static-libgcc avbd_extension.cpp -o avbd.linux.x86_64.so
    ${llvmMingw}/bin/x86_64-w64-mingw32-clang++ $flags -shared -static avbd_extension.cpp -o avbd.windows.x86_64.dll
    ${llvmMingw}/bin/x86_64-w64-mingw32-clang++ $flags -static replay.cpp -o avbd_core_replay.exe
  '';
  doCheck = true;
  checkPhase = ''
    nm -D --defined-only avbd.linux.x86_64.so | grep -w avbd_extension_begin
  '';
  installPhase = ''
    install -Dm644 -t $out avbd.gdextension avbd.linux.x86_64.so avbd.windows.x86_64.dll
    install -Dm755 -t $out/bin avbd_core_replay.exe
  '';
}
