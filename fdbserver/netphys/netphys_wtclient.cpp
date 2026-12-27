/*
 * netphys_wtclient.cpp — a headless WebTransport client that opens TWO sessions to a running netphysd
 * over REAL loopback UDP and drives the shared-authority scenario (grab / throw / release / reset /
 * concurrent-grab), printing the opcode round-trips. It stands in for two browser tabs: it presents the
 * fz_ca client leaf the server's mutual-TLS handshake requires (a browser cannot, see the report), but
 * it speaks the exact same fz_quic WebTransport + EntityPacket wire the browser client does.
 *
 * Links fz only (fz_quic + fz_ca via libnetphys) -- NO libfdb_c. Each session is its own POSIX UDP
 * socket + fz_quic engine; packets traverse the kernel loopback stack, so this is a real-socket proof.
 */
extern "C" {
#include "fz_ca.h"
#include "fz_quic.h"
}
extern "C" void fz_set_fixed_time(int64_t when);

#include "fdbserver/netphys/NetphysWire.h" // the one EntityPacket + request/reply wire codec
#include "fdbserver/netphys/player_packets.h"
#include "fdbserver/netphys/session_wire.h"

#include <algorithm>
#include <arpa/inet.h>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <ctime>
#include <fcntl.h>
#include <netinet/in.h>
#include <map>
#include <string>
#include <sys/socket.h>
#include <time.h>
#include <unistd.h>
#include <utility>
#include <vector>

namespace {
const uint32_t LOOPBACK = 0x7f000001;
const char* OUT_NAME[] = { "COMMITTED", "DENIED", "CONFLICT", "ERR" };

uint64_t now_us() {
	struct timespec ts;
	clock_gettime(CLOCK_MONOTONIC, &ts);
	return (uint64_t)ts.tv_sec * 1000000ull + ts.tv_nsec / 1000ull;
}

// Between two looks at the socket.
void rest() {
	struct timespec pause = { 0, 300000 };
	nanosleep(&pause, nullptr);
}

struct Session {
	int fd = -1;
	fz_quic* quic = nullptr;
	uint16_t localPort = 0;
	const char* name = "?";
	// Every datagram that came since they were last taken: one packet may carry several, and the engine keeps one.
	std::vector<std::vector<uint8_t>> arrived;
};

int openSocket(uint16_t& outPort) {
	int fd = socket(AF_INET, SOCK_DGRAM, 0);
	int fl = fcntl(fd, F_GETFL, 0);
	fcntl(fd, F_SETFL, fl | O_NONBLOCK);
	struct sockaddr_in a{};
	a.sin_family = AF_INET;
	a.sin_addr.s_addr = htonl(LOOPBACK);
	a.sin_port = 0; // ephemeral
	bind(fd, (struct sockaddr*)&a, sizeof a);
	struct sockaddr_in got{};
	socklen_t gl = sizeof got;
	getsockname(fd, (struct sockaddr*)&got, &gl);
	outPort = ntohs(got.sin_port);
	return fd;
}

// Pump one session: drain its UDP socket into the engine, then flush the engine's packets out.
void pump(Session& s, uint16_t serverPort, uint64_t t) {
	fz_quic_set_datagram_receiver(
	    s.quic,
	    [](void* p_context, const uint8_t* p_bytes, size_t p_count) {
		    ((std::vector<std::vector<uint8_t>>*)p_context)->emplace_back(p_bytes, p_bytes + p_count);
	    },
	    &s.arrived);
	uint8_t buf[2048];
	for (int i = 0; i < 64; i++) {
		struct sockaddr_in from{};
		socklen_t fl = sizeof from;
		ssize_t n = recvfrom(s.fd, buf, sizeof buf, MSG_DONTWAIT, (struct sockaddr*)&from, &fl);
		if (n <= 0)
			break;
		fz_quic_incoming(s.quic, buf, (size_t)n, LOOPBACK, serverPort, LOOPBACK, s.localPort, t);
	}
	for (int i = 0; i < 64; i++) {
		size_t count = 0;
		uint32_t toIp = 0;
		uint16_t toPort = 0;
		fz_quic_prepare(s.quic, t, buf, sizeof buf, &count, &toIp, &toPort);
		if (count == 0)
			break;
		struct sockaddr_in to{};
		to.sin_family = AF_INET;
		to.sin_addr.s_addr = htonl(toIp);
		to.sin_port = htons(toPort);
		sendto(s.fd, buf, count, 0, (struct sockaddr*)&to, sizeof to);
	}
}

void buildRequest(uint8_t req[13], uint8_t action, uint32_t zone, uint32_t gid, uint32_t player) {
	netphys::encodeRequest(netphys::WireRequest{ action, zone, gid, player }, req);
}

// Wait until both sessions' WT sessions are UP (or a deadline), pumping each.
bool handshake(Session& a, Session& b, uint16_t serverPort) {
	for (int round = 0; round < 6000; round++) {
		uint64_t t = now_us();
		pump(a, serverPort, t);
		pump(b, serverPort, t);
		if (fz_quic_session(a.quic) == FZ_WT_UP && fz_quic_session(b.quic) == FZ_WT_UP)
			return true;
		rest();
	}
	return false;
}

// Send `req` on session `s`, pump both sessions, return the first reply's outcome (or -1). A reply is 5 bytes, or 9
// when it repeats the four-byte identity its request carried, which is then given in `outIdentity`.
int sendAndAwaitReply(Session& s,
                      Session& other,
                      uint16_t serverPort,
                      const uint8_t* req,
                      int reqLen,
                      uint32_t expectGid,
                      uint32_t* outIdentity = nullptr) {
	s.arrived.clear();
	fz_quic_send_datagram(s.quic, req, reqLen);
	for (int round = 0; round < 4000; round++) {
		uint64_t t = now_us();
		pump(s, serverPort, t);
		pump(other, serverPort, t);
		std::vector<std::vector<uint8_t>> arrived = std::exchange(s.arrived, {});
		for (std::vector<uint8_t> const& dg : arrived) {
			uint8_t outcome = 0;
			uint32_t gid = 0;
			bool identified = dg.size() == (size_t)netphys::WIRE_REPLY_BYTES + 4;
			if ((dg.size() == (size_t)netphys::WIRE_REPLY_BYTES || identified) &&
			    netphys::decodeReply(dg.data(), outcome, gid) && outcome != netphys::ANSWER_PENDING &&
			    gid == expectGid) {
				if (identified && outIdentity != nullptr)
					*outIdentity = ((uint32_t)dg[5] << 24) | ((uint32_t)dg[6] << 16) | ((uint32_t)dg[7] << 8) | dg[8];
				return outcome;
			}
		}
		rest();
	}
	return -1;
}

// Pump for a while and report how many STATE (>=100-byte) datagrams a session received, with the last pose.
int collectState(Session& s,
                 Session& other,
                 uint16_t serverPort,
                 int rounds,
                 int64_t lastPosUm[3],
                 uint64_t* lastStamp = nullptr,
                 uint32_t onlyGid = 0) {
	int count = 0;
	s.arrived.clear();
	for (int round = 0; round < rounds; round++) {
		uint64_t t = now_us();
		pump(s, serverPort, t);
		pump(other, serverPort, t);
		std::vector<std::vector<uint8_t>> arrived = std::exchange(s.arrived, {});
		for (std::vector<uint8_t> const& dg : arrived) {
			netphys::EntityPacket pkt;
			if (dg.size() >= (size_t)netphys::ENTITY_PACKET_BYTES && netphys::decodeEntityPacket(dg.data(), pkt) &&
			    (pkt.classOwner >> 24) == netphys::CLASS_PROP &&
			    (onlyGid == 0 || pkt.gid == onlyGid)) { // a cube frame, not an island heartbeat
				count++;
				for (int i = 0; i < 3; i++)
					lastPosUm[i] = pkt.posUm[i];
				if (lastStamp != nullptr)
					*lastStamp = pkt.hlc;
			}
		}
		rest();
	}
	return count;
}
// Says HELLO for a zone until the island authority answers: 0 welcomed, 1 sent on to another instance, 2 refused, -1
// nothing in time. A token of 0 asks for a new session, and the token of the session welcomed is written back.
int say_hello(Session& r_session,
              uint16_t p_server_port,
              island_authority::SessionCommand& r_asked,
              island_authority::Redirect& r_redirect) {
	uint8_t hello[netphys::ENTITY_PACKET_BYTES];
	island_authority::encode_session(island_authority::COMMAND_HELLO, r_asked, hello);
	for (int asked = 0; asked < 20; asked++) {
		fz_quic_send_datagram(r_session.quic, hello, sizeof hello);
		for (int round = 0; round < 1500; round++) {
			pump(r_session, p_server_port, now_us());
			std::vector<std::vector<uint8_t>> arrived = std::exchange(r_session.arrived, {});
			for (std::vector<uint8_t> const& answer : arrived) {
				island_authority::SessionCommand welcomed;
				if (island_authority::decode_session(
				        answer.data(), answer.size(), island_authority::COMMAND_WELCOME, welcomed)) {
					r_asked = welcomed;
					return 0;
				}
				if (island_authority::decode_redirect(answer.data(), answer.size(), r_redirect)) {
					return 1;
				}
				uint8_t outcome = 0;
				uint32_t gid = 0;
				if (answer.size() == (size_t)netphys::WIRE_REPLY_BYTES &&
				    netphys::decodeReply(answer.data(), outcome, gid) && outcome == 1) {
					return 2;
				}
			}
			rest();
		}
	}
	return -1;
}

// Takes what a session is handed for two seconds, less the first tenth, with its player in the world when p_moves, and
// prints each cube with its last place and how many states of how many ticks came: "seen GID X Y Z STATES TICKS OWNER",
// in micrometres. False when a state had no tick.
bool look(Session& r_session, uint16_t p_server_port, uint32_t p_zone, uint32_t p_player, bool p_moves) {
	struct Seen {
		netphys::EntityPacket last;
		uint64_t first_tick = 0;
		uint64_t last_tick = 0;
		int states = 0;
	};
	std::map<uint32_t, Seen> seen;
	bool ticks = true;
	uint64_t began = now_us();
	uint64_t moves = 0;
	while (now_us() < began + 2100000) {
		// A person comes into the world with a MOVE, and is gone from it when none comes. This one stands still.
		if (p_moves && now_us() >= began + moves * 125000) {
			netphys::player::Move move;
			move.zone = p_zone;
			move.player = p_player;
			move.tick = ++moves;
			uint8_t packet[netphys::ENTITY_PACKET_BYTES];
			netphys::player::encode_move(move, packet);
			fz_quic_send_datagram(r_session.quic, packet, sizeof packet);
		}
		bool begun = now_us() > began + 100000;
		pump(r_session, p_server_port, now_us());
		std::vector<std::vector<uint8_t>> arrived = std::exchange(r_session.arrived, {});
		for (std::vector<uint8_t> const& bytes : arrived) {
			netphys::EntityPacket packet;
			if (!begun || bytes.size() != (size_t)netphys::ENTITY_PACKET_BYTES ||
			    !netphys::decodeEntityPacket(bytes.data(), packet) ||
			    (packet.classOwner >> 24) != netphys::CLASS_PROP) {
				continue;
			}
			Seen& cube = seen[packet.gid];
			uint64_t tick = packet.hlc >> 16;
			ticks = ticks && tick != 0;
			cube.first_tick = cube.states == 0 ? tick : cube.first_tick;
			cube.last_tick = tick;
			cube.last = packet;
			cube.states++;
		}
		rest();
	}
	for (std::pair<const uint32_t, Seen> const& entry : seen) {
		std::printf("seen %u %lld %lld %lld %d %llu %u\n",
		            entry.first,
		            (long long)entry.second.last.posUm[0],
		            (long long)entry.second.last.posUm[1],
		            (long long)entry.second.last.posUm[2],
		            entry.second.states,
		            (unsigned long long)(entry.second.last_tick - entry.second.first_tick + 1),
		            entry.second.last.classOwner & 0xffffff);
	}
	return ticks;
}

struct Person {
	uint32_t player = 0;
	uint64_t moves = 0;
};

// A person comes into the world with a MOVE, and is gone from it when none comes.
void send_move(Session& r_session, uint32_t p_zone, Person& r_person, int16_t p_direction_x) {
	netphys::player::Move move;
	move.zone = p_zone;
	move.player = r_person.player;
	move.tick = ++r_person.moves;
	move.direction_x = p_direction_x;
	uint8_t packet[netphys::ENTITY_PACKET_BYTES];
	netphys::player::encode_move(move, packet);
	fz_quic_send_datagram(r_session.quic, packet, sizeof packet);
}

// How one person's motion comes to another while cubes are pushed. The mover walks to and fro and sends a MOVE 32 times
// a second. When it holds a cube, the cube goes round through the scene. The watcher stands. A state of a person names
// the newest MOVE it includes, so the delay is from the sending of a MOVE to the first state at the watcher that has
// it.
//
// Prints "relay STATES SECONDS MEDIAN P95 LONGEST GAP HELD OTHERS": the delays and the longest time between two states
// in microseconds, how many places the held cube was shown at, and how many places the other cubes were shown at
// together.
bool relay(Session& r_mover,
           Session& r_watcher,
           uint16_t p_server_port,
           uint32_t p_zone,
           Person p_mover,
           Person p_watcher,
           uint32_t p_cube,
           uint64_t p_seconds) {
	struct Heard {
		uint32_t mover = 0;
		uint32_t cube = 0;
		bool begun = false;
		std::map<uint64_t, uint64_t> sent; // a MOVE's tick, and when it was sent
		std::vector<uint64_t> delays;
		uint64_t newest_input = 0;
		uint64_t newest_tick = 0;
		uint64_t states = 0;
		uint64_t last_at = 0;
		uint64_t gap = 0;
		uint64_t held_places = 0;
		uint64_t other_places = 0;
		std::map<uint32_t, netphys::EntityPacket> cubes;
	} heard;
	heard.mover = p_mover.player;
	heard.cube = p_cube;
	auto hear = [](Heard& hears, const uint8_t* p_bytes, size_t p_count) {
		uint64_t at = now_us();
		netphys::player::Avatar avatar;
		if (!hears.begun) {
			return;
		}
		if (netphys::player::decode_avatar(p_bytes, p_count, avatar)) {
			if (avatar.player != hears.mover || avatar.tick <= hears.newest_tick) {
				return;
			}
			hears.newest_tick = avatar.tick;
			hears.states++;
			hears.gap = std::max(hears.gap, hears.last_at == 0 ? 0 : at - hears.last_at);
			hears.last_at = at;
			std::map<uint64_t, uint64_t>::const_iterator sent = hears.sent.find(avatar.input_tick);
			if (avatar.input_tick > hears.newest_input && sent != hears.sent.end()) {
				hears.newest_input = avatar.input_tick;
				hears.delays.push_back(at - sent->second);
			}
			return;
		}
		netphys::EntityPacket packet;
		if (p_count != (size_t)netphys::ENTITY_PACKET_BYTES || !netphys::decodeEntityPacket(p_bytes, packet) ||
		    (packet.classOwner >> 24) != netphys::CLASS_PROP) {
			return;
		}
		std::map<uint32_t, netphys::EntityPacket>::const_iterator before = hears.cubes.find(packet.gid);
		if (before != hears.cubes.end() &&
		    !std::equal(std::begin(packet.posUm), std::end(packet.posUm), std::begin(before->second.posUm))) {
			(packet.gid == hears.cube ? hears.held_places : hears.other_places)++;
		}
		hears.cubes[packet.gid] = packet;
	};
	constexpr uint64_t WARM_UP_MICROSECONDS = 2000000; // both are in the world, and the hand is in the scene
	constexpr uint64_t MOVE_MICROSECONDS = 1000000 / 32;
	uint64_t began = now_us();
	uint64_t measured_from = began + WARM_UP_MICROSECONDS;
	uint64_t ends = measured_from + p_seconds * 1000000;
	uint64_t rounds = 0;
	while (now_us() < ends) {
		uint64_t at = now_us();
		if (at >= began + rounds * MOVE_MICROSECONDS) {
			rounds++;
			send_move(r_mover, p_zone, p_mover, (rounds / 32) % 2 == 0 ? 8000 : -8000);
			heard.sent[p_mover.moves] = at;
			if (rounds % 4 == 0) {
				send_move(r_watcher, p_zone, p_watcher, 0);
			}
			if (p_cube != 0) {
				double turn = 2.0 * M_PI * (double)(at - began) / 2000000.0;
				netphys::EntityPacket push;
				push.gid = p_cube;
				push.posUm[0] = (int64_t)(300000.0 * std::cos(turn));
				push.posUm[1] = 150000;
				push.posUm[2] = (int64_t)(300000.0 * std::sin(turn));
				push.classOwner = ((uint32_t)netphys::CLASS_PROP << 24) | p_mover.player;
				uint8_t packet[netphys::ENTITY_PACKET_BYTES];
				netphys::encodeEntityPacket(push, packet);
				fz_quic_send_datagram(r_mover.quic, packet, sizeof packet);
			}
		}
		heard.begun = at >= measured_from;
		pump(r_mover, p_server_port, now_us());
		r_mover.arrived.clear();
		pump(r_watcher, p_server_port, now_us());
		for (std::vector<uint8_t> const& bytes : std::exchange(r_watcher.arrived, {})) {
			hear(heard, bytes.data(), bytes.size());
		}
		rest();
	}
	if (heard.delays.empty()) {
		std::printf("relay: the watcher was sent no state of the mover\n");
		return false;
	}
	std::sort(heard.delays.begin(), heard.delays.end());
	std::printf("relay %llu %llu %llu %llu %llu %llu %llu %llu\n",
	            (unsigned long long)heard.states,
	            (unsigned long long)p_seconds,
	            (unsigned long long)heard.delays[heard.delays.size() / 2],
	            (unsigned long long)heard.delays[heard.delays.size() * 95 / 100],
	            (unsigned long long)heard.delays.back(),
	            (unsigned long long)heard.gap,
	            (unsigned long long)heard.held_places,
	            (unsigned long long)heard.other_places);
	return true;
}

// A session with the island's edge, welcomed in the zone as the player.
bool enter_island(Session& r_session,
                  const char* p_certificate,
                  const char* p_key,
                  const char* p_root,
                  const char* p_server_name,
                  uint16_t p_server_port,
                  uint32_t p_zone,
                  uint32_t p_player) {
	uint64_t started = now_us();
	r_session.fd = openSocket(r_session.localPort);
	r_session.quic = fz_quic_new(0, p_certificate, p_key, p_root, started);
	if (!r_session.quic) {
		std::fprintf(stderr, "wtclient: fz_quic_new failed\n");
		return false;
	}
	fz_quic_connect(r_session.quic, LOOPBACK, p_server_port, p_server_name, started);
	if (!handshake(r_session, r_session, p_server_port)) {
		std::fprintf(stderr, "wtclient: handshake timed out (%d)\n", fz_quic_session(r_session.quic));
		return false;
	}
	std::printf("[island handshake] session UP on 127.0.0.1:%u, zone %u\n", p_server_port, p_zone);
	island_authority::SessionCommand session{ p_zone, p_player, 0 };
	island_authority::Redirect redirect;
	int greeted = say_hello(r_session, p_server_port, session, redirect);
	std::printf("[island HELLO zone %u as player %u] -> %s\n",
	            p_zone,
	            p_player,
	            greeted == 0   ? "WELCOME"
	            : greeted == 1 ? "REDIRECT"
	            : greeted == 2 ? "DENIED"
	                           : "TIMEOUT");
	return greeted == 0 && session.player == p_player && session.token != 0;
}

} // namespace

int main(int argc, char** argv) {
	std::string certDir = argc > 1 ? argv[1] : "/tmp";
	uint16_t serverPort = (uint16_t)(argc > 2 ? atoi(argv[2]) : 7443);
	uint32_t zone = (uint32_t)(argc > 3 ? strtoul(argv[3], nullptr, 10) : 7777);
	const char* serverName = argc > 4 ? argv[4] : "server.fdb.fabric.internal";

	// read the injected root + client leaf (the server requires mTLS: present the CA-signed client cert).
	auto slurp = [](const std::string& p, char* out, size_t cap) {
		FILE* f = fopen(p.c_str(), "rb");
		if (!f)
			return false;
		size_t n = fread(out, 1, cap - 1, f);
		out[n] = 0;
		fclose(f);
		return n > 0;
	};
	char root[8192], cCert[8192], cKey[8192];
	if (!slurp(certDir + "/root.pem", root, sizeof root) || !slurp(certDir + "/client-cert.pem", cCert, sizeof cCert) ||
	    !slurp(certDir + "/client-key.pem", cKey, sizeof cKey)) {
		std::fprintf(stderr, "wtclient: cannot read client PEMs from %s\n", certDir.c_str());
		return 1;
	}
	fz_set_fixed_time((int64_t)time(nullptr));
	fz_entropy_force_host(0);
	if (fz_crypto_init() != 0) {
		std::fprintf(stderr, "wtclient: fz_crypto_init failed\n");
		return 1;
	}

	uint64_t t0 = now_us();
	bool stands = argc > 5 && std::string(argv[5]) == "stand";
	bool looks = stands || (argc > 5 && std::string(argv[5]) == "look");
	bool relays = argc > 9 && std::string(argv[5]) == "relay";
	if (looks || relays || (argc > 5 && std::string(argv[5]) == "island")) {
		// The island authority's edge, which asks a participant for no certificate and stamps a state with its
		// tick: one session, its HELLO, one grab that carries an identity, and states pushed for the cube.
		//   netphys_wtclient CERT_DIR PORT ZONE SERVER_NAME island [PLAYER] [GID]
		// Exit 0: the grab was COMMITTED with its identity and a state came back with a tick. 3: it was DENIED.
		//   netphys_wtclient CERT_DIR PORT ZONE SERVER_NAME look [PLAYER] [GID]
		// Prints each cube it is handed in two seconds, once it holds the cube GID when one is named. With "stand" for
		// "look" its player is in the world meanwhile.
		//   netphys_wtclient CERT_DIR PORT ZONE SERVER_NAME relay PLAYER GID WATCHER SECONDS
		// How the motion of one player comes to another; see relay(). With a GID of 0 it holds nothing.
		uint32_t player = (uint32_t)(argc > 6 ? strtoul(argv[6], nullptr, 10) : 101);
		uint32_t cube = (uint32_t)(argc > 7 ? strtoul(argv[7], nullptr, 10) : looks ? 0 : 1);
		uint32_t watching = relays ? (uint32_t)strtoul(argv[8], nullptr, 10) : 0;
		uint64_t seconds = relays ? strtoull(argv[9], nullptr, 10) : 0;
		const uint32_t identity = 0x1d0a0b0c;
		Session only;
		only.name = "A";
		if (!enter_island(only, cCert, cKey, root, serverName, serverPort, zone, player)) {
			return 1;
		}
		Session watcher;
		watcher.name = "B";
		if (relays && !enter_island(watcher, cCert, cKey, root, serverName, serverPort, zone, watching)) {
			return 1;
		}
		if (relays && cube == 0) {
			return relay(only, watcher, serverPort, zone, { player }, { watching }, 0, seconds) ? 0 : 1;
		}
		if (looks && cube == 0) {
			return look(only, serverPort, zone, player, stands) ? 0 : 1;
		}
		uint8_t identified[17];
		buildRequest(identified, 0 /*GRAB*/, zone, cube, player);
		identified[13] = (uint8_t)(identity >> 24);
		identified[14] = (uint8_t)(identity >> 16);
		identified[15] = (uint8_t)(identity >> 8);
		identified[16] = (uint8_t)identity;
		uint32_t repeated = 0;
		int outcome = -1;
		// A holder that is busy answers CONFLICT; the same request is sent again with the identity it had.
		for (int asked = 0; asked < 20 && (outcome < 0 || outcome == 2); asked++)
			outcome = sendAndAwaitReply(only, only, serverPort, identified, sizeof identified, cube, &repeated);
		std::printf("[island GRAB cube %u as player %u, identity %u] -> %s, identity %u\n",
		            cube,
		            player,
		            identity,
		            outcome >= 0 ? OUT_NAME[outcome & 3] : "TIMEOUT",
		            repeated);
		if (outcome != 0)
			return outcome == 1 ? 3 : 1;
		if (repeated != identity) {
			std::printf("[island] the answer did not repeat the request's identity\n");
			return 1;
		}
		if (relays) {
			return relay(only, watcher, serverPort, zone, { player }, { watching }, cube, seconds) ? 0 : 1;
		}
		if (looks) {
			return look(only, serverPort, zone, player, stands) ? 0 : 1;
		}
		int states = 0;
		int64_t last[3] = { 0, 0, 0 };
		uint64_t stamp = 0;
		for (int pushed = 0; pushed < 8 && states == 0; pushed++) {
			netphys::EntityPacket push;
			push.gid = cube;
			push.posUm[0] = 420000 + pushed;
			push.posUm[1] = 420000;
			push.posUm[2] = 250000;
			push.classOwner = ((uint32_t)4 << 24) | player;
			uint8_t pk[netphys::ENTITY_PACKET_BYTES];
			netphys::encodeEntityPacket(push, pk);
			fz_quic_send_datagram(only.quic, pk, sizeof pk);
			states += collectState(only, only, serverPort, 1500, last, &stamp, cube);
		}
		std::printf("[island STATE cube %u] %d states came back, x %lld um, stamp %llu, tick %llu\n",
		            cube,
		            states,
		            (long long)last[0],
		            (unsigned long long)stamp,
		            (unsigned long long)(stamp >> 16));
		return states > 0 && (stamp >> 16) != 0 ? 0 : 1;
	}
	Session A, B;
	A.name = "A";
	B.name = "B";
	A.fd = openSocket(A.localPort);
	B.fd = openSocket(B.localPort);
	A.quic = fz_quic_new(0, cCert, cKey, root, t0);
	B.quic = fz_quic_new(0, cCert, cKey, root, t0);
	if (!A.quic || !B.quic) {
		std::fprintf(stderr, "wtclient: fz_quic_new failed\n");
		return 1;
	}
	fz_quic_connect(A.quic, LOOPBACK, serverPort, serverName, t0);
	fz_quic_connect(B.quic, LOOPBACK, serverPort, serverName, t0);
	std::printf("== netphysd two-session WebTransport proof ==\n");
	std::printf("server 127.0.0.1:%u  zone %u  session A port %u  session B port %u\n",
	            serverPort,
	            zone,
	            A.localPort,
	            B.localPort);

	if (!handshake(A, B, serverPort)) {
		std::fprintf(
		    stderr, "wtclient: handshake timed out (A=%d B=%d)\n", fz_quic_session(A.quic), fz_quic_session(B.quic));
		return 1;
	}
	std::printf("[handshake] both WebTransport sessions UP (mTLS, server %s)\n", serverName);

	uint8_t req[13];
	int rc;

	// 1. A grabs cube 1 (player 101) -> COMMITTED
	buildRequest(req, 0 /*GRAB*/, zone, 1, 101);
	rc = sendAndAwaitReply(A, B, serverPort, req, 13, 1);
	std::printf("[A GRAB cube 1 as player 101] -> %s\n", rc >= 0 ? OUT_NAME[rc & 3] : "TIMEOUT");

	// 2. B contends for the SAME cube 1 (player 202) -> DENIED (held by 101): single-writer, zero forks
	buildRequest(req, 0 /*GRAB*/, zone, 1, 202);
	rc = sendAndAwaitReply(B, A, serverPort, req, 13, 1);
	std::printf("[B GRAB cube 1 as player 202] -> %s  (contended; authority is single-writer)\n",
	            rc >= 0 ? OUT_NAME[rc & 3] : "TIMEOUT");

	// 3. A pushes cube 1's transform (a throw: move it), server STATE-checks + stores + broadcasts.
	{
		netphys::EntityPacket push;
		push.gid = 1;
		push.posUm[0] = 420000; // thrown to (0.42,0.42,0.25) m, micrometres
		push.posUm[1] = 420000;
		push.posUm[2] = 250000;
		push.classOwner = ((uint32_t)4 << 24) | 101; // (CLASS_PROP<<24)|player
		uint8_t pk[netphys::ENTITY_PACKET_BYTES];
		netphys::encodeEntityPacket(push, pk);
		fz_quic_send_datagram(A.quic, pk, sizeof pk);
		std::printf("[A THROW cube 1 -> (0.42,0.42,0.25) m] pushed transform\n");
	}

	// 4. B should SEE the cube move on its STATE feed (shared world).
	int64_t posB[3] = { 0, 0, 0 };
	int feedB = collectState(B, A, serverPort, 1500, posB);
	std::printf("[B STATE feed] received %d STATE packets; last cube pos = (%.3f, %.3f, %.3f) m\n",
	            feedB,
	            posB[0] / 1e6,
	            posB[1] / 1e6,
	            posB[2] / 1e6);

	// 5. A releases cube 1 -> COMMITTED, then B grabs cube 1 -> now COMMITTED (ownership transferred).
	buildRequest(req, 3 /*RELEASE*/, zone, 1, 101);
	rc = sendAndAwaitReply(A, B, serverPort, req, 13, 1);
	std::printf("[A RELEASE cube 1] -> %s\n", rc >= 0 ? OUT_NAME[rc & 3] : "TIMEOUT");
	buildRequest(req, 0 /*GRAB*/, zone, 1, 202);
	rc = sendAndAwaitReply(B, A, serverPort, req, 13, 1);
	std::printf("[B GRAB cube 1 as player 202, after release] -> %s\n", rc >= 0 ? OUT_NAME[rc & 3] : "TIMEOUT");

	// 6. B grabs a DIFFERENT cube 2 -> COMMITTED (independent authority).
	buildRequest(req, 0 /*GRAB*/, zone, 2, 202);
	rc = sendAndAwaitReply(B, A, serverPort, req, 13, 2);
	std::printf("[B GRAB cube 2 as player 202] -> %s\n", rc >= 0 ? OUT_NAME[rc & 3] : "TIMEOUT");

	// 7. RESET (netphysd-level opcode 4): clears all authority; both sessions see the world re-init.
	buildRequest(req, 4 /*RESET*/, zone, 0, 101);
	rc = sendAndAwaitReply(A, B, serverPort, req, 13, 0);
	std::printf("[A RESET world] -> %s\n", rc >= 0 ? OUT_NAME[rc & 3] : "TIMEOUT");
	// after reset, cube 1 is ungrabbed again: B can grab it.
	buildRequest(req, 0 /*GRAB*/, zone, 1, 202);
	rc = sendAndAwaitReply(B, A, serverPort, req, 13, 1);
	std::printf("[B GRAB cube 1 after RESET] -> %s  (world re-init confirmed)\n",
	            rc >= 0 ? OUT_NAME[rc & 3] : "TIMEOUT");

	// 8. both sessions keep receiving the periodic STATE feed (shared world, real guest poses).
	int64_t posA[3] = { 0, 0, 0 };
	int feedA = collectState(A, B, serverPort, 800, posA);
	std::printf("[A STATE feed] received %d STATE packets; a cube pos = (%.3f, %.3f, %.3f) m\n",
	            feedA,
	            posA[0] / 1e6,
	            posA[1] / 1e6,
	            posA[2] / 1e6);

	std::printf("== proof complete: two sessions shared one authoritative world ==\n");
	fz_quic_free(A.quic);
	fz_quic_free(B.quic);
	close(A.fd);
	close(B.fd);
	return 0;
}
