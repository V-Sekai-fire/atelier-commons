/*
 * accounts_hubs_suite.h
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

// The gate's `accounts_hubs` suite: three hubs, each on a simulated process of its own, serving the same
// accounts. What one hub commits every other must act on at its next request, since a hub keeps nothing of a
// session or a grant but the rows.
//
// The first tester drives, and has one hub with it, which it can stop in the middle of a request. The second
// and third testers each run a hub and are sent the bytes of HTTP requests over Flow, so what crosses between
// the processes crosses the simulator's network and takes its faults. A request sent again after a failed
// connection carries the same identifier and is run once.
//
// Plants: `session_cached` (a hub goes on believing a session it once read), `device_approve_twice` (a code
// that was approved is approved again), `renew_mints_twice` (a token that was renewed renews again).
#ifndef FDBSERVER_SPATIAL_FABRIC_SUITES_ACCOUNTS_HUBS_SUITE_H
#define FDBSERVER_SPATIAL_FABRIC_SUITES_ACCOUNTS_HUBS_SUITE_H

#include "fdbserver/spatial_fabric/account_role.h"
#include "fdbserver/spatial_fabric/suites/accounts_suite.h"

#include "fdbrpc/fdbrpc.h"
#include "flow/ActorCollection.h"
#include "flow/serialize.h"

#include <map>
#include <memory>
#include <string>
#include <vector>

namespace spatial_fabric {

inline const char* const ACCOUNTS_HUBS_PREFIX = "accounts_hubs/";

struct HubCarriedReply {
	constexpr static FileIdentifier file_identifier = 13720441;
	std::string bytes; // what the hub wrote back

	template <class Archive>
	void serialize(Archive& archive) {
		serializer(archive, bytes);
	}
};

struct HubCarriedRequest {
	constexpr static FileIdentifier file_identifier = 13720442;
	UID identifier; // the same for every sending of one request
	std::string bytes; // an HTTP request
	ReplyPromise<HubCarriedReply> reply;

	template <class Archive>
	void serialize(Archive& archive) {
		serializer(archive, identifier, bytes, reply);
	}
};

struct HubProcessInterface {
	RequestStream<HubCarriedRequest> carried;
	RequestStream<SessionVerifyRequest> verify;

	template <class Archive>
	void serialize(Archive& archive) {
		serializer(archive, carried, verify);
	}
};

inline std::string hub_process_key(int client) {
	return netphys::releng::encodeTuple({ "hub_process", account_decimal(client) });
}

inline std::string hub_process_done_key() {
	return netphys::releng::encodeTuple({ "hub_process_done" });
}

inline Future<Void> reply_with_bytes(Future<std::string> written, ReplyPromise<HubCarriedReply> reply) {
	HubCarriedReply answer;
	std::string bytes = co_await written;
	answer.bytes = std::move(bytes);
	reply.send(answer);
	co_return;
}

inline Future<Void> wait_for_map_key(Database database, std::string prefix, std::string key, double seconds) {
	double deadline = now() + seconds;
	while (now() < deadline) {
		KeyValues rows = co_await read_map_keys(database, prefix, key);
		if (!rows.empty()) {
			co_return;
		}
		co_await delay(1.0);
	}
	co_return;
}

// What the second and third testers run: a hub of their own, until the first says the suite is over.
inline Future<Void> run_accounts_hub_process(Database database, int client, std::string plant) {
	const std::string prefix = ACCOUNTS_HUBS_PREFIX;
	const std::vector<uint8_t> no_guest;
	MapHub hub;
	set_up_accounts_hub(&hub, database, prefix, &no_guest, plant);
	HubProcessInterface interface;
	BinaryWriter writer(IncludeVersion());
	writer << interface;
	co_await put_map_rows(database, prefix, { MapRow{ hub_process_key(client), writer.toValue().toString() } });
	Future<Void> verifying = serve_session_verifications(database, prefix, interface.verify.getFuture());
	Future<Void> over = wait_for_map_key(database, prefix, hub_process_done_key(), 7200.0);
	FutureStream<HubCarriedRequest> requests = interface.carried.getFuture();
	std::map<UID, Future<std::string>> answers;
	ActorCollection replying(false);
	for (;;) {
		bool ended = false;
		bool arrived = false;
		HubCarriedRequest request;
		co_await Choose()
		    .When(requests,
		          [&request, &arrived](HubCarriedRequest const& next) {
			          request = next;
			          arrived = true;
		          })
		    .When(over, [&ended](Void const&) { ended = true; })
		    .run();
		if (ended) {
			co_return;
		}
		if (arrived) {
			// Sent again after a connection failed: the request is run once, and both sendings get its answer.
			if (answers.find(request.identifier) == answers.end()) {
				answers[request.identifier] = exchange_http_bytes(&hub, request.bytes);
			}
			replying.add(reply_with_bytes(answers[request.identifier], request.reply));
		}
	}
}

// A hub as the driver reaches it: its own, or another process's.
struct HubHandle {
	MapHub* local = nullptr;
	HubProcessInterface remote;
};

inline Future<std::string> carry_to_hub(HubProcessInterface remote, std::string bytes) {
	const UID identifier = deterministicRandom()->randomUniqueID();
	const double deadline = now() + 600.0;
	while (now() < deadline) {
		bool failed = false;
		try {
			HubCarriedRequest request;
			request.identifier = identifier;
			request.bytes = bytes;
			HubCarriedReply reply = co_await remote.carried.getReply(request);
			co_return reply.bytes;
		} catch (Error& error) {
			if (error.code() == error_code_actor_cancelled) {
				throw;
			}
			failed = true;
		}
		if (failed) {
			co_await delay(0.5);
		}
	}
	co_return std::string();
}

inline Future<HttpAnswer> ask_hub(HubHandle hub,
                                  std::string method,
                                  std::string target,
                                  std::vector<HttpHeader> headers,
                                  std::string body) {
	std::string bytes = http_request_bytes(method, target, headers, body);
	std::string written;
	if (hub.local != nullptr) {
		std::string answer = co_await exchange_http_bytes(hub.local, bytes);
		written = std::move(answer);
	} else {
		std::string answer = co_await carry_to_hub(hub.remote, bytes);
		written = std::move(answer);
	}
	co_return http_answer_of(written);
}

inline Future<std::string> hub_sign_in(HubHandle hub, std::string username, std::string password) {
	HttpAnswer answer =
	    co_await ask_hub(hub, "POST", "/api/v1/session", json_headers(), sign_in_body("username", username, password));
	co_return answer.status == 200 ? json_string_at(answer.body, { "data", "access_token" }) : std::string();
}

inline Future<int> hub_read(HubHandle hub, std::string token) {
	HttpAnswer answer = co_await ask_hub(hub, "GET", "/api/v1/session", bearer(token), "");
	co_return answer.status;
}

inline Future<HttpAnswer> hub_renew(HubHandle hub, std::string token) {
	return ask_hub(hub, "POST", "/api/v1/session/renew", bearer(token), "");
}

inline Future<std::string> hub_poll(HubHandle hub, std::string device_code, std::string* token) {
	JsonObjectText body;
	body.string("grant_type", DEVICE_GRANT_TYPE);
	body.string("device_code", device_code);
	HttpAnswer answer = co_await ask_hub(hub, "POST", "/api/v1/device/token", json_headers(), body.done());
	if (answer.status == 200) {
		if (token != nullptr) {
			*token = json_string_at(answer.body, { "data", "access_token" });
		}
		co_return std::string("ok");
	}
	co_return answer.status == 400 ? json_string_at(answer.body, { "error" }) : std::string("no answer");
}

inline Future<int> hub_decide(HubHandle hub, std::string path, std::string token, std::string user_code) {
	JsonObjectText body;
	body.string("user_code", user_code);
	HttpAnswer answer = co_await ask_hub(hub, "POST", "/api/v1/device/" + path, bearer(token), body.done());
	co_return answer.status;
}

inline Future<DeviceCodes> hub_start_device(HubHandle hub) {
	HttpAnswer answer =
	    co_await ask_hub(hub, "POST", "/api/v1/device/code", json_headers(), "{\"client_id\":\"headset\"}");
	DeviceCodes codes;
	codes.device_code = json_string_at(answer.body, { "device_code" });
	codes.user_code = json_string_at(answer.body, { "user_code" });
	co_return codes;
}

// Reads the session `times` times over, and says how many of the answers were not the session.
inline Future<int> hub_read_repeatedly(HubHandle hub, std::string token, int times) {
	int refused = 0;
	for (int index = 0; index < times; index++) {
		int status = co_await hub_read(hub, token);
		refused += status == 200 ? 0 : 1;
	}
	co_return refused;
}

inline Future<size_t> sessions_of(Database database, std::string account) {
	KeyValues rows = co_await read_map_keys(database, ACCOUNTS_HUBS_PREFIX, account_session_index_prefix(account));
	co_return rows.size();
}

inline Future<SessionVerifyReply> verify_over_flow(HubProcessInterface process, std::string token) {
	const double deadline = now() + 600.0;
	while (now() < deadline) {
		bool failed = false;
		try {
			SessionVerifyRequest request;
			request.token_digest = account_token_digest(token);
			SessionVerifyReply reply = co_await process.verify.getReply(request);
			co_return reply;
		} catch (Error& error) {
			if (error.code() == error_code_actor_cancelled) {
				throw;
			}
			failed = true;
		}
		if (failed) {
			co_await delay(0.5);
		}
	}
	co_return SessionVerifyReply();
}

inline Future<Void> run_accounts_hubs_suite(Database database,
                                            const std::vector<uint8_t>* guest,
                                            std::string plant,
                                            int client_count,
                                            GateReport* report) {
	const std::string prefix = ACCOUNTS_HUBS_PREFIX;
	const std::string invalid_token = "{\"error\":{\"status\":401,\"message\":\"Invalid token\"}}";
	report->check("there are testers enough for three hubs on three processes", client_count >= 3);
	if (client_count < 3) {
		co_return;
	}
	co_await seed_map(database, prefix, guest, "{}");
	AccountSeed person;
	person.username = "regularuser";
	person.email = "user@example.com";
	person.password = "correct horse";
	person.iterations = 3000;
	co_await seed_account(database, prefix, person);

	std::unique_ptr<MapHub> own = std::make_unique<MapHub>();
	set_up_accounts_hub(own.get(), database, prefix, guest, plant);
	std::vector<HubHandle> hubs(3);
	hubs[0].local = own.get();
	bool found = true;
	for (int client = 1; client <= 2; client++) {
		co_await wait_for_map_key(database, prefix, hub_process_key(client), 600.0);
		KeyValues rows = co_await read_map_keys(database, prefix, hub_process_key(client));
		if (rows.size() != 1) {
			found = false;
			continue;
		}
		BinaryReader reader(StringRef(rows[0].second), IncludeVersion());
		reader >> hubs[client].remote;
	}
	report->check("the other two processes each say where their hub is", found);
	if (!found) {
		co_return;
	}

	// ---- 1. made through one hub, a session is every hub's at once -----------------------------------------
	// Each seed gives each hub another part.
	int turn = deterministicRandom()->randomInt(0, 3);
	HubHandle first = hubs[turn];
	HubHandle second = hubs[(turn + 1) % 3];
	HubHandle third = hubs[(turn + 2) % 3];
	HttpAnswer signed_in = co_await ask_hub(
	    first, "POST", "/api/v1/session", json_headers(), sign_in_body("username", "regularuser", "correct horse"));
	const std::string token = json_string_at(signed_in.body, { "data", "access_token" });
	const std::string account = json_string_at(signed_in.body, { "data", "user", "id" });
	report->check("a person signs in through one hub", signed_in.status == 200 && token.size() == 58);
	{
		Future<int> at_second = hub_read(second, token);
		Future<int> at_third = hub_read(third, token);
		int second_status = co_await at_second;
		int third_status = co_await at_third;
		report->check("and the session is the other two hubs' at once", second_status == 200 && third_status == 200);
	}

	// ---- 2. ended through one hub, it is nobody's at the others, and to code that is no hub ----------------
	{
		SessionVerifyReply before = co_await verify_over_flow(hubs[2].remote, token);
		report->check("a process asked over Flow says whose the token is",
		              before.found && before.account == account && before.persona >= 2 && before.read_version > 0);
		int primed = co_await hub_read(first, token);
		HttpAnswer ended_answer = co_await ask_hub(second, "DELETE", "/api/v1/session", bearer(token), "");
		int ended = primed == 200 ? ended_answer.status : 0;
		int at_first = co_await hub_read(first, token);
		int at_third = co_await hub_read(third, token);
		report->check("the session is ended through a second hub", ended == 200);
		report->check("and the hub that made it, and read it, refuses it on the next request", at_first == 403);
		report->check("and so does the third", at_third == 403);
		SessionVerifyReply after = co_await verify_over_flow(hubs[1].remote, token);
		report->control("a process asked over Flow about a session that was ended", !after.found);
		SessionVerifyReply forged =
		    co_await verify_over_flow(hubs[1].remote, encode_base64(std::string(32, 'f'), true, false));
		report->control("and about a token nobody was given", !forged.found);
	}

	// ---- 3. two hubs renew one token at the same moment, while the third reads it --------------------------
	{
		turn = deterministicRandom()->randomInt(0, 3);
		first = hubs[turn];
		second = hubs[(turn + 1) % 3];
		third = hubs[(turn + 2) % 3];
		const std::string held = co_await hub_sign_in(third, "regularuser", "correct horse");
		size_t before = co_await sessions_of(database, account);
		double began = now();
		Future<HttpAnswer> one = hub_renew(first, held);
		Future<HttpAnswer> other = hub_renew(second, held);
		Future<int> reading = hub_read_repeatedly(third, held, 4);
		HttpAnswer one_answer = co_await one;
		HttpAnswer other_answer = co_await other;
		int unread = co_await reading;
		size_t after = co_await sessions_of(database, account);
		const HttpAnswer& winner = one_answer.status == 200 ? one_answer : other_answer;
		const HttpAnswer& loser = one_answer.status == 200 ? other_answer : one_answer;
		const std::string successor = json_string_at(winner.body, { "data", "access_token" });
		report->check("of two renewals at one moment, one is given a new token",
		              winner.status == 200 && successor.size() == 58 && successor != held);
		report->check_text("and the other the refusal that route has",
		                   std::to_string(loser.status) + " " + loser.body,
		                   "401 " + invalid_token);
		report->check("so one session was made, not two", !held.empty() && after == before + 1);
		// The old token reads for a minute after it is renewed; a simulator slow enough to pass it is no defect.
		report->check("and the third hub read the old token all the while", unread == 0 || now() - began >= 60.0);
		Future<int> at_first = hub_read(first, successor);
		Future<int> at_second = hub_read(second, successor);
		Future<int> at_third = hub_read(third, successor);
		int first_status = co_await at_first;
		int second_status = co_await at_second;
		int third_status = co_await at_third;
		report->check("the new token is all three hubs' at once",
		              first_status == 200 && second_status == 200 && third_status == 200);
		HttpAnswer again = co_await hub_renew(third, held);
		report->control("a token that was renewed, offered for renewal again", again.status == 401);
	}

	// ---- 4. a grant started at one hub, approved at two at the same moment, redeemed at the first ----------
	const std::string approver = co_await hub_sign_in(hubs[1], "regularuser", "correct horse");
	{
		turn = deterministicRandom()->randomInt(0, 3);
		first = hubs[turn];
		second = hubs[(turn + 1) % 3];
		third = hubs[(turn + 2) % 3];
		DeviceCodes codes = co_await hub_start_device(first);
		size_t before = co_await sessions_of(database, account);
		Future<int> one = hub_decide(second, "approve", approver, codes.user_code);
		Future<int> other = hub_decide(third, "approve", approver, codes.user_code);
		int one_status = co_await one;
		int other_status = co_await other;
		report->check("a code approved through two hubs at one moment is approved once",
		              !codes.user_code.empty() &&
		                  ((one_status == 200 && other_status == 404) || (one_status == 404 && other_status == 200)));
		int later = co_await hub_decide(first, "approve", approver, codes.user_code);
		report->control("and through the third, afterwards, not at all", later == 404);
		std::string device_token;
		std::string redeemed = co_await hub_poll(first, codes.device_code, &device_token);
		report->check_text("the hub that started the grant redeems it", redeemed, "ok");
		co_await delay(6.0);
		std::string again = co_await hub_poll(second, codes.device_code, nullptr);
		report->control("and another hub, asked afterwards, has no such grant", again == "invalid_grant");
		size_t after = co_await sessions_of(database, account);
		int read = co_await hub_read(third, device_token);
		report->check("the device has one session, which every hub reads", after == before + 1 && read == 200);
	}

	// ---- 5. three hubs sign one account in at one moment ---------------------------------------------------
	{
		size_t before = co_await sessions_of(database, account);
		Future<std::string> one = hub_sign_in(hubs[0], "regularuser", "correct horse");
		Future<std::string> two = hub_sign_in(hubs[1], "regularuser", "correct horse");
		Future<std::string> three = hub_sign_in(hubs[2], "regularuser", "correct horse");
		std::string one_token = co_await one;
		std::string two_token = co_await two;
		std::string three_token = co_await three;
		size_t after = co_await sessions_of(database, account);
		int crossed = co_await hub_read(hubs[0], three_token);
		report->check("three sign-ins at one moment are three sessions",
		              !one_token.empty() && !two_token.empty() && !three_token.empty() && one_token != two_token &&
		                  two_token != three_token && one_token != three_token && after == before + 3 &&
		                  crossed == 200);
	}

	// ---- 6. a hub stops in the middle of a renewal ---------------------------------------------------------
	{
		const std::string held = co_await hub_sign_in(hubs[0], "regularuser", "correct horse");
		size_t before = co_await sessions_of(database, account);
		{
			Future<HttpAnswer> cut = hub_renew(hubs[0], held);
			co_await delay(deterministicRandom()->random01() * 0.02);
			cut.cancel();
			own.reset();
		}
		// What the stopped hub acknowledged is still so at the others.
		int kept = co_await hub_read(hubs[1], held);
		report->check("the session a stopped hub acknowledged reads at another", kept == 200);
		own = std::make_unique<MapHub>();
		set_up_accounts_hub(own.get(), database, prefix, guest, plant);
		hubs[0].local = own.get();
		co_await delay(5.0);
		// The renewal landed, or it did not. Either way there is one successor, and no more.
		HttpAnswer renewed = co_await hub_renew(hubs[2], held);
		size_t after = co_await sessions_of(database, account);
		report->check("the renewal is finished at another hub, or was already",
		              renewed.status == 200 || renewed.status == 401);
		report->check("and the token has one successor, not two", !held.empty() && after == before + 1);
	}

	// ---- 7. a hub stops in the middle of redeeming a grant -------------------------------------------------
	{
		DeviceCodes codes = co_await hub_start_device(hubs[0]);
		size_t before = co_await sessions_of(database, account);
		int approved = co_await hub_decide(hubs[1], "approve", approver, codes.user_code);
		report->check("a grant started at the hub that will stop is approved at another", approved == 200);
		{
			Future<std::string> cut = hub_poll(hubs[0], codes.device_code, nullptr);
			co_await delay(deterministicRandom()->random01() * 0.02);
			cut.cancel();
			own.reset();
		}
		own = std::make_unique<MapHub>();
		set_up_accounts_hub(own.get(), database, prefix, guest, plant);
		hubs[0].local = own.get();
		co_await delay(6.0);
		std::string outcome = co_await hub_poll(hubs[2], codes.device_code, nullptr);
		co_await delay(6.0);
		std::string again = co_await hub_poll(hubs[1], codes.device_code, nullptr);
		size_t after = co_await sessions_of(database, account);
		report->check("the grant is redeemed at another hub, or was already",
		              outcome == "ok" || outcome == "invalid_grant");
		report->control("and is not redeemed after that", again == "invalid_grant");
		report->check("so it made one session, not two and not none", after == before + 1);
	}

	// ---- 8. a token one hub gave logs a map session in at another -----------------------------------------
	{
		const std::string given = co_await hub_sign_in(hubs[2], "regularuser", "correct horse");
		PipeConnection connection(own.get(), "crossed", SessionOptions());
		PipeClient client(&connection);
		bool up = co_await connect_pipe_client(&client);
		std::string answer;
		std::string write;
		if (up) {
			std::string login = co_await ask_over_pipe(&client, "login", "{\"acToken64U_RP1\":\"" + given + "\"}");
			answer = std::move(login);
			std::string opened = co_await ask_over_pipe(&client, "RMRoot:rmpobject_open", expected_open_data("Stool"));
			write = std::move(opened);
		}
		report->check_text("the token logs a map session in at a hub that did not give it",
		                   answer,
		                   "{\"nResult\":0,\"sSessionToken\":\"" + given + "\"}");
		report->check("as the account's persona, which has no right to write",
		              write.find("\"dwError\":4") != std::string::npos);
	}
	co_return;
}

} // namespace spatial_fabric

#endif
