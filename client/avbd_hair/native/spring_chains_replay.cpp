// SPDX-License-Identifier: MIT
// Copyright (c) 2026 K. S. Ernest (iFire) Lee
// Plays recorded bones through the client's own stepper, for ../../tools/check_springs.mjs: no engine needed.
//   spring_chains_replay IN OUT
// IN: how many 32-bit integers, 64-bit reals and frames there are, three 32-bit integers; those that
// spring_chains::read takes; then for each frame its seconds and, for every bone that carries, a turn and a place, all
// 64-bit reals. OUT: for every frame each joint's turn against the bone before it, 64-bit reals.
#include "spring_chains.hpp"
#include <cstdio>

int main(int count, char** arguments)
{
    FILE* in = count == 3 ? fopen(arguments[1], "rb") : nullptr;
    int sizes[3];
    if (!in || fread(sizes, sizeof(int), 3, in) != 3 || sizes[0] < 0 || sizes[1] < 0)
        return 1;
    std::vector<int> integers((size_t)sizes[0]);
    std::vector<double> reals((size_t)sizes[1]);
    if (fread(integers.data(), sizeof(int), integers.size(), in) != integers.size() || fread(reals.data(), sizeof(double), reals.size(), in) != reals.size())
        return 1;
    spring_chains::Chains chains = spring_chains::read(integers, reals);
    FILE* out = fopen(arguments[2], "wb");
    if (chains.joints.empty() || !out)
        return 2;
    std::vector<double> frame(1 + 7 * (size_t)chains.bones);
    std::vector<spring_chains::Pose> poses((size_t)chains.bones);
    for (int index = 0; index < sizes[2]; index++)
    {
        if (fread(frame.data(), sizeof(double), frame.size(), in) != frame.size())
            return 3;
        for (size_t bone = 0; bone < poses.size(); bone++)
        {
            const double* real = frame.data() + 1 + 7 * bone;
            poses[bone] = {{real[0], real[1], real[2], real[3]}, {real[4], real[5], real[6]}};
        }
        chains.frame(poses, frame[0]);
        for (size_t joint = 0; joint < chains.joints.size(); joint++)
        {
            const spring_chains::Turn turn = chains.shown(joint);
            fwrite(&turn, sizeof(double), 4, out);
        }
    }
    return fclose(out) ? 4 : 0;
}
