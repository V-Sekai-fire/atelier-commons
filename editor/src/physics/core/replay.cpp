// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// Plays a tape of ../../../tests/physics/core_tape.mjs through the core as an
// ordinary program: the core's memory on standard input, and what the host
// writes into it before each step; the reals after every step on standard
// output. With a number as its argument it plays the tape that many times,
// writes nothing, and says how long a step took.
#include "entry.cpp"
#include <chrono>
#include <cstdio>
#include <cstdlib>
#include <vector>
#ifdef _WIN32
#include <fcntl.h>
#include <io.h>
#endif

static std::vector<double> read_reals(size_t count)
{
    std::vector<double> values(count);
    if (fread(values.data(), sizeof(double), count, stdin) != count)
        exit(2);
    return values;
}

int main(int argument_count, char** arguments)
{
#ifdef _WIN32
    _setmode(_fileno(stdin), _O_BINARY);
    _setmode(_fileno(stdout), _O_BINARY);
#endif
    const std::vector<double> head = read_reals(3);
    const std::vector<double> first = read_reals((size_t)head[0]);
    std::vector<int> integers_first((size_t)head[1]);
    if (fread(integers_first.data(), sizeof(int), integers_first.size(), stdin) != integers_first.size())
        exit(2);
    struct Writes
    {
        std::vector<double> places, values;
    };
    std::vector<Writes> steps((size_t)head[2]);
    for (Writes& step : steps)
    {
        const size_t count = (size_t)read_reals(1)[0];
        step.places = read_reals(count);
        step.values = read_reals(count);
    }

    const int rounds = argument_count > 1 ? atoi(arguments[1]) : 0;
    std::chrono::duration<double> spent{0};
    for (int round = 0; round < (rounds ? rounds : 1); round++)
    {
        std::vector<double> reals = first;
        std::vector<int> integers = integers_first;
        for (const Writes& step : steps)
        {
            for (size_t k = 0; k < step.places.size(); k++)
                reals[(size_t)step.places[k]] = step.values[k];
            const std::chrono::steady_clock::time_point start = std::chrono::steady_clock::now();
            avbd_run(integers.data(), (int)integers.size(), reals.data(), (int)reals.size());
            spent += std::chrono::steady_clock::now() - start;
            if (!rounds)
                fwrite(reals.data(), sizeof(double), reals.size(), stdout);
        }
    }
    if (rounds)
        printf("%.3f us a step\n", 1e6 * spent.count() / (rounds * steps.size()));
    return 0;
}
