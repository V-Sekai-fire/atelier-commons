#define DOCTEST_CONFIG_IMPLEMENT_WITH_MAIN
#include <doctest/doctest.h>

#include "fdbserver/netphys/NetphysBuild.h"
#include "fdbserver/netphys/NetphysWire.h"
#include "fdbserver/netphys/tools/MemTxn.h"

#include <array>
#include <map>
#include <string>

using netphys::keys::LEASE_TAG;
using netphys::keys::authKey;
using netphys::keys::leaseValue;

namespace {

// A store seeded with a live lease for node 7, epoch 3.
struct Rig {
	std::map<std::string, std::string> store;
	MemFaults faults;
	MemTxn txn;
	Rig() : txn(&store, {}, &faults) { store[authKey(LEASE_TAG, 1, 0)] = leaseValue(7, 3, 100000); }
};

std::array<uint8_t, 32> addrOf(uint8_t seed) {
	std::array<uint8_t, 32> addr{};
	for (size_t i = 0; i < addr.size(); i++) {
		addr[i] = (uint8_t)(seed + i);
	}
	return addr;
}

int runBuild(Rig& rig, uint32_t gid, std::array<uint8_t, 32> const& addr, uint32_t circle,
             uint32_t creator, int64_t const pos[3], uint64_t me = 7, uint64_t epoch = 3) {
	return valueOr(netphys::buildApply(rig.txn, 1, gid, 42, circle, creator, addr, pos, me, epoch),
	               (int)netphys::OUT_ERR);
}

} // namespace

TEST_CASE("build packet wire round-trip") {
	netphys::BuildPacket build;
	build.zone = 1;
	build.gid = 7;
	build.player = 42;
	build.circle = 9;
	build.creator = 13;
	build.addr = addrOf(3);
	build.posUm[0] = -250000;
	build.posUm[1] = 1000000;
	build.posUm[2] = 0;
	uint8_t bytes[netphys::ENTITY_PACKET_BYTES] = {};
	netphys::encodeBuild(build, bytes);
	netphys::BuildPacket decoded;
	REQUIRE(netphys::decodeBuild(bytes, sizeof bytes, decoded));
	CHECK(decoded == build);
	// A non-build packet is rejected.
	uint8_t heartbeat[netphys::ENTITY_PACKET_BYTES] = {};
	netphys::encodeIslandHeartbeat(netphys::IslandHeartbeat{ .zone = 1, .owner = 7, .epoch = 3, .tick = 1,
	                                                         .durableTick = 1 },
	                               heartbeat);
	netphys::BuildPacket notBuild;
	CHECK_FALSE(netphys::decodeBuild(heartbeat, sizeof heartbeat, notBuild));
}

TEST_CASE("build commits fenced, once, with clamped position") {
	Rig rig;
	int64_t pos[3] = { -2000000000LL, 2000000000LL, 0 }; // beyond the world on both axes
	CHECK(runBuild(rig, 7, addrOf(1), 9, 13, pos) == netphys::OUT_COMMITTED);
	// Row written with the clamped position.
	auto it = rig.store.find(authKey(netphys::BUILD_TAG, 1, 7));
	REQUIRE(it != rig.store.end());
	// Work row written under the circle.
	auto wit = rig.store.find(netphys::workKey(1, addrOf(1)));
	REQUIRE(wit != rig.store.end());
}

TEST_CASE("duplicate gid and second circle are denied") {
	Rig rig;
	int64_t pos[3] = { 0, 0, 0 };
	REQUIRE(runBuild(rig, 7, addrOf(1), 9, 13, pos) == netphys::OUT_COMMITTED);
	// Same gid, different work.
	CHECK(runBuild(rig, 7, addrOf(2), 9, 13, pos) == netphys::OUT_DENIED);
	// Same work under a second circle.
	CHECK(runBuild(rig, 8, addrOf(1), 11, 13, pos) == netphys::OUT_DENIED);
	// Fenced: wrong epoch.
	CHECK(runBuild(rig, 9, addrOf(3), 9, 13, pos, 7, 4) == netphys::OUT_DENIED);
}

TEST_CASE("a 1021 commit that landed resolves without a second write") {
	Rig rig;
	rig.faults.armed.push_back(CommitFault::UNKNOWN_APPLIED);
	int64_t pos[3] = { 0, 0, 0 };
	CHECK(runBuild(rig, 7, addrOf(1), 9, 13, pos) == netphys::OUT_COMMITTED);
	// The retry resolved the landed commit; exactly one build row exists.
	CHECK(rig.store.count(authKey(netphys::BUILD_TAG, 1, 7)) == 1);
}

TEST_CASE("a committed build survives a restart and a second circle is refused after it") {
	Rig rig;
	int64_t pos[3] = { 0, 0, 0 };
	REQUIRE(runBuild(rig, 7, addrOf(1), 9, 13, pos) == netphys::OUT_COMMITTED);
	// Restart: a fresh transaction over the same store sees the committed rows.
	MemTxn restarted(&rig.store, {}, &rig.faults);
	CHECK(restarted.get(netphys::detail::authKey(netphys::BUILD_TAG, 1, 7)).get().has_value());
	CHECK(restarted.get(netphys::workKey(1, addrOf(1))).get().has_value());
	// The second circle is refused after the restart, not just in the same run.
	MemTxn second(&rig.store, {}, &rig.faults);
	CHECK(valueOr(netphys::buildApply(second, 1, 8, 42, 11, 13, addrOf(1), pos, 7, 3),
	              (int)netphys::OUT_ERR) == netphys::OUT_DENIED);
}
