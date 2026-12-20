// visgate_differential.cpp -- the live visibility gate's judge (NetphysVisGate.h) checked offline. A known
// four-bot roster has a known halo-0 answer; feeding the judge the correct observed-sets must PASS, and each
// planted defect -- a missing required peer, a leaked far peer, a per-layer oracle, a jitter blowout, a
// connection shortfall, a slow welcome, a bandwidth blowout -- must FAIL in the same run. A gate whose planted
// defects pass cannot see what it claims to check (CORE.md -> What CUA and the gate do). This tool is offline:
// it never opens a socket or talks to netphysd; it validates the judgement the VIS_GATE role runs live.
#include "fdbserver/netphys/NetphysVisGate.h"

#include <cstdint>
#include <cstdio>
#include <vector>

using namespace netphys::visgate;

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

static Point metres(double p_x, double p_y, double p_z) {
	return Point{ (int64_t)(p_x * 1e6 + 0.5), (int64_t)(p_y * 1e6 + 0.5), (int64_t)(p_z * 1e6 + 0.5) };
}

// A healthy observation: connected, welcomed fast, low jitter, modest bandwidth, steady feed. The caller sets
// player, position, layer and the observed owners.
static BotObservation healthy(uint32_t p_player, Point p_point, uint32_t p_layer, std::vector<uint32_t> p_observed) {
	BotObservation bot;
	bot.player = p_player;
	bot.point = p_point;
	bot.layer = p_layer;
	bot.connected = true;
	bot.welcomeUs = 100000; // 0.1 s
	bot.observedOwners = p_observed;
	bot.latenessUsP99 = 20000; // 20 ms
	bot.latenessUsMax = 30000;
	bot.feedHzMean = 50.0;
	bot.bytesPerSecond = 50000.0; // 50 KB/s
	return bot;
}

// The roster and its known oracle. Positions on the x axis, in metres:
//   101 at 0, 102 at 10, 103 at 20 (on stratum 3, an under-layer peer), 104 far at 200.
// Halo 0 is enter 50 m / keep 52 m, world-space across layers, so:
//   101 sees {102,103}, 102 sees {101,103}, 103 sees {101,102}, 104 sees {} (everyone is past 52 m from it).
static std::vector<BotObservation> correctRoster() {
	std::vector<BotObservation> bots;
	bots.push_back(healthy(101, metres(0, 0, 0), 0, { 102, 103 }));
	bots.push_back(healthy(102, metres(10, 0, 0), 0, { 101, 103 }));
	bots.push_back(healthy(103, metres(20, 0, 0), 3, { 101, 102 }));
	bots.push_back(healthy(104, metres(200, 0, 0), 0, {}));
	return bots;
}

int main() {
	std::printf("visgate_differential\n");
	PassMarks marks;

	std::vector<BotObservation> correct = correctRoster();
	Verdict pass = judge(correct, marks);
	std::printf("  roster: %llu viewers, %llu exact, %llu misses, %llu extras\n",
	            (unsigned long long)pass.viewers,
	            (unsigned long long)pass.viewersExact,
	            (unsigned long long)pass.viewerMisses,
	            (unsigned long long)pass.viewerExtras);
	expectEq("correct observations: four viewers", pass.viewers, 4);
	expectEq("correct observations: all exact", pass.viewersExact, 4);
	expectEq("correct observations: the gate passes", (uint64_t)pass.pass(), 1);

	// Planted: a split brain. 101 fails to see 102, which the oracle requires.
	std::vector<BotObservation> miss = correctRoster();
	miss[0].observedOwners = { 103 };
	Verdict missVerdict = judge(miss, marks);
	expectEq("planted miss: a required peer is caught", (uint64_t)missVerdict.viewerMisses, 1);
	expectEq("planted miss: the gate fails", (uint64_t)missVerdict.pass(), 0);

	// Planted: a broadcast leak. 101 sees 104, which is 200 m away and must not be in halo 0.
	std::vector<BotObservation> extra = correctRoster();
	extra[0].observedOwners = { 102, 103, 104 };
	Verdict extraVerdict = judge(extra, marks);
	expectEq("planted leak: a far peer is caught", (uint64_t)extraVerdict.viewerExtras, 1);
	expectEq("planted leak: the gate fails", (uint64_t)extraVerdict.pass(), 0);

	// Planted: a per-layer oracle. With crossLayers off, the under-layer peer 103 drops from 101's and 102's
	// required sets, so their correct observed sets now carry an extra. The real check must see across layers.
	Verdict perLayer = judge(correct, marks, true, false);
	expectEq("planted per-layer: the under-layer peer turns into an extra", (uint64_t)(perLayer.viewerExtras > 0), 1);
	expectEq("planted per-layer: the gate fails", (uint64_t)perLayer.pass(), 0);

	// Planted: a jitter blowout. One bot's p99 is 150 ms, past the 100 ms mark.
	std::vector<BotObservation> jitter = correctRoster();
	jitter[1].latenessUsP99 = 150000;
	Verdict jitterVerdict = judge(jitter, marks);
	expectEq("planted jitter: the gate fails", (uint64_t)jitterVerdict.pass(), 0);
	expectEq("planted jitter: visibility still exact", jitterVerdict.viewersExact, 4);

	// Planted: a connection shortfall. Two of four never joined, so under 99% connected.
	std::vector<BotObservation> dropped = correctRoster();
	dropped[2].connected = false;
	dropped[3].connected = false;
	Verdict droppedVerdict = judge(dropped, marks);
	expectEq("planted drop: the gate fails", (uint64_t)droppedVerdict.pass(), 0);

	// Planted: a slow welcome. One HELLO took 3 s, past the 2 s mark.
	std::vector<BotObservation> slow = correctRoster();
	slow[1].welcomeUs = 3000000;
	Verdict slowVerdict = judge(slow, marks);
	expectEq("planted slow welcome: the gate fails", (uint64_t)slowVerdict.pass(), 0);

	// Planted: a bandwidth blowout. One bot moved 150 KB/s, past the 100 KB/s mark.
	std::vector<BotObservation> fat = correctRoster();
	fat[1].bytesPerSecond = 150000.0;
	Verdict fatVerdict = judge(fat, marks);
	expectEq("planted bandwidth: the gate fails", (uint64_t)fatVerdict.pass(), 0);

	std::printf("RESULT: %s\n", g_fail == 0 ? "PASS" : "FAIL");
	return g_fail == 0 ? 0 : 1;
}
