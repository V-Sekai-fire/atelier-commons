/*
 * IslandAuthority.cpp
 *
 * This source file is part of the FoundationDB open source project
 *
 * Copyright 2013-2026 Apple Inc. and the FoundationDB project authors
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

// IslandAuthority — the recruited island-authority role. One recruited process holds one island (zone 0) under
// its lease. The island itself is a state machine with a mailbox (island_machine.h) and its shell
// (island_relay.cpp): it serves the sessions' edge, answers an action after its fenced commit, relays a
// holder's motion at once and writes it behind in fenced commits that are safe to send again. It hosts no
// guest: the resident physics world is a later move.

#include <utility>
#include <variant>

#include "fdbclient/NativeAPI.h"
#include "fdbserver/core/ServerDBInfo.h"
#include "fdbserver/core/WaitFailure.h"
#include "fdbserver/core/WorkerInterface.h"
#include "fdbserver/islandauthority/IslandAuthority.h"
#include "fdbserver/islandauthority/island_relay.h"
#include "fdbserver/netphys/NetphysKeys.h"
#include "fdbserver/netphys/NetphysLease.h"
#include "fdbserver/workloads/NetphysFlowTxn.h"
#include "flow/ActorCollection.h"
#include "flow/Trace.h"
#include "flow/flow.h"
#include "flow/network.h"

namespace {

// Release the lease we still hold, in a fresh transaction, outside the cancelled island's frame. leaseRelease
// handles its own transaction errors and returns an outcome; a cancellation (actor_cancelled) or a genuinely
// non-retryable error propagates as a Flow Error to the entry actor's handler.
Future<Void> releaseIslandLease(Database database, Reference<island_authority::IslandLeaseHeld> state) {
	Transaction transaction(database);
	netphys::gate::FlowTxnAdapter adapter{ &transaction };
	co_await netphys::leaseRelease(adapter, island_authority::ISLAND_ZONE, state->owner, state->epoch);
	state->held = false;
}

} // namespace

Future<Void> islandAuthority(IslandAuthorityInterface interf, Reference<AsyncVar<ServerDBInfo> const> dbInfo) {
	Database db = openDBOnServer(dbInfo, TaskPriority::DefaultEndpoint, LockAware::True);
	ActorCollection actors;
	Reference<island_authority::IslandLeaseHeld> state = makeReference<island_authority::IslandLeaseHeld>();

	TraceEvent("IslandAuthority_Start", interf.id()).log();
	actors.add(traceRole(Role::ISLAND_AUTHORITY, interf.id()));
	actors.add(waitFailureServer(interf.waitFailure.getFuture()));
	Future<Void> core = island_authority::run_island(db, interf, state);

	try {
		// actors.getResult() never returns without throwing. core returns when it is fenced off the island;
		// a halt request arrives on index 1.
		std::variant<Void, HaltIslandAuthorityRequest, Void> result =
		    co_await race(core, interf.haltIslandAuthority.getFuture(), actors.getResult());
		core = Void(); // cancel the island loop before releasing so no in-flight commit races the release

		if (state->held) {
			co_await releaseIslandLease(db, state);
		}

		if (result.index() == 1) {
			HaltIslandAuthorityRequest request = std::get<1>(std::move(result));
			request.reply.send(Void());
			TraceEvent("IslandAuthority_Halted", interf.id()).detail("ReqID", request.requesterID);
		} else {
			TraceEvent("IslandAuthority_Dropped", interf.id());
		}
	} catch (Error& error) {
		// On cancellation the island is handed over by TTL expiry (a release cannot be co_awaited while
		// unwinding a cancellation). Any other error is a role failure the worker re-recruits past; rethrow
		// either way, and never at SevError here, so a benign cancellation does not fail the run.
		TraceEvent("IslandAuthority_Error", interf.id()).errorUnsuppressed(error);
		throw;
	}
}
