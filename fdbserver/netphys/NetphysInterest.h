/*
 * NetphysInterest.h -- which cubes each session of a node is fed: its player's halo 0 (CORE.md -> What every player
 * sees). A player is seen, and sees, where the cubes it holds are; netphysd knows no other position of a player. The
 * rule itself is NetphysVisCheck.h's: in at 50 m, kept to 52 m, world-space across layers.
 *
 * A session whose player holds nothing stands nowhere, so it is fed every cube, as a page is before its first grab.
 * A cube at rest is not streamed. So a session is sent a cube when it comes into its halo, at rest or not, and the
 * table remembers which cubes each session has in it. The outer halos of CORE.md are not built: a cube that leaves
 * halo 0 is no longer sent, and the wire has no word for that, so a page keeps showing it where it last was.
 *
 * Pure and header-only, like the vis-check. netphysd alone uses it, and .#fdbserver builds without it.
 */
#ifndef FDBSERVER_NETPHYS_NETPHYSINTEREST_H
#define FDBSERVER_NETPHYS_NETPHYSINTEREST_H
#pragma once

#include "fdbserver/netphys/NetphysVisCheck.h"

#include <cstdint>
#include <map>
#include <set>
#include <utility>
#include <vector>

namespace netphys {

// Where each player stands: at every cube it holds, on any island of the node.
using PlayerPlaces = std::map<uint32_t, std::vector<vischeck::Point>>;

class InterestTable {
public:
	// p_placeNeeded: a player who stands nowhere is sent no cube. Off, such a session is sent every cube, which is what a
	// client that sends no MOVE has relied on.
	explicit InterestTable(bool p_placeNeeded = false) : placeNeeded(p_placeNeeded) {}

	using Cube = std::pair<uint32_t, uint32_t>; // its zone and gid

	// The player a session acts for, as its last committed request or push named it.
	void setPlayer(uint64_t p_session, uint32_t p_player) { sessions[p_session].player = p_player; }
	// 0 when it has named none.
	uint32_t playerOf(uint64_t p_session) const {
		std::map<uint64_t, Session>::const_iterator session = sessions.find(p_session);
		return session == sessions.end() ? 0 : session->second.player;
	}

	// Whether to send p_session the cube at p_point now. p_changed: it has a state that no session was sent yet.
	bool sends(uint64_t p_session,
	           Cube const& p_cube,
	           vischeck::Point const& p_point,
	           bool p_changed,
	           PlayerPlaces const& p_places) {
		Session& session = sessions[p_session];
		bool hadIt = session.inHalo.contains(p_cube);
		auto places = p_places.find(session.player);
		bool stands = session.player != 0 && places != p_places.end();
		bool sees = !stands && !placeNeeded;
		if (stands) {
			vischeck::Peer peer{ p_cube.second, p_point, 0, hadIt };
			for (vischeck::Point const& place : places->second) {
				sees = sees || vischeck::sees(place, peer, 0);
			}
		}
		if (!sees) {
			session.inHalo.erase(p_cube);
			return false;
		}
		session.inHalo.insert(p_cube);
		return p_changed || !hadIt;
	}

	// Forget the sessions that p_live does not hold.
	template <class Sessions>
	void keepOnly(Sessions& p_live) {
		std::set<uint64_t> live;
		for (auto const& entry : p_live) {
			live.insert(entry.first);
		}
		std::erase_if(sessions,
		              [&](std::pair<const uint64_t, Session> const& entry) { return !live.contains(entry.first); });
	}

	size_t size() const { return sessions.size(); }

private:
	struct Session {
		uint32_t player = 0;
		std::set<Cube> inHalo;
	};
	bool placeNeeded = false;
	std::map<uint64_t, Session> sessions; // by the feed's session key
};

} // namespace netphys

#endif // FDBSERVER_NETPHYS_NETPHYSINTEREST_H
