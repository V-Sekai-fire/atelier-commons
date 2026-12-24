/*
 * account_role.h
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

// What a process that is not a map hub asks, over Flow, to learn whose a session token is.
//
// The request carries the token's digest, so the token itself goes no further than the process its client
// gave it to. Whoever serves the request needs a database and the map's prefix and nothing else: no hub, and
// nothing kept between requests. The answer is true as of the version it was read at, which it states. A
// caller that is about to commit on the strength of a token should not ask at all, and should read the
// session in its own transaction instead (read_session_of_digest, account_service.h): only then is a session
// that ended before the commit sure to be refused by it.
#ifndef FDBSERVER_SPATIAL_FABRIC_ACCOUNT_ROLE_H
#define FDBSERVER_SPATIAL_FABRIC_ACCOUNT_ROLE_H

#include "fdbserver/spatial_fabric/account_service.h"

#include "fdbclient/NativeAPI.h"
#include "fdbrpc/fdbrpc.h"
#include "flow/ActorCollection.h"
#include "flow/flow.h"

#include <cstdint>
#include <string>

namespace spatial_fabric {

struct SessionVerifyReply {
	constexpr static FileIdentifier file_identifier = 13720431;
	bool found = false; // the digest names a session that has not run out, of an account that is not locked
	std::string account;
	int64_t persona = 0;
	int64_t expires_at = 0; // milliseconds of the Flow clock
	int64_t read_version = 0; // what the answer is true as of

	template <class Archive>
	void serialize(Archive& archive) {
		serializer(archive, found, account, persona, expires_at, read_version);
	}
};

struct SessionVerifyRequest {
	constexpr static FileIdentifier file_identifier = 13720432;
	std::string token_digest; // account_token_digest of the token
	ReplyPromise<SessionVerifyReply> reply;

	template <class Archive>
	void serialize(Archive& archive) {
		serializer(archive, token_digest, reply);
	}
};

inline Future<Void> answer_session_verification(Database database, std::string prefix, SessionVerifyRequest request) {
	SessionVerifyReply reply;
	const int64_t now = account_clock();
	Transaction transaction(database);
	MapTransaction reader{ &transaction, prefix };
	for (;;) {
		int failure = 0;
		try {
			SessionLookup lookup = co_await read_session_of_digest(&reader, request.token_digest, now);
			Version version = co_await transaction.getReadVersion();
			reply.found = lookup.found && lookup.account.locked_at == 0;
			if (reply.found) {
				reply.account = lookup.account.id;
				reply.persona = lookup.account.persona;
				reply.expires_at = lookup.session.expires_at;
			}
			reply.read_version = version;
			break;
		} catch (Error& error) {
			if (error.code() == error_code_actor_cancelled) {
				throw;
			}
			failure = error.code();
		}
		co_await reader.onError(failure);
	}
	request.reply.send(reply);
	co_return;
}

// Answers until cancelled. Each request is its own actor and its own transaction.
inline Future<Void> serve_session_verifications(Database database,
                                                std::string prefix,
                                                FutureStream<SessionVerifyRequest> requests) {
	ActorCollection answering(false);
	for (;;) {
		SessionVerifyRequest request;
		co_await Choose().When(requests, [&request](SessionVerifyRequest const& arrived) { request = arrived; }).run();
		answering.add(answer_session_verification(database, prefix, request));
	}
}

} // namespace spatial_fabric

#endif
