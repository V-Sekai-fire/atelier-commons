// Gate for fabric::decodePositionXY, the relay's fast path that reads a ghost's planar position straight off
// the ent-row tuple value instead of unpacking the whole packet. For every position it must return exactly what
// the full decodeEntityValue would, and it must decline a negative coordinate (game positions never go
// negative) so relay_read falls back rather than misreading. Self-contained: builds its own packets, so it
// needs no golden corpus. Prints DECODE_XY_PASS / DECODE_XY_FAIL.
#include "fabric.hpp"

#include <cstdint>
#include <cstdio>
#include <vector>

namespace {

int failures = 0;

void check(bool condition, const char* label) {
	if (!condition) {
		std::printf("  FAIL: %s\n", label);
		++failures;
	}
}

// decodePositionXY must agree with the full decode for a position both axes of which are non-negative.
void expectMatch(int64_t x, int64_t y, const char* label) {
	fabric::Packet packet;
	packet.position[0] = x;
	packet.position[1] = y;
	packet.position[2] = 7; // a non-zero later field must not disturb the first two
	packet.classOwner = (1u << 24) | 3u;
	packet.hlc = fabric::hlc::pack(fabric::hlc::Clock{ 42, 1 });
	const std::string value = fabric::encodeEntityValue(packet);
	StringRef encoded((const uint8_t*)value.data(), (int)value.size());
	const fabric::Packet full = fabric::decodeEntityValue(encoded, packet.gid);
	int64_t fastX = 0, fastY = 0;
	const bool ok = fabric::decodePositionXY(encoded, fastX, fastY);
	check(ok, label);
	check(fastX == full.position[0] && fastY == full.position[1], label);
	check(fastX == x && fastY == y, label);
}

} // namespace

int main() {
	// Zero (the tuple integer zero code 0x14), one-byte, the game's real range (~10^7 um, three bytes), and the
	// byte-width boundaries up to eight bytes: every positive width the fast reader must handle.
	expectMatch(0, 0, "zero");
	expectMatch(0, 5000000, "zero then three-byte");
	expectMatch(1, 255, "one-byte boundary");
	expectMatch(256, 65535, "two-byte boundary");
	expectMatch(5000000, 9999000, "game range (world is 10000 units = 10^7 um)");
	expectMatch(16777216, 4294967295LL, "three/four-byte boundary");
	expectMatch((int64_t)1 << 48, ((int64_t)1 << 62), "high widths (seven/eight byte)");

	// Control: a negative coordinate encodes with a tuple code below the integer zero code, which the fast
	// reader must decline (so relay_read falls back to the full decode). A reader that accepted it would not
	// fire this control. Negative on either axis, and on the second axis alone (the first parses, the second
	// must still be refused).
	for (auto pair : std::vector<std::pair<int64_t, int64_t>>{ { -1, 10 }, { 10, -1 }, { -5, -5 } }) {
		fabric::Packet packet;
		packet.position[0] = pair.first;
		packet.position[1] = pair.second;
		const std::string value = fabric::encodeEntityValue(packet);
		int64_t x = 123, y = 456;
		const bool accepted =
		    fabric::decodePositionXY(StringRef((const uint8_t*)value.data(), (int)value.size()), x, y);
		check(!accepted, "CONTROL: decodePositionXY declines a negative coordinate");
		const fabric::Packet full =
		    fabric::decodeEntityValue(StringRef((const uint8_t*)value.data(), (int)value.size()), packet.gid);
		check(full.position[0] == pair.first && full.position[1] == pair.second,
		      "the full decode still reads the negative position the fast path declined");
	}

	if (failures == 0) {
		std::printf("DECODE_XY_PASS\n");
		return 0;
	}
	std::printf("DECODE_XY_FAIL (%d checks failed)\n", failures);
	return 1;
}
