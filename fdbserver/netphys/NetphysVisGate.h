/*
 * NetphysVisGate.h -- the judge of the live visibility gate. A VIS testing bot drives many players against a
 * running netphysd over the WebTransport edge; this compares what each bot actually saw over the feed against
 * the halo-0 oracle (NetphysVisCheck.h), and checks the capacity pass-marks (CORE.md -> Capacity and passing).
 * Pure and header-only like NetphysVisCheck.h: the bot driver measures, this decides, so the same judgement
 * runs offline in visgate_differential and live inside the VIS_GATE role.
 *
 * The gate's roster places every bot clearly inside halo 0 (within 50 m) or clearly outside it (past 52 m), so
 * no bot sits in the 2 m hysteresis band and the required-set is the same whether or not a peer was seen last
 * tick. That is what lets the live observed-set be compared to the oracle as a plain set equality.
 */
#pragma once

#include "fdbserver/netphys/NetphysVisCheck.h"

#include <cstdint>
#include <vector>

namespace netphys {
namespace visgate {

using netphys::vischeck::Peer;
using netphys::vischeck::Point;

// One bot's ground truth and what it observed over a gate run. observedOwners is the distinct set of player
// owners (the entity packet's low-24-bit owner) this bot received feed from -- its observed halo 0. The
// capacity fields are the bot's own measurements, which this judge only thresholds.
struct BotObservation {
	uint32_t player;
	Point point;
	uint32_t layer; // the bot's stratum; never gates visibility, carried only so the per-layer control bites
	bool connected; // the WebTransport session reached FZ_WT_UP
	uint64_t welcomeUs; // time to session-up; 0 means never welcomed
	std::vector<uint32_t> observedOwners;
	uint64_t latenessUsP99; // inter-arrival jitter p99, the tick-jitter proxy
	uint64_t latenessUsMax;
	double feedHzMean; // mean rate at which this bot's visible peers arrived
	double bytesPerSecond; // bytes this bot moved, both directions, per second
};

// The pass-marks of CORE.md -> Capacity and passing. The defaults are the CORE numbers.
struct PassMarks {
	double visExactFraction = 0.999; // >= 99.9% of viewers see exactly their halo-0 set
	double connectedFraction = 0.99; // >= 99% of bots connected
	double welcomeFraction = 0.999; // >= 99.9% of HELLOs welcomed within welcomeUs
	uint64_t welcomeUs = 2000000; // within 2 s
	uint64_t latenessUsP99 = 100000; // tick jitter p99 < 100 ms
	double bytesPerPlayerPerSecond = 100000; // <= 100 KB per player per second
	double feedHzMin = 1.0; // a connected bot must receive its visible peers at some rate
};

struct Verdict {
	uint64_t viewers = 0;
	uint64_t viewersExact = 0; // observed == oracle
	uint64_t viewerMisses = 0; // a required peer was missing (split brain)
	uint64_t viewerExtras = 0; // a peer past the keep radius was seen (a broadcast leak)
	double visExactFraction = 0.0;
	double connectedFraction = 0.0;
	double welcomeFraction = 0.0;
	uint64_t latenessUsP99Max = 0;
	double bytesPerPlayerPerSecondMax = 0.0;
	double feedHzMinSeen = 0.0;

	bool visPass = false;
	bool connectedPass = false;
	bool welcomePass = false;
	bool jitterPass = false;
	bool bandwidthPass = false;
	bool feedPass = false;

	bool pass() const { return visPass && connectedPass && welcomePass && jitterPass && bandwidthPass && feedPass; }
};

// The halo-0 owner set one viewer should see, from the ground-truth positions of all the others.
inline std::vector<uint32_t> oracleFor(const BotObservation& p_viewer,
                                       const std::vector<BotObservation>& p_bots,
                                       bool p_hysteresis,
                                       bool p_crossLayers) {
	std::vector<Peer> peers;
	for (const BotObservation& other : p_bots) {
		if (other.player == p_viewer.player) {
			continue;
		}
		// seenLast is set true so a hysteresis-off control can flip a banded roster; on the gate's own
		// band-free roster it changes nothing.
		peers.push_back(Peer{ other.player, other.point, other.layer, true });
	}
	return netphys::vischeck::halo0(p_viewer.point, p_viewer.layer, peers, p_hysteresis, p_crossLayers);
}

// Set equality, order-independent. Both sides are halo-0 small, so the nested scan stays allocation-free.
inline void compareSets(const std::vector<uint32_t>& p_oracle,
                        const std::vector<uint32_t>& p_observed,
                        bool& r_miss,
                        bool& r_extra) {
	r_miss = false;
	r_extra = false;
	for (uint32_t want : p_oracle) {
		bool found = false;
		for (uint32_t got : p_observed) {
			if (got == want) {
				found = true;
				break;
			}
		}
		if (!found) {
			r_miss = true;
		}
	}
	for (uint32_t got : p_observed) {
		bool wanted = false;
		for (uint32_t want : p_oracle) {
			if (want == got) {
				wanted = true;
				break;
			}
		}
		if (!wanted) {
			r_extra = true;
		}
	}
}

inline Verdict judge(const std::vector<BotObservation>& p_bots,
                     const PassMarks& p_marks,
                     bool p_hysteresis = true,
                     bool p_crossLayers = true) {
	Verdict verdict;
	uint64_t connected = 0;
	uint64_t welcomed = 0;
	bool haveFeed = false;
	for (const BotObservation& bot : p_bots) {
		// A bot that never joined has no feed, so only a connected bot is judged for visibility.
		if (!bot.connected) {
			continue;
		}
		connected++;
		if (bot.welcomeUs != 0 && bot.welcomeUs <= p_marks.welcomeUs) {
			welcomed++;
		}
		if (bot.latenessUsP99 > verdict.latenessUsP99Max) {
			verdict.latenessUsP99Max = bot.latenessUsP99;
		}
		if (bot.bytesPerSecond > verdict.bytesPerPlayerPerSecondMax) {
			verdict.bytesPerPlayerPerSecondMax = bot.bytesPerSecond;
		}
		if (!haveFeed || bot.feedHzMean < verdict.feedHzMinSeen) {
			verdict.feedHzMinSeen = bot.feedHzMean;
			haveFeed = true;
		}
		verdict.viewers++;
		std::vector<uint32_t> oracle = oracleFor(bot, p_bots, p_hysteresis, p_crossLayers);
		bool miss = false;
		bool extra = false;
		compareSets(oracle, bot.observedOwners, miss, extra);
		if (!miss && !extra) {
			verdict.viewersExact++;
		}
		if (miss) {
			verdict.viewerMisses++;
		}
		if (extra) {
			verdict.viewerExtras++;
		}
	}
	uint64_t total = (uint64_t)p_bots.size();
	verdict.visExactFraction = verdict.viewers ? (double)verdict.viewersExact / (double)verdict.viewers : 0.0;
	verdict.connectedFraction = total ? (double)connected / (double)total : 0.0;
	verdict.welcomeFraction = connected ? (double)welcomed / (double)connected : 0.0;

	verdict.visPass = verdict.viewers > 0 && verdict.visExactFraction >= p_marks.visExactFraction;
	verdict.connectedPass = verdict.connectedFraction >= p_marks.connectedFraction;
	verdict.welcomePass = verdict.welcomeFraction >= p_marks.welcomeFraction;
	verdict.jitterPass = verdict.viewers > 0 && verdict.latenessUsP99Max <= p_marks.latenessUsP99;
	verdict.bandwidthPass =
	    verdict.viewers > 0 && verdict.bytesPerPlayerPerSecondMax <= p_marks.bytesPerPlayerPerSecond;
	verdict.feedPass = haveFeed && verdict.feedHzMinSeen >= p_marks.feedHzMin;
	return verdict;
}

} // namespace visgate
} // namespace netphys
