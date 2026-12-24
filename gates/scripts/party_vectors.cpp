// party_vectors.cpp -- writes and checks layers/vsekaiCommons/design/party_vectors.json against the party's schedule
// (fdbserver/islandauthority/party_schedule.h). It is compiled by the gate and by nothing else.
//
//   party_vectors write FILE                 writes the cases
//   party_vectors check FILE                 every case's `next` is what the function gives
//   party_vectors check FILE no_reflection   the same with the reflection left out: a planted control that must fail
//   party_vectors check FILE restarted       the same with every period taken as period 1: another that must fail
//
// SPDX-License-Identifier: Apache-2.0
#include "fdbserver/islandauthority/party_schedule.h"

#include <cinttypes>
#include <cstdio>
#include <cstring>
#include <string>

namespace {

struct Case {
	uint64_t seed;
	uint64_t period;
	party_schedule::Point previous;
	int64_t max_jump_m;
	int64_t radius_m;
	int64_t region_half_m;
	int64_t margin_m;
};

constexpr int64_t METRE = 1000000;

party_schedule::Point computed(Case const& p_case, const char* p_planted) {
	bool no_reflection = std::strcmp(p_planted, "no_reflection") == 0;
	bool restarted = std::strcmp(p_planted, "restarted") == 0;
	return party_schedule::next_point(p_case.seed,
	                                  restarted ? 1 : p_case.period,
	                                  p_case.previous,
	                                  p_case.max_jump_m * METRE,
	                                  no_reflection ? INT64_MAX / 4 : p_case.region_half_m * METRE,
	                                  no_reflection ? 0 : p_case.margin_m * METRE);
}

int write_cases(const char* p_path) {
	std::FILE* file = std::fopen(p_path, "wb");
	if (file == nullptr) {
		return 2;
	}
	std::fprintf(
	    file,
	    "{\n  \"_comment\": \"The party's seeded schedule (fdbserver/islandauthority/party_schedule.h). The point "
	    "is (x, z) on the ground plane in micrometres; lengths given in metres are whole metres. The draw of "
	    "period p is the p-th output of splitmix64 from the seed, p from 1; its low four bits choose one of "
	    "sixteen directions; the jump is max_jump * direction / 1000000, truncated toward zero; each axis is "
	    "then reflected into [-(region_half - margin), +(region_half - margin)]. The first sixteen cases walk "
	    "one seed from the origin, each from the point before. The rest start near an edge, so that the jump "
	    "is reflected. radius_m is announced with the point and does not move it. Written by "
	    "gates/scripts/party_vectors.cpp.\",\n");
	std::fprintf(
	    file,
	    "  \"direction_x\": [1000000, 923880, 707107, 382683, 0, -382683, -707107, -923880, -1000000, -923880, "
	    "-707107, -382683, 0, 382683, 707107, 923880],\n");
	std::fprintf(file,
	             "  \"direction_z\": [0, 382683, 707107, 923880, 1000000, 923880, 707107, 382683, 0, -382683, -707107, "
	             "-923880, -1000000, -923880, -707107, -382683],\n  \"cases\": [\n");
	Case cases[40];
	int count = 0;
	party_schedule::Point walk;
	for (uint64_t period = 1; period <= 16; period++) {
		cases[count] = Case{ 0x5eed0000c0ffee01ull, period, walk, 500, 50, 1000, 100 };
		walk = computed(cases[count], "");
		count++;
	}
	const int64_t edge = 880 * METRE;
	const party_schedule::Point corners[4] = { { edge, 0 }, { -edge, edge }, { 0, -edge }, { edge, edge } };
	for (int corner = 0; corner < 4; corner++) {
		for (uint64_t period = 1; period <= 4; period++) {
			cases[count++] =
			    Case{ 0x0123456789abcdefull + (uint64_t)corner, period * 7, corners[corner], 500, 50, 1000, 100 };
		}
	}
	cases[count++] = Case{ 0, 1, { 0, 0 }, 500, 50, 1000, 100 };
	cases[count++] = Case{ 0xffffffffffffffffull, 1920, { 123456789, -987654321 }, 250, 25, 600, 50 };
	for (int index = 0; index < count; index++) {
		party_schedule::Point next = computed(cases[index], "");
		std::fprintf(file,
		             "    {\"seed\": \"0x%016" PRIx64 "\", \"period\": %" PRIu64 ", \"previous\": [%" PRId64
		             ", %" PRId64 "], \"max_jump_m\": %" PRId64 ", \"radius_m\": %" PRId64
		             ", \"region_half_m\": %" PRId64 ", \"margin_m\": %" PRId64
		             ", \"direction\": %d, \"next\": [%" PRId64 ", %" PRId64 "]}%s\n",
		             cases[index].seed,
		             cases[index].period,
		             cases[index].previous.x,
		             cases[index].previous.z,
		             cases[index].max_jump_m,
		             cases[index].radius_m,
		             cases[index].region_half_m,
		             cases[index].margin_m,
		             (int)(party_schedule::draw(cases[index].seed, cases[index].period) & 15),
		             next.x,
		             next.z,
		             index + 1 < count ? "," : "");
	}
	std::fprintf(file, "  ]\n}\n");
	std::fclose(file);
	return 0;
}

int check_cases(const char* p_path, const char* p_planted) {
	std::FILE* file = std::fopen(p_path, "rb");
	if (file == nullptr) {
		return 2;
	}
	char line[2048];
	int checked = 0;
	int wrong = 0;
	int reflected = 0;
	while (std::fgets(line, sizeof line, file) != nullptr) {
		Case one{};
		party_schedule::Point next;
		int direction = 0;
		if (std::sscanf(line,
		                " {\"seed\": \"0x%" SCNx64 "\", \"period\": %" SCNu64 ", \"previous\": [%" SCNd64 ", %" SCNd64
		                "], \"max_jump_m\": %" SCNd64 ", \"radius_m\": %" SCNd64 ", \"region_half_m\": %" SCNd64
		                ", \"margin_m\": %" SCNd64 ", \"direction\": %d, \"next\": [%" SCNd64 ", %" SCNd64 "]",
		                &one.seed,
		                &one.period,
		                &one.previous.x,
		                &one.previous.z,
		                &one.max_jump_m,
		                &one.radius_m,
		                &one.region_half_m,
		                &one.margin_m,
		                &direction,
		                &next.x,
		                &next.z) != 11) {
			continue;
		}
		checked++;
		party_schedule::Point unreflected = computed(one, "no_reflection");
		reflected += unreflected == next ? 0 : 1;
		if (!(computed(one, p_planted) == next) ||
		    direction != (int)(party_schedule::draw(one.seed, one.period) & 15)) {
			wrong++;
		}
	}
	std::fclose(file);
	std::printf("party_vectors: %d cases, %d reflected at the edge, %d wrong\n", checked, reflected, wrong);
	return checked >= 16 && reflected >= 4 && wrong == 0 ? 0 : 1;
}

} // namespace

int main(int p_count, char** p_arguments) {
	if (p_count >= 3 && std::strcmp(p_arguments[1], "write") == 0) {
		return write_cases(p_arguments[2]);
	}
	if (p_count >= 3 && std::strcmp(p_arguments[1], "check") == 0) {
		return check_cases(p_arguments[2], p_count >= 4 ? p_arguments[3] : "");
	}
	std::fprintf(stderr, "usage: party_vectors write|check FILE [no_reflection|restarted]\n");
	return 2;
}
