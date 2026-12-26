/*
 * build_proof.cpp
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

// build_proof.cpp — a piece from its bytes to its row and back (NetphysBuild.h), over an in-memory store.
//
//   build_proof <build_golden.csv>
//
// The commands are held to a table a second program wrote. The commit is run through every fault MemTxn can
// plant. Each check that could pass by seeing nothing has a planted wrong version beside it that must fail.
#include "fdbserver/netphys/NetphysBuild.h"
#include "fdbserver/netphys/NetphysIncoming.h"
#include "fdbserver/netphys/tools/MemTxn.h"

#include <algorithm>
#include <cstdio>
#include <deque>
#include <fstream>
#include <functional>
#include <map>
#include <random>
#include <set>
#include <sstream>
#include <string>
#include <vector>

using namespace netphys::build;
using Store = std::map<std::string, std::string>;
using Pieces = std::map<uint32_t, Piece>;

static constexpr uint32_t ZONE = 7777;
static constexpr std::array<int64_t, 3> MIDDLE = { 5'000'000, 0, -3'000'000 };

static Piece ball(uint32_t p_player, uint32_t p_number) {
	Piece piece;
	piece.zone = ZONE;
	piece.player = p_player;
	piece.number = p_number;
	piece.circle = 7;
	piece.creator = 9;
	piece.op = PIECE_SPHERE;
	piece.colour[0] = 217;
	piece.colour[1] = 74;
	piece.sizes[0] = 150'000;
	piece.micrometres[0] = MIDDLE[0] + 1;
	piece.micrometres[1] = 1'200'000;
	piece.micrometres[2] = MIDDLE[2] - 1;
	piece.turn[2] = -32768; // a half turn
	return piece;
}

static void grant(Store& r_store, uint32_t p_player) {
	r_store[grantKey(p_player, ZONE)] = "";
}

// r_standing is the piece that netphysd tells everyone of; when the answer is COMMITTED and there is none, it tells
// them that the piece is gone.
static Answer builds(Store& r_store,
                     Piece const& p_piece,
                     Fence p_fence,
                     MemFaults* p_faults,
                     std::optional<Piece>& r_standing) {
	MemTxn txn(&r_store, {}, p_faults);
	return valueOr(applyBuild(txn, p_piece, MIDDLE, p_fence, r_standing), Answer{});
}

static Answer builds(Store& r_store, Piece const& p_piece, Fence p_fence = {}, MemFaults* p_faults = nullptr) {
	std::optional<Piece> ignored;
	return builds(r_store, p_piece, p_fence, p_faults, ignored);
}

static Answer removes(Store& r_store, Removal const& p_removal, Fence p_fence = {}, MemFaults* p_faults = nullptr) {
	MemTxn txn(&r_store, {}, p_faults);
	return valueOr(applyRemoval(txn, p_removal, p_fence), Answer{});
}

static Pieces standing(Store& r_store) {
	MemTxn txn(&r_store);
	return readPieces(txn, ZONE).get();
}

static std::vector<int64_t> numbersOf(std::string const& p_fields) {
	std::istringstream in(p_fields);
	std::vector<int64_t> out;
	int64_t number;
	while (in >> number) {
		out.push_back(number);
	}
	return out;
}

static std::string hexOf(PacketBytes const& p_packet) {
	std::string out;
	char digits[3];
	for (uint8_t byte : p_packet) {
		std::snprintf(digits, sizeof digits, "%02x", byte);
		out += digits;
	}
	return out;
}

static std::vector<uint8_t> bytesOfHex(std::string const& p_hex) {
	std::vector<uint8_t> out;
	for (size_t index = 0; index + 1 < p_hex.size(); index += 2) {
		out.push_back((uint8_t)std::stoul(p_hex.substr(index, 2), nullptr, 16));
	}
	return out;
}

static Piece pieceFrom(std::vector<int64_t> const& p_n) {
	Piece piece;
	piece.zone = (uint32_t)p_n[0];
	piece.player = (uint32_t)p_n[1];
	piece.number = (uint32_t)p_n[2];
	piece.circle = (uint32_t)p_n[3];
	piece.creator = (uint32_t)p_n[4];
	piece.op = (uint8_t)p_n[5];
	for (size_t index = 0; index < 3; index++) {
		piece.colour[index] = (uint8_t)p_n[6 + index];
		piece.sizes[index] = (uint32_t)p_n[9 + index];
		piece.micrometres[index] = p_n[12 + index];
		piece.turn[index] = (int16_t)p_n[15 + index];
	}
	piece.fromZone = (uint32_t)p_n[18];
	piece.fromGid = (uint32_t)p_n[19];
	return piece;
}

int main(int p_count, char** p_arguments) {
	int failures = 0;
	std::function<void(std::string const&, bool)> check = [&](std::string const& p_name, bool p_pass) {
		std::printf("%s %s\n", p_pass ? "PASS" : "FAIL", p_name.c_str());
		failures += p_pass ? 0 : 1;
	};

	// ---- the bytes
	std::ifstream table(p_count > 1 ? p_arguments[1] : "");
	std::string line;
	size_t rows = 0;
	size_t wrong = 0;
	size_t altered = 0;
	size_t alteredTaken = 0;
	std::getline(table, line);
	while (std::getline(table, line)) {
		const size_t first = line.find(',');
		const size_t second = line.find(',', first + 1);
		const std::string kind = line.substr(0, first);
		const std::vector<int64_t> n = numbersOf(line.substr(first + 1, second - first - 1));
		std::string hex = line.substr(second + 1, 200);
		const std::vector<uint8_t> bytes = bytesOfHex(hex);
		rows++;
		std::function<bool(std::vector<uint8_t> const&)> takes;
		bool right = false;
		if (kind == "build" || kind == "built") {
			const uint16_t type = kind == "build" ? COMMAND_BUILD : COMMAND_BUILT;
			const Piece piece = pieceFrom(n);
			takes = [type](std::vector<uint8_t> const& p_b) {
				return decodePiece(type, p_b.data(), p_b.size()).has_value();
			};
			right = hexOf(encodePiece(type, piece)) == hex && decodePiece(type, bytes.data(), bytes.size()) == piece;
		} else if (kind == "standing") {
			takes = [](std::vector<uint8_t> const& p_b) { return decodeStanding(p_b.data(), p_b.size()).has_value(); };
			right = hexOf(encodeStanding((uint32_t)n[0])) == hex &&
			        decodeStanding(bytes.data(), bytes.size()) == std::optional<uint32_t>((uint32_t)n[0]);
		} else if (kind == "maker") {
			std::istringstream fields(line.substr(first + 1, second - first - 1));
			Maker maker;
			std::string circle;
			std::string name;
			fields >> maker.zone >> maker.player >> circle >> name;
			const std::vector<uint8_t> circleBytes = bytesOfHex(circle == "-" ? "" : circle);
			const std::vector<uint8_t> nameBytes = bytesOfHex(name);
			maker.circle.assign(circleBytes.begin(), circleBytes.end());
			maker.creatorName.assign(nameBytes.begin(), nameBytes.end());
			takes = [](std::vector<uint8_t> const& p_b) { return decodeMaker(p_b.data(), p_b.size()).has_value(); };
			right = hexOf(encodeMaker(maker)) == hex && decodeMaker(bytes.data(), bytes.size()) == maker;
		} else if (kind == "remove") {
			const Removal removal{ (uint32_t)n[0], (uint32_t)n[1], (uint32_t)n[2], (uint32_t)n[3] };
			takes = [](std::vector<uint8_t> const& p_b) { return decodeRemoval(p_b.data(), p_b.size()).has_value(); };
			right = hexOf(encodeRemoval(removal)) == hex && decodeRemoval(bytes.data(), bytes.size()) == removal;
		} else {
			const Answer answer{ (uint32_t)n[0], (uint32_t)n[1], (uint32_t)n[2], (uint32_t)n[3], (uint32_t)n[4] };
			takes = [](std::vector<uint8_t> const& p_b) { return decodeAnswer(p_b.data(), p_b.size()).has_value(); };
			right = hexOf(encodeAnswer(answer)) == hex && decodeAnswer(bytes.data(), bytes.size()) == answer;
		}
		wrong += right ? 0 : 1;
		// Bytes outside the run, a wrong type, a wrong length: none of them is this command.
		for (size_t at : { (size_t)0, (size_t)45, (size_t)51, (size_t)52, (size_t)54, (size_t)99 }) {
			std::vector<uint8_t> changed = bytes;
			changed[at] ^= 0x40;
			altered++;
			alteredTaken += takes(changed) ? 1 : 0;
		}
		std::vector<uint8_t> shorter(bytes.begin(), bytes.end() - 1);
		altered++;
		alteredTaken += takes(shorter) ? 1 : 0;
	}
	check("the golden table was read (" + std::to_string(rows) + " rows)", rows == 17);
	check("every row encodes and decodes exactly", wrong == 0);
	check("planted: " + std::to_string(altered) + " altered packets are all refused", altered > 0 && alteredTaken == 0);

	// ---- a piece is a piece
	std::vector<std::pair<std::string, std::function<void(Piece&)>>> bad = {
		{ "an unknown primitive", [](Piece& r) { r.op = 0x06; } },
		{ "a size under the least", [](Piece& r) { r.sizes[0] = SIZE_LEAST_MICROMETRES - 1; } },
		{ "a size over the most", [](Piece& r) { r.sizes[0] = SIZE_MOST_MICROMETRES + 1; } },
		{ "a size the primitive does not have", [](Piece& r) { r.sizes[1] = 100'000; } },
		{ "a torus with no hole",
		  [](Piece& r) {
		      r.op = PIECE_TORUS;
		      r.sizes[1] = r.sizes[0];
		  } },
		{ "a place outside the island", [](Piece& r) { r.micrometres[2] = MIDDLE[2] + PLACE_MOST_MICROMETRES + 1; } },
		{ "a place at the end of the integers", [](Piece& r) { r.micrometres[0] = INT64_MIN; } }
	};
	for (std::pair<std::string, std::function<void(Piece&)>> const& each : bad) {
		Store store;
		grant(store, 201);
		const Store before = store;
		Piece piece = ball(201, 1);
		each.second(piece);
		check("refused, and nothing written: " + each.first,
		      builds(store, piece).code == ANSWER_NOT_A_PIECE && store == before);
	}
	{
		Store store;
		grant(store, 201);
		Piece edge = ball(201, 1);
		edge.sizes[0] = SIZE_MOST_MICROMETRES;
		edge.micrometres[2] = MIDDLE[2] + PLACE_MOST_MICROMETRES;
		check("control: the largest piece at the island's bound is taken",
		      builds(store, edge).code == ANSWER_COMMITTED);
	}

	// ---- the commit
	{
		Store store;
		grant(store, 201);
		const Answer answer = builds(store, ball(201, 1));
		Piece expected = ball(201, 1);
		expected.number = 1;
		Pieces pieces = standing(store);
		check("a build stands as asked, turn and all",
		      answer.code == ANSWER_COMMITTED && answer.gid == 1 && pieces == Pieces{ { 1, expected } });
		Piece other = expected;
		other.colour[0]++;
		check("planted: another colour is not the same piece", !(pieces == Pieces{ { 1, other } }));

		const Store before = store;
		Piece again = ball(201, 1);
		check("a repeat answers with the piece it made, and writes nothing",
		      builds(store, again) == answer && store == before);
		check("the next build is another piece", builds(store, ball(201, 2)).gid == 2 && standing(store).size() == 2);
	}
	{
		Store store;
		const Store before = store;
		check("without the grant nothing is built",
		      builds(store, ball(201, 1)).code == ANSWER_DENIED && store == before);
		grant(store, 202);
		check("another player's grant does not help", builds(store, ball(201, 1)).code == ANSWER_DENIED);
	}
	for (CommitFault fault : { CommitFault::CONFLICT,
	                           CommitFault::TRANSACTION_TOO_OLD,
	                           CommitFault::UNKNOWN_APPLIED,
	                           CommitFault::UNKNOWN_LOST }) {
		Store store;
		grant(store, 201);
		MemFaults faults;
		faults.armed = { fault, fault };
		const Answer answer = builds(store, ball(201, 1), {}, &faults);
		check("commit fault " + std::to_string((int)fault) + ": one piece, not two, not none",
		      answer.code == ANSWER_COMMITTED && answer.gid == 1 && standing(store).size() == 1);
	}
	{
		// A commit that times out may land after the person was told that it failed. Their repeat must find it.
		Store store;
		grant(store, 201);
		MemFaults faults;
		faults.armed = { CommitFault::TIMEOUT_IN_FLIGHT };
		const Answer failed = builds(store, ball(201, 1), {}, &faults);
		landInFlight(faults, store, 0);
		const Answer repeated = builds(store, ball(201, 1));
		check("a build that landed late is found by the repeat",
		      failed.code == ANSWER_ERROR && repeated.code == ANSWER_COMMITTED && repeated.gid == 1 &&
		          standing(store).size() == 1);
	}
	{
		Store store;
		grant(store, 201);
		store[netphys::keys::authKey(netphys::keys::LEASE_TAG, ZONE, 0)] = netphys::keys::leaseValue(5, 3, 1);
		const Store before = store;
		check("a node that lost the island builds nothing",
		      builds(store, ball(201, 1), { true, 5, 2 }).code == ANSWER_FENCED &&
		          builds(store, ball(201, 1), { true, 4, 3 }).code == ANSWER_FENCED && store == before);
		check("control: the node that holds it does",
		      builds(store, ball(201, 1), { true, 5, 3 }).code == ANSWER_COMMITTED);
	}
	{
		Store store;
		grant(store, 201);
		grant(store, 202);
		bool all = true;
		for (uint32_t number = 1; number <= PIECES_MOST_IN_ZONE; number++) {
			all = all && builds(store, ball(201, number)).code == ANSWER_COMMITTED;
		}
		check("a zone takes its most pieces and then says it is full",
		      all && builds(store, ball(202, 1)).code == ANSWER_FULL && standing(store).size() == PIECES_MOST_IN_ZONE);
		check("a place that was freed is given again, under a new gid",
		      removes(store, { ZONE, 201, 5, 1 }).code == ANSWER_COMMITTED &&
		          builds(store, ball(202, 1)).gid == PIECES_MOST_IN_ZONE + 1);
	}

	// ---- the store fails while it is read
	{
		Store store;
		grant(store, 201);
		Piece expected = ball(201, 1);
		expected.number = 1;
		// Each read in turn fails, for a moment or for good, in a build and in its repeat.
		int failed = 0, toldGone = 0, wrong = 0;
		for (int code : { netphys::TXN_FUTURE_VERSION, netphys::TXN_TIMED_OUT }) {
			for (size_t read = 0; read < 8; read++) {
				for (bool repeat : { false, true }) {
					store.clear();
					grant(store, 201);
					if (repeat) {
						builds(store, ball(201, 1));
					}
					MemFaults faults;
					faults.armedReads.assign(read, 0);
					faults.armedReads.push_back(code);
					std::optional<Piece> piece;
					const Answer answer = builds(store, ball(201, 1), {}, &faults, piece);
					const bool reached = faults.armedReads.empty();
					failed += reached;
					toldGone += answer.code == ANSWER_COMMITTED && !piece.has_value();
					const bool good = code == netphys::TXN_FUTURE_VERSION || !reached;
					wrong += good ? piece != expected : answer.code != ANSWER_ERROR;
				}
			}
		}
		check("whichever read fails, nobody is told that a piece that stands is gone (" + std::to_string(failed) +
		          " reads failed)",
		      failed >= 12 && toldGone == 0 && wrong == 0);
		std::optional<Piece> piece;
		removes(store, { ZONE, 201, 1, 1 });
		check("control: a repeat of a build that was taken away finds that it is gone",
		      builds(store, ball(201, 1), {}, nullptr, piece).code == ANSWER_COMMITTED && !piece.has_value());
	}
	{
		Store store;
		grant(store, 201);
		builds(store, ball(201, 1));
		MemFaults faults;
		faults.armedReads = { netphys::TXN_FUTURE_VERSION, netphys::TXN_TRANSACTION_TOO_OLD };
		MemTxn txn(&store, {}, &faults);
		check("a zone whose read fails for a moment comes up with its pieces",
		      valueOr(readPieces(txn, ZONE), Pieces{}).size() == 1 && faults.armedReads.empty());
		faults.armedReads = { netphys::TXN_TIMED_OUT };
		MemTxn failing(&store, {}, &faults);
		check("a zone that can't be read is not an empty zone", readPieces(failing, ZONE).failed());
	}

	// ---- taking a piece away
	{
		Store store;
		grant(store, 201);
		builds(store, ball(201, 1));
		const Store before = store;
		check("nobody removes another's piece",
		      removes(store, { ZONE, 202, 1, 1 }).code == ANSWER_DENIED && store == before);
		check("its maker does, and may ask twice",
		      removes(store, { ZONE, 201, 1, 1 }).code == ANSWER_COMMITTED &&
		          removes(store, { ZONE, 201, 1, 1 }).code == ANSWER_COMMITTED && standing(store).empty());
		builds(store, ball(201, 1));
		check("a late repeat of the build does not bring it back", standing(store).empty());
	}

	// ---- two builds in one pass of the drain
	{
		const PacketBytes first = encodePiece(COMMAND_BUILD, ball(201, 1));
		const PacketBytes second = encodePiece(COMMAND_BUILD, ball(201, 2));
		std::vector<netphys::SessionDatagram> arrivals;
		for (PacketBytes const& packet : { first, second }) {
			arrivals.push_back({ nullptr, std::vector<uint8_t>(packet.begin(), packet.end()) });
		}
		check("two builds that arrive together are both served", netphys::coalescePushes(arrivals).size() == 2);
		// The same two as hand pushes of one cube are one: the newest. This is what the builds were taken for.
		for (netphys::SessionDatagram& arrival : arrivals) {
			arrival.bytes[51] = netphys::CLASS_PROP;
		}
		check("control: two pushes of one cube are served as the newest",
		      netphys::coalescePushes(arrivals).size() == 1);
	}

	// ---- telling viewers: a link that loses, repeats and reorders, and a viewer who believes only what they get
	struct Viewer {
		std::map<uint32_t, Piece> pieces;
		std::map<uint32_t, std::string> names;
		std::set<uint32_t> removed;
		bool all = false;
		size_t missingAtAll = 0; // pieces of the first telling not there when it was said to be all
	};
	std::function<bool(MailDefects, uint32_t, size_t&)> tells = [&](MailDefects p_defects,
	                                                                uint32_t p_seed,
	                                                                size_t& r_sent) {
		std::mt19937 chance(p_seed);
		PieceMail mail;
		mail.defects = p_defects;
		Viewer viewer;
		Pieces truth;
		std::string name;
		std::vector<PacketBytes> first = { encodeMaker({ ZONE, 201, "", "First" }) };
		for (uint32_t gid = 1; gid <= 40; gid++) {
			truth[gid] = ball(201, gid);
			first.push_back(encodePiece(COMMAND_BUILT, truth[gid]));
		}
		mail.introduce(ZONE, first);
		std::deque<PacketBytes> underWay;
		for (int turn = 0; turn < 4000 && (turn < 60 || !mail.allKnown() || mail.hasOutgoing() || !underWay.empty());
		     turn++) {
			if (turn < 50) { // the world changes while the letters are under way
				const uint32_t gid = 41 + (uint32_t)turn;
				truth[gid] = ball(202, gid);
				mail.tell(encodePiece(COMMAND_BUILT, truth[gid]));
				if (turn % 2 == 0) {
					truth.erase(gid - 20);
					mail.tell(encodeRemoval({ ZONE, 201, gid - 20, 5 }));
				}
				name = "Name " + std::to_string(turn);
				mail.tell(encodeMaker({ ZONE, 201, "Circle", name }));
			}
			for (PacketBytes const& packet : mail.take()) {
				underWay.push_back(packet);
				r_sent++;
			}
			for (size_t count = underWay.size() / 2 + 1; count > 0 && !underWay.empty(); count--) {
				const size_t which = chance() % std::min<size_t>(underWay.size(), 4);
				const PacketBytes packet = underWay[which];
				underWay.erase(underWay.begin() + (std::ptrdiff_t)which);
				const bool lost = chance() % 10 < 3;
				if (!lost) {
					if (std::optional<Piece> piece = decodePiece(COMMAND_BUILT, packet.data(), packet.size())) {
						if (viewer.removed.count(piece->number) == 0) {
							viewer.pieces[piece->number] = *piece;
						}
					} else if (std::optional<Removal> removal = decodeRemoval(packet.data(), packet.size())) {
						viewer.pieces.erase(removal->gid);
						viewer.removed.insert(removal->gid);
					} else if (std::optional<Maker> maker = decodeMaker(packet.data(), packet.size())) {
						viewer.names[maker->player] = maker->creatorName;
					} else if (decodeStanding(packet.data(), packet.size()).has_value()) {
						viewer.all = true;
						for (uint32_t gid = 1; gid <= 20; gid++) {
							viewer.missingAtAll += viewer.pieces.count(gid) == 0 ? 1 : 0;
						}
					}
				}
				mail.heard(packet.data(), packet.size(), !lost);
			}
		}
		return viewer.all && viewer.missingAtAll == 0 && viewer.pieces == truth && viewer.names[201] == name &&
		       mail.allKnown();
	};
	{
		size_t right = 0;
		size_t sent = 0;
		size_t sentIsKnown = 0;
		size_t newestAtOnce = 0;
		for (uint32_t seed = 1; seed <= 64; seed++) {
			size_t ignored = 0;
			right += tells({}, seed, sent) ? 1 : 0;
			sentIsKnown += tells({ .sentIsKnown = true }, seed, ignored) ? 0 : 1;
			newestAtOnce += tells({ .newestAtOnce = true }, seed, ignored) ? 0 : 1;
		}
		check("64 links that lose 3 in 10 and reorder: the viewer ends with exactly what stands, and \"that is all\" "
		      "comes after all of it (" +
		          std::to_string(sent / 64) + " packets a link)",
		      right == 64);
		check("planted: a letter that was sent counts as arrived (" + std::to_string(sentIsKnown) + " of 64 found)",
		      sentIsKnown == 64);
		check("planted: a newer letter goes while an older one is under way (" + std::to_string(newestAtOnce) +
		          " of 64 links end with an old name)",
		      newestAtOnce > 0);
	}
	{
		// An older letter arrives after a newer one was told: it says nothing of the newer.
		std::function<bool(MailDefects)> asksAgain = [&](MailDefects p_defects) {
			PieceMail mail;
			mail.defects = p_defects;
			const PacketBytes built = encodePiece(COMMAND_BUILT, ball(201, 1));
			const PacketBytes gone = encodeRemoval({ ZONE, 201, 1, 5 });
			mail.tell(built);
			mail.tell(gone);
			mail.heard(built.data(), built.size(), true);
			mail.take();
			mail.heard(gone.data(), gone.size(), false);
			const std::vector<PacketBytes> again = mail.take();
			return again.size() == 1 && again[0] == gone;
		};
		check("the word that a piece is gone goes again, though the word that it stood arrived", asksAgain({}));
		check("planted: any arrival counts for the newest letter", !asksAgain({ .anyArrivalCounts = true }));
		PieceMail empty;
		empty.introduce(ZONE, {});
		check("a newcomer to an empty zone is told that it is all",
		      empty.take() == std::vector<PacketBytes>{ encodeStanding(ZONE) });
	}

	// ---- names
	{
		Store store;
		grant(store, 201);
		MemTxn txn(&store);
		const Maker maker{ ZONE, 201, "", "灯の人" };
		check("a name is committed", valueOr(applyMaker(txn, maker, Fence{}), Answer{}).code == ANSWER_COMMITTED);
		MemTxn again(&store);
		check("a player without the grant has none",
		      valueOr(applyMaker(again, Maker{ ZONE, 202, "", "Someone" }, Fence{}), Answer{}).code == ANSWER_DENIED);
		MemTxn read(&store);
		check("and it is read back whole", readMakers(read, ZONE).get() == std::map<uint32_t, Maker>{ { 201, maker } });
		size_t taken = 0;
		const std::vector<std::string> bad = { "",
			                                   std::string(36, 'a'),
			                                   "a\nb",
			                                   "\x7f",
			                                   "\xc0\xaf", // an over-long slash
			                                   "\xed\xa0\x80", // half of a surrogate pair
			                                   "\xe7\x81", // cut short
			                                   "\xe2\x80\xaegnp", // turns the text around
			                                   "\xf5\x80\x80\x80" };
		for (std::string const& name : bad) {
			const PacketBytes packet = encodeMaker({ ZONE, 201, "", name });
			taken += decodeMaker(packet.data(), packet.size()).has_value() && name.size() <= NAME_BYTES ? 1 : 0;
			taken += name.size() > NAME_BYTES && isName(name) ? 1 : 0;
		}
		check("planted: " + std::to_string(bad.size()) + " names that may not be shown are refused", taken == 0);
	}

	std::printf("RESULT: %s\n", failures == 0 ? "PASS" : "FAIL");
	return failures == 0 ? 0 : 1;
}
