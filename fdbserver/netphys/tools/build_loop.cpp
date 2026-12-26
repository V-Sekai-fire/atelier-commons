/*
 * build_loop.cpp
 *
 * This source file is part of the V-Sekai fork of FoundationDB.
 *
 * Copyright (c) 2026 K. S. Ernest (iFire) Lee
 *
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 *     http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

// build_loop.cpp — bots that go once round the game loop on a live netphysd, and the judge of the turn.
//
//   build_loop --cert-dir DIR --port N --zone Z --situation 0..7 [--people N] [--pieces N] [--loss PERCENT]
//              [--restart COMMAND] [--first-number N] [--kill answered|idle|asked|committed] [--store-late MS]
//              [--arrival after|during] [--orders FILE] [--silent MS]
//
// A and B build, everyone watches, and COMMAND kills and starts the server. --kill says when: as the last answer
// arrives, a second after it, or while a build is on its way, before or after its commit. The last two need a store
// whose every answer is MS late (tools/late_store.py, which reads FILE), because that is what holds the moment open. --arrival during
// has somebody connect while a build is on its way. --silent makes the store say nothing for MS, with a build on its way. The bars are in BUILD_LOOP_CHANGELOG.md. The judge then reads the same turn again with each fault planted
// in what was seen, and must find every one. It prints one JSON line and exits 0 when the turn succeeded.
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
#include <cstring>
#include <ctime>
#include <deque>
#include <functional>
#include <map>
#include <memory>
#include <netinet/in.h>
#include <poll.h>
#include <random>
#include <set>
#include <string>
#include <sys/socket.h>
#include <unistd.h>
#include <vector>

namespace {

using namespace netphys::build;

constexpr uint32_t LOOPBACK = 0x7f000001;
constexpr uint64_t SEEN_WITHIN_US = 125'000;
constexpr uint64_t ARRIVAL_WITHIN_US = 1'500'000;
constexpr uint32_t ASK_AGAIN_BEATS = 2; // the island beat twice since, and did not answer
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
	std::map<uint32_t, Maker> makers;
	std::deque<PacketBytes> outgoing;
	uint64_t allUs = 0; // when it was told that this is all that stands
	uint32_t beats = 0; // of the island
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
	uint32_t firstNumber = 1;
	std::string kill = "answered";
	uint64_t storeLateUs = 0;
	std::string arrival = "after";
	std::string orders; // what late_store.py does next
	int silentMs = 0;
};

struct World {
	Options options;
	netphys::LeafSet leaves;
	std::vector<std::unique_ptr<Bot>> bots;
	std::mt19937 chance;
	std::map<uint32_t, Maker> makers; // the names that were answered for
	std::map<uint32_t, Piece> standing; // what the answers say is in the world, by gid
	std::vector<std::string> wrong;
	uint64_t worstSeenUs = 0;
	uint64_t worstArrivalUs = 0;
	uint64_t worstAnswerUs = 0;
	uint32_t faultsCaught = 0;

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
	netphys::IslandHeartbeat heartbeat;
	if (std::optional<Piece> piece = decodePiece(COMMAND_BUILT, p_bytes, p_count)) {
		if (r_bot.gone.contains(piece->number)) {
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
	} else if (std::optional<Maker> maker = decodeMaker(p_bytes, p_count)) {
		r_bot.makers[maker->player] = *maker;
	} else if (decodeStanding(p_bytes, p_count).has_value()) {
		r_bot.allUs = now;
	} else if (netphys::decodeIslandHeartbeat(p_bytes, p_count, heartbeat)) {
		r_bot.beats++;
	}
}

void receiveDatagram(void* p_bot, const uint8_t* p_bytes, size_t p_count) {
	hear(*static_cast<Bot*>(p_bot), p_bytes, p_count);
}

size_t nextDatagram(void* p_bot, uint64_t, uint8_t* r_out, size_t p_capacity, int* r_more) {
	std::deque<PacketBytes>& outgoing = static_cast<Bot*>(p_bot)->outgoing;
	if (outgoing.empty() || outgoing.front().size() > p_capacity) {
		return 0;
	}
	std::memcpy(r_out, outgoing.front().data(), outgoing.front().size());
	outgoing.pop_front();
	*r_more = outgoing.empty() ? 0 : 1;
	return PacketBytes{}.size();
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
		waiting.reserve(r_world.bots.size());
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
	if (r_bot.quic != nullptr) {
		fz_quic_set_datagram_receiver(r_bot.quic, &receiveDatagram, &r_bot);
		fz_quic_set_datagram_source(r_bot.quic, &nextDatagram, &r_bot);
	}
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
	r_bot.outgoing.push_back(p_packet);
	fz_quic_datagram_ready(r_bot.quic);
	flush(r_world, r_bot);
}

// Ask, and ask again when the island goes on beating without an answer, as a client does.
std::vector<Answer> ask(World& r_world, Bot& r_bot, std::vector<std::pair<uint32_t, PacketBytes>> const& p_requests) {
	const uint64_t start = nowUs();
	for (std::pair<uint32_t, PacketBytes> const& request : p_requests) {
		send(r_world, r_bot, request.second);
	}
	uint32_t asked = r_bot.beats;
	const bool answered = serve(r_world, start + GIVE_UP_US, [&] {
		size_t open = 0;
		const bool due = r_bot.beats - asked >= ASK_AGAIN_BEATS;
		for (std::pair<uint32_t, PacketBytes> const& request : p_requests) {
			if (!r_bot.answers.contains(request.first)) {
				open++;
				if (due) {
					send(r_world, r_bot, request.second);
				}
			}
		}
		if (due) {
			asked = r_bot.beats;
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
	requests.reserve(p_pieces.size());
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
				return p_bot->pieces.contains(piece.number);
			});
		});
		for (std::unique_ptr<Bot> const& bot : r_world.bots) {
			const auto seen = bot->pieces.find(piece.number);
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

// What one session holds at the end of the turn.
struct View {
	std::map<uint32_t, Piece> pieces;
	std::map<uint32_t, Maker> makers;
	bool all = false; // it was told that this is all
	uint32_t changes = 0;
};

// Every session has exactly the pieces that stand. What is wrong, or nothing.
std::string judge(std::vector<View> const& p_views,
                  std::map<uint32_t, Piece> const& p_standing,
                  std::map<uint32_t, Maker> const& p_makers) {
	for (View const& view : p_views) {
		if (view.makers != p_makers) {
			return "the makers' names are not right";
		}
		if (!view.all) {
			return "a viewer was not told that it is all";
		}
		if (view.changes != 0) {
			return "a piece changed";
		}
		for (std::pair<const uint32_t, Piece> const& piece : p_standing) {
			const auto seen = view.pieces.find(piece.first);
			if (seen == view.pieces.end()) {
				return "a piece is missing";
			}
			if (!(seen->second == piece.second)) {
				return "a piece is not as it was built";
			}
		}
		if (view.pieces.size() != p_standing.size()) {
			return "a piece is shown that does not stand";
		}
	}
	return "";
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
			return p_bot->pieces.contains(p_gid);
		});
	});
	for (std::unique_ptr<Bot> const& bot : r_world.bots) {
		const auto told = bot->gone.find(p_gid);
		if (told == bot->gone.end() || told->second > answered + SEEN_WITHIN_US) {
			r_world.fail("a viewer was told of a removal late");
		}
	}
}

// Change what was seen, as a broken server would have it: the judge must then find something wrong.
const std::vector<std::pair<std::string, std::function<void(std::vector<View>&, std::map<uint32_t, Piece>&)>>>
    FAULTS = { { "answered but never committed",
	             [](std::vector<View>&, std::map<uint32_t, Piece>& r_standing) {
	                 Piece piece = r_standing.rbegin()->second;
	                 piece.number++;
	                 r_standing[piece.number] = piece;
	             } },
	           { "a refused build is shown",
	             [](std::vector<View>& r_views, std::map<uint32_t, Piece>& r_standing) {
	                 Piece piece = r_standing.rbegin()->second;
	                 piece.player = STRANGER;
	                 piece.number++;
	                 r_views.back().pieces[piece.number] = piece;
	             } },
	           { "one viewer is never told",
	             [](std::vector<View>& r_views, std::map<uint32_t, Piece>&) {
	                 r_views.front().pieces.erase(r_views.front().pieces.begin());
	             } },
	           { "another colour",
	             [](std::vector<View>& r_views, std::map<uint32_t, Piece>&) {
	                 r_views.back().pieces.begin()->second.colour[1] ^= 1;
	             } },
	           { "another maker",
	             [](std::vector<View>& r_views, std::map<uint32_t, Piece>&) {
	                 Piece& piece = r_views.back().pieces.rbegin()->second;
	                 piece.player = A + B - piece.player;
	             } },
	           { "a turn the other way",
	             [](std::vector<View>& r_views, std::map<uint32_t, Piece>&) {
	                 Piece& piece = r_views.back().pieces.rbegin()->second;
	                 piece.turn[2] = (int16_t)~piece.turn[2];
	             } },
	           { "made from another piece",
	             [](std::vector<View>& r_views, std::map<uint32_t, Piece>&) {
	                 r_views.back().pieces.rbegin()->second.fromGid++;
	             } },
	           { "a maker with another's name",
	             [](std::vector<View>& r_views, std::map<uint32_t, Piece>&) {
	                 r_views.back().makers[A].creatorName = r_views.back().makers[B].creatorName;
	             } },
	           { "never told that it is all",
	             [](std::vector<View>& r_views, std::map<uint32_t, Piece>&) { r_views.front().all = false; } },
	           { "a build that was asked again made two",
	             [](std::vector<View>& r_views, std::map<uint32_t, Piece>& r_standing) {
	                 Piece piece = r_standing.rbegin()->second;
	                 piece.number++;
	                 for (View& view : r_views) {
	                     view.pieces[piece.number] = piece;
	                 }
	             } },
	           { "a piece that changed on the way",
	             [](std::vector<View>& r_views, std::map<uint32_t, Piece>&) { r_views.back().changes++; } } };

// Judge the turn, then each fault planted in a copy of what was seen.
void judgeWorld(World& r_world) {
	std::vector<View> views;
	for (std::unique_ptr<Bot> const& bot : r_world.bots) {
		View view;
		view.changes = bot->changes;
		view.makers = bot->makers;
		view.all = bot->allUs != 0;
		for (std::pair<const uint32_t, Seen> const& seen : bot->pieces) {
			view.pieces[seen.first] = seen.second.piece;
		}
		views.push_back(std::move(view));
	}
	const std::string wrong = judge(views, r_world.standing, r_world.makers);
	if (!wrong.empty()) {
		r_world.fail("at the end " + wrong);
		return;
	}
	for (std::pair<std::string, std::function<void(std::vector<View>&, std::map<uint32_t, Piece>&)>> const& fault :
	     FAULTS) {
		std::vector<View> faulty = views;
		std::map<uint32_t, Piece> standing = r_world.standing;
		fault.second(faulty, standing);
		if (judge(faulty, standing, r_world.makers).empty()) {
			r_world.fail("PLANTED FAULT NOT CAUGHT: " + fault.first);
		} else {
			r_world.faultsCaught++;
		}
	}
}

// Everyone comes back after the server was killed.
Bot* comeBack(World& r_world) {
	if (std::system(r_world.options.restart.c_str()) != 0) {
		r_world.fail("the server did not come back");
		return nullptr;
	}
	r_world.bots.clear();
	Bot* a = arrive(r_world, A);
	arrive(r_world, B);
	return a;
}

// Tell late_store.py what to do from now on, and let it read that.
void order(World& r_world, std::string const& p_order) {
	std::FILE* file = std::fopen(r_world.options.orders.c_str(), "w");
	if (file == nullptr) {
		r_world.fail("the store takes no orders");
		return;
	}
	std::fprintf(file, "%s\n", p_order.c_str());
	std::fclose(file);
	serve(r_world, nowUs() + 50'000, [] { return false; });
}

// A asks for a piece, and the server dies before the answer: before the commit, or between the commit and telling of
// it. Nobody may have been told; asked again under the same number it is one piece. late_store.py says when the
// commit with the piece's row goes by: it is durable at once, and the server hears of it one lateness later. What the
// new server holds says on which side of the commit the kill fell, and on the wrong side the turn does not count.
void dieBeforeTheAnswer(World& r_world, Bot& r_bot, Piece const& p_piece) {
	const bool committed = r_world.options.kill == "committed";
	const uint64_t late = r_world.options.storeLateUs;
	if (late == 0) {
		r_world.fail("the store is not late, so the kill cannot be timed");
		return;
	}
	const std::string seen = r_world.options.orders + ".seen";
	if (committed) {
		std::string row;
		for (const unsigned char byte : netphys::store::rowValue(pieceRow(p_piece))) {
			char digits[3];
			std::snprintf(digits, sizeof digits, "%02x", byte);
			row += digits;
		}
		order(r_world, "watch " + row);
	}
	send(r_world, r_bot, encodePiece(COMMAND_BUILD, p_piece));
	if (committed && !serve(r_world, nowUs() + GIVE_UP_US, [&] { return access(seen.c_str(), F_OK) == 0; })) {
		r_world.fail("the commit was not seen to go by");
		return;
	}
	serve(r_world, nowUs() + late / 2, [] { return false; });
	const uint32_t number = p_piece.number;
	for (std::unique_ptr<Bot> const& bot : r_world.bots) {
		if (bot->answers.contains(number) && bot->player == r_bot.player) {
			r_world.fail("the kill missed its moment: it was answered");
			return;
		}
		if (bot->pieces.size() != r_world.standing.size()) {
			r_world.fail("somebody was told of a piece before its answer was due");
			return;
		}
	}
	Bot* a = comeBack(r_world);
	if (a == nullptr) {
		return;
	}
	serve(r_world, nowUs() + 4'000'000, [&] { return a->allUs != 0; });
	const size_t expected = r_world.standing.size() + (committed ? 1 : 0);
	if (a->pieces.size() != expected) {
		r_world.fail(committed ? "the kill missed its moment: nothing was committed"
		                       : "the kill missed its moment: it was committed");
		return;
	}
	buildAll(r_world, *a, { p_piece }, false);
}

// The store says nothing for longer than the server waits. Whatever the answer is, the same request asked again makes
// one piece, and everyone is told of it.
void buildThroughSilence(World& r_world, Bot& r_bot, Piece const& p_piece) {
	order(r_world, "silent " + std::to_string(r_world.options.silentMs));
	const uint64_t until = nowUs() + 30'000'000;
	send(r_world, r_bot, encodePiece(COMMAND_BUILD, p_piece));
	while (nowUs() < until) {
		serve(r_world, nowUs() + 2'000'000, [&] { return r_bot.answers.contains(p_piece.number); });
		if (r_bot.answers.contains(p_piece.number) && r_bot.answers[p_piece.number].code == ANSWER_COMMITTED) {
			break;
		}
		r_bot.answers.erase(p_piece.number); // "the database did not take it" is no answer to whether it stands
		send(r_world, r_bot, encodePiece(COMMAND_BUILD, p_piece));
	}
	r_bot.answers.erase(p_piece.number);
	buildAll(r_world, r_bot, { p_piece }, false);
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
	for (std::pair<Bot*, Maker> const& each :
	     { std::pair<Bot*, Maker>{ a, { options.zone, A, "", "灯の人" } },
	       std::pair<Bot*, Maker>{ b, { options.zone, B, "Second circle", "Maker of lanterns" } } }) {
		if (ask(r_world, *each.first, { { 0, encodeMaker(each.second) } })[0].code != ANSWER_COMMITTED) {
			r_world.fail("a name was refused");
		}
		r_world.makers[each.second.player] = each.second;
	}
	uint32_t number = options.firstNumber;
	for (int made = 0; made < options.pieces; made += 16) {
		std::vector<Piece> crowd;
		for (int index = made; index < std::min(options.pieces, made + 16); index++) {
			Piece piece = pieceOfSituation(r_world, A, number++);
			piece.micrometres[0] = INT64_C(10'000) * index;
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
	const auto shown = b->pieces.find(first[0].number);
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
	// Somebody is still being told of what stands while this build is on its way.
	if (options.arrival == "during" && arrive(r_world, 204) == nullptr) {
		return;
	}
	buildAll(r_world, *b, { second }, true);
	if (options.silentMs != 0) {
		buildThroughSilence(r_world, *a, pieceOfSituation(r_world, A, number++));
	}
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
		if (options.kill == "asked" || options.kill == "committed") {
			dieBeforeTheAnswer(r_world, *a, last[0]);
			if (!r_world.wrong.empty()) {
				return;
			}
		} else {
			buildAll(r_world, *a, last, false);
			if (options.kill == "idle") {
				serve(r_world, nowUs() + 1'000'000, [] { return false; });
			}
			if (comeBack(r_world) == nullptr) {
				return;
			}
		}
	}
	Bot* c = arrive(r_world, 203);
	if (c == nullptr) {
		return;
	}
	serve(r_world, c->upUs + 4'000'000, [&] {
		return std::all_of(r_world.bots.begin(), r_world.bots.end(), [&](std::unique_ptr<Bot> const& p_bot) {
			return p_bot->allUs != 0 && p_bot->pieces.size() == r_world.standing.size() &&
			       p_bot->makers == r_world.makers;
		});
	});
	r_world.worstArrivalUs = c->allUs > c->upUs ? c->allUs - c->upUs : 0;
	if (r_world.worstArrivalUs > ARRIVAL_WITHIN_US) {
		r_world.fail("somebody who arrived later was told late");
	}
	judgeWorld(r_world);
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
		{ "--kill", [&](std::string const& v) { options.kill = v; } },
		{ "--store-late", [&](std::string const& v) { options.storeLateUs = std::stoull(v) * 1000; } },
		{ "--arrival", [&](std::string const& v) { options.arrival = v; } },
		{ "--orders", [&](std::string const& v) { options.orders = v; } },
		{ "--silent", [&](std::string const& v) { options.silentMs = std::stoi(v); } },
		{ "--first-number", [&](std::string const& v) { options.firstNumber = (uint32_t)std::stoul(v); } }
	};
	for (int index = 1; index + 1 < p_count; index += 2) {
		const auto flag =
		    flags.find(p_arguments[index]);
		if (flag == flags.end()) {
			std::fprintf(stderr, "build_loop: unknown option %s\n", p_arguments[index]);
			return 2;
		}
		flag->second(p_arguments[index + 1]);
	}
	if (!std::set<std::string>{ "answered", "idle", "asked", "committed" }.contains(options.kill) ||
	    !std::set<std::string>{ "after", "during" }.contains(options.arrival)) {
		std::fprintf(stderr, "build_loop: unknown --kill or --arrival\n");
		return 2;
	}
	world.chance.seed((uint32_t)options.situation + 1);
	fz_set_fixed_time((int64_t)time(nullptr));
	fz_entropy_force_host(0);
	if (fz_crypto_init() != 0 || !netphys::readClientLeaves(options.certificates, world.leaves)) {
		std::fprintf(stderr, "build_loop: no certificates in %s\n", options.certificates.c_str());
		return 2;
	}
	turn(world);
	std::string wrong;
	for (std::string const& what : world.wrong) {
		wrong += (wrong.empty() ? "\"" : ", \"") + what + "\"";
	}
	std::printf("{\"situation\": %d, \"people\": %d, \"pieces\": %d, \"loss\": %d, \"faults_caught\": %u, \"faults\": "
	            "%zu, \"success\": %s, "
	            "\"answer_ms\": %.1f, \"seen_ms\": %.1f, \"arrival_ms\": %.1f, \"wrong\": [%s]}\n",
	            options.situation,
	            options.people,
	            options.pieces,
	            options.loss,
	            world.faultsCaught,
	            FAULTS.size(),
	            world.wrong.empty() ? "true" : "false",
	            (double)world.worstAnswerUs / 1e3,
	            (double)world.worstSeenUs / 1e3,
	            (double)world.worstArrivalUs / 1e3,
	            wrong.c_str());
	return world.wrong.empty() ? 0 : 1;
}
