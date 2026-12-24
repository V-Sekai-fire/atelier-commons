/*
 * blake3_known_answers.cpp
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

// blake3_known_answers <test_vectors.json> -- contrib/blake3/blake3.h against the BLAKE3 reference repository's
// known answers for the hash mode.
//
// Each case of the file is an input length and the extended output for an input of the repeating bytes
// 0, 1, ..., 250. The first 32 bytes of that output are the digest. Every case is hashed three ways (one
// update, updates of uneven sizes, one byte at an update) and each must give the file's digest as raw bytes,
// as hex and as the 64-bit number of its first 8 bytes. The lengths on both sides of each chunk and tree
// boundary must be present, or the file is not the one this was written for.
//
// Planted control, in the same run: with one bit of one expected digest changed, exactly that case must
// stop matching. Prints PASS or FAIL as its last line; exits 0 only on PASS.
#include "contrib/blake3/blake3.h"

#include <cstdio>
#include <cstdlib>
#include <fstream>
#include <sstream>
#include <string>
#include <vector>

namespace {

struct KnownAnswer {
	size_t input_length = 0;
	uint8_t digest[32] = {};
};

int hex_value(char digit) {
	if (digit >= '0' && digit <= '9') {
		return digit - '0';
	}
	if (digit >= 'a' && digit <= 'f') {
		return digit - 'a' + 10;
	}
	return -1;
}

// Reads the `"input_len": N` and `"hash": "..."` members in file order. The file is flat enough that a
// case's hash is the first "hash" member after its length.
bool read_known_answers(const std::string& text, std::vector<KnownAnswer>& known_answers) {
	const std::string length_member = "\"input_len\":";
	const std::string hash_member = "\"hash\":";
	size_t position = 0;
	while ((position = text.find(length_member, position)) != std::string::npos) {
		position += length_member.size();
		KnownAnswer known_answer;
		known_answer.input_length = static_cast<size_t>(std::strtoull(text.c_str() + position, nullptr, 10));
		size_t hash_position = text.find(hash_member, position);
		if (hash_position == std::string::npos) {
			return false;
		}
		size_t open_quote = text.find('"', hash_position + hash_member.size());
		if (open_quote == std::string::npos || open_quote + 1 + 64 > text.size()) {
			return false;
		}
		for (int index = 0; index < 32; index++) {
			int high = hex_value(text[open_quote + 1 + 2 * index]);
			int low = hex_value(text[open_quote + 2 + 2 * index]);
			if (high < 0 || low < 0) {
				return false;
			}
			known_answer.digest[index] = static_cast<uint8_t>(high * 16 + low);
		}
		known_answers.push_back(known_answer);
		position = open_quote;
	}
	return !known_answers.empty();
}

std::string to_hex(const uint8_t digest[32]) {
	static const char digits[] = "0123456789abcdef";
	std::string text(64, '0');
	for (int index = 0; index < 32; index++) {
		text[2 * index] = digits[digest[index] >> 4];
		text[2 * index + 1] = digits[digest[index] & 15];
	}
	return text;
}

bool same_digest(const uint8_t left[32], const uint8_t right[32]) {
	for (int index = 0; index < 32; index++) {
		if (left[index] != right[index]) {
			return false;
		}
	}
	return true;
}

// True when the header gives this case's digest in every output form and however the input is cut.
bool case_holds(const KnownAnswer& known_answer) {
	std::vector<uint8_t> input(known_answer.input_length);
	for (size_t index = 0; index < input.size(); index++) {
		input[index] = static_cast<uint8_t>(index % 251);
	}
	uint64_t expected_number = 0;
	for (int index = 0; index < 8; index++) {
		expected_number |= static_cast<uint64_t>(known_answer.digest[index]) << (8 * index);
	}
	const std::string expected_hex = to_hex(known_answer.digest);

	uint8_t digest[32];
	blake3::digest(input.data(), input.size(), digest);
	if (!same_digest(digest, known_answer.digest)) {
		return false;
	}
	if (blake3::hex(input.data(), input.size()) != expected_hex) {
		return false;
	}
	if (blake3::digest_u64(input.data(), input.size()) != expected_number) {
		return false;
	}

	const size_t uneven_sizes[] = { 1, 63, 64, 65, 7, 1024, 1023, 1025, 3, 4096 };
	blake3::Ctx uneven;
	size_t offset = 0;
	size_t turn = 0;
	while (offset < input.size()) {
		size_t take = uneven_sizes[turn++ % (sizeof uneven_sizes / sizeof uneven_sizes[0])];
		if (take > input.size() - offset) {
			take = input.size() - offset;
		}
		uneven.update(input.data() + offset, take);
		offset += take;
	}
	uneven.digest(digest);
	if (!same_digest(digest, known_answer.digest) || uneven.hex() != expected_hex) {
		return false;
	}

	blake3::Ctx single_bytes;
	for (size_t index = 0; index < input.size(); index++) {
		single_bytes.update(input.data() + index, 1);
	}
	single_bytes.digest(digest);
	return same_digest(digest, known_answer.digest) && single_bytes.digest_u64() == expected_number;
}

int count_failed(const std::vector<KnownAnswer>& known_answers, bool print) {
	int failed = 0;
	for (const KnownAnswer& known_answer : known_answers) {
		bool holds = case_holds(known_answer);
		if (!holds) {
			failed++;
		}
		if (print) {
			std::printf("  [%s] input of %zu bytes -> %s\n",
			            holds ? "ok" : "FAIL",
			            known_answer.input_length,
			            to_hex(known_answer.digest).c_str());
		}
	}
	return failed;
}

} // namespace

int main(int argc, char** argv) {
	if (argc != 2) {
		std::fprintf(stderr, "usage: blake3_known_answers <test_vectors.json>\n");
		return 2;
	}
	std::ifstream file(argv[1], std::ios::binary);
	std::stringstream buffer;
	buffer << file.rdbuf();
	std::vector<KnownAnswer> known_answers;
	if (!file || !read_known_answers(buffer.str(), known_answers)) {
		std::printf("could not read known answers from %s\nFAIL\n", argv[1]);
		return 1;
	}

	bool pass = true;
	const size_t required_lengths[] = { 0, 1, 1023, 1024, 1025, 2048, 3072, 4096, 8192, 102400 };
	for (size_t required_length : required_lengths) {
		bool present = false;
		for (const KnownAnswer& known_answer : known_answers) {
			present = present || known_answer.input_length == required_length;
		}
		if (!present) {
			std::printf("  [FAIL] the file has no case of %zu bytes\n", required_length);
			pass = false;
		}
	}

	int failed = count_failed(known_answers, true);
	std::printf("%zu known answers, %d not given by the header\n", known_answers.size(), failed);
	pass = pass && failed == 0;

	// Control: one changed bit in one expected digest, at each of three places, is one case that fails.
	int controls_caught = 0;
	const size_t control_cases[] = { 0, known_answers.size() / 2, known_answers.size() - 1 };
	const int control_bits[] = { 0, 131, 255 };
	for (int control = 0; control < 3; control++) {
		std::vector<KnownAnswer> changed = known_answers;
		changed[control_cases[control]].digest[control_bits[control] / 8] ^=
		    static_cast<uint8_t>(1u << (control_bits[control] % 8));
		int changed_failed = count_failed(changed, false);
		bool caught = changed_failed == failed + 1;
		std::printf("  [%s] control: bit %d of the digest for %zu bytes changed -> %d not given\n",
		            caught ? "ok" : "FAIL",
		            control_bits[control],
		            changed[control_cases[control]].input_length,
		            changed_failed);
		controls_caught += caught ? 1 : 0;
	}
	pass = pass && controls_caught == 3;

	std::printf("%s\n", pass ? "PASS" : "FAIL");
	return pass ? 0 : 1;
}
