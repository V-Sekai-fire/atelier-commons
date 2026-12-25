// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// The one door to the compiled core. avbd.cpp is what slangc makes of
// avbd.slang; GlobalParams_0 is its name for the two buffers of memory.slang.
#include "avbd.cpp"

extern "C" __attribute__((visibility("default"), used)) void avbd_run(int* integers, int integer_count, double* reals, int real_count)
{
    GlobalParams_0 buffers{};
    buffers.N_0.data = integers;
    buffers.N_0.count = (size_t)integer_count;
    buffers.D_0.data = reals;
    buffers.D_0.count = (size_t)real_count;
    ComputeVaryingInput one{};
    one.endGroupID = {1, 1, 1};
    run(&one, nullptr, &buffers);
}
