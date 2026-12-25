/*
 * NetphysVisCheck.h -- the halo-0 area-of-interest, the vis-check correctness property of the one shared
 * world (CORE.md -> What every player sees; PRD.md section 5; core.json `vis`). A viewer sees every peer
 * within halo0_m by world-space distance, and keeps a peer it already sees until halo0_keep_m (the 2-metre
 * hysteresis band against flicker). Distance is world-space and crosses layers: an under-layer peer inside
 * the bubble is seen (core.json strata.aoi_crosses_layers). vischeck_differential asserts a seeded-vector
 * hash and plants the controls that must fail (no hysteresis, per-layer distance), the tidepool-fire GOLD
 * every-player-sees-every-required-player shape reduced to one deterministic integer check.
 *
 * Positions are int64 micrometres in the canonical frame. Only halo 0 lives here; the outer reach halos are
 * a separate representation-budget concern (PRD.md section 5) and never change who is seen at full rate.
 */
#pragma once

#include <cstdint>
#include <vector>

namespace netphys {
namespace vischeck {

// core.json `vis`: halo 0 enters at 50 m and is kept out to 52 m. Micrometres, to match the frame.
inline constexpr int64_t HALO0_ENTER_UM = 50000000; // 50 m
inline constexpr int64_t HALO0_KEEP_UM = 52000000; // 52 m (2 m hysteresis)

struct Point {
	int64_t x, y, z; // absolute micrometres
};

// A peer under the vis-check: its position, its layer (strata index), and whether the viewer saw it last
// tick (the hysteresis input). The check is world-space, so `layer` never gates visibility; it is carried
// only so the per-layer control has something to get wrong.
struct Peer {
	uint32_t id;
	Point point;
	uint32_t layer;
	bool seenLast;
};

// |a - b|, which can be as much as 2^64 - 1 and so has no int64.
inline uint64_t apartUm(int64_t p_a, int64_t p_b) {
	return p_a > p_b ? (uint64_t)p_a - (uint64_t)p_b : (uint64_t)p_b - (uint64_t)p_a;
}

// Once every axis is within the limit, the square sum is well inside int64 for a limit up to a thousand kilometres.
inline bool withinUm(const Point& p_a, const Point& p_b, int64_t p_limitUm) {
	uint64_t limit = (uint64_t)p_limitUm;
	uint64_t dx = apartUm(p_a.x, p_b.x);
	uint64_t dy = apartUm(p_a.y, p_b.y);
	uint64_t dz = apartUm(p_a.z, p_b.z);
	if (dx > limit || dy > limit || dz > limit) {
		return false;
	}
	return dx * dx + dy * dy + dz * dz <= limit * limit;
}

// Whether the viewer sees this peer this tick. Enter at 50 m; once seen, kept until past 52 m. The
// `p_crossLayers` default is the core rule; passing false is the per-layer control, which hides an
// under-layer peer the real check must still see.
inline bool sees(const Point& p_viewer,
                 const Peer& p_peer,
                 uint32_t p_viewerLayer,
                 bool p_hysteresis = true,
                 bool p_crossLayers = true) {
	if (!p_crossLayers && p_peer.layer != p_viewerLayer) {
		return false;
	}
	if (withinUm(p_viewer, p_peer.point, HALO0_ENTER_UM)) {
		return true;
	}
	return p_hysteresis && p_peer.seenLast && withinUm(p_viewer, p_peer.point, HALO0_KEEP_UM);
}

// The viewer's halo-0 set: every peer id it sees this tick, in the order given. The authority's AOI answer
// must equal this, and the gate plants a miss that must be caught (CORE.md -> What CUA and the gate do).
inline std::vector<uint32_t> halo0(const Point& p_viewer,
                                   uint32_t p_viewerLayer,
                                   const std::vector<Peer>& p_peers,
                                   bool p_hysteresis = true,
                                   bool p_crossLayers = true) {
	std::vector<uint32_t> seen;
	for (const Peer& peer : p_peers) {
		if (sees(p_viewer, peer, p_viewerLayer, p_hysteresis, p_crossLayers)) {
			seen.push_back(peer.id);
		}
	}
	return seen;
}

} // namespace vischeck
} // namespace netphys
