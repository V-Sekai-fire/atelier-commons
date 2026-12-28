// featured_vectors.cpp -- checks layers/vsekaiCommons/design/featured_vectors.json against the rule for where the party
// goes (fdbserver/islandauthority/featuring.h). The file is the one copy: the client's test reads it too. This is
// compiled by the gate and by nothing else.
//
//   featured_vectors FILE          every scenario's hostings are what the function gives, and the numbers agree
//   featured_vectors FILE FAULT    the same with one part of the rule taken away: a planted control that must fail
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

int64_t whole(Value const& p_value) {
	return std::strtoll(p_value.text.c_str(), nullptr, 10);
}

} // namespace

int main(int p_count, char** p_arguments) {
	if (p_count < 2) {
		std::fprintf(stderr, "usage: featured_vectors FILE [FAULT]\n");
		return 2;
	}
	std::ifstream file(p_arguments[1], std::ios::binary);
	std::stringstream held;
	held << file.rdbuf();
	std::string text = held.str();
	const std::map<std::string, featuring::Planted> faults = {
		{ "", featuring::Planted::none },
		{ "no_fading", featuring::Planted::no_fading },
		{ "no_saturation", featuring::Planted::no_saturation },
		{ "returns_in_full", featuring::Planted::returns_in_full },
		{ "circle_in_full", featuring::Planted::circle_in_full },
		{ "invited_in_full", featuring::Planted::invited_in_full },
		{ "no_lift", featuring::Planted::no_lift },
		{ "no_wear", featuring::Planted::no_wear },
		{ "circle_not_worn", featuring::Planted::circle_not_worn },
		{ "no_grace", featuring::Planted::no_grace },
	};
	std::map<std::string, featuring::Planted>::const_iterator planted = faults.find(p_count > 2 ? p_arguments[2] : "");
	if (text.empty() || planted == faults.end()) {
		std::fprintf(stderr, "featured_vectors: the file is empty or not there, or no fault has that name\n");
		return 2;
	}
	Reader reader{ text };
	Value document = reader.read();
	int wrong = 0;
	const std::map<std::string, int64_t> numbers = {
		{ "ONE", featuring::ONE },
		{ "ACTIVITY_HALF", featuring::ACTIVITY_HALF },
		{ "HEAT_HALF", featuring::HEAT_HALF },
		{ "INSIDER", featuring::INSIDER },
		{ "LIFT", featuring::LIFT },
		{ "KNOWN", featuring::KNOWN },
		{ "NEW_HALF", featuring::NEW_HALF },
		{ "WORN_HALF", featuring::WORN_HALF },
		{ "REST", featuring::REST },
		{ "HOLD", featuring::HOLD },
		{ "GRACE", featuring::GRACE },
		{ "GRACE_HALF", featuring::GRACE_HALF },
	};
	for (std::pair<const std::string, int64_t> const& number : numbers) {
		if (whole(document.at("numbers").at(number.first.c_str())) != number.second) {
			std::printf("the header's %s is not the file's\n", number.first.c_str());
			wrong++;
		}
	}
	wrong += document.at("numbers").members.size() == numbers.size() ? 0 : 1;
	int64_t periods = 0;
	for (Value const& scenario : document.at("scenarios").items) {
		std::vector<featuring::Build> builds;
		for (Value const& build : scenario.at("builds").items) {
			builds.push_back({ build.at("key").text, build.at("circle").text, whole(build.at("committed_period")) });
		}
		std::vector<featuring::Stay> stays;
		for (Value const& stay : scenario.at("stays").items) {
			stays.push_back({ stay.at("build").text,
			                  stay.at("person").text,
			                  stay.at("circle").text,
			                  whole(stay.at("period")),
			                  whole(stay.at("activity")),
			                  stay.at("invited").text == "true" });
		}
		uint64_t seed = std::strtoull(scenario.at("seed").text.c_str(), nullptr, 10);
		std::vector<featuring::Hosted> hosted;
		for (int64_t period = 0; period < whole(scenario.at("periods")); period++, periods++) {
			std::string key = featuring::place(seed, period, builds, stays, hosted, planted->second);
			if (!key.empty() && (hosted.empty() || hosted.back().build != key)) {
				hosted.push_back({ period, key });
			}
		}
		std::vector<Value> const& said = scenario.at("hosted").items;
		bool same = said.size() == hosted.size();
		for (size_t index = 0; same && index < said.size(); index++) {
			same = whole(said[index].at("period")) == hosted[index].period &&
			       said[index].at("build").text == hosted[index].build;
		}
		if (!same) {
			std::printf("%s: the cases have %zu hostings, the function %zu, and they differ\n",
			            scenario.at("name").text.c_str(),
			            said.size(),
			            hosted.size());
			wrong++;
		}
	}
	std::printf("featured_vectors %s: %" PRId64 " periods, %d wrong\n", planted->first.c_str(), periods, wrong);
	return wrong == 0 && periods > 0 ? 0 : 1;
}
