/*
 * island_world.cpp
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

#include "fdbserver/islandauthority/island_world.h"

#include "fdbserver/islandauthority/island_relay.h"
#include "fdbserver/netphys/TranslatedGuest.h"
#include "flow/Trace.h"

namespace island_authority {

namespace {

// An asset row holds a kilobyte (seed.cpp), so a page is hashed in well under a millisecond.
constexpr int GUEST_CHUNKS_A_READ = 100;

struct NamedGuest {
	std::string name;
	GuestProgram program;
};

Future<Void> read_guest(Database p_database, NamedGuest* r_guest) {
	Key next;
	Key end;
	bool more = true;
	while (more) {
		Transaction transaction(p_database);
		for (;;) {
			Error failure;
			try {
				if (r_guest->name.empty()) {
					std::string key = guest_key();
					Optional<Value> row = co_await transaction.get(Key(StringRef(key)));
					if (!row.present() || row.get().size() == 0) {
						co_return;
					}
					r_guest->name = row.get().toString();
					std::string first = netphys::releng::encodeTuple({ "asset", "mujoco-guest", r_guest->name });
					std::string last = netphys::releng::strinc(first);
					next = Key(StringRef(first));
					end = Key(StringRef(last));
				}
				RangeResult chunks = co_await transaction.getRange(KeyRangeRef(next, end), GUEST_CHUNKS_A_READ);
				for (KeyValueRef const& chunk : chunks) {
					r_guest->program.append(chunk.value.begin(), (size_t)chunk.value.size());
				}
				more = !chunks.empty();
				if (more) {
					next = keyAfter(chunks.back().key);
				}
				break;
			} catch (Error& error) {
				failure = error;
			}
			co_await transaction.onError(failure);
		}
	}
}

} // namespace

Future<bool> IslandWorld::run() {
	for (;;) {
		IslandPhysics::Progress progress = physics.advance();
		if (progress != IslandPhysics::Progress::running) {
			co_return progress == IslandPhysics::Progress::done;
		}
		co_await yield();
	}
}

Future<bool> IslandWorld::begin(Database p_database) {
	NamedGuest guest;
	co_await read_guest(p_database, &guest);
	if (guest.name.empty()) {
		co_return false;
	}
	char const* reason = "";
	netphys::FlowRV::NativeProgram const* translated = netphys::translated_guest(guest.name, reason);
	if (translated == nullptr) {
		TraceEvent(SevWarnAlways, "IslandAuthority_GuestInterpreted").detail("Named", guest.name).detail("Why", reason);
	}
	if (!physics.load(guest.program, guest.name, translated)) {
		TraceEvent(SevWarnAlways, "IslandAuthority_GuestRefused")
		    .detail("Named", guest.name)
		    .detail("Is", guest.program.name())
		    .detail("Bytes", guest.program.program().size());
		co_return false;
	}
	bool ready = co_await run();
	co_return ready;
}

Future<Optional<WorldTick>> IslandWorld::tick(std::vector<WorldCommand> p_commands, int p_steps) {
	if (!physics.begin_tick(p_commands, p_steps)) {
		co_return Optional<WorldTick>();
	}
	bool done = co_await run();
	if (!done) {
		co_return Optional<WorldTick>();
	}
	co_return physics.result();
}

} // namespace island_authority
