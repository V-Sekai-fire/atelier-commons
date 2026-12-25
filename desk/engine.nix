# engine.nix -- .#client-engine-custom-build, the Windows editor that the client runs on, built from its pinned
# commit. Its output is the folder that `desk release` publishes: the two programs, BUILD-INFO.txt and licences/.
# .#client-engine-custom-windows is the published build; this one is for making the next.
{ pkgs }:
let
  lib = pkgs.lib;
  repository = "https://github.com/V-Sekai-fire/godot-4-8-stable";
  commit = "2f0795f5b226e00af2a628bffcea62cbd31bbb42";
  time = "1798085558"; # the commit's
  engine = pkgs.fetchgit {
    url = "${repository}.git";
    rev = commit;
    hash = "sha256-JDwRR0cinAxjUpaIxkVCPS4iGluemcZycPZkPrUoPOM=";
  };
  # What the commit is made of, for the build note.
  parts = ''
    base    6b1d9928daae3867beddb1110a99468b4b09cf34  4.8-stable
    merged  2adfe24488252c7e37c4f0f13635bf46445cc25d  dev/speech (modules/speech)
    merged  7c4f4ab40c8ebdc9a8442706820baaf52bdb7b2e  dev/http3 (modules/http3, picoquic, picotls)
    copied  modules/lasso from V-Sekai-fire/entities-godot archived/lasso f7bf876a183ecd45e8c8869a7e26dd3892f2e140 (MIT)
    merged  fcd657dca191e8ea060d417efa9fa868381f88c8  dev/order-independent-transparency
    merged  381d8b7410b0648a713b8d9b6ba8e37f5c0552a1  dev/tapered-capsules'';

  # The toolchain of the other engine releases. The flake's own nixpkgs has another MinGW.
  toolchainCommit = "c555305170f8bdcc9d420912c04cdf3d6d61d08c";
  toolchain = import (builtins.fetchTarball {
    url = "https://github.com/NixOS/nixpkgs/archive/${toolchainCommit}.tar.gz";
    sha256 = "sha256-P2MPChVGraSc3Lt8RCUpTwu07reSinLxqmVV/rzq2io=";
  }) { system = "x86_64-linux"; };
  mingw = toolchain.pkgsCross.ucrt64; # picoquic calls _dupenv_s, which only the UCRT has
  flags = [
    "platform=windows"
    "arch=x86_64"
    "use_mingw=yes"
    "precision=double"
    "production=yes"
    "lto=none"
    "d3d12=no"
    "target=editor"
  ];
  name = "godot.windows.editor.double.x86_64";

  # Licences that the tree points to and does not hold.
  webrtcCommit = "6f44fa020ba55ffb2d4b132c76dab8d45bace1ca";
  webrtc = file: hash: pkgs.fetchurl {
    name = "webrtc-${file}.base64";
    url = "https://webrtc.googlesource.com/src/+/${webrtcCommit}/${file}?format=TEXT";
    inherit hash;
  };
  opusCommit = "22244de5a79bd1d6d623c32e72bf1954b56235be"; # v1.6.1
  opus = file: hash: pkgs.fetchurl {
    url = "https://raw.githubusercontent.com/xiph/opus/${opusCommit}/${file}";
    inherit hash;
  };
  picotlsCommit = "e446233b4100ebcdec60901c05bfb7f4cd369c5d";
  picotlsReadme = pkgs.fetchurl {
    url = "https://raw.githubusercontent.com/h2o/picotls/${picotlsCommit}/README.md";
    hash = "sha256-Ol9mxZkL1uWDNN1ktxHI3b246xP8GVcp+ALrg+MwdYQ=";
  };
  # A file of the engine's tree, and its name under licences/.
  fromTree = {
    "COPYRIGHT.txt" = "COPYRIGHT.txt";
    "LICENSE.txt" = "LICENSE.txt";
    "thirdparty/README.md" = "thirdparty-README.md";
    "modules/speech/LICENSE" = "speech-module/LICENSE";
    "modules/speech/AUTHORS.md" = "speech-module/AUTHORS.md";
    "modules/lasso/LICENSE" = "lasso-module/LICENSE";
    "thirdparty/rnnoise/COPYING" = "rnnoise/COPYING";
    "thirdparty/rnnoise/AUTHORS" = "rnnoise/AUTHORS";
    "thirdparty/libsamplerate/COPYING" = "libsamplerate/COPYING";
    "thirdparty/libsamplerate/AUTHORS" = "libsamplerate/AUTHORS";
    "thirdparty/AEC3/base/abseil/LICENSE" = "abseil/LICENSE";
    "thirdparty/AEC3/base/abseil/AUTHORS" = "abseil/AUTHORS";
    "thirdparty/AEC3/base/jsoncpp/LICENSE" = "jsoncpp/LICENSE";
    "thirdparty/AEC3/base/jsoncpp/AUTHORS" = "jsoncpp/AUTHORS";
    "thirdparty/AEC3/README.md" = "webrtc-aec3/README.md";
    "thirdparty/AEC3/audio_processing/utility/ooura_fft.cc" = "webrtc-aec3/ooura_fft.cc";
    "thirdparty/picoquic/LICENSE" = "picoquic/LICENSE";
    "thirdparty/picotls/include/picotls.h" = "picotls/picotls.h";
    "thirdparty/webtransportd/frame.h" = "webtransportd/frame.h";
    "thirdparty/witness-cpp/LICENSE" = "witness-cpp/LICENSE";
  };
  licences = pkgs.runCommand "client-engine-licences" { } ''
    mkdir -p "$out"/{webrtc-aec3,opus,picotls}
    ${lib.concatStrings (lib.mapAttrsToList (from: to: ''
      install -Dm644 "${engine}/${from}" "$out/${to}"
    '') fromTree)}
    base64 -d ${webrtc "LICENSE" "sha256-rG9XQ1fpWGqTOOmeUK8D8IQbl4Uw2n4e950s8zT3b0E="} > "$out/webrtc-aec3/LICENSE"
    base64 -d ${webrtc "PATENTS" "sha256-4uMznuporqO2caJLV30VcAQchTUSldXX8hIUagS3KQs="} > "$out/webrtc-aec3/PATENTS"
    base64 -d ${webrtc "AUTHORS" "sha256-R/6ZKAK7cYRVmF4UztbTtvGNbqt0xQAA1z3sYLUb69o="} > "$out/webrtc-aec3/AUTHORS"
    install -m644 ${opus "COPYING" "sha256-AeEWfVSgltEjz237vrGVhyeIRcZIHS1m1UVmmEYHlVE="} "$out/opus/COPYING"
    install -m644 ${opus "AUTHORS" "sha256-+f2EnmUiGc6Y4AgwM3CzUtN2Y9D/snuNxRStk8nHQ4s="} "$out/opus/AUTHORS"
    install -m644 ${picotlsReadme} "$out/picotls/README.md"
    cat > "$out/SOURCES.txt" <<'TEXT'
    Where each file here came from. Every file is an unaltered copy.

    webrtc-aec3/LICENSE, PATENTS, AUTHORS: https://webrtc.googlesource.com/src at ${webrtcCommit}.
      The engine's thirdparty/AEC3 points to these files without holding them, and does not say which
      WebRTC revision it was taken from, so these are the project's files at that later commit.
    opus/: https://github.com/xiph/opus at ${opusCommit} (v1.6.1), which thirdparty/opus_speech vendors.
    picotls/README.md: https://github.com/h2o/picotls at ${picotlsCommit}, the vendored commit.
      It has no licence file of its own; the notice is in picotls.h.
    Every other file: ${repository} at ${commit}:
    ${lib.concatStrings (lib.mapAttrsToList (from: to: "  ${to} is ${from}\n") fromTree)}
    TEXT
  '';
in
mingw.stdenv.mkDerivation {
  pname = "client-engine-custom-build";
  version = "4.8-${lib.substring 0 12 commit}";
  src = engine;
  passthru = { inherit commit licences repository; };
  nativeBuildInputs = [ toolchain.scons toolchain.python3 toolchain.pkg-config ];
  depsBuildBuild = [ toolchain.stdenv.cc ];
  buildInputs = [ mingw.windows.pthreads ];
  enableParallelBuilding = true;
  dontStrip = true;
  configurePhase = "find . -type f -exec touch -d @${time} {} +";
  buildPhase = ''
    runHook preBuild
    $CC --version | head -n 1 | tee "$TMPDIR/compiler"
    scons -j"$NIX_BUILD_CORES" ${lib.escapeShellArgs flags} \
      import_env_vars="$(env | grep -o '^NIX_[A-Za-z0-9_]*' | paste -sd, -)"
    runHook postBuild
  '';
  installPhase = ''
    runHook preInstall
    install -Dm755 bin/${name}*.console.exe "$out/${name}.console.exe"
    install -Dm755 "$(ls bin/${name}*.exe | grep -v console)" "$out/${name}.exe"
    cp -r ${licences} "$out/licences"
    {
      echo "Godot editor for Windows x86_64, double precision, Vulkan: 4.8-stable with the speech, HTTP/3"
      echo "(WebTransport) and lasso modules, order-independent transparency, and tapered capsules."
      echo
      echo "engine tree: ${commit}"
      echo "source: ${repository}"
      echo "scons flags: ${lib.concatStringsSep " " flags}"
      echo "compiler: $(cat "$TMPDIR/compiler")"
      echo "nixpkgs: ${toolchainCommit}"
      cat <<'TEXT'
    ${parts}
    TEXT
    } > "$out/BUILD-INFO.txt"
    runHook postInstall
  '';
}
