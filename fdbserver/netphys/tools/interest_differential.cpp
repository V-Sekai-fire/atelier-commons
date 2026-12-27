// interest_differential.cpp -- netphysd's per-session interest (NetphysInterest.h) against the halo-0 oracle
// (NetphysVisCheck.h). Players walk a seeded world for many ticks. After each tick, what a session has been fed must be
// the oracle's set, with last tick's set as its hysteresis; and what a session holds of each cube in its halo must be
// that cube's newest state, also when the cube is at rest and the player is the one who walked up. Two planted tables
// must fail the same checks: one that feeds everyone everything, which is netphysd before this, and one that forgets
// to send a resting cube on entry. Offline: no socket, no netphysd.
#include "fdbserver/netphys/NetphysInterest.h"

#include <cstdint>
#include <cstdio>
#include <cstring>
#include <optional>
#include <functional>
#include <map>
#include <set>
#include <vector>

using namespace netphys;
using vischeck::Peer;
using vischeck::Point;

namespace {

int g_fail = 0;

void expect(const char* p_what, bool p_ok) {
	std::printf("  %-78s %s\n", p_what, p_ok ? "OK" : "FAIL <<<");
	g_fail += p_ok ? 0 : 1;
}

constexpr uint32_t ZONE = 7777;
constexpr uint32_t PLAYERS = 24;
constexpr uint32_t RESTING = 40; // cubes nobody holds, which never move
constexpr int TICKS = 400;
constexpr int64_t SIDE_UM = 160000000;
constexpr int64_t STEP_UM = 1500000;

struct Stream {
	uint64_t state;
	int64_t inRange(int64_t p_range) {
		state = state * 6364136223846793005ull + 1442695040888963407ull;
		return (int64_t)((state >> 16) % (uint64_t)p_range);
	}
};

struct Faults {
	uint64_t staleNear = 0; // a cube in halo 0 whose newest state the session was not sent
	uint64_t staleFar = 0; // one farther off whose state of the last eight steps it was not sent
	uint64_t missing = 0; // one it was never sent
};

using Decide =
    std::function<bool(InterestTable&, uint64_t, InterestTable::Cube, Point, bool, PlayerPlaces const&, uint64_t)>;

InterestTable::State stateOf(Point const& p_point) {
	InterestTable::State state{};
	std::memcpy(state.data(), &p_point, sizeof p_point);
	return state;
}

// Player p holds cube p, for p in 1..PLAYERS, on session 1000 + p; the cubes after those rest.
Faults walk(Decide const& p_decide, uint64_t& r_sent) {
	Stream stream{ 0x5eed };
	std::vector<Point> cubes(PLAYERS + RESTING);
	for (Point& cube : cubes) {
		cube = Point{ stream.inRange(SIDE_UM), 0, stream.inRange(SIDE_UM) };
	}
	InterestTable table;
	std::vector<std::set<uint32_t>> seenLast(PLAYERS + 1);
	std::vector<std::map<uint32_t, Point>> fed(PLAYERS + 1); // what each session was last sent of each cube
	std::vector<std::vector<Point>> were; // where the cubes were, by tick
	for (uint32_t player = 1; player <= PLAYERS; player++) {
		table.setPlayer(1000 + player, player);
	}
	Faults faults;
	r_sent = 0;
	for (int tick = 0; tick < TICKS; tick++) {
		PlayerPlaces places;
		for (uint32_t player = 1; player <= PLAYERS; player++) {
			Point& cube = cubes[player - 1];
			cube.x += stream.inRange(2 * STEP_UM + 1) - STEP_UM;
			cube.z += stream.inRange(2 * STEP_UM + 1) - STEP_UM;
			places[player] = { cube };
		}
		were.push_back(cubes);
		for (uint32_t player = 1; player <= PLAYERS; player++) {
			std::vector<Peer> peers;
			for (uint32_t gid = 1; gid <= cubes.size(); gid++) {
				Point const& cube = cubes[gid - 1];
				bool held = gid <= PLAYERS;
				peers.push_back(Peer{ gid, cube, 0, seenLast[player].contains(gid) });
				if (p_decide(table, 1000 + player, { ZONE, gid }, cube, held, places, tick)) {
					fed[player][gid] = cube;
					r_sent++;
				}
			}
			std::vector<uint32_t> oracle = vischeck::halo0(cubes[player - 1], 0, peers);
			std::set<uint32_t> wanted(oracle.begin(), oracle.end());
			for (uint32_t gid : wanted) {
				auto last = fed[player].find(gid);
				if (last == fed[player].end() || last->second.x != cubes[gid - 1].x ||
				    last->second.z != cubes[gid - 1].z) {
					faults.staleNear++;
				}
			}
			for (uint32_t gid = 1; gid <= cubes.size(); gid++) {
				auto last = fed[player].find(gid);
				if (last == fed[player].end()) {
					faults.missing++;
					continue;
				}
				bool recent = false;
				for (size_t ago = 0; ago < 8 && ago < were.size(); ago++) {
					Point const& was = were[were.size() - 1 - ago][gid - 1];
					recent = recent || (was.x == last->second.x && was.z == last->second.z);
				}
				faults.staleFar += recent ? 0 : 1;
			}
			seenLast[player] = wanted;
		}
	}
	return faults;
}

bool decide(InterestTable& r_table,
            uint64_t p_session,
            InterestTable::Cube p_cube,
            Point p_point,
            bool p_changed,
            PlayerPlaces const& p_places,
            uint64_t p_step) {
	return r_table.sends(p_session, p_cube, p_point, p_changed, p_places, stateOf(p_point), p_step).has_value();
}

Point metres(int64_t p_x) {
	return Point{ p_x * 1000000, 0, 0 };
}

} // namespace

int main() {
	std::printf("interest_differential: %u players, %u resting cubes, %d ticks\n", PLAYERS, RESTING, TICKS);
	uint64_t sent = 0;
	Faults real = walk(decide, sent);
	expect("every session holds the newest state of every cube in halo 0", real.staleNear == 0);
	expect("and of every other cube one of the last eight steps", real.staleFar == 0 && real.missing == 0);

	uint64_t sentToAll = 0;
	Faults everything = walk(
	    [](InterestTable&, uint64_t, InterestTable::Cube, Point, bool, PlayerPlaces const&, uint64_t) { return true; },
	    sentToAll);
	expect("a node that feeds everyone everything misses nothing", everything.staleNear + everything.staleFar == 0);
	expect("the rings save half of the sends", sent > 0 && 2 * sent < sentToAll);
	std::printf(
	    "  sends: %llu with the rings, %llu without\n", (unsigned long long)sent, (unsigned long long)sentToAll);

	uint64_t sentForgetful = 0;
	Faults forgetful = walk(
	    [](InterestTable& r_table,
	       uint64_t p_session,
	       InterestTable::Cube p_cube,
	       Point p_point,
	       bool p_changed,
	       PlayerPlaces const& p_places,
	       uint64_t p_step) {
		    return decide(r_table, p_session, p_cube, p_point, p_changed, p_places, p_step) && p_changed;
	    },
	    sentForgetful);
	expect("planted: a resting cube that is never sent is caught", forgetful.missing > 0);

	uint64_t sentNear = 0;
	Faults cutOff = walk(
	    [](InterestTable& r_table,
	       uint64_t p_session,
	       InterestTable::Cube p_cube,
	       Point p_point,
	       bool p_changed,
	       PlayerPlaces const& p_places,
	       uint64_t p_step) {
		    return r_table.sends(p_session, p_cube, p_point, p_changed, p_places, stateOf(p_point), p_step) == 0u;
	    },
	    sentNear);
	expect("planted: a table that ends at halo 0 is caught", cutOff.missing > 0 && cutOff.staleFar > 0);

	// The cases that a walk does not name.
	InterestTable table;
	InterestTable::Cube far{ ZONE, 9 };
	uint64_t step = 0;
	std::function<std::optional<uint32_t>(uint64_t, int64_t, bool, PlayerPlaces const&)> sends =
	    [&](uint64_t p_session, int64_t p_away, bool p_changed, PlayerPlaces const& p_places) {
		    return table.sends(p_session, far, metres(p_away), p_changed, p_places, stateOf(metres(p_away)), step);
	    };
	expect("a session with no player is sent every change", sends(1, 500, true, {}).has_value());
	expect("and a resting cube only once",
	       sends(2, 500, false, {}).has_value() && !sends(2, 500, false, {}).has_value());
	PlayerPlaces standing{ { 7, { metres(0) } } };
	table.setPlayer(3, 7);
	expect("a player who stands somewhere is sent a cube at 500 m", sends(3, 500, true, standing) == 2u);
	expect("near at 50 m", sends(3, 50, true, standing) == 0u);
	step = 1;
	expect("kept so to 52 m", sends(3, 52, true, standing) == 0u);
	step = 100;
	expect("at 53 m it is not", sends(3, 53, true, standing) == 1u);
	step = 200;
	expect("and not again at 51 m", sends(3, 51, true, standing) == 1u);
	int repeats = 0;
	for (int tick = 0; tick < 1024; tick++) {
		step++;
		repeats += sends(3, 51, false, standing).has_value() ? 1 : 0;
	}
	expect("a cube at rest is repeated a few times", repeats >= 6 && repeats <= 9);
	standing[7].push_back(metres(480));
	expect("a player who holds two cubes sees from both", sends(3, 500, true, standing) == 0u);
	std::map<uint64_t, int> live{ { 3, 0 } };
	table.keepOnly(live);
	expect("a closed session is forgotten", table.size() == 1);

	// With people on the tick, whoever stands nowhere is sent nothing, near or far.
	std::function<int(bool)> strangersSent = [&](bool p_placeNeeded) {
		InterestTable people(p_placeNeeded);
		people.setPlayer(2, 8);
		int sentToThem = 0;
		for (uint64_t session : { 1, 2 }) { // one that named nobody, and one whose player stands nowhere
			for (int64_t distance : { 0, 49, 900 }) {
				sentToThem +=
				    people.sends(session, { ZONE, (uint32_t)distance + 1 }, metres(distance), true, standing, {}, 1)
				            .has_value()
				        ? 1
				        : 0;
			}
		}
		return sentToThem;
	};
	expect("who stands nowhere is sent no cube", strangersSent(true) == 0);
	expect("planted: a table that sends them everything is caught", strangersSent(false) > 0);
	InterestTable people(true);
	people.setPlayer(4, 7);
	standing[7] = { metres(0) };
	expect("whoever comes to stand is sent a resting cube they did not have",
	       !people.sends(4, far, metres(10), false, {}, {}, 1).has_value() &&
	           people.sends(4, far, metres(10), false, standing, {}, 1).has_value());

	std::printf("RESULT: %s\n", g_fail == 0 ? "PASS" : "FAIL");
	return g_fail == 0 ? 0 : 1;
}
