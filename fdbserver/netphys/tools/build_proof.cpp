// build_proof.cpp — a piece from its bytes to its row and back (NetphysBuild.h), over an in-memory store.
//
//   build_proof <build_golden.csv>
//
// The commands are held to a table a second program wrote. The commit is run through every fault MemTxn can
// plant. Each check that could pass by seeing nothing has a planted wrong version beside it that must fail.
#include "fdbserver/netphys/NetphysBuild.h"
#include "fdbserver/netphys/NetphysIncoming.h"
#include "fdbserver/netphys/tools/MemTxn.h"

#include <cstdio>
#include <fstream>
#include <functional>
#include <map>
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

static Answer builds(Store& r_store, Piece const& p_piece, Fence p_fence = {}, MemFaults* p_faults = nullptr) {
	MemTxn txn(&r_store, {}, p_faults);
	return valueOr(applyBuild(txn, p_piece, MIDDLE, p_fence), Answer{});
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
			takes = [type](std::vector<uint8_t> const& p_b) { return decodePiece(type, p_b.data(), p_b.size()).has_value(); };
			right = hexOf(encodePiece(type, piece)) == hex && decodePiece(type, bytes.data(), bytes.size()) == piece;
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
	check("the golden table was read (" + std::to_string(rows) + " rows)", rows == 13);
	check("every row encodes and decodes exactly", wrong == 0);
	check("planted: " + std::to_string(altered) + " altered packets are all refused", altered > 0 && alteredTaken == 0);

	// ---- a piece is a piece
	std::vector<std::pair<std::string, std::function<void(Piece&)>>> bad = {
		{ "an unknown primitive", [](Piece& r) { r.op = 0x06; } },
		{ "a size under the least", [](Piece& r) { r.sizes[0] = SIZE_LEAST_MICROMETRES - 1; } },
		{ "a size over the most", [](Piece& r) { r.sizes[0] = SIZE_MOST_MICROMETRES + 1; } },
		{ "a size the primitive does not have", [](Piece& r) { r.sizes[1] = 100'000; } },
		{ "a torus with no hole", [](Piece& r) { r.op = PIECE_TORUS; r.sizes[1] = r.sizes[0]; } },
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
		check("control: the largest piece at the island's bound is taken", builds(store, edge).code == ANSWER_COMMITTED);
	}

	// ---- the commit
	{
		Store store;
		grant(store, 201);
		const Answer answer = builds(store, ball(201, 1));
		Piece expected = ball(201, 1);
		expected.number = 1;
		Pieces pieces = standing(store);
		check("a build stands as asked, turn and all", answer.code == ANSWER_COMMITTED && answer.gid == 1 &&
		                                                   pieces == Pieces{ { 1, expected } });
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
		check("without the grant nothing is built", builds(store, ball(201, 1)).code == ANSWER_DENIED && store == before);
		grant(store, 202);
		check("another player's grant does not help", builds(store, ball(201, 1)).code == ANSWER_DENIED);
	}
	for (CommitFault fault : { CommitFault::CONFLICT, CommitFault::TRANSACTION_TOO_OLD, CommitFault::UNKNOWN_APPLIED,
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
		check("a build that landed late is found by the repeat", failed.code == ANSWER_ERROR &&
		                                                             repeated.code == ANSWER_COMMITTED &&
		                                                             repeated.gid == 1 && standing(store).size() == 1);
	}
	{
		Store store;
		grant(store, 201);
		store[netphys::keys::authKey(netphys::keys::LEASE_TAG, ZONE, 0)] = netphys::keys::leaseValue(5, 3, 1);
		const Store before = store;
		check("a node that lost the island builds nothing", builds(store, ball(201, 1), { true, 5, 2 }).code == ANSWER_FENCED &&
		                                                        builds(store, ball(201, 1), { true, 4, 3 }).code == ANSWER_FENCED &&
		                                                        store == before);
		check("control: the node that holds it does", builds(store, ball(201, 1), { true, 5, 3 }).code == ANSWER_COMMITTED);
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

	// ---- taking a piece away
	{
		Store store;
		grant(store, 201);
		builds(store, ball(201, 1));
		const Store before = store;
		check("nobody removes another's piece", removes(store, { ZONE, 202, 1, 1 }).code == ANSWER_DENIED && store == before);
		check("its maker does, and may ask twice", removes(store, { ZONE, 201, 1, 1 }).code == ANSWER_COMMITTED &&
		                                                removes(store, { ZONE, 201, 1, 1 }).code == ANSWER_COMMITTED &&
		                                                standing(store).empty());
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
		check("control: two pushes of one cube are served as the newest", netphys::coalescePushes(arrivals).size() == 1);
	}

	// ---- telling viewers again
	for (uint32_t count : { 1u, 64u, 1024u }) {
		Pieces pieces;
		for (uint32_t gid = 1; gid <= count; gid++) {
			pieces[gid * 3] = ball(201, gid * 3);
		}
		PieceRepeater repeater;
		std::map<uint32_t, uint64_t> told;
		uint64_t longest = 0;
		size_t most = 0;
		const uint64_t step = 15'625;
		for (uint64_t now = step; now <= 6'000'000; now += step) {
			std::vector<uint32_t> due = repeater.due(pieces, now);
			most = std::max(most, due.size());
			for (uint32_t gid : due) {
				longest = std::max(longest, now - (told.count(gid) ? told[gid] : step));
				told[gid] = now;
			}
		}
		check(std::to_string(count) + " pieces: each told again within a second and a tick, in even steps",
		      told.size() == count && longest <= PIECE_REPEAT_US + 2 * step && most <= count / 64 + 1);
	}

	std::printf("RESULT: %s\n", failures == 0 ? "PASS" : "FAIL");
	return failures == 0 ? 0 : 1;
}
