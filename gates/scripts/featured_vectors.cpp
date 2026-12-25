// featured_vectors.cpp -- checks layers/vsekaiCommons/design/featured_vectors.json against the rule for what the
// party features (fdbserver/islandauthority/featuring.h). The file is the one copy: the client's test reads it too.
// This is compiled by the gate and by nothing else.
//
//   featured_vectors FILE           every period of every scenario features what the function selects
//   featured_vectors FILE RULE      the same with one rule taken away or replaced: a planted control that must fail.
//                                   RULE is no_kept_slot, no_sit_out, no_circle_limit, one_scale, likes_ignored or
//                                   limit_by_creator_name
//   featured_vectors FILE print NAME    what the function selects for the scenario NAME, as the file writes it
//
// SPDX-License-Identifier: Apache-2.0
#include "fdbserver/islandauthority/featuring.h"

#include <cinttypes>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <fstream>
#include <map>
#include <sstream>
#include <string>
#include <vector>

namespace {

// As much of JSON as the vectors use: objects, arrays, strings without escapes, and whole numbers.
struct Value {
	std::string text; // a string, or a number as it is written
	std::vector<Value> items;
	std::map<std::string, Value> members;
	Value const& at(const char* p_key) const {
		static const Value none;
		std::map<std::string, Value>::const_iterator found = members.find(p_key);
		return found == members.end() ? none : found->second;
	}
};

struct Reader {
	std::string const& text;
	size_t position = 0;
	void blanks() {
		while (position < text.size() && std::strchr(" \t\r\n,:", text[position]) != nullptr) {
			position++;
		}
	}
	Value read() {
		Value value;
		blanks();
		if (position >= text.size()) {
			return value;
		}
		char first = text[position];
		if (first == '{') {
			position++;
			for (blanks(); position < text.size() && text[position] != '}'; blanks()) {
				Value key = read();
				value.members[key.text] = read();
			}
			position++;
		} else if (first == '[') {
			position++;
			for (blanks(); position < text.size() && text[position] != ']'; blanks()) {
				value.items.push_back(read());
			}
			position++;
		} else if (first == '"') {
			size_t end = text.find('"', position + 1);
			value.text = text.substr(position + 1, end - position - 1);
			position = end + 1;
		} else {
			size_t end = position;
			while (end < text.size() && std::strchr(" \t\r\n,:]}", text[end]) == nullptr) {
				end++;
			}
			value.text = text.substr(position, end - position);
			position = end;
		}
		return value;
	}
};

} // namespace

int main(int p_count, char** p_arguments) {
	if (p_count < 2) {
		std::fprintf(stderr, "usage: featured_vectors FILE [RULE | print NAME]\n");
		return 2;
	}
	std::ifstream file(p_arguments[1], std::ios::binary);
	std::stringstream held;
	held << file.rdbuf();
	std::string text = held.str();
	if (text.empty()) {
		std::fprintf(stderr, "featured_vectors: %s is not there or is empty\n", p_arguments[1]);
		return 2;
	}
	int rules = featuring::ALL_RULES;
	std::string planted = p_count > 2 ? p_arguments[2] : "";
	std::string print = planted == "print" && p_count > 3 ? p_arguments[3] : "";
	if (planted == "no_kept_slot") {
		rules &= ~featuring::RESERVED_SLOT;
	} else if (planted == "no_sit_out") {
		rules &= ~featuring::SIT_OUT;
	} else if (planted == "no_circle_limit") {
		rules &= ~featuring::CIRCLE_LIMIT;
	} else if (planted == "one_scale") {
		rules &= ~featuring::BY_TIER;
	} else if (planted == "likes_ignored") {
		rules &= ~featuring::WEIGHT_BY_LIKES;
	} else if (planted == "limit_by_creator_name") {
		rules |= featuring::LIMIT_BY_CREATOR_NAME;
	} else if (!planted.empty() && planted != "print") {
		std::fprintf(stderr, "featured_vectors: no rule is called %s\n", planted.c_str());
		return 2;
	}

	Reader reader{ text };
	Value document = reader.read();
	int scenarios = 0;
	int periods = 0;
	int wrong = 0;
	for (Value const& scenario : document.at("scenarios").items) {
		scenarios++;
		uint64_t seed = std::strtoull(scenario.at("seed").text.c_str(), nullptr, 10);
		std::vector<featuring::Build> builds;
		for (Value const& build : scenario.at("builds").items) {
			builds.push_back(featuring::Build{ build.at("key").text,
			                                   build.at("circle").text,
			                                   build.at("creator_name").text.empty() ? build.at("circle").text
			                                                                         : build.at("creator_name").text,
			                                   std::strtoll(build.at("committed_period").text.c_str(), nullptr, 10) });
		}
		std::vector<featuring::Like> likes;
		for (Value const& like : scenario.at("likes").items) {
			likes.push_back(
			    featuring::Like{ like.at("build").text, std::strtoll(like.at("period").text.c_str(), nullptr, 10) });
		}
		std::vector<featuring::Featured> featured;
		bool printing = scenario.at("name").text == print;
		for (Value const& expected : scenario.at("periods").items) {
			int64_t period = std::strtoll(expected.at("period").text.c_str(), nullptr, 10);
			std::vector<std::string> selected = featuring::featured_in(seed, period, builds, likes, featured, rules);
			std::vector<std::string> said;
			for (Value const& key : expected.at("featured").items) {
				said.push_back(key.text);
			}
			periods++;
			if (printing) {
				std::printf("{\"period\": %" PRId64 ", \"featured\": [", period);
				for (size_t index = 0; index < selected.size(); index++) {
					std::printf("%s\"%s\"", index == 0 ? "" : ", ", selected[index].c_str());
				}
				std::printf("]}, ");
			} else if (selected != said) {
				wrong++;
				if (wrong <= 5) {
					std::printf("%s, period %" PRId64 ": the vectors feature %zu, the function %zu\n",
					            scenario.at("name").text.c_str(),
					            period,
					            said.size(),
					            selected.size());
				}
			}
			// Each period sees what the function featured before it, as the client's test does.
			for (std::string const& key : selected) {
				featured.push_back(featuring::Featured{ period, key });
			}
		}
	}
	if (!print.empty()) {
		std::printf("\n");
		return 0;
	}
	std::printf("featured_vectors%s%s: %d scenarios, %d periods, %d wrong\n",
	            planted.empty() ? "" : " ",
	            planted.c_str(),
	            scenarios,
	            periods,
	            wrong);
	return wrong == 0 && periods > 0 ? 0 : 1;
}
