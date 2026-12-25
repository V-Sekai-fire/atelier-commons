// vischeck_differential.cpp -- the halo-0 vis-check (NetphysVisCheck.h): named cases, then 4096 seeded
// vectors whose seen-sets hash to one constant, so a change to who-sees-whom is caught. The two controls
// that must fail in the same run are the ones PRD.md section 6 names: with hysteresis off the band peers
// flip, and with per-layer distance the under-layer peers vanish. A gate whose controls pass cannot see
// what it claims to check.
#include "fdbserver/netphys/NetphysVisCheck.h"

#include <cstdint>
#include <cstdio>
#include <vector>

using namespace netphys::vischeck;

// Computed by this tool over its own oracle (CORE.md -> What every player sees), and reconciled across
// languages: guests/microcKernel/lean/VisCheck.lean reproduces this seeded stream from the vis-check spec and
// pins vectorHash to this constant (VisCheck.vectorHash_matches_C, by native_decide), so a drift in who-sees-whom
// on either side breaks a build.
static constexpr uint64_t VISCHECK_VECTOR_HASH = 15741601225996403194ull;

static int g_fail = 0;
static void expectEq(const char* p_what, uint64_t p_got, uint64_t p_want) {
	bool ok = p_got == p_want;
	std::printf("  %-58s got=%llu want=%llu %s\n",
	            p_what,
	            (unsigned long long)p_got,
	            (unsigned long long)p_want,
	            ok ? "OK" : "FAIL <<<");
	g_fail += ok ? 0 : 1;
}

static Peer peerAt(double p_metres, uint32_t p_layer, bool p_seenLast) {
	int64_t um = (int64_t)(p_metres * 1e6 + 0.5);
	return Peer{ 1, Point{ um, 0, 0 }, p_layer, p_seenLast };
}

// The shared vector stream: a 64-bit LCG (Knuth MMIX constants), as proximity_differential uses.
static uint64_t g_state = 1;
static uint64_t next() {
	g_state = g_state * 6364136223846793005ull + 1442695040888963407ull;
	return g_state >> 16;
}
static int64_t spread(uint64_t p_range) {
	return (int64_t)(next() % p_range) - (int64_t)(p_range / 2);
}

struct VectorRun {
	uint64_t hash, seenPeers;
};
// 4096 vectors: a viewer at the origin on a random layer, one to five peers at offsets within +/-60 m on a
// random layer with a random seen-last bit. The hash folds each vector's seen-id list.
static VectorRun runVectors(bool p_hysteresis, bool p_crossLayers) {
	g_state = 1;
	uint64_t hash = 14695981039346656037ull; // FNV-1a 64
	uint64_t seenPeers = 0;
	Point viewer{ 0, 0, 0 };
	for (int vector = 0; vector < 4096; vector++) {
		uint32_t viewerLayer = (uint32_t)(next() % 4);
		std::vector<Peer> peers;
		uint64_t count = next() % 5 + 1;
		for (uint32_t peer = 1; peer <= count; peer++) {
			Point point{ spread(120000000), spread(120000000), spread(120000000) };
			uint32_t layer = (uint32_t)(next() % 4);
			bool seenLast = (next() % 2) == 1;
			peers.push_back(Peer{ peer, point, layer, seenLast });
		}
		std::vector<uint32_t> seen = halo0(viewer, viewerLayer, peers, p_hysteresis, p_crossLayers);
		seenPeers += seen.size();
		hash = (hash ^ (seen.size() & 0xff)) * 1099511628211ull;
		for (uint32_t id : seen) {
			for (int b = 0; b < 4; b++) {
				hash = (hash ^ ((id >> (8 * b)) & 0xff)) * 1099511628211ull;
			}
		}
	}
	return VectorRun{ hash, seenPeers };
}

// Distance over the whole of int64, against 128-bit arithmetic: pairs whose axes are each drawn near one another, near
// the opposite edge, or anywhere, so that many are inside the band and many wrap an int64.
using Within = bool (*)(Point const&, Point const&, int64_t);
static int64_t anywhere() {
	return (int64_t)((next() << 32) ^ next());
}
static uint64_t wrongPairs(Within p_within, uint64_t& r_near) {
	g_state = 1;
	uint64_t wrong = 0;
	r_near = 0;
	for (int pair = 0; pair < 400000; pair++) {
		int64_t one[3];
		int64_t other[3];
		__int128 squares = 0;
		uint64_t kind = next() % 4;
		for (int axis = 0; axis < 3; axis++) {
			one[axis] = kind == 3 ? INT64_MAX - (int64_t)(next() % 60000000) : anywhere();
			__int128 wanted = (__int128)one[axis] + spread(70000000);
			if (kind == 0) {
				wanted = anywhere();
			} else if (kind == 1) {
				wanted = -(__int128)one[axis] + spread(70000000);
			}
			other[axis] = wanted > INT64_MAX ? INT64_MAX : wanted < INT64_MIN ? INT64_MIN : (int64_t)wanted;
			__int128 apart = (__int128)one[axis] - other[axis];
			apart = apart < 0 ? -apart : apart;
			squares += apart > HALO0_KEEP_UM ? (__int128)HALO0_KEEP_UM * HALO0_KEEP_UM + 1 : apart * apart;
		}
		bool near = squares <= (__int128)HALO0_KEEP_UM * HALO0_KEEP_UM;
		r_near += near ? 1 : 0;
		bool got = p_within({ one[0], one[1], one[2] }, { other[0], other[1], other[2] }, HALO0_KEEP_UM);
		wrong += got == near ? 0 : 1;
	}
	return wrong;
}
// The control: the difference taken in int64, as it wraps.
static bool withinWrapped(Point const& p_a, Point const& p_b, int64_t p_limitUm) {
	int64_t const axes[3][2] = { { p_a.x, p_b.x }, { p_a.y, p_b.y }, { p_a.z, p_b.z } };
	int64_t squares = 0;
	for (int64_t const(&axis)[2] : axes) {
		int64_t apart = (int64_t)(axis[0] > axis[1] ? (uint64_t)axis[0] - (uint64_t)axis[1]
		                                            : (uint64_t)axis[1] - (uint64_t)axis[0]);
		if (apart > p_limitUm) {
			return false;
		}
		squares = (int64_t)((uint64_t)squares + (uint64_t)apart * (uint64_t)apart);
	}
	return squares <= p_limitUm * p_limitUm;
}

int main() {
	std::printf("vischeck_differential\n");
	Point o{ 0, 0, 0 };
	expectEq("49 m is seen", (uint64_t)sees(o, peerAt(49, 0, false), 0), 1);
	expectEq("50 m exactly is seen", (uint64_t)sees(o, peerAt(50, 0, false), 0), 1);
	expectEq("51 m unseen stays unseen", (uint64_t)sees(o, peerAt(51, 0, false), 0), 0);
	expectEq("51 m seen-last is kept (hysteresis)", (uint64_t)sees(o, peerAt(51, 0, true), 0), 1);
	expectEq("52 m exactly, seen-last, is kept", (uint64_t)sees(o, peerAt(52, 0, true), 0), 1);
	expectEq("53 m seen-last is dropped", (uint64_t)sees(o, peerAt(53, 0, true), 0), 0);
	expectEq("under-layer peer at 10 m is seen (cross-layer)", (uint64_t)sees(o, peerAt(10, 3, false), 0), 1);
	expectEq(
	    "control: per-layer hides the under-layer peer", (uint64_t)sees(o, peerAt(10, 3, false), 0, true, false), 0);

	VectorRun run = runVectors(true, true);
	std::printf("  vectors: %llu peers seen across 4096\n", (unsigned long long)run.seenPeers);
	expectEq("seeded vectors hash", run.hash, VISCHECK_VECTOR_HASH);
	expectEq("planted: hysteresis off changes the picks", runVectors(false, true).hash != run.hash, 1);
	expectEq("planted: per-layer distance changes the picks", runVectors(true, false).hash != run.hash, 1);

	uint64_t near = 0;
	expectEq("400000 pairs over all of int64 are as 128 bits say", wrongPairs(withinUm, near), 0);
	expectEq("and many of them are within the band", near > 10000, 1);
	expectEq("planted: a difference taken in int64 is caught", wrongPairs(withinWrapped, near) > 0, 1);

	std::printf("RESULT: %s\n", g_fail == 0 ? "PASS" : "FAIL");
	return g_fail == 0 ? 0 : 1;
}
