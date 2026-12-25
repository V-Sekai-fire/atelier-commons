// party_vectors.cpp -- checks layers/vsekaiCommons/design/party_vectors.json against the party's schedule
// (fdbserver/islandauthority/party_schedule.h). The file is the one copy: the client's test reads it too, and a
// second program wrote it from the statement of the rule. This is compiled by the gate and by nothing else.
//
//   party_vectors FILE                 the splitmix64 outputs and every vector's point are what the function gives
//   party_vectors FILE no_reflection   the same with the reflection left out: a planted control that must fail
//   party_vectors FILE restarted       the same with every later period taken as period 1: another that must fail
//
// SPDX-License-Identifier: Apache-2.0
#include "fdbserver/islandauthority/party_schedule.h"

#include <cinttypes>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>

namespace {

// The value after the next `"key":` at or after r_from, as text up to the comma, bracket or brace that ends it,
// with quotes and blanks taken off. Empty when the key is not there. r_from moves past it.
std::string value_after(std::string const& p_text, const char* p_key, size_t& r_from) {
	std::string key = std::string("\"") + p_key + "\":";
	size_t at = p_text.find(key, r_from);
	if (at == std::string::npos) {
		return std::string();
	}
	at += key.size();
	std::string value;
	int depth = 0;
	for (; at < p_text.size(); at++) {
		char one = p_text[at];
		if (one == '[') {
			depth++;
			continue;
		}
		if (one == ']' && depth > 0) {
			depth--;
			value += ' ';
			continue;
		}
		if ((one == ',' && depth == 0) || one == '}' || one == ']') {
			break;
		}
		if (one == ',') {
			value += ' ';
		} else if (one != '"' && one != '\n' && one != '\r' && one != '\t') {
			value += one;
		}
	}
	r_from = at;
	return value;
}

} // namespace

int main(int p_count, char** p_arguments) {
	if (p_count < 2) {
		std::fprintf(stderr, "usage: party_vectors FILE [no_reflection|restarted]\n");
		return 2;
	}
	const char* planted = p_count >= 3 ? p_arguments[2] : "";
	bool no_reflection = std::strcmp(planted, "no_reflection") == 0;
	bool restarted = std::strcmp(planted, "restarted") == 0;
	std::FILE* file = std::fopen(p_arguments[1], "rb");
	if (file == nullptr) {
		return 2;
	}
	std::string text;
	char buffer[4096];
	size_t read = 0;
	while ((read = std::fread(buffer, 1, sizeof buffer, file)) > 0) {
		text.append(buffer, read);
	}
	std::fclose(file);

	int wrong = 0;
	// The generator's own outputs, before anything is made of them.
	size_t at = text.find("\"splitmix64\"");
	size_t vectors_at = text.find("\"vectors\"");
	int outputs = 0;
	if (at != std::string::npos && vectors_at != std::string::npos) {
		uint64_t seed = std::strtoull(value_after(text, "seed", at).c_str(), nullptr, 10);
		std::string listed = value_after(text, "outputs", at);
		const char* cursor = listed.c_str();
		for (uint64_t index = 0;; index++) {
			char* end = nullptr;
			uint64_t output = std::strtoull(cursor, &end, 10);
			if (end == cursor) {
				break;
			}
			cursor = end;
			outputs++;
			wrong += output == party_schedule::splitmix64(seed, index) ? 0 : 1;
		}
	}

	int checked = 0;
	int reflected = 0;
	for (at = vectors_at == std::string::npos ? text.size() : vectors_at;;) {
		std::string seed_text = value_after(text, "seed", at);
		if (seed_text.empty()) {
			break;
		}
		uint64_t seed = std::strtoull(seed_text.c_str(), nullptr, 10);
		uint64_t period = std::strtoull(value_after(text, "period", at).c_str(), nullptr, 10);
		party_schedule::Point previous;
		party_schedule::Point point;
		std::sscanf(value_after(text, "previous", at).c_str(), "%" SCNd64 " %" SCNd64, &previous.x, &previous.z);
		int64_t jump = std::strtoll(value_after(text, "jump_micrometres", at).c_str(), nullptr, 10);
		int64_t bound = std::strtoll(value_after(text, "bound_micrometres", at).c_str(), nullptr, 10);
		std::sscanf(value_after(text, "point", at).c_str(), "%" SCNd64 " %" SCNd64, &point.x, &point.z);
		bool marked = value_after(text, "reflected", at).find("true") != std::string::npos;
		checked++;
		reflected += marked ? 1 : 0;
		party_schedule::Point computed =
		    party_schedule::step(seed, restarted && period > 1 ? 1 : period, previous, jump, bound, !no_reflection);
		bool was_reflected = !(party_schedule::step(seed, period, previous, jump, bound, false) ==
		                       party_schedule::step(seed, period, previous, jump, bound, true));
		if (!(computed == point) || (period > 0 && was_reflected != marked)) {
			wrong++;
		}
	}
	std::printf("party_vectors: %d generator outputs, %d vectors, %d reflected at the bound, %d wrong\n",
	            outputs,
	            checked,
	            reflected,
	            wrong);
	return outputs >= 3 && checked >= 16 && reflected >= 4 && wrong == 0 ? 0 : 1;
}
