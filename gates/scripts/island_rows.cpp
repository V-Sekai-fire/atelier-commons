// island_rows.cpp -- the keys of the island authority's rows, written as the database's command line takes them,
// for a script that seeds or reads a real cluster. It is compiled by the script that uses it and by nothing else.
//
//   island_rows grant ZONE PLAYER      the commands that grant a player an island: `member` and `may_grab`
//   island_rows zone ZONE PLACE        the command that lists a zone for the island authority, at a place among its
//   ports island_rows party_seed SEED        the command that seeds the party island_rows controller ZONE GID    the
//   key of the row that says who controls a cube island_rows span ZONE              the key of the row of an island's
//   last committed span island_rows number TEXT [N]        the N-th eight bytes (from 0) of a value as the command line
//   printed it, as a
//                                      big-endian number
//
// SPDX-License-Identifier: Apache-2.0
#include "fdbserver/netphys/NetphysKeys.h"
#include "fdbserver/netphys/RelEngine.h"
#include "fdbserver/netphys/island_zones.h"

#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <string>

namespace {

std::string escaped(std::string const& p_bytes) {
	static const char digits[] = "0123456789abcdef";
	std::string text;
	for (unsigned char byte : p_bytes) {
		text += "\\x";
		text += digits[byte >> 4];
		text += digits[byte & 15];
	}
	return text;
}

} // namespace

int main(int p_count, char** p_arguments) {
	std::string what = p_count > 1 ? p_arguments[1] : "";
	if (what == "grant" && p_count == 4) {
		std::string zone = p_arguments[2];
		std::string player = p_arguments[3];
		for (std::string const& key : { netphys::releng::encodeTuple({ "edb", "member", player, zone }),
		                                netphys::releng::encodeTuple({ "edbr", "member", zone, player }),
		                                netphys::releng::encodeTuple({ "edb", "may_grab", player, "cube" }),
		                                netphys::releng::encodeTuple({ "edbr", "may_grab", "cube", player }) }) {
			std::printf("set %s \"\"\n", escaped(key).c_str());
		}
		return 0;
	}
	if (what == "controller" && p_count == 4) {
		std::string key = netphys::keys::authKey(4,
		                                         (uint32_t)std::strtoul(p_arguments[2], nullptr, 10),
		                                         (uint32_t)std::strtoul(p_arguments[3], nullptr, 10));
		std::printf("%s\n", escaped(key).c_str());
		return 0;
	}
	if (what == "span" && p_count == 3) {
		std::string key = netphys::keys::authKey(
		    netphys::keys::LEASE_STATE_TAG, (uint32_t)std::strtoul(p_arguments[2], nullptr, 10), 1);
		std::printf("%s\n", escaped(key).c_str());
		return 0;
	}
	if (what == "number" && (p_count == 3 || p_count == 4)) {
		std::string text = p_arguments[2];
		std::string bytes;
		for (size_t at = 0; at < text.size(); at++) {
			unsigned char byte = (unsigned char)text[at];
			if (text[at] == '\\' && at + 3 < text.size() && text[at + 1] == 'x') {
				byte = (unsigned char)std::strtoul(text.substr(at + 2, 2).c_str(), nullptr, 16);
				at += 3;
			}
			bytes += (char)byte;
		}
		size_t group = p_count == 4 ? std::strtoul(p_arguments[3], nullptr, 10) : 0;
		std::printf(
		    "%llu\n",
		    (unsigned long long)netphys::keys::parseU64(bytes.size() > group * 8 ? bytes.substr(group * 8, 8) : ""));
		return 0;
	}
	if (what == "zone" && p_count == 4) {
		std::string key = island_authority::zone_key((uint32_t)std::strtoul(p_arguments[2], nullptr, 10));
		std::string value = island_authority::zone_value((uint32_t)std::strtoul(p_arguments[3], nullptr, 10));
		std::printf("set %s \"%s\"\n", escaped(key).c_str(), escaped(value).c_str());
		return 0;
	}
	if (what == "elsewhere" && p_count == 5) {
		uint64_t owner = std::strtoull(p_arguments[3], nullptr, 10);
		std::string lease =
		    netphys::keys::authKey(netphys::keys::LEASE_TAG, (uint32_t)std::strtoul(p_arguments[2], nullptr, 10), 0);
		std::printf("set %s \"%s\"\n",
		            escaped(lease).c_str(),
		            escaped(netphys::keys::leaseValue(owner, 1, UINT64_MAX)).c_str());
		std::printf("set %s \"%s\"\n", escaped(netphys::keys::nodeKey(owner)).c_str(), escaped(p_arguments[4]).c_str());
		return 0;
	}
	if (what == "party_seed" && p_count == 3) {
		std::string value = netphys::keys::valueU64(std::strtoull(p_arguments[2], nullptr, 10));
		std::printf(
		    "set %s \"%s\"\n", escaped(netphys::releng::encodeTuple({ "party_seed" })).c_str(), escaped(value).c_str());
		return 0;
	}
	if (what == "guest" && p_count == 3) {
		std::string key = netphys::releng::encodeTuple({ "island_guest" });
		std::printf("set %s \"%s\"\n", escaped(key).c_str(), escaped(p_arguments[2]).c_str());
		return 0;
	}
	std::fprintf(stderr,
	             "usage: island_rows zone ZONE PLACE | party_seed SEED | guest SHA256 | grant ZONE PLAYER | controller "
	             "ZONE GID | "
	             "elsewhere ZONE OWNER ENDPOINT | span ZONE | number TEXT [N]\n");
	return 2;
}
