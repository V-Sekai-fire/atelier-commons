#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
# Compiles the solver with its runner as ./run, against the MuJoCo of the pixi environment here (pixi install).
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"
mujoco="$PWD/.pixi/envs/default/lib/python3.11/site-packages/mujoco"
g++ -std=c++17 -O3 -march=x86-64-v3 -ffp-contract=off -Wall -I"$mujoco/include" -I../../../contrib/blake3 ../native/muscle_body.cpp \
	../native/muscle_body_run.cpp -L"$mujoco" -l:libmujoco.so.3.4.0 -Wl,-rpath,"$mujoco" -o run
