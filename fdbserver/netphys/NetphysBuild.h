/*
 * NetphysBuild.h — the build commit (design/commands.md, type 2).
 *
 * One fenced transaction: read the island lease (owner + epoch fence), read
 * the build and work rows, deny a duplicate gid or a work already published
 * under another circle, clamp the position to the world, then write both
 * rows and bump the build clock. Answered only after the commit, as every
 * action is (design/tick.md). A commit reports the rows it wrote through
 * r_committed, so netphysd keeps them without reading them back.
 */
#ifndef FDBSERVER_NETPHYS_NETPHYSBUILD_H
#define FDBSERVER_NETPHYS_NETPHYSBUILD_H
#pragma once

#include "fdbserver/netphys/NetphysCore.h"
#include "fdbserver/netphys/NetphysKeys.h"

#include <array>
#include <cstdint>
#include <optional>

namespace netphys {

inline constexpr uint8_t BUILD_TAG = 18; // authKey(18, zone, gid) -> build row
inline constexpr uint8_t WORK_TAG = 19; // authKey(19, zone, addr-prefix) -> work row

// The build row a committed build wrote, for netphysd's sim bookkeeping.
struct BuildCommitted {
	uint32_t circle = 0;
	uint32_t creator = 0;
	std::array<uint8_t, 32> addr = {};
	int64_t posUm[3] = { 0, 0, 0 };
	uint64_t clock = 0;
};

// Serialized build row value: circle u32 BE, creator u32 BE, addr 32 bytes,
// pos 3 x int64 BE, clock u64 BE.
inline ByteString encodeBuildRow(BuildCommitted const& p_row) {
	ByteString value;
	value.reserve(8 + 32 + 24 + 8);
	auto append = [](ByteString& p_out, uint64_t p_value, int p_bytes) {
		for (int i = p_bytes - 1; i >= 0; i--) {
			p_out.push_back((uint8_t)(p_value >> (8 * i)));
		}
	};
	append(value, p_row.circle, 4);
	append(value, p_row.creator, 4);
	for (uint8_t byte : p_row.addr) {
		value.push_back(byte);
	}
	for (int axis = 0; axis < 3; axis++) {
		append(value, (uint64_t)p_row.posUm[axis], 8);
	}
	append(value, p_row.clock, 8);
	return value;
}

// The work row: the full 32-byte address, then the circle it is published under.
inline ByteString encodeWorkRow(std::array<uint8_t, 32> const& p_addr, uint32_t p_circle) {
	ByteString value;
	value.reserve(36);
	for (uint8_t byte : p_addr) {
		value.push_back(byte);
	}
	for (int i = 3; i >= 0; i--) {
		value.push_back((uint8_t)(p_circle >> (8 * i)));
	}
	return value;
}

// Key of a work row: tag 19, zone, first 4 bytes of the address. A prefix
// collision with a different full address is refused by the full-address
// comparison in buildApply (safe direction).
inline ByteString workKey(uint32_t p_zone, std::array<uint8_t, 32> const& p_addr) {
	ByteString key = keys::authKey(WORK_TAG, p_zone, 0);
	key.resize(9);
	for (int i = 0; i < 4; i++) {
		key[5 + i] = p_addr[i];
	}
	return key;
}

inline bool buildLanded(std::array<uint8_t, 32> const& p_addr, uint32_t p_circle, ByteString const& p_value) {
	if (p_value.size() != 36) {
		return false;
	}
	for (size_t i = 0; i < 32; i++) {
		if (p_value[i] != p_addr[i]) {
			return false;
		}
	}
	uint32_t circle = 0;
	for (size_t i = 0; i < 4; i++) {
		circle = (circle << 8) | (uint8_t)p_value[32 + i];
	}
	return circle == p_circle;
}

template <class Txn>
typename Txn::template Result<int> buildApply(Txn& p_txn,
                                              uint32_t p_zone,
                                              uint32_t p_gid,
                                              uint32_t p_player,
                                              uint32_t p_circle,
                                              uint32_t p_creator,
                                              std::array<uint8_t, 32> const& p_addr,
                                              int64_t const p_posUm[3],
                                              uint64_t p_me,
                                              uint64_t p_epoch,
                                              BuildCommitted* r_committed = nullptr) {
	(void)p_player;
	// Position clamp, before any read or write (L7/L8 seeds hit the fence
	// first, so a clamped build is still a build, not a denial).
	int64_t posUm[3];
	for (int axis = 0; axis < 3; axis++) {
		posUm[axis] = p_posUm[axis] < keys::positional::WORLD_MIN_UM ? keys::positional::WORLD_MIN_UM
		              : p_posUm[axis] > keys::positional::WORLD_MIN_UM + keys::positional::WORLD_EXTENT_UM
		                  ? keys::positional::WORLD_MIN_UM + keys::positional::WORLD_EXTENT_UM
		                  : p_posUm[axis];
	}
	bool unknownResult = false;
	uint64_t committedClock = 0;
	for (;;) {
		int transient = 0;
		try {
			std::optional<ByteString> leaseRaw = co_await p_txn.get(keys::authKey(keys::LEASE_TAG, p_zone, 0));
			std::optional<keys::LeaseRecord> lease = leaseRaw.has_value() ? keys::parseLease(*leaseRaw) : std::nullopt;
			if (!lease.has_value() || lease->owner != p_me || lease->epoch != p_epoch) {
				co_return OUT_DENIED; // fenced: not this node's island
			}
			std::optional<ByteString> build = co_await p_txn.get(detail::authKey(BUILD_TAG, p_zone, p_gid));
			std::optional<ByteString> work = co_await p_txn.get(workKey(p_zone, p_addr));
			if (unknownResult && build.has_value() && build->size() >= 8 && work.has_value() &&
			    buildLanded(p_addr, p_circle, *work)) {
				BuildCommitted committed;
				committed.circle = p_circle;
				committed.creator = p_creator;
				committed.addr = p_addr;
				for (int axis = 0; axis < 3; axis++) {
					committed.posUm[axis] = posUm[axis];
				}
				committed.clock = committedClock;
				if (r_committed != nullptr) {
					*r_committed = committed;
				}
				co_return OUT_COMMITTED; // our 1021 attempt landed; do not re-apply
			}
			if (build.has_value()) {
				co_return OUT_DENIED; // gid already built
			}
			if (work.has_value()) {
				// Same work under a second circle is refused; a prefix
				// collision with a different address is refused too.
				co_return OUT_DENIED;
			}
			committedClock = 1;
			BuildCommitted row;
			row.circle = p_circle;
			row.creator = p_creator;
			row.addr = p_addr;
			for (int axis = 0; axis < 3; axis++) {
				row.posUm[axis] = posUm[axis];
			}
			row.clock = committedClock;
			p_txn.set(detail::authKey(BUILD_TAG, p_zone, p_gid), encodeBuildRow(row));
			p_txn.set(workKey(p_zone, p_addr), encodeWorkRow(p_addr, p_circle));
			co_await p_txn.commit();
			if (r_committed != nullptr) {
				*r_committed = row;
			}
			co_return OUT_COMMITTED;
		} catch (typename Txn::Error& error) {
			const int errorCode = Txn::code(error);
			if (errorCode == TXN_OPERATION_CANCELLED) {
				throw;
			}
			if (errorCode == TXN_NOT_COMMITTED) {
				co_return OUT_CONFLICT;
			}
			if (errorCode == TXN_COMMIT_UNKNOWN_RESULT) {
				unknownResult = true;
			}
			transient = errorCode;
		}
		co_await p_txn.onError(transient);
	}
}

} // namespace netphys

#endif // FDBSERVER_NETPHYS_NETPHYSBUILD_H
