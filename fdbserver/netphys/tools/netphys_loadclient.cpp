/*
 * netphys_loadclient.cpp -- a load generator for netphysd's WebTransport edge, and the self-test that gates it.
 *
 *   netphys_loadclient run --cert-dir DIR [--port 7443] [--zone 7777] [--sessions 1] [--entities 20]
 *       [--hertz 15] [--seconds 20] [--warmup 5] [--first-gid 1] [--player-base 1000] [--reset]
 *       [--server-name server.fdb.fabric.internal]
 *   netphys_loadclient run --roster FILE [--travel-speed 5] [--misplace PLAYER] --cert-dir DIR ...
 *   netphys_loadclient self-test
 *   netphys_loadclient stub-server --cert-dir DIR [--zone 7777] [--seconds 60] [--interest]
 *
 * Each session is one bot with its own UDP socket, so netphysd sees it as its own peer. A bot GRABs `entities`
 * cubes, streams a STATE pose for each of them at `hertz`, staggered over the period, and counts the feed. The
 * feed tells what the server did: each awake cube is broadcast once per tick, and its hlc counts the authority
 * commits on it. fz_quic holds one datagram each way, so a send is flushed before the next one and a received
 * packet's datagram is taken before the next packet is read. `run` prints one JSON line.
 *
 * With --roster the bots are the players of the live visibility gate. Each line of FILE is "player x y z layer", in
 * metres. netphysd knows no player position, only cubes, so a bot stands where its one cube is: it carries the cube
 * to its place, and the measurement begins when the feed shows every cube there. The JSON line then holds, per bot,
 * what NetphysVisGate.h judges -- the players it saw among the rest -- and the verdict. A bot whose own cube is not
 * fed back from its place is reported as not placed, since a verdict on wrong positions means nothing. The exit
 * status says whether the observations are sound; `vis_gate` is pass, fail, or unsound when a bot is not placed.
 */
extern "C" {
#include "fz_ca.h"
#include "fz_quic.h"
}
extern "C" void fz_set_fixed_time(int64_t when);

#include "fdbserver/netphys/NetphysCore.h"
#include "fdbserver/netphys/NetphysLeaves.h"
#include "fdbserver/netphys/NetphysVisGate.h"
#include "fdbserver/netphys/NetphysWire.h"
#include "fdbserver/netphys/netphys_motion_sample.h"
#include "fdbserver/netphys/session_wire.h"

#include <algorithm>
#include <arpa/inet.h>
#include <array>
#include <cmath>
#include <cerrno>
#include <csignal>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <ctime>
#include <fstream>
#include <map>
#include <netinet/in.h>
#include <poll.h>
#include <sstream>
#include <string>
#include <sys/random.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <unistd.h>
#include <vector>

namespace {

constexpr uint32_t LOOPBACK_ADDRESS = 0x7f000001;
constexpr uint8_t ACTION_RESET = 4; // netphysd's RESET, an opcode above the carved wire
constexpr uint8_t CLASS_PROP = 4; // the EntityPacket class byte of a cube
constexpr long FIRST_FLIGHT_PAUSE_NANOSECONDS = 20000000;

volatile sig_atomic_t g_stopRequested = 0;

void onStopSignal(int) {
	g_stopRequested = 1;
}

uint64_t monotonicMicroseconds() {
	struct timespec now{};
	clock_gettime(CLOCK_MONOTONIC, &now);
	return (uint64_t)now.tv_sec * 1000000ull + (uint64_t)now.tv_nsec / 1000ull;
}

// A non-blocking UDP socket on 127.0.0.1 and an ephemeral port (0) or a fixed one.
int openLoopbackSocket(uint16_t p_port, uint16_t& r_boundPort) {
	int descriptor = socket(AF_INET, SOCK_DGRAM | SOCK_NONBLOCK, 0);
	if (descriptor < 0) {
		return -1;
	}
	int bufferBytes = 4 << 20;
	setsockopt(descriptor, SOL_SOCKET, SO_RCVBUF, &bufferBytes, sizeof bufferBytes);
	struct sockaddr_in address{};
	address.sin_family = AF_INET;
	address.sin_addr.s_addr = htonl(LOOPBACK_ADDRESS);
	address.sin_port = htons(p_port);
	if (bind(descriptor, (struct sockaddr*)&address, sizeof address) != 0) {
		close(descriptor);
		return -1;
	}
	struct sockaddr_in bound{};
	socklen_t boundLength = sizeof bound;
	getsockname(descriptor, (struct sockaddr*)&bound, &boundLength);
	r_boundPort = ntohs(bound.sin_port);
	return descriptor;
}

// What one engine sent and received, and where its last packet went: the evidence when a session stalls.
struct LinkCounters {
	uint64_t packetsIn = 0;
	uint64_t packetsOut = 0;
	uint64_t bytes = 0; // both directions
	uint64_t sendFailures = 0;
	int lastSendError = 0;
	uint16_t lastDestinationPort = 0;
};

// Send everything the engine has ready; returns the engine's next wake time.
uint64_t flushEngine(fz_quic* p_quic, int p_socket, uint64_t p_now, LinkCounters& r_link) {
	uint8_t packet[2048];
	for (int round = 0; round < 64; round++) {
		size_t count = 0;
		uint32_t toAddress = 0;
		uint16_t toPort = 0;
		fz_quic_prepare(p_quic, p_now, packet, sizeof packet, &count, &toAddress, &toPort);
		if (count == 0) {
			break;
		}
		struct sockaddr_in destination{};
		destination.sin_family = AF_INET;
		destination.sin_addr.s_addr = htonl(toAddress);
		destination.sin_port = htons(toPort);
		r_link.lastDestinationPort = toPort;
		if (sendto(p_socket, packet, count, 0, (struct sockaddr*)&destination, sizeof destination) < 0) {
			r_link.sendFailures++;
			r_link.lastSendError = errno;
		} else {
			r_link.packetsOut++;
			r_link.bytes += count;
		}
	}
	return fz_quic_next_wake(p_quic, p_now);
}

bool startCrypto() {
	fz_set_fixed_time((int64_t)time(nullptr));
	fz_entropy_force_host(0);
	return fz_crypto_init() == 0;
}

// ---- the options and the summary of a load run ---------------------------------------------------------

// One player of the visibility gate: who it is and where it stands.
struct RosterEntry {
	uint32_t player = 0;
	int64_t positionMicrometres[3] = { 0, 0, 0 };
	uint32_t layer = 0;
};

struct LoadOptions {
	std::vector<RosterEntry> roster; // empty: a plain load run
	double travelMetresPerSecond = 5.0;
	uint32_t misplacedPlayer = 0; // the planted control: this bot stands beside its place
	bool stubInterest = false; // stub-server: send a peer only the cubes in its halo 0
	std::string certificateDirectory;
	std::string serverName = netphys::SERVER_LEAF_NAME;
	uint16_t serverPort = 7443;
	uint32_t zone = 7777;
	int sessions = 1;
	int entitiesPerSession = 20;
	double hertz = 15.0;
	double measureSeconds = 20.0;
	double warmupSeconds = 5.0;
	uint32_t firstGid = 1;
	uint32_t playerBase = 1000;
	bool resetWorld = false;
	bool sayHello = false; // the island authority takes nothing from a session before it has welcomed it
};

struct LoadSummary {
	int sessions = 0;
	int sessionsUp = 0;
	int entitiesPerSession = 0;
	double hertz = 0.0;
	double measureSeconds = 0.0;
	double handshakeMillisecondsMaximum = 0.0;
	int resetOutcome = -1;
	uint64_t grabsCommitted = 0;
	uint64_t grabsRefused = 0;
	uint64_t requestTimeouts = 0;
	uint64_t reconnects = 0;
	uint64_t statesSent = 0;
	uint64_t slotsMissed = 0;
	double statesPerSecond = 0.0;
	double latenessMicrosecondsMedian = 0.0;
	double latenessMicrosecondsP99 = 0.0;
	double latenessMicrosecondsMaximum = 0.0;
	uint64_t feedDatagrams = 0;
	double feedDatagramsPerSessionPerSecond = 0.0;
	uint64_t heldEntities = 0;
	double heldFeedHertzMean = 0.0;
	double heldFeedHertzMinimum = 0.0;
	double heldCommittedPerSecondTotal = 0.0;
	double heldCommittedPerEntityMean = 0.0;
};

std::string summaryJson(LoadSummary const& p_summary, LoadOptions const& p_options) {
	char line[2048];
	std::snprintf(line,
	              sizeof line,
	              "{\"tool\":\"netphys_loadclient\",\"zone\":%u,\"port\":%u,\"sessions\":%d,\"sessions_up\":%d,"
	              "\"entities\":%d,\"hertz\":%.3f,\"seconds\":%.3f,\"handshake_ms_max\":%.1f,\"reset_outcome\":%d,"
	              "\"grabs_committed\":%llu,\"grabs_refused\":%llu,\"request_timeouts\":%llu,\"reconnects\":%llu,"
	              "\"states_sent\":%llu,"
	              "\"states_per_second\":%.1f,\"slots_missed\":%llu,\"lateness_us_p50\":%.0f,"
	              "\"lateness_us_p99\":%.0f,\"lateness_us_max\":%.0f,\"feed_datagrams\":%llu,"
	              "\"feed_per_session_per_second\":%.1f,\"held_entities\":%llu,\"held_feed_hz_mean\":%.2f,"
	              "\"held_feed_hz_min\":%.2f,\"held_committed_per_second\":%.1f,"
	              "\"held_committed_per_entity_hz\":%.2f}",
	              p_options.zone,
	              (unsigned)p_options.serverPort,
	              p_summary.sessions,
	              p_summary.sessionsUp,
	              p_summary.entitiesPerSession,
	              p_summary.hertz,
	              p_summary.measureSeconds,
	              p_summary.handshakeMillisecondsMaximum,
	              p_summary.resetOutcome,
	              (unsigned long long)p_summary.grabsCommitted,
	              (unsigned long long)p_summary.grabsRefused,
	              (unsigned long long)p_summary.requestTimeouts,
	              (unsigned long long)p_summary.reconnects,
	              (unsigned long long)p_summary.statesSent,
	              p_summary.statesPerSecond,
	              (unsigned long long)p_summary.slotsMissed,
	              p_summary.latenessMicrosecondsMedian,
	              p_summary.latenessMicrosecondsP99,
	              p_summary.latenessMicrosecondsMaximum,
	              (unsigned long long)p_summary.feedDatagrams,
	              p_summary.feedDatagramsPerSessionPerSecond,
	              (unsigned long long)p_summary.heldEntities,
	              p_summary.heldFeedHertzMean,
	              p_summary.heldFeedHertzMinimum,
	              p_summary.heldCommittedPerSecondTotal,
	              p_summary.heldCommittedPerEntityMean);
	return line;
}

enum class Flag {
	CertificateDirectory,
	Port,
	Zone,
	Sessions,
	Entities,
	Hertz,
	Seconds,
	Warmup,
	FirstGid,
	PlayerBase,
	Reset,
	ServerName,
	Roster,
	TravelSpeed,
	Misplace,
	Interest,
	Hello
};

struct FlagName {
	const char* name;
	Flag flag;
	bool takesValue;
};

const FlagName FLAG_NAMES[] = {
	{ "--cert-dir", Flag::CertificateDirectory, true },
	{ "--port", Flag::Port, true },
	{ "--zone", Flag::Zone, true },
	{ "--sessions", Flag::Sessions, true },
	{ "--entities", Flag::Entities, true },
	{ "--hertz", Flag::Hertz, true },
	{ "--seconds", Flag::Seconds, true },
	{ "--warmup", Flag::Warmup, true },
	{ "--first-gid", Flag::FirstGid, true },
	{ "--player-base", Flag::PlayerBase, true },
	{ "--reset", Flag::Reset, false },
	{ "--server-name", Flag::ServerName, true },
	{ "--roster", Flag::Roster, true },
	{ "--travel-speed", Flag::TravelSpeed, true },
	{ "--misplace", Flag::Misplace, true },
	{ "--interest", Flag::Interest, false },
	{ "--hello", Flag::Hello, false },
};

// "player x y z layer" a line, in metres; blank lines and lines from '#' are skipped.
bool readRoster(const char* p_path, std::vector<RosterEntry>& r_roster) {
	std::ifstream file(p_path);
	std::string line;
	while (std::getline(file, line)) {
		if (line.empty() || line[0] == '#') {
			continue;
		}
		std::istringstream fields(line);
		RosterEntry entry;
		double metres[3] = { 0.0, 0.0, 0.0 };
		if (!(fields >> entry.player >> metres[0] >> metres[1] >> metres[2] >> entry.layer) || entry.player == 0 ||
		    entry.player > 0xffffffu) {
			std::fprintf(stderr, "netphys_loadclient: bad roster line: %s\n", line.c_str());
			return false;
		}
		for (int axis = 0; axis < 3; axis++) {
			entry.positionMicrometres[axis] = (int64_t)std::llround(metres[axis] * 1e6);
		}
		r_roster.push_back(entry);
	}
	return !r_roster.empty();
}

bool parseOptions(int p_count, char** p_arguments, int p_first, LoadOptions& r_options) {
	for (int index = p_first; index < p_count; index++) {
		const FlagName* match = nullptr;
		for (FlagName const& candidate : FLAG_NAMES) {
			if (std::strcmp(candidate.name, p_arguments[index]) == 0) {
				match = &candidate;
			}
		}
		if (match == nullptr || (match->takesValue && index + 1 >= p_count)) {
			std::fprintf(stderr, "netphys_loadclient: bad option %s\n", p_arguments[index]);
			return false;
		}
		const char* value = match->takesValue ? p_arguments[++index] : "";
		switch (match->flag) {
		case Flag::CertificateDirectory:
			r_options.certificateDirectory = value;
			break;
		case Flag::Port:
			r_options.serverPort = (uint16_t)std::strtoul(value, nullptr, 10);
			break;
		case Flag::Zone:
			r_options.zone = (uint32_t)std::strtoul(value, nullptr, 10);
			break;
		case Flag::Sessions:
			r_options.sessions = std::atoi(value);
			break;
		case Flag::Entities:
			r_options.entitiesPerSession = std::atoi(value);
			break;
		case Flag::Hertz:
			r_options.hertz = std::strtod(value, nullptr);
			break;
		case Flag::Seconds:
			r_options.measureSeconds = std::strtod(value, nullptr);
			break;
		case Flag::Warmup:
			r_options.warmupSeconds = std::strtod(value, nullptr);
			break;
		case Flag::FirstGid:
			r_options.firstGid = (uint32_t)std::strtoul(value, nullptr, 10);
			break;
		case Flag::PlayerBase:
			r_options.playerBase = (uint32_t)std::strtoul(value, nullptr, 10);
			break;
		case Flag::Reset:
			r_options.resetWorld = true;
			break;
		case Flag::ServerName:
			r_options.serverName = value;
			break;
		case Flag::Roster:
			if (!readRoster(value, r_options.roster)) {
				std::fprintf(stderr, "netphys_loadclient: cannot read the roster %s\n", value);
				return false;
			}
			break;
		case Flag::TravelSpeed:
			r_options.travelMetresPerSecond = std::strtod(value, nullptr);
			break;
		case Flag::Misplace:
			r_options.misplacedPlayer = (uint32_t)std::strtoul(value, nullptr, 10);
			break;
		case Flag::Interest:
			r_options.stubInterest = true;
			break;
		case Flag::Hello:
			r_options.sayHello = true;
			break;
		}
	}
	if (!r_options.roster.empty()) {
		r_options.sessions = (int)r_options.roster.size();
		r_options.entitiesPerSession = 1;
	}
	return !r_options.certificateDirectory.empty() && r_options.sessions > 0 && r_options.entitiesPerSession > 0 &&
	       r_options.hertz > 0.0 && r_options.measureSeconds > 0.0 && r_options.firstGid > 0 &&
	       r_options.travelMetresPerSecond > 0.0;
}

// ---- the bots -------------------------------------------------------------------------------------------

constexpr uint64_t REQUEST_TIMEOUT_MICROSECONDS = 400000;
constexpr int REQUEST_ATTEMPTS = 8;
constexpr uint64_t CONNECT_TIMEOUT_MICROSECONDS = 12000000;
constexpr uint64_t CONNECT_RETRY_MICROSECONDS = 2000000;
constexpr int CONNECT_ATTEMPTS = 4;
constexpr uint64_t HELLO_RETRY_MICROSECONDS = 250000;
constexpr uint64_t GRAB_TIMEOUT_MICROSECONDS = 20000000;
constexpr double HOLD_HEIGHT_METRES = 0.55;
constexpr double HOLD_CIRCLE_METRES = 0.05;
constexpr double HOLD_CIRCLE_HERTZ = 0.5;
constexpr double PI = 3.141592653589793;
constexpr double PLACED_METRES = 0.5; // how near its place a bot's cube must be fed back
constexpr double MISPLACED_METRES = 10.0; // how far --misplace puts a bot from its place
constexpr uint64_t TRAVEL_MARGIN_MICROSECONDS = 20000000; // past the time the longest way takes

double percentile(std::vector<uint32_t>& r_values, double p_fraction) {
	if (r_values.empty()) {
		return 0.0;
	}
	size_t index = (size_t)std::floor(p_fraction * (double)(r_values.size() - 1));
	std::nth_element(r_values.begin(), r_values.begin() + (std::ptrdiff_t)index, r_values.end());
	return (double)r_values[index];
}

struct HeldEntity {
	uint32_t gid = 0;
	bool held = false;
	uint64_t nextSendMicroseconds = 0;
	uint64_t feedPackets = 0;
	uint64_t firstHlc = 0;
	uint64_t lastHlc = 0;
	uint64_t firstSeenMicroseconds = 0;
	uint64_t lastSeenMicroseconds = 0;
};

// What a bot received of one other player's cubes while it measured.
struct PeerFeed {
	uint64_t packets = 0;
	uint64_t lastArrivalMicroseconds = 0;
};

struct BotSession {
	int socketDescriptor = -1;
	fz_quic* quic = nullptr;
	uint16_t localPort = 0;
	uint32_t player = 0;
	bool up = false;
	uint64_t upAtMicroseconds = 0;
	uint64_t token = 0; // the session a WELCOME gave it
	uint64_t helloSentMicroseconds = 0;
	uint64_t connectStartedMicroseconds = 0;
	int connectAttempts = 0;
	LinkCounters link;
	uint64_t nextWakeMicroseconds = 0;
	std::vector<HeldEntity> entities;
	bool requestPending = false;
	uint8_t requestAction = 0;
	uint32_t requestGid = 0;
	uint64_t requestSentMicroseconds = 0;
	int requestAttempts = 0;
	size_t nextGrabIndex = 0;
	uint64_t statesSent = 0;
	uint64_t slotsMissed = 0;
	uint64_t feedDatagrams = 0;
	uint64_t replies = 0;
	uint64_t requestTimeouts = 0;
	std::array<uint64_t, 256> grabOutcomes{};
	// A roster run only.
	bool ownCubeSeen = false;
	double ownCubeMetres[3] = { 0.0, 0.0, 0.0 }; // as the server last fed it back
	double departureMetres[3] = { 0.0, 0.0, 0.0 }; // where it was when the bot set out
	double positionErrorMetres = 0.0; // the largest while measuring
	std::map<uint32_t, PeerFeed> peersSeen; // by player
	std::vector<uint32_t> peerLatenessMicroseconds; // each gap between a peer's cubes, past one tick
	uint64_t bytesAtMeasureStart = 0;
	uint64_t bytesMeasured = 0;
};

enum class Phase { Connect, Reset, Grab, Stream, Done };

struct LoadRun {
	LoadOptions options;
	netphys::LeafSet const* leaves = nullptr;
	std::vector<BotSession> bots;
	Phase phase = Phase::Connect;
	uint64_t startMicroseconds = 0;
	uint64_t phaseDeadlineMicroseconds = 0;
	uint64_t streamStartMicroseconds = 0;
	uint64_t measureStartMicroseconds = 0;
	uint64_t measureEndMicroseconds = 0;
	uint64_t periodMicroseconds = 0;
	int resetOutcome = -1;
	std::vector<uint32_t> latenessMicroseconds;
};

bool insideMeasureWindow(LoadRun const& p_run, uint64_t p_now) {
	return p_run.measureStartMicroseconds != 0 && p_now >= p_run.measureStartMicroseconds &&
	       p_now < p_run.measureEndMicroseconds;
}

// Each held cube circles a few centimetres in the air above its seed slot in netphysd's 4-wide layout, so
// held cubes never touch. Godot frame (Y up): the slot is MuJoCo (x, y) -> Godot (x, -y).
void holdTarget(uint32_t p_gid, double p_seconds, double r_target[3]) {
	uint32_t index = p_gid - 1;
	uint32_t columnIndex = index % 4;
	uint32_t rowIndex = index / 4;
	double column = (double)columnIndex;
	double row = (double)rowIndex;
	double slotX = (column - 2.0) * 0.35 + 0.175;
	double slotY = (row - 2.0) * 0.35 + 0.175;
	double phase = 2.0 * PI * HOLD_CIRCLE_HERTZ * p_seconds + 0.7 * (double)index;
	r_target[0] = slotX + HOLD_CIRCLE_METRES * std::cos(phase);
	r_target[1] = HOLD_HEIGHT_METRES;
	r_target[2] = -slotY + HOLD_CIRCLE_METRES * std::sin(phase);
}

RosterEntry const* rosterEntryOf(LoadRun const& p_run, uint32_t p_player) {
	for (RosterEntry const& entry : p_run.options.roster) {
		if (entry.player == p_player) {
			return &entry;
		}
	}
	return nullptr;
}

double distanceMetres(double const (&p_from)[3], double const (&p_to)[3]) {
	return std::hypot(p_from[0] - p_to[0], p_from[1] - p_to[1], p_from[2] - p_to[2]);
}

// Where a roster bot is to stand; --misplace moves one bot's cube, not what is said of it.
void rosterPlace(RosterEntry const& p_entry, uint32_t p_misplacedPlayer, double (&r_place)[3]) {
	for (int axis = 0; axis < 3; axis++) {
		r_place[axis] = (double)p_entry.positionMicrometres[axis] / 1e6;
	}
	if (p_entry.player == p_misplacedPlayer) {
		r_place[2] += MISPLACED_METRES;
	}
}

// The hand of a roster bot: along a straight line to its place at the travel speed, then a small circle there, so
// that the cube stays awake and is fed.
void travelTarget(LoadRun const& p_run, BotSession const& p_bot, double p_seconds, double (&r_target)[3]) {
	double place[3];
	rosterPlace(*rosterEntryOf(p_run, p_bot.player), p_run.options.misplacedPlayer, place);
	double way = distanceMetres(p_bot.departureMetres, place);
	double done = way > 0.0 ? std::min(p_seconds * p_run.options.travelMetresPerSecond / way, 1.0) : 1.0;
	double phase = 2.0 * PI * HOLD_CIRCLE_HERTZ * p_seconds;
	for (int axis = 0; axis < 3; axis++) {
		r_target[axis] = p_bot.departureMetres[axis] + (place[axis] - p_bot.departureMetres[axis]) * done;
	}
	r_target[0] += HOLD_CIRCLE_METRES * std::cos(phase);
	r_target[2] += HOLD_CIRCLE_METRES * std::sin(phase);
}

bool everyBotArrived(LoadRun const& p_run) {
	for (BotSession const& bot : p_run.bots) {
		double place[3];
		rosterPlace(*rosterEntryOf(p_run, bot.player), p_run.options.misplacedPlayer, place);
		if (bot.up && (!bot.ownCubeSeen || distanceMetres(bot.ownCubeMetres, place) > PLACED_METRES)) {
			return false;
		}
	}
	return true;
}

void flushBot(BotSession& r_bot, uint64_t p_now) {
	r_bot.nextWakeMicroseconds = flushEngine(r_bot.quic, r_bot.socketDescriptor, p_now, r_bot.link);
}

void sendRequest(BotSession& r_bot, uint8_t p_action, uint32_t p_zone, uint32_t p_gid, uint64_t p_now) {
	uint8_t request[netphys::WIRE_REQUEST_BYTES];
	netphys::encodeRequest(netphys::WireRequest{ p_action, p_zone, p_gid, r_bot.player }, request);
	fz_quic_send_datagram(r_bot.quic, request, sizeof request);
	flushBot(r_bot, p_now);
	r_bot.requestPending = true;
	r_bot.requestAction = p_action;
	r_bot.requestGid = p_gid;
	r_bot.requestSentMicroseconds = p_now;
	r_bot.requestAttempts++;
}

void sayHello(LoadRun const& p_run, BotSession& r_bot, uint64_t p_now) {
	if (r_bot.helloSentMicroseconds != 0 && p_now - r_bot.helloSentMicroseconds < HELLO_RETRY_MICROSECONDS) {
		return;
	}
	uint8_t bytes[netphys::ENTITY_PACKET_BYTES];
	island_authority::encode_session(island_authority::COMMAND_HELLO,
	                                 island_authority::SessionCommand{ p_run.options.zone, r_bot.player, 0 },
	                                 bytes);
	fz_quic_send_datagram(r_bot.quic, bytes, sizeof bytes);
	flushBot(r_bot, p_now);
	r_bot.helloSentMicroseconds = p_now;
}

// p_outcome is the reply's outcome byte, or -1 when every attempt timed out.
void finishRequest(LoadRun& r_run, BotSession& r_bot, int p_outcome) {
	r_bot.requestPending = false;
	r_bot.requestAttempts = 0;
	if (p_outcome < 0) {
		r_bot.requestTimeouts++;
	}
	switch (r_bot.requestAction) {
	case ACTION_RESET:
		r_run.resetOutcome = p_outcome;
		break;
	case netphys::OP_GRAB:
		if (p_outcome >= 0) {
			r_bot.grabOutcomes[(size_t)p_outcome]++;
			r_bot.entities[r_bot.nextGrabIndex].held = p_outcome == netphys::OUT_COMMITTED;
		}
		r_bot.nextGrabIndex++;
		break;
	default:
		break;
	}
}

void sendState(LoadRun const& p_run, BotSession& r_bot, HeldEntity const& p_entity, uint64_t p_now) {
	netphys::EntityPacket packet;
	packet.gid = p_entity.gid;
	double target[3];
	double seconds = (double)(p_now - p_run.streamStartMicroseconds) / 1e6;
	if (p_run.options.roster.empty()) {
		holdTarget(p_entity.gid, seconds, target);
	} else {
		travelTarget(p_run, r_bot, seconds, target);
		// The guest dead-reckons the hand between pushes, so a travelling hand says how fast it goes.
		double next[3];
		travelTarget(p_run, r_bot, seconds + 1.0 / (double)netphys::TICK_HZ, next);
		for (int axis = 0; axis < 3; axis++) {
			packet.vel[axis] =
			    netphys_velocity_code_from_um_per_tick((int64_t)std::llround((next[axis] - target[axis]) * 1e6));
		}
	}
	for (int axis = 0; axis < 3; axis++) {
		packet.posUm[axis] = (int64_t)std::llround(target[axis] * 1e6);
	}
	packet.hlc = r_bot.statesSent;
	packet.classOwner = ((uint32_t)CLASS_PROP << 24) | (r_bot.player & 0xffffffu);
	packet.subIndex = p_run.options.zone;
	uint8_t bytes[netphys::ENTITY_PACKET_BYTES];
	netphys::encodeEntityPacket(packet, bytes);
	fz_quic_send_datagram(r_bot.quic, bytes, sizeof bytes);
	flushBot(r_bot, p_now);
}

// What a roster bot makes of a cube on the feed: its own tells where it stands, another player's that it is seen.
void observeCube(LoadRun const& p_run, BotSession& r_bot, netphys::EntityPacket const& p_packet, uint64_t p_now) {
	uint32_t owner = p_packet.classOwner & 0xffffffu;
	bool measuring = insideMeasureWindow(p_run, p_now);
	if (p_packet.gid == r_bot.entities.front().gid && p_packet.subIndex == p_run.options.zone) {
		for (int axis = 0; axis < 3; axis++) {
			r_bot.ownCubeMetres[axis] = (double)p_packet.posUm[axis] / 1e6;
		}
		r_bot.ownCubeSeen = true;
		if (measuring) {
			double place[3];
			rosterPlace(*rosterEntryOf(p_run, r_bot.player), 0, place);
			r_bot.positionErrorMetres = std::max(r_bot.positionErrorMetres, distanceMetres(r_bot.ownCubeMetres, place));
		}
		return;
	}
	if (!measuring || owner == 0 || owner == r_bot.player) {
		return;
	}
	PeerFeed& peer = r_bot.peersSeen[owner];
	if (peer.packets > 0) {
		uint64_t gap = p_now - peer.lastArrivalMicroseconds;
		r_bot.peerLatenessMicroseconds.push_back(
		    gap > netphys::TICK_PERIOD_US ? (uint32_t)(gap - netphys::TICK_PERIOD_US) : 0);
	}
	peer.packets++;
	peer.lastArrivalMicroseconds = p_now;
}

void handleBotDatagram(LoadRun& r_run, BotSession& r_bot, const uint8_t* p_bytes, size_t p_length, uint64_t p_now) {
	switch (p_length) {
	case netphys::WIRE_REPLY_BYTES: {
		uint8_t outcome = 0;
		uint32_t gid = 0;
		if (!netphys::decodeReply(p_bytes, outcome, gid) || outcome == netphys::ANSWER_PENDING) {
			break; // its real answer comes later
		}
		r_bot.replies++;
		if (r_bot.requestPending && gid == r_bot.requestGid) {
			finishRequest(r_run, r_bot, outcome);
		}
		break;
	}
	case netphys::ENTITY_PACKET_BYTES: {
		island_authority::SessionCommand welcome;
		if (island_authority::decode_session(p_bytes, p_length, island_authority::COMMAND_WELCOME, welcome)) {
			r_bot.token = welcome.token;
			break;
		}
		netphys::EntityPacket packet;
		// A cube frame. An island heartbeat is 100 bytes too, and is not one.
		if (!netphys::decodeEntityPacket(p_bytes, packet) || (packet.classOwner >> 24) != CLASS_PROP) {
			break;
		}
		if (!r_run.options.roster.empty()) {
			observeCube(r_run, r_bot, packet, p_now);
		}
		if (!insideMeasureWindow(r_run, p_now)) {
			break;
		}
		r_bot.feedDatagrams++;
		uint32_t firstOwnGid = r_bot.entities.front().gid;
		if (packet.subIndex != r_run.options.zone || packet.gid < firstOwnGid ||
		    packet.gid - firstOwnGid >= (uint32_t)r_bot.entities.size()) {
			break;
		}
		HeldEntity& entity = r_bot.entities[packet.gid - firstOwnGid];
		if (entity.feedPackets == 0) {
			entity.firstHlc = packet.hlc;
			entity.firstSeenMicroseconds = p_now;
		}
		entity.feedPackets++;
		entity.lastHlc = packet.hlc;
		entity.lastSeenMicroseconds = p_now;
		break;
	}
	default:
		break;
	}
}

// Keeps every datagram of a packet: the engine itself keeps one.
void keepDatagram(void* p_context, const uint8_t* p_bytes, size_t p_count) {
	((std::vector<std::vector<uint8_t>>*)p_context)->emplace_back(p_bytes, p_bytes + p_count);
}

// Read every queued packet, and take the datagrams of each at the time it was read.
void drainBot(LoadRun& r_run, BotSession& r_bot, uint64_t p_now) {
	uint8_t packet[2048];
	std::vector<std::vector<uint8_t>> datagrams;
	fz_quic_set_datagram_receiver(r_bot.quic, keepDatagram, &datagrams);
	for (int round = 0; round < 1024; round++) {
		struct sockaddr_in source{};
		socklen_t sourceLength = sizeof source;
		ssize_t received =
		    recvfrom(r_bot.socketDescriptor, packet, sizeof packet, 0, (struct sockaddr*)&source, &sourceLength);
		if (received <= 0) {
			break;
		}
		r_bot.link.packetsIn++;
		r_bot.link.bytes += (uint64_t)received;
		fz_quic_incoming(r_bot.quic,
		                 packet,
		                 (size_t)received,
		                 ntohl(source.sin_addr.s_addr),
		                 ntohs(source.sin_port),
		                 LOOPBACK_ADDRESS,
		                 r_bot.localPort,
		                 p_now);
		for (std::vector<uint8_t> const& datagram : datagrams) {
			handleBotDatagram(r_run, r_bot, datagram.data(), datagram.size(), p_now);
		}
		datagrams.clear();
	}
	fz_quic_set_datagram_receiver(r_bot.quic, nullptr, nullptr);
	flushBot(r_bot, p_now);
}

// A fresh socket and client engine, connected to the server.
bool connectBot(LoadRun const& p_run, BotSession& r_bot, uint64_t p_now) {
	netphys::LeafSet const& leaves = *p_run.leaves;
	r_bot.socketDescriptor = openLoopbackSocket(0, r_bot.localPort);
	if (r_bot.socketDescriptor < 0) {
		return false;
	}
	r_bot.quic = fz_quic_new(0, leaves.clientCertificate.c_str(), leaves.clientKey.c_str(), leaves.root.c_str(), p_now);
	if (r_bot.quic == nullptr ||
	    fz_quic_connect(
	        r_bot.quic, LOOPBACK_ADDRESS, p_run.options.serverPort, p_run.options.serverName.c_str(), p_now) != 0) {
		return false;
	}
	r_bot.connectStartedMicroseconds = p_now;
	r_bot.connectAttempts++;
	flushBot(r_bot, p_now);
	return true;
}

// A session that is not up after CONNECT_RETRY_MICROSECONDS starts again on a new socket, and says why.
void reconnectStalledBots(LoadRun& r_run, uint64_t p_now) {
	for (size_t index = 0; index < r_run.bots.size(); index++) {
		BotSession& bot = r_run.bots[index];
		if (bot.up || bot.connectAttempts >= CONNECT_ATTEMPTS ||
		    p_now - bot.connectStartedMicroseconds < CONNECT_RETRY_MICROSECONDS) {
			continue;
		}
		std::fprintf(stderr,
		             "netphys_loadclient: session %zu (port %u) is not up after %.1f s: state %d, %llu packets in, "
		             "%llu out, %llu sends failed (last errno %d); connecting again\n",
		             index,
		             (unsigned)bot.localPort,
		             (double)(p_now - bot.connectStartedMicroseconds) / 1e6,
		             fz_quic_session(bot.quic),
		             (unsigned long long)bot.link.packetsIn,
		             (unsigned long long)bot.link.packetsOut,
		             (unsigned long long)bot.link.sendFailures,
		             bot.link.lastSendError);
		fz_quic_free(bot.quic);
		close(bot.socketDescriptor);
		bot.link = LinkCounters{};
		if (!connectBot(r_run, bot, p_now)) {
			bot.connectAttempts = CONNECT_ATTEMPTS;
		}
	}
}

bool openBots(LoadRun& r_run, uint64_t p_now) {
	LoadOptions const& options = r_run.options;
	r_run.bots.resize((size_t)options.sessions);
	for (int index = 0; index < options.sessions; index++) {
		BotSession& bot = r_run.bots[(size_t)index];
		if (!connectBot(r_run, bot, p_now)) {
			return false;
		}
		bot.player =
		    options.roster.empty() ? options.playerBase + (uint32_t)index : options.roster[(size_t)index].player;
		bot.entities.resize((size_t)options.entitiesPerSession);
		for (int entityIndex = 0; entityIndex < options.entitiesPerSession; entityIndex++) {
			bot.entities[(size_t)entityIndex].gid =
			    options.firstGid + (uint32_t)(index * options.entitiesPerSession + entityIndex);
		}
	}
	return true;
}

void startMeasuringAfterWarmup(LoadRun& r_run, uint64_t p_now) {
	r_run.measureStartMicroseconds = p_now + (uint64_t)(r_run.options.warmupSeconds * 1e6);
	r_run.measureEndMicroseconds = r_run.measureStartMicroseconds + (uint64_t)(r_run.options.measureSeconds * 1e6);
}

// Stagger every bot's cubes evenly over one period, so the offered load is smooth.
void scheduleStream(LoadRun& r_run, uint64_t p_now) {
	size_t botCount = r_run.bots.size();
	size_t entityCount = (size_t)r_run.options.entitiesPerSession;
	r_run.streamStartMicroseconds = p_now;
	if (r_run.options.roster.empty()) {
		startMeasuringAfterWarmup(r_run, p_now);
	} else {
		double longestWay = 0.0;
		for (BotSession& bot : r_run.bots) {
			std::copy(std::begin(bot.ownCubeMetres), std::end(bot.ownCubeMetres), std::begin(bot.departureMetres));
			double place[3];
			rosterPlace(*rosterEntryOf(r_run, bot.player), r_run.options.misplacedPlayer, place);
			longestWay = std::max(longestWay, distanceMetres(bot.departureMetres, place));
		}
		r_run.phaseDeadlineMicroseconds =
		    p_now + (uint64_t)(longestWay / r_run.options.travelMetresPerSecond * 1e6) + TRAVEL_MARGIN_MICROSECONDS;
	}
	for (size_t botIndex = 0; botIndex < botCount; botIndex++) {
		for (size_t entityIndex = 0; entityIndex < entityCount; entityIndex++) {
			uint64_t slot = (uint64_t)(entityIndex * botCount + botIndex);
			r_run.bots[botIndex].entities[entityIndex].nextSendMicroseconds =
			    p_now + slot * r_run.periodMicroseconds / (uint64_t)(botCount * entityCount);
		}
	}
	r_run.latenessMicroseconds.reserve((size_t)((double)(botCount * entityCount) * r_run.options.hertz *
	                                            (r_run.options.warmupSeconds + r_run.options.measureSeconds + 1.0)));
}

void sendDueStates(LoadRun& r_run, BotSession& r_bot, uint64_t p_now) {
	for (HeldEntity& entity : r_bot.entities) {
		if (!entity.held || entity.nextSendMicroseconds > p_now) {
			continue;
		}
		while (entity.nextSendMicroseconds + r_run.periodMicroseconds <= p_now) {
			entity.nextSendMicroseconds += r_run.periodMicroseconds;
			r_bot.slotsMissed++;
		}
		sendState(r_run, r_bot, entity, p_now);
		if (insideMeasureWindow(r_run, p_now)) {
			r_bot.statesSent++;
			r_run.latenessMicroseconds.push_back((uint32_t)(p_now - entity.nextSendMicroseconds));
		}
		entity.nextSendMicroseconds += r_run.periodMicroseconds;
	}
}

void advancePhase(LoadRun& r_run, uint64_t p_now) {
	switch (r_run.phase) {
	case Phase::Connect: {
		bool allUp = true;
		for (BotSession& bot : r_run.bots) {
			if (!bot.up && fz_quic_session(bot.quic) == FZ_WT_UP) {
				bot.up = true;
				bot.upAtMicroseconds = p_now;
			}
			if (r_run.options.sayHello && bot.up && bot.token == 0) {
				sayHello(r_run, bot, p_now);
			}
			allUp = allUp && bot.up && (!r_run.options.sayHello || bot.token != 0);
		}
		reconnectStalledBots(r_run, p_now);
		if (allUp || p_now >= r_run.phaseDeadlineMicroseconds) {
			r_run.phase = r_run.options.resetWorld ? Phase::Reset : Phase::Grab;
			r_run.phaseDeadlineMicroseconds = p_now + GRAB_TIMEOUT_MICROSECONDS;
			if (r_run.options.resetWorld && r_run.bots.front().up) {
				sendRequest(r_run.bots.front(), ACTION_RESET, r_run.options.zone, 0, p_now);
			}
		}
		break;
	}
	case Phase::Reset:
		if (!r_run.bots.front().requestPending) {
			r_run.phase = Phase::Grab;
		}
		break;
	case Phase::Grab: {
		bool allDone = true;
		for (BotSession& bot : r_run.bots) {
			if (!bot.up) {
				continue;
			}
			if (!bot.requestPending && bot.nextGrabIndex < bot.entities.size()) {
				sendRequest(bot, netphys::OP_GRAB, r_run.options.zone, bot.entities[bot.nextGrabIndex].gid, p_now);
			}
			allDone = allDone && bot.nextGrabIndex >= bot.entities.size();
			// A roster bot sets out from where its cube is, so it waits to be told.
			allDone = allDone && (r_run.options.roster.empty() || bot.ownCubeSeen || !bot.entities.front().held);
		}
		if (allDone || p_now >= r_run.phaseDeadlineMicroseconds) {
			r_run.phase = Phase::Stream;
			scheduleStream(r_run, p_now);
		}
		break;
	}
	case Phase::Stream:
		for (BotSession& bot : r_run.bots) {
			if (bot.up) {
				sendDueStates(r_run, bot, p_now);
			}
		}
		if (r_run.measureEndMicroseconds == 0) {
			// Bots that never arrive are measured too: their observations then say that they are not placed.
			if (everyBotArrived(r_run) || p_now >= r_run.phaseDeadlineMicroseconds) {
				startMeasuringAfterWarmup(r_run, p_now);
			}
			break;
		}
		for (BotSession& bot : r_run.bots) {
			if (bot.bytesAtMeasureStart == 0 && p_now >= r_run.measureStartMicroseconds) {
				bot.bytesAtMeasureStart = bot.link.bytes;
			}
		}
		if (p_now >= r_run.measureEndMicroseconds) {
			for (BotSession& bot : r_run.bots) {
				bot.bytesMeasured = bot.link.bytes - bot.bytesAtMeasureStart;
			}
			r_run.phase = Phase::Done;
		}
		break;
	case Phase::Done:
		break;
	}
}

void retryRequests(LoadRun& r_run, uint64_t p_now) {
	for (BotSession& bot : r_run.bots) {
		if (!bot.requestPending || p_now - bot.requestSentMicroseconds < REQUEST_TIMEOUT_MICROSECONDS) {
			continue;
		}
		if (bot.requestAttempts >= REQUEST_ATTEMPTS) {
			finishRequest(r_run, bot, -1);
			continue;
		}
		sendRequest(bot, bot.requestAction, r_run.options.zone, bot.requestGid, p_now);
	}
}

uint64_t nextDeadline(LoadRun const& p_run, uint64_t p_now) {
	uint64_t deadline = p_now + 2000;
	for (BotSession const& bot : p_run.bots) {
		deadline = std::min(deadline, bot.nextWakeMicroseconds);
		if (bot.requestPending) {
			deadline = std::min(deadline, bot.requestSentMicroseconds + REQUEST_TIMEOUT_MICROSECONDS);
		}
		if (p_run.phase != Phase::Stream) {
			continue;
		}
		for (HeldEntity const& entity : bot.entities) {
			if (entity.held) {
				deadline = std::min(deadline, entity.nextSendMicroseconds);
			}
		}
	}
	return deadline;
}

void waitForTraffic(LoadRun& r_run, std::vector<struct pollfd>& r_polls, uint64_t p_now) {
	uint64_t deadline = nextDeadline(r_run, p_now);
	uint64_t waitMicroseconds = deadline > p_now ? deadline - p_now : 0;
	struct timespec timeout{};
	timeout.tv_sec = (time_t)(waitMicroseconds / 1000000ull);
	timeout.tv_nsec = (long)(waitMicroseconds % 1000000ull) * 1000L;
	for (struct pollfd& entry : r_polls) {
		entry.revents = 0;
	}
	int ready = ppoll(r_polls.data(), (nfds_t)r_polls.size(), &timeout, nullptr);
	uint64_t now = monotonicMicroseconds();
	for (size_t index = 0; index < r_polls.size() && ready > 0; index++) {
		if ((r_polls[index].revents & POLLIN) != 0) {
			drainBot(r_run, r_run.bots[index], now);
		}
	}
	for (BotSession& bot : r_run.bots) {
		if (bot.nextWakeMicroseconds <= now) {
			flushBot(bot, now);
		}
	}
}

LoadSummary summarize(LoadRun& r_run) {
	LoadSummary summary;
	LoadOptions const& options = r_run.options;
	summary.sessions = options.sessions;
	summary.entitiesPerSession = options.entitiesPerSession;
	summary.hertz = options.hertz;
	summary.measureSeconds = options.measureSeconds;
	summary.resetOutcome = r_run.resetOutcome;
	double feedHertzSum = 0.0;
	double committedPerEntitySum = 0.0;
	summary.heldFeedHertzMinimum = -1.0;
	for (BotSession const& bot : r_run.bots) {
		if (bot.up) {
			summary.sessionsUp++;
			summary.handshakeMillisecondsMaximum = std::max(
			    summary.handshakeMillisecondsMaximum, (double)(bot.upAtMicroseconds - r_run.startMicroseconds) / 1e3);
		}
		summary.grabsCommitted += bot.grabOutcomes[netphys::OUT_COMMITTED];
		for (size_t outcome = 1; outcome < bot.grabOutcomes.size(); outcome++) {
			summary.grabsRefused += bot.grabOutcomes[outcome];
		}
		summary.requestTimeouts += bot.requestTimeouts;
		summary.reconnects += (uint64_t)(bot.connectAttempts - 1);
		summary.statesSent += bot.statesSent;
		summary.slotsMissed += bot.slotsMissed;
		summary.feedDatagrams += bot.feedDatagrams;
		for (HeldEntity const& entity : bot.entities) {
			if (!entity.held) {
				continue;
			}
			summary.heldEntities++;
			double feedHertz = (double)entity.feedPackets / options.measureSeconds;
			feedHertzSum += feedHertz;
			summary.heldFeedHertzMinimum =
			    summary.heldFeedHertzMinimum < 0.0 ? feedHertz : std::min(summary.heldFeedHertzMinimum, feedHertz);
			double seenSeconds = (double)(entity.lastSeenMicroseconds - entity.firstSeenMicroseconds) / 1e6;
			double committedPerSecond =
			    seenSeconds > 0.0 ? (double)(entity.lastHlc - entity.firstHlc) / seenSeconds : 0.0;
			committedPerEntitySum += committedPerSecond;
			summary.heldCommittedPerSecondTotal += committedPerSecond;
		}
	}
	summary.heldFeedHertzMinimum = std::max(summary.heldFeedHertzMinimum, 0.0);
	if (summary.heldEntities > 0) {
		summary.heldFeedHertzMean = feedHertzSum / (double)summary.heldEntities;
		summary.heldCommittedPerEntityMean = committedPerEntitySum / (double)summary.heldEntities;
	}
	summary.statesPerSecond = (double)summary.statesSent / options.measureSeconds;
	if (summary.sessionsUp > 0) {
		summary.feedDatagramsPerSessionPerSecond =
		    (double)summary.feedDatagrams / (double)summary.sessionsUp / options.measureSeconds;
	}
	summary.latenessMicrosecondsMedian = percentile(r_run.latenessMicroseconds, 0.5);
	summary.latenessMicrosecondsP99 = percentile(r_run.latenessMicroseconds, 0.99);
	summary.latenessMicrosecondsMaximum = percentile(r_run.latenessMicroseconds, 1.0);
	return summary;
}

// ---- the visibility gate's input ------------------------------------------------------------------------

struct RosterResult {
	std::vector<netphys::visgate::BotObservation> observations;
	std::vector<double> positionErrorMetres;
	std::vector<bool> placed;
	netphys::visgate::Verdict verdict;

	bool everyBotPlaced() const { return std::find(placed.begin(), placed.end(), false) == placed.end(); }
};

RosterResult judgeRoster(LoadRun& r_run) {
	RosterResult result;
	double seconds = r_run.options.measureSeconds;
	for (BotSession& bot : r_run.bots) {
		RosterEntry const& entry = *rosterEntryOf(r_run, bot.player);
		netphys::visgate::BotObservation seen;
		seen.player = bot.player;
		seen.point = netphys::visgate::Point{ entry.positionMicrometres[0],
			                                  entry.positionMicrometres[1],
			                                  entry.positionMicrometres[2] };
		seen.layer = entry.layer;
		seen.connected = bot.up;
		seen.welcomeUs = bot.up ? std::max<uint64_t>(bot.upAtMicroseconds - r_run.startMicroseconds, 1) : 0;
		uint64_t peerPackets = 0;
		for (std::pair<const uint32_t, PeerFeed> const& peer : bot.peersSeen) {
			seen.observedOwners.push_back(peer.first);
			peerPackets += peer.second.packets;
		}
		seen.latenessUsP99 = (uint64_t)percentile(bot.peerLatenessMicroseconds, 0.99);
		seen.latenessUsMax = (uint64_t)percentile(bot.peerLatenessMicroseconds, 1.0);
		// A bot with nobody in its halo is judged by the feed of its own cube.
		HeldEntity const& own = bot.entities.front();
		seen.feedHzMean = bot.peersSeen.empty() ? (double)own.feedPackets / seconds
		                                        : (double)peerPackets / (double)bot.peersSeen.size() / seconds;
		seen.bytesPerSecond = (double)bot.bytesMeasured / seconds;
		result.observations.push_back(seen);
		result.positionErrorMetres.push_back(bot.positionErrorMetres);
		result.placed.push_back(own.held && own.feedPackets > 0 && bot.positionErrorMetres <= PLACED_METRES);
	}
	result.verdict = netphys::visgate::judge(result.observations, netphys::visgate::PassMarks{});
	return result;
}

std::string rosterJson(RosterResult const& p_result, std::string const& p_load) {
	netphys::visgate::Verdict const& verdict = p_result.verdict;
	std::ostringstream line;
	line << "{\"placed\":" << (p_result.everyBotPlaced() ? "true" : "false") << ",\"vis_gate\":\""
	     << (!p_result.everyBotPlaced() ? "unsound" : (verdict.pass() ? "pass" : "fail"))
	     << "\",\"vis_exact\":" << verdict.visExactFraction << ",\"viewers\":" << verdict.viewers
	     << ",\"viewers_missing_a_peer\":" << verdict.viewerMisses
	     << ",\"viewers_seeing_too_much\":" << verdict.viewerExtras
	     << ",\"lateness_us_p99_max\":" << verdict.latenessUsP99Max
	     << ",\"bytes_per_player_per_second_max\":" << verdict.bytesPerPlayerPerSecondMax
	     << ",\"feed_hz_min\":" << verdict.feedHzMinSeen << ",\"bots\":[";
	for (size_t index = 0; index < p_result.observations.size(); index++) {
		netphys::visgate::BotObservation const& bot = p_result.observations[index];
		line << (index == 0 ? "" : ",") << "{\"player\":" << bot.player << ",\"point_um\":[" << bot.point.x << ","
		     << bot.point.y << "," << bot.point.z << "],\"layer\":" << bot.layer
		     << ",\"placed\":" << (p_result.placed[index] ? "true" : "false")
		     << ",\"position_error_m\":" << p_result.positionErrorMetres[index]
		     << ",\"connected\":" << (bot.connected ? "true" : "false") << ",\"welcome_us\":" << bot.welcomeUs
		     << ",\"observed\":[";
		for (size_t peer = 0; peer < bot.observedOwners.size(); peer++) {
			line << (peer == 0 ? "" : ",") << bot.observedOwners[peer];
		}
		line << "],\"lateness_us_p99\":" << bot.latenessUsP99 << ",\"lateness_us_max\":" << bot.latenessUsMax
		     << ",\"feed_hz_mean\":" << bot.feedHzMean << ",\"bytes_per_second\":" << bot.bytesPerSecond << "}";
	}
	line << "],\"load\":" << p_load << "}";
	return line.str();
}

bool runLoad(LoadOptions const& p_options,
             netphys::LeafSet const& p_leaves,
             LoadSummary& r_summary,
             RosterResult* r_roster = nullptr) {
	LoadRun run;
	run.options = p_options;
	run.periodMicroseconds = (uint64_t)std::llround(1e6 / p_options.hertz);
	run.startMicroseconds = monotonicMicroseconds();
	run.phaseDeadlineMicroseconds = run.startMicroseconds + CONNECT_TIMEOUT_MICROSECONDS;
	run.leaves = &p_leaves;
	if (!openBots(run, run.startMicroseconds)) {
		std::fprintf(stderr, "netphys_loadclient: cannot open %d sessions\n", p_options.sessions);
		return false;
	}
	std::vector<struct pollfd> polls(run.bots.size());
	for (size_t index = 0; index < run.bots.size(); index++) {
		polls[index].fd = run.bots[index].socketDescriptor;
		polls[index].events = POLLIN;
	}
	while (run.phase != Phase::Done && g_stopRequested == 0) {
		uint64_t now = monotonicMicroseconds();
		advancePhase(run, now);
		retryRequests(run, now);
		for (size_t index = 0; index < run.bots.size(); index++) {
			polls[index].fd = run.bots[index].socketDescriptor;
		}
		waitForTraffic(run, polls, now);
	}
	r_summary = summarize(run);
	if (r_roster != nullptr && !p_options.roster.empty()) {
		*r_roster = judgeRoster(run);
	}
	for (BotSession& bot : run.bots) {
		fz_quic_free(bot.quic);
		close(bot.socketDescriptor);
	}
	return true;
}

// ---- the stub server: the self-test's stand-in for netphysd's edge ----------------------------------

struct StubEntity {
	bool grabbed = false;
	int64_t positionMicrometres[3] = { 0, 0, 0 };
	uint64_t states = 0;
	uint64_t firstMicroseconds = 0;
	uint64_t lastMicroseconds = 0;
};

struct StubPeer {
	fz_quic* quic = nullptr;
	uint16_t port = 0;
	uint32_t player = 0;
	bool up = false;
	uint64_t nextWakeMicroseconds = 0;
	LinkCounters link;
	std::map<uint32_t, StubEntity> entities;
};

struct StubPeerReport {
	unsigned port = 0;
	int up = 0;
	unsigned grabbed = 0;
	unsigned streamed = 0;
	unsigned long long states = 0;
	double totalRate = 0.0;
	double minimumEntityRate = 0.0;
	double maximumEntityRate = 0.0;
};

void replyFromStub(StubPeer& r_peer, int p_socket, uint8_t p_outcome, uint32_t p_gid, uint64_t p_now) {
	uint8_t reply[netphys::WIRE_REPLY_BYTES];
	netphys::encodeReply(p_outcome, p_gid, reply);
	fz_quic_send_datagram(r_peer.quic, reply, sizeof reply);
	r_peer.nextWakeMicroseconds = flushEngine(r_peer.quic, p_socket, p_now, r_peer.link);
}

void handleStubDatagram(StubPeer& r_peer, int p_socket, const uint8_t* p_bytes, size_t p_length, uint64_t p_now) {
	switch (p_length) {
	case netphys::WIRE_REQUEST_BYTES: {
		netphys::WireRequest request;
		netphys::decodeRequest(p_bytes, request);
		switch (request.action) {
		case netphys::OP_GRAB:
			r_peer.entities[request.gid].grabbed = true;
			r_peer.player = request.player;
			replyFromStub(r_peer, p_socket, netphys::OUT_COMMITTED, request.gid, p_now);
			break;
		case ACTION_RESET:
			replyFromStub(r_peer, p_socket, netphys::OUT_COMMITTED, 0, p_now);
			break;
		default:
			replyFromStub(r_peer, p_socket, netphys::OUT_DENIED, request.gid, p_now);
			break;
		}
		break;
	}
	case netphys::ENTITY_PACKET_BYTES: {
		netphys::EntityPacket packet;
		if (!netphys::decodeEntityPacket(p_bytes, packet)) {
			break;
		}
		if (!r_peer.entities.contains(packet.gid) || !r_peer.entities.at(packet.gid).grabbed) {
			break;
		}
		StubEntity& entity = r_peer.entities.at(packet.gid);
		if (entity.states == 0) {
			entity.firstMicroseconds = p_now;
		}
		entity.states++;
		entity.lastMicroseconds = p_now;
		std::copy(std::begin(packet.posUm), std::end(packet.posUm), std::begin(entity.positionMicrometres));
		break;
	}
	default:
		break;
	}
}

// Whether p_receiver's first cube, which is where that player stands, has p_entity in its halo 0.
bool inStubInterest(StubPeer const& p_receiver, StubEntity const& p_entity) {
	if (p_receiver.entities.empty()) {
		return false;
	}
	int64_t const(&from)[3] = p_receiver.entities.begin()->second.positionMicrometres;
	int64_t const(&to)[3] = p_entity.positionMicrometres;
	return netphys::vischeck::withinUm(netphys::vischeck::Point{ from[0], from[1], from[2] },
	                                   netphys::vischeck::Point{ to[0], to[1], to[2] },
	                                   netphys::vischeck::HALO0_ENTER_UM);
}

// Like netphysd: every tick, every grabbed cube goes to every peer, each datagram flushed before the next. With
// p_interest a peer gets only the cubes in its halo 0, which is what the visibility gate asks of a server.
void broadcastStubFeed(std::map<uint64_t, StubPeer>& r_peers,
                       int p_socket,
                       uint32_t p_zone,
                       bool p_interest,
                       uint64_t p_now) {
	for (std::pair<const uint64_t, StubPeer>& holder : r_peers) {
		for (std::pair<const uint32_t, StubEntity>& held : holder.second.entities) {
			if (!held.second.grabbed) {
				continue;
			}
			netphys::EntityPacket packet;
			packet.gid = held.first;
			packet.hlc = held.second.states;
			packet.classOwner = ((uint32_t)CLASS_PROP << 24) | (holder.second.player & 0xffffffu);
			packet.subIndex = p_zone;
			std::copy(std::begin(held.second.positionMicrometres),
			          std::end(held.second.positionMicrometres),
			          std::begin(packet.posUm));
			uint8_t bytes[netphys::ENTITY_PACKET_BYTES];
			netphys::encodeEntityPacket(packet, bytes);
			for (std::pair<const uint64_t, StubPeer>& receiver : r_peers) {
				if (!receiver.second.up || (p_interest && !inStubInterest(receiver.second, held.second))) {
					continue;
				}
				fz_quic_send_datagram(receiver.second.quic, bytes, sizeof bytes);
				receiver.second.nextWakeMicroseconds =
				    flushEngine(receiver.second.quic, p_socket, p_now, receiver.second.link);
			}
		}
	}
}

StubPeerReport reportStubPeer(StubPeer const& p_peer) {
	StubPeerReport report;
	report.port = p_peer.port;
	report.up = p_peer.up ? 1 : 0;
	report.minimumEntityRate = -1.0;
	for (std::pair<const uint32_t, StubEntity> const& entry : p_peer.entities) {
		StubEntity const& entity = entry.second;
		if (!entity.grabbed) {
			continue;
		}
		report.grabbed++;
		report.states += entity.states;
		double rate = 0.0;
		if (entity.states >= 2) {
			report.streamed++;
			rate = (double)(entity.states - 1) / ((double)(entity.lastMicroseconds - entity.firstMicroseconds) / 1e6);
		}
		report.totalRate += rate;
		report.minimumEntityRate = report.minimumEntityRate < 0.0 ? rate : std::min(report.minimumEntityRate, rate);
		report.maximumEntityRate = std::max(report.maximumEntityRate, rate);
	}
	report.minimumEntityRate = std::max(report.minimumEntityRate, 0.0);
	return report;
}

int runStubServer(std::string const& p_certificateDirectory, uint32_t p_zone, double p_seconds, bool p_interest) {
	netphys::LeafSet leaves;
	if (!startCrypto() || !netphys::readServerLeaves(p_certificateDirectory, leaves)) {
		std::fprintf(
		    stderr, "netphys_loadclient stub: cannot start crypto or read %s\n", p_certificateDirectory.c_str());
		return 1;
	}
	uint16_t port = 0;
	int stubSocket = openLoopbackSocket(0, port);
	if (stubSocket < 0) {
		return 1;
	}
	std::signal(SIGTERM, onStopSignal);
	std::printf("PORT %u\n", (unsigned)port);
	std::fflush(stdout);
	std::map<uint64_t, StubPeer> peers;
	uint64_t now = monotonicMicroseconds();
	uint64_t deadline = now + (uint64_t)(p_seconds * 1e6);
	uint64_t nextTick = now + netphys::TICK_PERIOD_US;
	uint8_t packet[2048];
	std::vector<std::vector<uint8_t>> datagrams;
	while (g_stopRequested == 0 && now < deadline) {
		uint64_t wake = nextTick;
		for (std::pair<const uint64_t, StubPeer> const& entry : peers) {
			wake = std::min(wake, entry.second.nextWakeMicroseconds);
		}
		uint64_t waitMicroseconds = wake > now ? std::min<uint64_t>(wake - now, 2000) : 0;
		struct pollfd poll{};
		poll.fd = stubSocket;
		poll.events = POLLIN;
		struct timespec timeout{};
		timeout.tv_nsec = (long)waitMicroseconds * 1000L;
		ppoll(&poll, 1, &timeout, nullptr);
		now = monotonicMicroseconds();
		for (int round = 0; round < 1024; round++) {
			struct sockaddr_in source{};
			socklen_t sourceLength = sizeof source;
			ssize_t received = recvfrom(stubSocket, packet, sizeof packet, 0, (struct sockaddr*)&source, &sourceLength);
			if (received <= 0) {
				break;
			}
			// Stamp each packet with the time it is read. A reply read with the time of the send it answers
			// gives picoquic a first RTT of 0, and its pacer then never sends on that connection again.
			now = monotonicMicroseconds();
			uint32_t sourceAddress = ntohl(source.sin_addr.s_addr);
			uint16_t sourcePort = ntohs(source.sin_port);
			uint64_t key = ((uint64_t)sourceAddress << 16) | sourcePort;
			if (!peers.contains(key)) {
				StubPeer joining;
				joining.port = sourcePort;
				joining.quic = fz_quic_new(
				    1, leaves.serverCertificate.c_str(), leaves.serverKey.c_str(), leaves.root.c_str(), now);
				if (joining.quic == nullptr) {
					continue;
				}
				fz_quic_set_datagram_receiver(joining.quic, keepDatagram, &datagrams);
				peers.emplace(key, joining);
			}
			StubPeer& peer = peers.at(key);
			fz_quic_incoming(
			    peer.quic, packet, (size_t)received, sourceAddress, sourcePort, LOOPBACK_ADDRESS, port, now);
			peer.up = peer.up || fz_quic_session(peer.quic) == FZ_WT_UP;
			for (std::vector<uint8_t> const& datagram : datagrams) {
				handleStubDatagram(peer, stubSocket, datagram.data(), datagram.size(), now);
			}
			datagrams.clear();
			peer.link.packetsIn++;
			uint64_t packetsOutBefore = peer.link.packetsOut;
			peer.nextWakeMicroseconds = flushEngine(peer.quic, stubSocket, now, peer.link);
			if (packetsOutBefore == 0 && peer.link.packetsOut > 0) {
				// Act as a server descheduled right after its first flight, as CI runners are at random: the
				// client's reply is then queued before the stub reads again.
				struct timespec pause{};
				pause.tv_nsec = FIRST_FLIGHT_PAUSE_NANOSECONDS;
				nanosleep(&pause, nullptr);
			}
		}
		if (now >= nextTick) {
			nextTick = std::max(nextTick + netphys::TICK_PERIOD_US, now);
			broadcastStubFeed(peers, stubSocket, p_zone, p_interest, now);
		}
		for (std::pair<const uint64_t, StubPeer>& entry : peers) {
			if (entry.second.nextWakeMicroseconds <= now) {
				entry.second.nextWakeMicroseconds = flushEngine(entry.second.quic, stubSocket, now, entry.second.link);
			}
		}
	}
	for (std::pair<const uint64_t, StubPeer> const& entry : peers) {
		StubPeerReport report = reportStubPeer(entry.second);
		LinkCounters const& link = entry.second.link;
		std::printf("PEER port=%u up=%d grabbed=%u streamed=%u states=%llu total_rate=%.4f min_rate=%.4f "
		            "max_rate=%.4f in=%llu out=%llu send_failures=%llu last_errno=%d last_port=%u\n",
		            report.port,
		            report.up,
		            report.grabbed,
		            report.streamed,
		            report.states,
		            report.totalRate,
		            report.minimumEntityRate,
		            report.maximumEntityRate,
		            (unsigned long long)link.packetsIn,
		            (unsigned long long)link.packetsOut,
		            (unsigned long long)link.sendFailures,
		            link.lastSendError,
		            (unsigned)link.lastDestinationPort);
		fz_quic_free(entry.second.quic);
	}
	std::printf("DONE\n");
	std::fflush(stdout);
	close(stubSocket);
	return 0;
}

// ---- the self-test --------------------------------------------------------------------------------------

struct SelfTestExpectation {
	int sessions = 4;
	int entities = 20;
	double hertz = 15.0;
	double tolerance = 0.10;
};

bool withinTolerance(double p_value, double p_expected, double p_tolerance) {
	return std::fabs(p_value - p_expected) <= p_tolerance * p_expected;
}

// What the stub saw: exactly the expected sessions, every cube grabbed and streamed, each at the asked rate.
// A session the client gave up on and opened again leaves one idle peer (up or not, nothing grabbed) on the
// stub; there must be no more idle peers than the client's reconnects.
std::vector<std::string> checkStubPeers(std::vector<StubPeerReport> const& p_peers,
                                        SelfTestExpectation const& p_expect,
                                        uint64_t p_reconnects) {
	std::vector<std::string> failures;
	std::vector<StubPeerReport> working;
	for (StubPeerReport const& peer : p_peers) {
		if (peer.up != 0 && peer.grabbed > 0) {
			working.push_back(peer);
		}
	}
	uint64_t idle = p_peers.size() - working.size();
	if ((int)working.size() != p_expect.sessions || idle > p_reconnects) {
		failures.push_back("stub saw " + std::to_string(working.size()) + " working sessions and " +
		                   std::to_string(idle) + " idle peers, expected " + std::to_string(p_expect.sessions) +
		                   " working and at most " + std::to_string(p_reconnects) + " idle");
	}
	double sessionRate = (double)p_expect.entities * p_expect.hertz;
	for (StubPeerReport const& peer : working) {
		std::string name = "peer " + std::to_string(peer.port);
		if ((int)peer.grabbed != p_expect.entities || (int)peer.streamed != p_expect.entities) {
			failures.push_back(name + " grabbed " + std::to_string(peer.grabbed) + " and streamed " +
			                   std::to_string(peer.streamed) + " cubes, expected " + std::to_string(p_expect.entities));
		}
		if (!withinTolerance(peer.totalRate, sessionRate, p_expect.tolerance)) {
			failures.push_back(name + " STATE rate " + std::to_string(peer.totalRate) + "/s, expected " +
			                   std::to_string(sessionRate) + "/s");
		}
		if (!withinTolerance(peer.minimumEntityRate, p_expect.hertz, p_expect.tolerance) ||
		    !withinTolerance(peer.maximumEntityRate, p_expect.hertz, p_expect.tolerance)) {
			failures.push_back(name + " per-cube rate " + std::to_string(peer.minimumEntityRate) + ".." +
			                   std::to_string(peer.maximumEntityRate) + " Hz, expected " +
			                   std::to_string(p_expect.hertz) + " Hz");
		}
	}
	return failures;
}

// What the client saw: its sessions up, its cubes grabbed, and the feed for them. Only that the feed arrives is
// checked: the sender's one-slot datagram queue drops part of each tick's burst, as netphysd's does.
std::vector<std::string> checkClientSummary(LoadSummary const& p_summary, SelfTestExpectation const& p_expect) {
	std::vector<std::string> failures;
	if (p_summary.sessionsUp != p_expect.sessions) {
		failures.push_back("client has " + std::to_string(p_summary.sessionsUp) + " sessions up, expected " +
		                   std::to_string(p_expect.sessions));
	}
	uint64_t expectedGrabs = (uint64_t)p_expect.sessions * (uint64_t)p_expect.entities;
	if (p_summary.grabsCommitted != expectedGrabs) {
		failures.push_back("client grabbed " + std::to_string(p_summary.grabsCommitted) + " cubes, expected " +
		                   std::to_string(expectedGrabs));
	}
	if (p_summary.heldFeedHertzMean <= 0.0 || p_summary.heldCommittedPerSecondTotal <= 0.0) {
		failures.push_back("client saw no feed for its cubes");
	}
	return failures;
}

// The checker must reject runs that are wrong in each way it claims to catch.
std::vector<std::string> checkPlantedControls(SelfTestExpectation const& p_expect) {
	StubPeerReport nominal;
	nominal.up = 1;
	nominal.grabbed = (unsigned)p_expect.entities;
	nominal.streamed = (unsigned)p_expect.entities;
	nominal.totalRate = (double)p_expect.entities * p_expect.hertz;
	nominal.minimumEntityRate = p_expect.hertz;
	nominal.maximumEntityRate = p_expect.hertz;
	std::vector<StubPeerReport> good((size_t)p_expect.sessions, nominal);
	std::vector<std::string> failures;
	if (!checkStubPeers(good, p_expect, 0).empty()) {
		failures.push_back("planted control: the checker rejects a nominal run");
	}
	std::vector<StubPeerReport> oneShort(good.begin(), good.end() - 1);
	std::vector<StubPeerReport> doubleRate = good;
	doubleRate[0].totalRate *= 2.0;
	doubleRate[0].maximumEntityRate *= 2.0;
	std::vector<StubPeerReport> starved = good;
	starved[0].streamed -= 1;
	starved[0].minimumEntityRate = 0.0;
	starved[0].totalRate -= p_expect.hertz;
	std::vector<StubPeerReport> idleExtra = good;
	StubPeerReport idlePeer;
	idlePeer.up = 1;
	idleExtra.push_back(idlePeer);
	const std::pair<const char*, std::vector<StubPeerReport> const*> controls[] = {
		{ "one session short", &oneShort },
		{ "double STATE rate", &doubleRate },
		{ "one starved cube", &starved },
		{ "an idle peer and no reconnect", &idleExtra },
	};
	for (std::pair<const char*, std::vector<StubPeerReport> const*> const& control : controls) {
		bool rejected = !checkStubPeers(*control.second, p_expect, 0).empty();
		std::printf("  planted control (%s): %s\n", control.first, rejected ? "rejected" : "ACCEPTED");
		if (!rejected) {
			failures.push_back(std::string("planted control accepted: ") + control.first);
		}
	}
	return failures;
}

bool parseStubPeer(const char* p_line, StubPeerReport& r_report) {
	return std::sscanf(p_line,
	                   "PEER port=%u up=%d grabbed=%u streamed=%u states=%llu total_rate=%lf min_rate=%lf "
	                   "max_rate=%lf",
	                   &r_report.port,
	                   &r_report.up,
	                   &r_report.grabbed,
	                   &r_report.streamed,
	                   &r_report.states,
	                   &r_report.totalRate,
	                   &r_report.minimumEntityRate,
	                   &r_report.maximumEntityRate) == 8;
}

// netphysd's leaf names end in FZ_FDB_NAME_SUFFIX, which only a seeded CA issues.
bool mintSelfTestLeaves(std::string const& p_directory) {
	int64_t now = (int64_t)time(nullptr);
	unsigned char seed[FZ_SEED_BYTES];
	if (getrandom(seed, sizeof seed, 0) != (ssize_t)sizeof seed) {
		return false;
	}
	fz_ca* authority = fz_ca_new_seeded(seed, sizeof seed, now - 60, 3600);
	std::memset(seed, 0, sizeof seed);
	if (authority == nullptr) {
		return false;
	}
	netphys::LeafSet leaves;
	bool minted = netphys::mintLeafSet(authority, now - 60, 3600, leaves) && netphys::writeLeafSet(p_directory, leaves);
	fz_ca_free(authority);
	return minted;
}

void removeSelfTestLeaves(std::string const& p_directory) {
	for (const char* name : { netphys::ROOT_FILE,
	                          netphys::SERVER_CERTIFICATE_FILE,
	                          netphys::SERVER_KEY_FILE,
	                          netphys::CLIENT_CERTIFICATE_FILE,
	                          netphys::CLIENT_KEY_FILE }) {
		unlink((p_directory + "/" + name).c_str());
	}
	rmdir(p_directory.c_str());
}

// The stub is this binary re-executed, so it starts its own crypto in a fresh process.
pid_t spawnStub(std::string const& p_directory, bool p_interest, FILE*& r_output) {
	int pipeDescriptors[2];
	if (pipe(pipeDescriptors) != 0) {
		return -1;
	}
	pid_t child = fork();
	if (child == 0) {
		dup2(pipeDescriptors[1], STDOUT_FILENO);
		close(pipeDescriptors[0]);
		close(pipeDescriptors[1]);
		execl("/proc/self/exe",
		      "netphys_loadclient",
		      "stub-server",
		      "--cert-dir",
		      p_directory.c_str(),
		      "--seconds",
		      "60",
		      p_interest ? "--interest" : (char*)nullptr,
		      (char*)nullptr);
		_exit(127);
	}
	close(pipeDescriptors[1]);
	r_output = fdopen(pipeDescriptors[0], "r");
	return child;
}

// The four players of visgate_differential: 101, 102 and 103 see each other, and 104 is out of everyone's halo.
std::vector<RosterEntry> selfTestRoster() {
	return { RosterEntry{ 101, { 0, 1000000, 0 }, 0 },
		     RosterEntry{ 102, { 10000000, 1000000, 0 }, 0 },
		     RosterEntry{ 103, { 20000000, 1000000, 0 }, 3 },
		     RosterEntry{ 104, { 200000000, 1000000, 0 }, 0 } };
}

struct RosterCase {
	const char* name;
	bool interest; // the stub keeps to each player's halo 0
	uint32_t misplacedPlayer;
	bool wantPlaced;
	uint64_t wantViewersExact;
	uint64_t wantViewersSeeingTooMuch;
};

// Each case against a stub of its own. The second is netphysd as it is today, which feeds every cube to every
// session; the third is the planted wrong position, which must be named and must not pass as sound.
std::vector<std::string> checkRosterRuns(std::string const& p_directory, netphys::LeafSet const& p_leaves) {
	std::vector<std::string> failures;
	for (RosterCase const& each : { RosterCase{ "a server that keeps to halo 0", true, 0, true, 4, 0 },
	                                RosterCase{ "a server that feeds everyone everything", false, 0, true, 0, 4 },
	                                RosterCase{ "103 stands beside its place", true, 103, false, 4, 0 } }) {
		std::string name = std::string("roster (") + each.name + "): ";
		FILE* output = nullptr;
		pid_t stub = spawnStub(p_directory, each.interest, output);
		char line[512];
		unsigned port = 0;
		if (stub < 0 || output == nullptr || std::fgets(line, sizeof line, output) == nullptr ||
		    std::sscanf(line, "PORT %u", &port) != 1) {
			failures.push_back(name + "the stub server did not start");
			continue;
		}
		LoadOptions options;
		options.certificateDirectory = p_directory;
		options.serverPort = (uint16_t)port;
		options.roster = selfTestRoster();
		options.sessions = (int)options.roster.size();
		options.entitiesPerSession = 1;
		options.hertz = 30.0;
		options.travelMetresPerSecond = 200.0;
		options.warmupSeconds = 0.5;
		options.measureSeconds = 1.5;
		options.misplacedPlayer = each.misplacedPlayer;
		LoadSummary summary;
		RosterResult result;
		bool ran = runLoad(options, p_leaves, summary, &result);
		kill(stub, SIGTERM);
		while (std::fgets(line, sizeof line, output) != nullptr) {
		}
		std::fclose(output);
		waitpid(stub, nullptr, 0);
		std::printf("  %s%s\n", name.c_str(), rosterJson(result, "null").c_str());
		if (!ran || result.observations.size() != options.roster.size()) {
			failures.push_back(name + "the run did not start");
			continue;
		}
		if (result.everyBotPlaced() != each.wantPlaced) {
			failures.push_back(name +
			                   (each.wantPlaced ? "a bot is not at its place" : "a misplaced bot was not named"));
		}
		for (size_t index = 0; index < result.placed.size(); index++) {
			bool misplaced = result.observations[index].player == each.misplacedPlayer;
			if (result.placed[index] == misplaced) {
				failures.push_back(name + "player " + std::to_string(result.observations[index].player) +
				                   (misplaced ? " is said to be placed" : " is said not to be placed"));
			}
		}
		if (result.verdict.viewers != options.roster.size() || result.verdict.viewersExact != each.wantViewersExact ||
		    result.verdict.viewerExtras != each.wantViewersSeeingTooMuch || result.verdict.viewerMisses != 0) {
			failures.push_back(name + std::to_string(result.verdict.viewersExact) + " of " +
			                   std::to_string(result.verdict.viewers) + " viewers exact, " +
			                   std::to_string(result.verdict.viewerExtras) + " seeing too much, " +
			                   std::to_string(result.verdict.viewerMisses) + " missing a peer");
		}
		if (result.verdict.visPass != (each.wantViewersExact == options.roster.size())) {
			failures.push_back(name + "the visibility verdict is wrong");
		}
	}
	return failures;
}

int runSelfTest() {
	SelfTestExpectation expect;
	const char* temporaryRoot = std::getenv("TMPDIR");
	std::string pattern = std::string(temporaryRoot != nullptr ? temporaryRoot : "/tmp") + "/netphys_loadclient.XXXXXX";
	std::vector<char> directoryName(pattern.begin(), pattern.end());
	directoryName.push_back('\0');
	if (mkdtemp(directoryName.data()) == nullptr) {
		std::fprintf(stderr, "self-test: cannot make a cert dir under %s\n", pattern.c_str());
		return 1;
	}
	std::string directory(directoryName.data());
	if (!startCrypto() || !mintSelfTestLeaves(directory)) {
		std::fprintf(stderr, "self-test: cannot mint the test leaves\n");
		removeSelfTestLeaves(directory);
		return 1;
	}
	FILE* stubOutput = nullptr;
	pid_t stub = spawnStub(directory, false, stubOutput);
	char line[512];
	unsigned stubPort = 0;
	if (stub < 0 || stubOutput == nullptr || std::fgets(line, sizeof line, stubOutput) == nullptr ||
	    std::sscanf(line, "PORT %u", &stubPort) != 1) {
		std::fprintf(stderr, "self-test: the stub server did not start\n");
		removeSelfTestLeaves(directory);
		return 1;
	}
	std::printf("== netphys_loadclient self-test: %d sessions x %d cubes x %.0f Hz against a loopback stub ==\n",
	            expect.sessions,
	            expect.entities,
	            expect.hertz);
	LoadOptions options;
	options.certificateDirectory = directory;
	options.serverPort = (uint16_t)stubPort;
	options.sessions = expect.sessions;
	options.entitiesPerSession = expect.entities;
	options.hertz = expect.hertz;
	options.warmupSeconds = 1.0;
	options.measureSeconds = 3.0;
	netphys::LeafSet leaves;
	LoadSummary summary;
	bool ran = netphys::readClientLeaves(directory, leaves) && runLoad(options, leaves, summary);
	std::printf("  client: %s\n", summaryJson(summary, options).c_str());
	kill(stub, SIGTERM);
	std::vector<StubPeerReport> peers;
	while (std::fgets(line, sizeof line, stubOutput) != nullptr) {
		StubPeerReport report;
		if (parseStubPeer(line, report)) {
			peers.push_back(report);
		}
		std::printf("  stub: %s", line);
	}
	std::fclose(stubOutput);
	int stubStatus = 0;
	waitpid(stub, &stubStatus, 0);
	std::vector<std::string> rosterFailures = checkRosterRuns(directory, leaves);
	removeSelfTestLeaves(directory);

	std::vector<std::string> failures;
	if (!ran) {
		failures.emplace_back("the load run did not start");
	}
	for (std::vector<std::string> const& found : { checkStubPeers(peers, expect, summary.reconnects),
	                                               checkClientSummary(summary, expect),
	                                               checkPlantedControls(expect),
	                                               rosterFailures }) {
		failures.insert(failures.end(), found.begin(), found.end());
	}
	for (std::string const& failure : failures) {
		std::printf("  FAIL: %s\n", failure.c_str());
	}
	std::printf("== self-test %s ==\n", failures.empty() ? "PASS" : "FAIL");
	return failures.empty() ? 0 : 1;
}

int printUsage() {
	std::fprintf(stderr,
	             "usage: netphys_loadclient run --cert-dir DIR [--port P] [--zone Z] [--sessions N] [--entities E]\n"
	             "           [--hertz H] [--seconds S] [--warmup W] [--first-gid G] [--player-base B] [--reset]\n"
	             "           [--server-name NAME]\n"
	             "           [--roster FILE [--travel-speed M/S] [--misplace PLAYER]]\n"
	             "       netphys_loadclient self-test\n"
	             "       netphys_loadclient stub-server --cert-dir DIR [--zone Z] [--seconds S] [--interest]\n");
	return 64;
}

} // namespace

int main(int argc, char** argv) {
	if (argc < 2) {
		return printUsage();
	}
	std::signal(SIGPIPE, SIG_IGN);
	std::string mode = argv[1];
	if (mode == "self-test") {
		return runSelfTest();
	}
	LoadOptions options;
	options.measureSeconds = mode == "stub-server" ? 60.0 : options.measureSeconds;
	if (!parseOptions(argc, argv, 2, options)) {
		return printUsage();
	}
	if (mode == "stub-server") {
		return runStubServer(options.certificateDirectory, options.zone, options.measureSeconds, options.stubInterest);
	}
	if (mode != "run") {
		return printUsage();
	}
	netphys::LeafSet leaves;
	if (!startCrypto() || !netphys::readClientLeaves(options.certificateDirectory, leaves)) {
		std::fprintf(
		    stderr, "netphys_loadclient: cannot read the client leaves in %s\n", options.certificateDirectory.c_str());
		return 1;
	}
	std::signal(SIGINT, onStopSignal);
	std::signal(SIGTERM, onStopSignal);
	LoadSummary summary;
	RosterResult roster;
	if (!runLoad(options, leaves, summary, &roster)) {
		return 1;
	}
	std::string load = summaryJson(summary, options);
	std::printf("%s\n", (options.roster.empty() ? load : rosterJson(roster, load)).c_str());
	bool complete = summary.sessionsUp == options.sessions &&
	                summary.grabsCommitted == (uint64_t)options.sessions * (uint64_t)options.entitiesPerSession;
	return complete && roster.everyBotPlaced() ? 0 : 2;
}
