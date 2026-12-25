// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// The one door to the compiled core. avbd.cpp is what slangc makes of
// avbd.slang.
#include "avbd.cpp"

extern "C" __attribute__((visibility("default"), used)) void avbd_run(int* integers, int integer_count, double* reals, int real_count)
{
    struct Span
    {
        void* data;
        size_t count;
    } buffers[2] = {{integers, (size_t)integer_count}, {reals, (size_t)real_count}};
    ComputeVaryingInput one{};
    one.endGroupID = {1, 1, 1};
    run(&one, nullptr, buffers);
}
