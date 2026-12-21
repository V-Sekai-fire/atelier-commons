// scaling_differential.cpp -- the order of growth of halo-0 one-way messages, as a reproducible count rather
// than a wall-clock or bytes/s measurement (FLOW_LANES.md: the message count IS VisCheck.halo0's output delta
// across ticks). A seeded world of N entities is stepped; per viewer per tick we count two things against the
// real NetphysVisCheck.h oracle:
//   cold   = |halo0|                      -- the full view-frame fanout, the Theta(k) cold-start cost;
//   steady = |halo0(t) XOR halo0(t-1)|    -- the enter/leave delta, the Theta(Delta) dead-reckoned cost.
// Swept over N at FIXED density, both per-viewer counts are flat in N (the per-actor claim: an actor owning one
// zone pays for who it sees, not for the world's population). Two controls must fire in the same run, or the
// gate cannot see what it claims: the CROWDING control fixes the map so density climbs with N -- its per-viewer
// cost is super-linear and must diverge from flat, which is exactly why the model partitions into bounded-density
// zones; the QUIET control runs a motionless world -- it must emit zero steady messages, the formal content of
// "a dead-reckoned quiet pair costs zero" (VisCheck.lean `sees_fixpoint`). No AWS, no GB/s: `nix build` reproduces
// every integer below on any machine. The slope is the only floating value and is asserted with a wide tolerance.
#include "fdbserver/netphys/NetphysVisCheck.h"

#include <cmath>
#include <cstdint>
#include <cstdio>
#include <vector>

using namespace netphys::vischeck;

// core.json: a flat 2-D world (z = 0, the AOI model's plane) at a fixed areal density chosen so a viewer's
// halo-0 occupancy is a handful of peers, and the worst-case per-tick step is the velocity clamp.
static constexpr double DENSITY_PER_M2 = 1.0e-3; // ~8 peers in a 50 m disk
static constexpr int64_t V_MAX_UM = 500000; // 0.5 m/tick, core.json motion.v_max_um_per_tick
static constexpr int TICKS = 8;

// FNV-1a over the canonical N=64 world's per-tick halo0 sizes. Integer-only (no float enters the fold), so it
// is identical on every machine; a change to the vis-check oracle or the world-gen moves it. VisCheck.lean's
// scalingFold reproduces it from the spec (scalingFold_matches_C, native_decide).
static constexpr uint64_t SCALING_FOLD = 4314917571088352825ull;

static int g_fail = 0;
static void expectTrue(const char* p_what, bool p_ok) {
	std::printf("  %-56s %s\n", p_what, p_ok ? "OK" : "FAIL <<<");
	g_fail += p_ok ? 0 : 1;
}

// A 64-bit LCG (Knuth MMIX constants), the stream vischeck_differential and VisCheck.lean share, so the same
// world can be reproduced from the spec side. One instance per configuration keeps each N independent of the
// sweep order.
struct SeededStream {
	uint64_t state;
	explicit SeededStream(uint64_t p_seed) : state(p_seed) {}
	uint64_t next() {
		state = state * 6364136223846793005ull + 1442695040888963407ull;
		return state >> 16;
	}
	int64_t inRange(int64_t p_range) { return (int64_t)(next() % (uint64_t)p_range); }
};

// One mover: integer micrometre position in the z = 0 plane and an integer per-tick velocity, reflected off the
// region edges so the population and density are conserved across ticks.
struct Entity {
	int64_t x, y;
	int64_t velocityX, velocityY;
};

static int64_t reflect(int64_t p_pos, int64_t& p_vel, int64_t p_side) {
	if (p_pos < 0) {
		p_vel = -p_vel;
		return -p_pos;
	}
	if (p_pos >= p_side) {
		p_vel = -p_vel;
		return 2 * p_side - p_pos - 1;
	}
	return p_pos;
}

// Whether `p_id` is in a viewer's previous-tick seen list -- the hysteresis input. The lists are a handful of
// ids, so a linear scan is the whole cost; membership is order-independent, so the count never depends on it.
static bool wasSeen(const std::vector<uint32_t>& p_prev, uint32_t p_id) {
	for (uint32_t id : p_prev) {
		if (id == p_id) {
			return true;
		}
	}
	return false;
}

// The symmetric-difference size |a XOR b| of two seen lists: the enter + leave events between two ticks.
static uint64_t deltaSize(const std::vector<uint32_t>& p_a, const std::vector<uint32_t>& p_b) {
	uint64_t shared = 0;
	for (uint32_t id : p_a) {
		if (wasSeen(p_b, id)) {
			shared++;
		}
	}
	return (uint64_t)p_a.size() + (uint64_t)p_b.size() - 2 * shared;
}

struct RunResult {
	double coldPerViewer; // mean |halo0| at tick 0 (everyone unseen-last): the Theta(k) fanout
	double steadyPerViewer; // mean enter/leave events per viewer per tick after tick 0: the Theta(Delta) cost
	uint64_t steadyTotal; // raw event sum, so the quiet control can assert it is exactly zero
	uint64_t fold; // FNV-1a over the per-tick halo0 sizes, the cross-language reconciliation anchor
};

// Step an N-entity world for TICKS ticks over a square `p_sideUm` on a side, and count the two message costs
// against NetphysVisCheck.h. A uniform grid of KEEP-sized cells bounds the neighbour scan to the 3x3 block that
// covers the keep ball, so the membership is identical to a flat scan at a fraction of the work. Motion off
// when `p_move` is false (the quiet control).
static RunResult runWorld(int p_n, int64_t p_sideUm, bool p_move, uint64_t p_seed) {
	SeededStream stream(p_seed);
	std::vector<Entity> world((size_t)p_n);
	for (int entity = 0; entity < p_n; entity++) {
		int64_t velocityX = p_move ? stream.inRange(2 * V_MAX_UM + 1) - V_MAX_UM : 0;
		int64_t velocityY = p_move ? stream.inRange(2 * V_MAX_UM + 1) - V_MAX_UM : 0;
		world[(size_t)entity] = Entity{ stream.inRange(p_sideUm), stream.inRange(p_sideUm), velocityX, velocityY };
	}

	int64_t cell = HALO0_KEEP_UM;
	int64_t gridWidth = p_sideUm / cell + 1;

	std::vector<std::vector<uint32_t>> seenPrev((size_t)p_n);
	RunResult result{ 0.0, 0.0, 0, 14695981039346656037ull };
	uint64_t coldSum = 0;
	uint64_t steadySum = 0;

	for (int tick = 0; tick < TICKS; tick++) {
		if (tick > 0) {
			for (int entity = 0; entity < p_n; entity++) {
				Entity& mover = world[(size_t)entity];
				mover.x = reflect(mover.x + mover.velocityX, mover.velocityX, p_sideUm);
				mover.y = reflect(mover.y + mover.velocityY, mover.velocityY, p_sideUm);
			}
		}

		std::vector<std::vector<uint32_t>> buckets((size_t)(gridWidth * gridWidth));
		for (int entity = 0; entity < p_n; entity++) {
			int64_t cellX = world[(size_t)entity].x / cell;
			int64_t cellY = world[(size_t)entity].y / cell;
			buckets[(size_t)(cellY * gridWidth + cellX)].push_back((uint32_t)entity);
		}

		for (int viewer = 0; viewer < p_n; viewer++) {
			Point viewerPoint{ world[(size_t)viewer].x, world[(size_t)viewer].y, 0 };
			int64_t viewerCellX = world[(size_t)viewer].x / cell;
			int64_t viewerCellY = world[(size_t)viewer].y / cell;
			std::vector<uint32_t> seen;
			for (int64_t neighborY = viewerCellY - 1; neighborY <= viewerCellY + 1; neighborY++) {
				if (neighborY < 0 || neighborY >= gridWidth) {
					continue;
				}
				for (int64_t neighborX = viewerCellX - 1; neighborX <= viewerCellX + 1; neighborX++) {
					if (neighborX < 0 || neighborX >= gridWidth) {
						continue;
					}
					for (uint32_t candidate : buckets[(size_t)(neighborY * gridWidth + neighborX)]) {
						if ((int)candidate == viewer) {
							continue;
						}
						Point point{ world[(size_t)candidate].x, world[(size_t)candidate].y, 0 };
						Peer peer{ candidate, point, 0, wasSeen(seenPrev[(size_t)viewer], candidate) };
						if (sees(viewerPoint, peer, 0)) {
							seen.push_back(candidate);
						}
					}
				}
			}

			if (tick == 0) {
				coldSum += seen.size();
			} else {
				steadySum += deltaSize(seen, seenPrev[(size_t)viewer]);
			}
			result.fold = (result.fold ^ (seen.size() & 0xff)) * 1099511628211ull;
			seenPrev[(size_t)viewer] = seen;
		}
	}

	result.coldPerViewer = (double)coldSum / (double)p_n;
	result.steadyPerViewer = (double)steadySum / ((double)p_n * (double)(TICKS - 1));
	result.steadyTotal = steadySum;
	return result;
}

// Least-squares slope of log(y) against log(N): the fitted exponent of the order of growth. ~0 is flat (cost
// independent of population), ~1 is linear (cost tracks population).
static double logLogSlope(const std::vector<int>& p_ns, const std::vector<double>& p_ys) {
	double count = (double)p_ns.size();
	double sumX = 0, sumY = 0, sumXX = 0, sumXY = 0;
	for (size_t i = 0; i < p_ns.size(); i++) {
		double logX = std::log((double)p_ns[i]);
		double logY = std::log(p_ys[i]);
		sumX += logX;
		sumY += logY;
		sumXX += logX * logX;
		sumXY += logX * logY;
	}
	return (count * sumXY - sumX * sumY) / (count * sumXX - sumX * sumX);
}

static int64_t fixedDensitySide(int p_n) {
	return (int64_t)(std::sqrt((double)p_n / DENSITY_PER_M2) * 1e6 + 0.5);
}

int main() {
	std::printf("scaling_differential\n");
	std::vector<int> populations = { 256, 512, 1024, 2048, 4096 };

	// Model: fixed density. The side grows as sqrt(N), so halo-0 occupancy is constant and both costs should be
	// flat -- the per-actor claim. The dead-reckoning gap cold/steady is reported, not asserted to a magic value.
	std::vector<double> cold, steady;
	std::printf("  fixed density (per-viewer messages/tick):\n");
	std::printf("  %8s %10s %10s\n", "N", "cold", "steady");
	for (int population : populations) {
		RunResult run = runWorld(population, fixedDensitySide(population), true, 0x5ca11u ^ (uint64_t)population);
		cold.push_back(run.coldPerViewer);
		steady.push_back(run.steadyPerViewer);
		std::printf("  %8d %10.4f %10.4f\n", population, run.coldPerViewer, run.steadyPerViewer);
	}
	double coldSlope = logLogSlope(populations, cold);
	double steadySlope = logLogSlope(populations, steady);
	std::printf("  cold exponent  = %+.3f (want ~0)\n", coldSlope);
	std::printf("  steady exponent= %+.3f (want ~0)\n", steadySlope);
	expectTrue("cold cost is flat in N (Theta(k) per actor)", std::fabs(coldSlope) < 0.20);
	expectTrue("steady cost is flat in N (Theta(Delta) per actor)", std::fabs(steadySlope) < 0.25);
	double ratio = cold.back() / steady.back();
	std::printf("  dead-reckoning gap cold/steady at N=%d: %.1fx\n", populations.back(), ratio);
	expectTrue("steady is far below cold (dead reckoning pays off)", ratio > 4.0);

	// Control: crowding. The map is pinned at the smallest side, so density -- and the per-viewer visible set --
	// climbs with N. The cost must be super-linear and diverge from flat: this is why the model caps per-tile
	// density by zone partition. A gate whose crowding control stayed flat would be asserting nothing.
	std::vector<double> crowd;
	int64_t fixedSide = fixedDensitySide(populations.front());
	std::printf("  crowding control (fixed map, density climbs):\n");
	for (int population : populations) {
		RunResult run = runWorld(population, fixedSide, true, 0xc0ffeeu ^ (uint64_t)population);
		crowd.push_back(run.coldPerViewer);
		std::printf("  %8d %10.4f\n", population, run.coldPerViewer);
	}
	double crowdSlope = logLogSlope(populations, crowd);
	std::printf("  crowding exponent = %+.3f (must be ~1)\n", crowdSlope);
	expectTrue("planted: crowding diverges from flat (zones required)", crowdSlope > 0.60);

	// Control: quiet. A motionless world crosses no AOI boundary, so after tick 0 no enter/leave event fires and
	// the steady cost is exactly zero -- the kinetic certificate's fixpoint (VisCheck.lean sees_fixpoint). The
	// moving world above already showed a nonzero steady count, so this is a live metric, not a trivial zero.
	RunResult quiet = runWorld(1024, fixedDensitySide(1024), false, 0x91e7u ^ 1024u);
	std::printf("  quiet control: steady events over a motionless world = %llu\n",
	            (unsigned long long)quiet.steadyTotal);
	expectTrue("planted: a quiet world emits zero steady messages", quiet.steadyTotal == 0);

	// The cross-language anchor: a small world VisCheck.lean reproduces from the spec and pins by native_decide,
	// the way it pins the 4096-vector hash. The fold is integer-only, so the constant holds on every machine.
	RunResult canonical = runWorld(64, fixedDensitySide(64), true, 0x5ca11u ^ 64u);
	std::printf("  SCALING_FOLD=%llu (N=64, %d ticks)\n", (unsigned long long)canonical.fold, TICKS);
	expectTrue("canonical fold matches the pinned constant (VisCheck.lean scalingFold)",
	           canonical.fold == SCALING_FOLD);

	std::printf("RESULT: %s\n", g_fail == 0 ? "PASS" : "FAIL");
	return g_fail == 0 ? 0 : 1;
}
