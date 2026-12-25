// blake3_of.cpp -- prints the BLAKE3 digest of each file named, one a line in hex, or of its input when none is named.
// The gates that keep simulation results compile it for their keys (gates/scripts/simulation_store.sh).
//
// SPDX-License-Identifier: Apache-2.0
#include "contrib/blake3/blake3.h"

#include <cstdio>
#include <fstream>
#include <iostream>
#include <iterator>
#include <string>

int main(int p_count, char** p_arguments) {
	if (p_count == 1) {
		std::string bytes((std::istreambuf_iterator<char>(std::cin)), std::istreambuf_iterator<char>());
		std::printf("%s\n", blake3::hex(bytes.data(), bytes.size()).c_str());
		return 0;
	}
	for (int index = 1; index < p_count; index++) {
		std::ifstream file(p_arguments[index], std::ios::binary);
		if (!file) {
			std::fprintf(stderr, "blake3_of: cannot read %s\n", p_arguments[index]);
			return 1;
		}
		std::string bytes((std::istreambuf_iterator<char>(file)), std::istreambuf_iterator<char>());
		std::printf("%s\n", blake3::hex(bytes.data(), bytes.size()).c_str());
	}
	return 0;
}
