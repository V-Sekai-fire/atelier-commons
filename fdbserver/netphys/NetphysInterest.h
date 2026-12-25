/*
 * NetphysInterest.h -- which cubes each session of a node is fed, and when (presence.md -> What every player sees). A
 * player who stands somewhere is sent every cube there is, the farther the more seldom: sight_rings.h has the rule. A
 * player stands at their root, or, without people on the tick, where the cubes are that they hold.
 *
 * A session whose player stands nowhere is fed every cube, as a page is before its first grab, or none, when people are
 * on the tick (placeNeeded).
 *
 * Pure and header-only, like the vis-check. netphysd alone uses it, and .#fdbserver builds without it.
 */
#ifndef FDBSERVER_NETPHYS_NETPHYSINTEREST_H
#define FDBSERVER_NETPHYS_NETPHYSINTEREST_H
#pragma once

#include "fdbserver/netphys/NetphysVisCheck.h"
#include "fdbserver/netphys/NetphysWire.h"
#include "fdbserver/netphys/sight_rings.h"

#include <array>
#include <cstdint>
#include <map>
#include <optional>
#include <set>
#include <utility>
#include <vector>

namespace netphys {

// Where each player stands: at every cube it holds, on any island of the node.
using PlayerPlaces = std::map<uint32_t, std::vector<vischeck::Point>>;

class InterestTable {
public:
	// p_placeNeeded: a player who stands nowhere is sent no cube. Off, such a session is sent every cube, which is what
	// a client that sends no MOVE has relied on.
	explicit InterestTable(bool p_placeNeeded = false) : placeNeeded(p_placeNeeded) {}

	using Cube = std::pair<uint32_t, uint32_t>; // its zone and gid
	using State = std::array<uint8_t, ENTITY_PACKET_BYTES>; // its packet, but for the tick and the time

	// The player a session acts for, as its last committed request or push named it.
	void setPlayer(uint64_t p_session, uint32_t p_player) { sessions[p_session].player = p_player; }
	// 0 when it has named none.
	uint32_t playerOf(uint64_t p_session) const {
		std::map<uint64_t, Session>::const_iterator session = sessions.find(p_session);
		return session == sessions.end() ? 0 : session->second.player;
	}

	// The ring in which to send p_session the cube at p_point now, if it is to be sent. A player who stands somewhere
	// is sent every cube, the farther the more seldom, and one at rest is repeated (sight_rings.h). p_changed is for
	// the others: it has a state that no session was sent yet. p_step counts 32 a second, whatever the host's own rate.
	std::optional<uint32_t> sends(uint64_t p_session,
	                              Cube const& p_cube,
	                              vischeck::Point const& p_point,
	                              bool p_changed,
	                              PlayerPlaces const& p_places,
	                              State const& p_state,
	                              uint64_t p_step) {
		Session& session = sessions[p_session];
		PlayerPlaces::const_iterator places = p_places.find(session.player);
		sight::Thing thing{ sight::Kind::cube, p_cube.first, p_cube.second };
		if (session.player != 0 && places != p_places.end()) {
			session.fed.erase(p_cube);
			return session.sight.look(places->second, thing, p_point, p_state, p_step);
		}
		session.sight.gone(thing);
		if (placeNeeded || (!session.fed.insert(p_cube).second && !p_changed)) {
			return std::nullopt;
		}
		return 0;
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
		sight::Sight<State> sight;
		std::set<Cube> fed; // while it stands nowhere
	};
	bool placeNeeded = false;
	std::map<uint64_t, Session> sessions; // by the feed's session key
};

} // namespace netphys

#endif // FDBSERVER_NETPHYS_NETPHYSINTEREST_H
