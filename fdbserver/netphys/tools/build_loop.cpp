// build_loop.cpp — bots that go once round the game loop on a live netphysd, and the judge of the turn.
//
//   build_loop --cert-dir DIR --port N --zone Z --situation 0..7 [--people N] [--pieces N] [--loss PERCENT]
//              [--restart COMMAND] [--fault NAME] [--first-number N]
//
// A and B build, everyone watches, and COMMAND kills and starts the server once every build is answered. The bars
// are in BUILD_LOOP_CHANGELOG.md. --fault changes what a bot saw before the judge reads it, so a run with a fault
// must fail. It prints one JSON line and exits 0 when the turn succeeded.
extern "C" {
#include "fz_ca.h"
#include "fz_quic.h"
}
extern "C" void fz_set_fixed_time(int64_t when);

#include "fdbserver/netphys/NetphysBuild.h"
#include "fdbserver/netphys/NetphysLeaves.h"

#include <algorithm>
#include <arpa/inet.h>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <ctime>
#include <functional>
#include <map>
#include <memory>
#include <netinet/in.h>
#include <poll.h>
#include <random>
#include <string>
#include <sys/socket.h>
#include <unistd.h>
#include <vector>

namespace {

using namespace netphys::build;

constexpr uint32_t LOOPBACK = 0x7f000001;
constexpr uint64_t SEEN_WITHIN_US = 125'000;
constexpr uint64_t ARRIVAL_WITHIN_US = 1'500'000;
constexpr uint64_t ASK_AGAIN_US = 250'000;
constexpr uint64_t GIVE_UP_US = 8'000'000;
constexpr uint32_t A = 201;
constexpr uint32_t B = 202;
constexpr uint32_t STRANGER = 999; // no grant

uint64_t nowUs() {
	struct timespec now{};
	clock_gettime(CLOCK_MONOTONIC, &now);
	return (uint64_t)now.tv_sec * 1'000'000ull + (uint64_t)now.tv_nsec / 1'000ull;
}

struct Seen {
	Piece piece;
	uint64_t firstUs = 0;
};

// One person: a session, what it was told, and the answers to what it asked.
struct Bot {
	uint32_t player = 0;
	int descriptor = -1;
	uint16_t port = 0;
	fz_quic* quic = nullptr;
	uint64_t upUs = 0;
	std::map<uint32_t, Seen> pieces;
	std::map<uint32_t, uint64_t> gone; // gid -> when it was told of the removal
	std::map<uint32_t, Answer> answers; // by the number of the request
	std::map<uint32_t, uint64_t> answeredUs;
	uint32_t changes = 0; // a gid told with other fields than before

	Bot() = default;
	Bot(Bot const&) = delete;
	Bot& operator=(Bot const&) = delete;
	~Bot() {
		if (quic != nullptr) {
			fz_quic_free(quic);
		}
		if (descriptor >= 0) {
			close(descriptor);
		}
	}
};

struct Options {
	std::string certificates;
	uint16_t port = 0;
	uint32_t zone = 7777;
	int situation = 0;
	int people = 2;
	int pieces = 0;
	int loss = 0;
	std::string restart;
	std::string fault;
	uint32_t firstNumber = 1;
};

struct World {
	Options options;
	netphys::LeafSet leaves;
	std::vector<std::unique_ptr<Bot>> bots;
	std::mt19937 chance;
	std::map<uint32_t, Piece> standing; // what the answers say is in the world, by gid
	std::vector<std::string> wrong;
	uint64_t worstSeenUs = 0;
	uint64_t worstArrivalUs = 0;
	uint64_t worstAnswerUs = 0;

	bool lost() { return options.loss > 0 && (int)(chance() % 100) < options.loss; }
	void fail(std::string p_what) {
		if (std::find(wrong.begin(), wrong.end(), p_what) == wrong.end()) {
			wrong.push_back(std::move(p_what));
		}
	}
};

void flush(World& r_world, Bot& r_bot) {
	uint8_t packet[2048];
	for (int round = 0; round < 64; round++) {
		size_t count = 0;
		uint32_t address = 0;
		uint16_t port = 0;
		fz_quic_prepare(r_bot.quic, nowUs(), packet, sizeof packet, &count, &address, &port);
		if (count == 0) {
			return;
		}
		if (r_bot.upUs != 0 && r_world.lost()) {
			continue;
		}
		struct sockaddr_in to{};
		to.sin_family = AF_INET;
		to.sin_addr.s_addr = htonl(address);
		to.sin_port = htons(port);
		(void)sendto(r_bot.descriptor, packet, count, 0, (struct sockaddr*)&to, sizeof to);
	}
}

void hear(Bot& r_bot, const uint8_t* p_bytes, size_t p_count) {
	const uint64_t now = nowUs();
	if (std::optional<Piece> piece = decodePiece(COMMAND_BUILT, p_bytes, p_count)) {
		if (r_bot.gone.count(piece->number) != 0) {
			return; // a gid is never given twice, so this is an older packet that came late
		}
		std::pair<std::map<uint32_t, Seen>::iterator, bool> put =
		    r_bot.pieces.try_emplace(piece->number, Seen{ *piece, now });
		if (!put.second && !(put.first->second.piece == *piece)) {
			r_bot.changes++;
		}
	} else if (std::optional<Removal> removal = decodeRemoval(p_bytes, p_count)) {
		r_bot.pieces.erase(removal->gid);
		r_bot.gone.try_emplace(removal->gid, now);
	} else if (std::optional<Answer> answer = decodeAnswer(p_bytes, p_count)) {
		if (answer->player == r_bot.player && r_bot.answers.try_emplace(answer->number, *answer).second) {
			r_bot.answeredUs[answer->number] = now;
		}
	}
}

// Serve every session until p_done, or until p_untilUs. True when p_done held.
bool serve(World& r_world, uint64_t p_untilUs, std::function<bool()> const& p_done) {
	for (;;) {
		for (std::unique_ptr<Bot>& bot : r_world.bots) {
			uint8_t packet[2048];
			for (int round = 0; round < 512; round++) {
				struct sockaddr_in from{};
				socklen_t length = sizeof from;
				const ssize_t received =
				    recvfrom(bot->descriptor, packet, sizeof packet, 0, (struct sockaddr*)&from, &length);
				if (received <= 0) {
					break;
				}
				if (bot->upUs != 0 && r_world.lost()) {
					continue;
				}
				fz_quic_incoming(bot->quic,
				                 packet,
				                 (size_t)received,
				                 ntohl(from.sin_addr.s_addr),
				                 ntohs(from.sin_port),
				                 LOOPBACK,
				                 bot->port,
				                 nowUs());
				uint8_t datagram[FZ_WT_DATAGRAM_MAX];
				while (const size_t count = fz_quic_take_datagram(bot->quic, datagram, sizeof datagram)) {
					hear(*bot, datagram, count);
				}
			}
			if (bot->upUs == 0 && fz_quic_session(bot->quic) == FZ_WT_UP) {
				bot->upUs = nowUs();
			}
			flush(r_world, *bot);
		}
		if (p_done()) {
			return true;
		}
		if (nowUs() >= p_untilUs) {
			return false;
		}
		std::vector<struct pollfd> waiting;
		for (std::unique_ptr<Bot>& bot : r_world.bots) {
			waiting.push_back({ bot->descriptor, POLLIN, 0 });
		}
		(void)poll(waiting.data(), waiting.size(), 2);
	}
}

bool connectBot(World& r_world, Bot& r_bot) {
	r_bot.descriptor = socket(AF_INET, SOCK_DGRAM | SOCK_NONBLOCK, 0);
	int room = 4 << 20;
	setsockopt(r_bot.descriptor, SOL_SOCKET, SO_RCVBUF, &room, sizeof room);
	struct sockaddr_in address{};
	address.sin_family = AF_INET;
	address.sin_addr.s_addr = htonl(LOOPBACK);
	if (bind(r_bot.descriptor, (struct sockaddr*)&address, sizeof address) != 0) {
		return false;
	}
	socklen_t length = sizeof address;
	getsockname(r_bot.descriptor, (struct sockaddr*)&address, &length);
	r_bot.port = ntohs(address.sin_port);
	r_bot.quic = fz_quic_new(0,
	                         r_world.leaves.clientCertificate.c_str(),
	                         r_world.leaves.clientKey.c_str(),
	                         r_world.leaves.root.c_str(),
	                         nowUs());
	return r_bot.quic != nullptr &&
	       fz_quic_connect(r_bot.quic, LOOPBACK, r_world.options.port, "server.fdb.fabric.internal", nowUs()) == 0;
}

// A new session for a person. A first flight can be lost, so it is tried again on a new socket.
Bot* arrive(World& r_world, uint32_t p_player) {
	for (int attempt = 0; attempt < 6; attempt++) {
		r_world.bots.push_back(std::make_unique<Bot>());
		Bot* bot = r_world.bots.back().get();
		bot->player = p_player;
		if (connectBot(r_world, *bot) && serve(r_world, nowUs() + 2'000'000, [bot] { return bot->upUs != 0; })) {
			return bot;
		}
		r_world.bots.pop_back();
	}
	r_world.fail("nobody could connect");
	return nullptr;
}

void send(World& r_world, Bot& r_bot, PacketBytes const& p_packet) {
	fz_quic_send_datagram(r_bot.quic, p_packet.data(), p_packet.size());
	flush(r_world, r_bot);
}

// Ask, and ask again until answered, as a client does.
std::vector<Answer> ask(World& r_world,
                        Bot& r_bot,
                        std::vector<std::pair<uint32_t, PacketBytes>> const& p_requests) {
	const uint64_t start = nowUs();
	uint64_t next = 0;
	const bool answered = serve(r_world, start + GIVE_UP_US, [&] {
		size_t open = 0;
		const bool due = nowUs() >= next;
		for (std::pair<uint32_t, PacketBytes> const& request : p_requests) {
			if (r_bot.answers.count(request.first) == 0) {
				open++;
				if (due) {
					send(r_world, r_bot, request.second);
				}
			}
		}
		if (due) {
			next = nowUs() + ASK_AGAIN_US;
		}
		return open == 0;
	});
	if (!answered) {
		r_world.fail("a request was never answered");
	}
	std::vector<Answer> out;
	for (std::pair<uint32_t, PacketBytes> const& request : p_requests) {
		out.push_back(r_bot.answers[request.first]);
		if (answered) {
			r_world.worstAnswerUs = std::max(r_world.worstAnswerUs, r_bot.answeredUs[request.first] - start);
		}
	}
	return out;
}

Piece pieceOfSituation(World const& p_world, uint32_t p_player, uint32_t p_number) {
	Piece piece;
	piece.zone = p_world.options.zone;
	piece.player = p_player;
	piece.number = p_number;
	piece.circle = p_player == A ? 1 : 2;
	piece.creator = p_player;
	piece.op = PIECE_BOX;
	piece.colour[0] = (uint8_t)(200 - p_world.options.situation);
	piece.colour[1] = 90;
	piece.colour[2] = (uint8_t)p_number;
	piece.sizes[0] = 200'000;
	piece.sizes[1] = 100'000;
	piece.sizes[2] = 50'000;
	piece.micrometres[0] = 1'000'000 + (int64_t)p_number;
	piece.micrometres[1] = 1'200'000;
	piece.micrometres[2] = -700'000;
	piece.turn[0] = 5000;
	piece.turn[2] = 12345;
	switch (p_world.options.situation) {
	case 0:
		piece.micrometres[0] = PLACE_MOST_MICROMETRES;
		break;
	case 4:
		piece.micrometres[2] = -PLACE_MOST_MICROMETRES;
		break;
	case 5:
		piece.op = PIECE_TORUS;
		piece.sizes[0] = SIZE_MOST_MICROMETRES;
		piece.sizes[1] = SIZE_LEAST_MICROMETRES;
		piece.sizes[2] = 0;
		break;
	case 7:
		piece.turn[0] = 0;
		piece.turn[2] = -32768;
		break;
	default:
		break;
	}
	return piece;
}

// Build, and hold every session to having each piece in time. The pieces that were made, by gid.
std::vector<Piece> buildAll(World& r_world, Bot& r_bot, std::vector<Piece> p_pieces, bool p_timed) {
	std::vector<std::pair<uint32_t, PacketBytes>> requests;
	for (Piece const& piece : p_pieces) {
		requests.emplace_back(piece.number, encodePiece(COMMAND_BUILD, piece));
	}
	const std::vector<Answer> answers = ask(r_world, r_bot, requests);
	std::vector<Piece> made;
	for (size_t index = 0; index < p_pieces.size(); index++) {
		if (answers[index].code != ANSWER_COMMITTED || answers[index].gid == 0) {
			r_world.fail("a build was refused: " + std::to_string(answers[index].code));
			continue;
		}
		Piece piece = p_pieces[index];
		const uint32_t number = piece.number;
		piece.number = answers[index].gid;
		if (!r_world.standing.try_emplace(piece.number, piece).second) {
			r_world.fail("two builds have one gid");
		}
		made.push_back(piece);
		if (!p_timed) {
			continue;
		}
		const uint64_t answered = r_bot.answeredUs[number];
		serve(r_world, answered + 3'000'000, [&] {
			return std::all_of(r_world.bots.begin(), r_world.bots.end(), [&](std::unique_ptr<Bot> const& p_bot) {
				return p_bot->pieces.count(piece.number) != 0;
			});
		});
		for (std::unique_ptr<Bot> const& bot : r_world.bots) {
			std::map<uint32_t, Seen>::const_iterator seen = bot->pieces.find(piece.number);
			if (seen == bot->pieces.end()) {
				r_world.fail("a viewer was not told of a build");
				continue;
			}
			const uint64_t late = seen->second.firstUs > answered ? seen->second.firstUs - answered : 0;
			r_world.worstSeenUs = std::max(r_world.worstSeenUs, late);
			if (late > SEEN_WITHIN_US) {
				r_world.fail("a viewer was told of a build late");
			}
		}
	}
	return made;
}

// Every session has exactly the pieces that stand.
void judgeWorld(World& r_world, char const* p_when) {
	for (std::unique_ptr<Bot> const& bot : r_world.bots) {
		if (bot->changes != 0) {
			r_world.fail(std::string(p_when) + ": a piece changed");
		}
		for (std::pair<const uint32_t, Piece> const& piece : r_world.standing) {
			std::map<uint32_t, Seen>::const_iterator seen = bot->pieces.find(piece.first);
			if (seen == bot->pieces.end()) {
				r_world.fail(std::string(p_when) + ": a piece is missing");
			} else if (!(seen->second.piece == piece.second)) {
				r_world.fail(std::string(p_when) + ": a piece is not as it was built");
			}
		}
		for (std::pair<const uint32_t, Seen> const& seen : bot->pieces) {
			// The world of a level is used by its eight turns, so older pieces of A and B may stand.
			if (r_world.standing.count(seen.first) == 0 && seen.second.piece.player == STRANGER) {
				r_world.fail(std::string(p_when) + ": a refused build is shown");
			}
		}
	}
}

void removeOne(World& r_world, Bot& r_bot, uint32_t p_gid, uint32_t p_number) {
	const std::vector<Answer> answer =
	    ask(r_world, r_bot, { { p_number, encodeRemoval({ r_world.options.zone, r_bot.player, p_gid, p_number }) } });
	if (answer[0].code != ANSWER_COMMITTED) {
		r_world.fail("a removal was refused");
		return;
	}
	r_world.standing.erase(p_gid);
	const uint64_t answered = r_bot.answeredUs[p_number];
	serve(r_world, answered + 6'000'000, [&] {
		return std::none_of(r_world.bots.begin(), r_world.bots.end(), [&](std::unique_ptr<Bot> const& p_bot) {
			return p_bot->pieces.count(p_gid) != 0;
		});
	});
	for (std::unique_ptr<Bot> const& bot : r_world.bots) {
		std::map<uint32_t, uint64_t>::const_iterator told = bot->gone.find(p_gid);
		if (told == bot->gone.end() || told->second > answered + SEEN_WITHIN_US) {
			r_world.fail("a viewer was told of a removal late");
		}
	}
}

// Change what was seen, as a broken server would have it.
void plant(World& r_world) {
	std::string const& fault = r_world.options.fault;
	if (fault.empty() || r_world.standing.empty()) {
		return;
	}
	const uint32_t gid = r_world.standing.rbegin()->first;
	Bot& bot = *r_world.bots.back();
	std::map<uint32_t, Seen>::iterator seen = bot.pieces.find(gid);
	if (fault == "phantom") {
		Piece piece = r_world.standing.at(gid);
		piece.number = 0xFFFFFF00;
		r_world.standing[piece.number] = piece; // answered and shown, and never committed
	} else if (fault == "stranger") {
		Piece piece = r_world.standing.at(gid);
		piece.player = STRANGER;
		piece.number = 0xFFFFFF01;
		bot.pieces[piece.number] = Seen{ piece, nowUs() };
	} else if (seen == bot.pieces.end()) {
		return;
	} else if (fault == "untold") {
		bot.pieces.erase(seen);
	} else if (fault == "colour") {
		seen->second.piece.colour[1] ^= 1;
	} else if (fault == "maker") {
		seen->second.piece.player = A + B - seen->second.piece.player;
	} else if (fault == "mirror") {
		seen->second.piece.turn[2] = (int16_t)~seen->second.piece.turn[2];
	} else if (fault == "source") {
		seen->second.piece.fromGid++;
	}
}

void turn(World& r_world) {
	Options const& options = r_world.options;
	Bot* a = arrive(r_world, A);
	Bot* b = arrive(r_world, B);
	for (int person = 2; person < options.people && a != nullptr; person++) {
		arrive(r_world, 1000 + (uint32_t)person);
	}
	if (a == nullptr || b == nullptr || !r_world.wrong.empty()) {
		return;
	}
	uint32_t number = options.firstNumber;
	for (int made = 0; made < options.pieces; made += 16) {
		std::vector<Piece> crowd;
		for (int index = made; index < std::min(options.pieces, made + 16); index++) {
			Piece piece = pieceOfSituation(r_world, A, number++);
			piece.micrometres[0] = 10'000 * index;
			crowd.push_back(piece);
		}
		buildAll(r_world, *a, crowd, false);
	}

	// A builds. Two at once in one situation, one request sent twice in another.
	std::vector<Piece> asked = { pieceOfSituation(r_world, A, number++) };
	if (options.situation == 1) {
		asked.push_back(pieceOfSituation(r_world, A, number++));
	}
	if (options.situation == 3) {
		send(r_world, *a, encodePiece(COMMAND_BUILD, asked[0]));
	}
	const std::vector<Piece> first = buildAll(r_world, *a, asked, true);
	if (first.size() != asked.size()) {
		return;
	}
	// B builds from what B was shown, not from what A asked for.
	std::map<uint32_t, Seen>::const_iterator shown = b->pieces.find(first[0].number);
	if (shown == b->pieces.end()) {
		return;
	}
	Piece second = shown->second.piece;
	second.player = B;
	second.creator = B;
	second.circle = 2;
	second.number = options.firstNumber;
	second.fromZone = first[0].zone;
	second.fromGid = first[0].number;
	if (options.situation != 2) {
		second.colour[1] = 180;
		second.micrometres[1] += 300'000;
	}
	buildAll(r_world, *b, { second }, true);
	if (options.situation == 6) {
		removeOne(r_world, *a, first[0].number, number++);
	}

	Bot* stranger = arrive(r_world, STRANGER);
	if (stranger != nullptr) {
		Piece refused = pieceOfSituation(r_world, STRANGER, 1);
		const std::vector<Answer> answer = ask(r_world, *stranger, { { 1, encodePiece(COMMAND_BUILD, refused) } });
		if (answer[0].code != ANSWER_DENIED) {
			r_world.fail("a build without the grant was not refused");
		}
	}

	// A last build, and the server dies as its answer arrives.
	if (!options.restart.empty()) {
		std::vector<Piece> last = { pieceOfSituation(r_world, A, number++) };
		last[0].micrometres[1] += 600'000;
		buildAll(r_world, *a, last, false);
		if (std::system(options.restart.c_str()) != 0) {
			r_world.fail("the server did not come back");
			return;
		}
		r_world.bots.clear();
		arrive(r_world, A);
		arrive(r_world, B);
	}
	Bot* c = arrive(r_world, 203);
	if (c == nullptr) {
		return;
	}
	serve(r_world, c->upUs + 4'000'000, [&] {
		return std::all_of(r_world.standing.begin(), r_world.standing.end(), [&](std::pair<const uint32_t, Piece> const& p_piece) {
			return c->pieces.count(p_piece.first) != 0;
		});
	});
	for (std::pair<const uint32_t, Seen> const& seen : c->pieces) {
		if (r_world.standing.count(seen.first) != 0) {
			r_world.worstArrivalUs = std::max(r_world.worstArrivalUs, seen.second.firstUs - c->upUs);
		}
	}
	if (r_world.worstArrivalUs > ARRIVAL_WITHIN_US) {
		r_world.fail("somebody who arrived later was told late");
	}
	plant(r_world);
	judgeWorld(r_world, options.restart.empty() ? "at the end" : "after the restart");
}

} // namespace

int main(int p_count, char** p_arguments) {
	World world;
	Options& options = world.options;
	const std::map<std::string, std::function<void(std::string const&)>> flags = {
		{ "--cert-dir", [&](std::string const& v) { options.certificates = v; } },
		{ "--port", [&](std::string const& v) { options.port = (uint16_t)std::stoul(v); } },
		{ "--zone", [&](std::string const& v) { options.zone = (uint32_t)std::stoul(v); } },
		{ "--situation", [&](std::string const& v) { options.situation = std::stoi(v); } },
		{ "--people", [&](std::string const& v) { options.people = std::stoi(v); } },
		{ "--pieces", [&](std::string const& v) { options.pieces = std::stoi(v); } },
		{ "--loss", [&](std::string const& v) { options.loss = std::stoi(v); } },
		{ "--restart", [&](std::string const& v) { options.restart = v; } },
		{ "--fault", [&](std::string const& v) { options.fault = v; } },
		{ "--first-number", [&](std::string const& v) { options.firstNumber = (uint32_t)std::stoul(v); } }
	};
	for (int index = 1; index + 1 < p_count; index += 2) {
		std::map<std::string, std::function<void(std::string const&)>>::const_iterator flag =
		    flags.find(p_arguments[index]);
		if (flag == flags.end()) {
			std::fprintf(stderr, "build_loop: unknown option %s\n", p_arguments[index]);
			return 2;
		}
		flag->second(p_arguments[index + 1]);
	}
	world.chance.seed((uint32_t)options.situation + 1);
	fz_set_fixed_time((int64_t)time(nullptr));
	fz_entropy_force_host(0);
	if (fz_crypto_init() != 0 || !netphys::readLeafFile(options.certificates, "root.pem", world.leaves.root) ||
	    !netphys::readLeafFile(options.certificates, "client.pem", world.leaves.clientCertificate) ||
	    !netphys::readLeafFile(options.certificates, "client.key", world.leaves.clientKey)) {
		std::fprintf(stderr, "build_loop: no certificates in %s\n", options.certificates.c_str());
		return 2;
	}
	turn(world);
	std::string wrong;
	for (std::string const& what : world.wrong) {
		wrong += (wrong.empty() ? "\"" : ", \"") + what + "\"";
	}
	std::printf("{\"situation\": %d, \"people\": %d, \"pieces\": %d, \"loss\": %d, \"fault\": \"%s\", \"success\": %s, "
	            "\"answer_ms\": %.1f, \"seen_ms\": %.1f, \"arrival_ms\": %.1f, \"wrong\": [%s]}\n",
	            options.situation,
	            options.people,
	            options.pieces,
	            options.loss,
	            options.fault.c_str(),
	            world.wrong.empty() ? "true" : "false",
	            (double)world.worstAnswerUs / 1e3,
	            (double)world.worstSeenUs / 1e3,
	            (double)world.worstArrivalUs / 1e3,
	            wrong.c_str());
	return world.wrong.empty() ? 0 : 1;
}
