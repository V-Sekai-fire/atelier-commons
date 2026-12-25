/*
 * netphysd_steps_differential.cpp
 *
 * This source file is part of the V-Sekai fork of FoundationDB.
 *
 * Copyright (c) 2026 K. S. Ernest (iFire) Lee
 *
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 *     http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

// netphysd_steps_differential -- netphysd's step gives what it gave at f734a880.
//
// netphysd_steps.h compiled against the headers of f734a880, where a step was still one call that did not return before
// its end, wrote netphysd_steps_f734a880.txt. The same run on this tree's headers must write the same lines, and with
// one push planted a millimetre elsewhere it must differ from that push's tick on.
//
//   netphysd_steps_differential <guest.elf> print            the lines
//   netphysd_steps_differential <guest.elf> <lines.txt>      the comparison
#include "fdbserver/netphys/tools/netphysd_steps.h"

#include <fstream>

namespace {

std::vector<std::string> lines_of(std::vector<netphysd_steps::Tick> const& p_ticks) {
	std::vector<std::string> lines;
	for (size_t index = 0; index < p_ticks.size(); index++) {
		lines.push_back(netphysd_steps::line_of(index + 1, p_ticks[index]));
	}
	return lines;
}

// The first tick whose lines differ, or 0.
size_t first_difference(std::vector<std::string> const& p_one, std::vector<std::string> const& p_other) {
	for (size_t index = 0; index < std::max(p_one.size(), p_other.size()); index++) {
		if (index >= p_one.size() || index >= p_other.size() || p_one[index] != p_other[index]) {
			return index + 1;
		}
	}
	return 0;
}

} // namespace

int main(int p_count, char** p_arguments) {
	if (p_count != 3) {
		std::printf("usage: netphysd_steps_differential <guest.elf> print|<lines.txt>\n");
		return 2;
	}
	std::ifstream file(p_arguments[1], std::ios::binary);
	std::vector<uint8_t> guest((std::istreambuf_iterator<char>(file)), std::istreambuf_iterator<char>());
	std::vector<std::string> lines = lines_of(netphysd_steps::run(guest));
	if (std::string(p_arguments[2]) == "print") {
		for (std::string const& line : lines) {
			std::printf("%s\n", line.c_str());
		}
		return lines.size() == netphysd_steps::TICKS ? 0 : 1;
	}
	std::ifstream recorded(p_arguments[2]);
	std::vector<std::string> live;
	for (std::string line; std::getline(recorded, line);) {
		live.push_back(line);
	}
	size_t differs = first_difference(live, lines);
	bool same = live.size() == netphysd_steps::TICKS && differs == 0;
	std::printf("%s  %zu ticks as they were at f734a880 (first difference at %zu)\n",
	            same ? "PASS" : "FAIL",
	            lines.size(),
	            differs);
	size_t changed = first_difference(live, lines_of(netphysd_steps::run(guest, true)));
	bool seen = changed == netphysd_steps::CHANGED_TICK;
	std::printf("%s  planted: a push one millimetre elsewhere is seen at its own tick (%zu)\n",
	            seen ? "PASS" : "FAIL",
	            changed);
	std::printf("netphysd_steps_differential: %s\n", same && seen ? "PASS" : "FAIL");
	return same && seen ? 0 : 1;
}
