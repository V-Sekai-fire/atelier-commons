# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
# Builds avbd.windows.x86_64.dll beside this file: the solver from its Slang source, and the class the client sees.
# -Slangc   slangc 2026.21, the one editor/nix/avbd_core.nix uses
# -Compiler a clang++ or g++ for 64-bit Windows; llvm-mingw 20261215 was used. Visual Studio's own needs the Windows SDK
# -Engine   the engine's console program, which writes the header of its own interface
param([Parameter(Mandatory)][string]$Slangc, [Parameter(Mandatory)][string]$Compiler, [Parameter(Mandatory)][string]$Engine)
$ErrorActionPreference = 'Stop'
$work = Join-Path $PSScriptRoot 'build'
New-Item -ItemType Directory -Force $work | Out-Null
Copy-Item "$PSScriptRoot\..\..\..\editor\src\physics\core\*" $work -Force
Copy-Item "$PSScriptRoot\avbd_extension.cpp", "$PSScriptRoot\spring_chains.hpp" $work -Force
Push-Location $work
try {
    & $Slangc avbd.slang -target cpp -entry run -stage compute -line-directive-mode none -o avbd.cpp
    if ($LASTEXITCODE) { throw 'slangc failed' }
    & $Engine --headless --dump-gdextension-interface | Out-Null
    # No fused multiply-add, so that the bits are those of the page.
    $flags = '-std=c++20', '-O3', '-w', '-ffp-contract=off', '-fno-exceptions', '-fno-rtti', '-static', '-DSLANG_PLATFORM', '-DSLANG_PRELUDE_EXPORT=static'
    & $Compiler @flags -shared avbd_extension.cpp -o avbd.windows.x86_64.dll
    if ($LASTEXITCODE) { throw 'The class did not compile' }
    & $Compiler @flags replay.cpp -o avbd_core_replay.exe
    if ($LASTEXITCODE) { throw 'The replay did not compile' }
    Copy-Item avbd.windows.x86_64.dll $PSScriptRoot -Force
} finally { Pop-Location }
