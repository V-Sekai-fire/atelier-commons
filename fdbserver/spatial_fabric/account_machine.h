/*
 * account_machine.h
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

// The two machines of an account's sign-in, in the manner of state_machine.h: a session, one for each token,
// and a device grant, one for each device code (RFC 8628).
//
// Neither lives in an actor's memory. A machine's fields are its row: whoever serves a request makes the
// machine from the row inside a transaction, hands it one event, and carries out its actions in that
// transaction. Two events on one row conflict there, so the cluster gives them one order whichever hubs they
// came to. The time is in the event; a machine reads no clock. No store, no socket and no Flow here.
#ifndef FDBSERVER_SPATIAL_FABRIC_ACCOUNT_MACHINE_H
#define FDBSERVER_SPATIAL_FABRIC_ACCOUNT_MACHINE_H

#include <cstdint>
#include <string>
#include <vector>

namespace spatial_fabric {

// Times are milliseconds.
constexpr int64_t SESSION_LIFETIME = 168LL * 3600 * 1000;
constexpr int64_t SESSION_RENEWED_GRACE = 60 * 1000;
constexpr int64_t DEVICE_GRANT_LIFETIME = 600 * 1000;
constexpr int64_t DEVICE_GRANT_INTERVAL_SECONDS = 5;

class SessionMachine {
public:
	// none: no row. live: the token signs requests. renewed: a successor was made, and this one ends soon.
	enum class State { none, live, renewed };
	enum class EventKind { sign_in, read, renew, sign_out };
	struct Event {
		EventKind kind = EventKind::read;
		int64_t now = 0;
		std::string account; // sign_in
	};
	// write: put this machine's fields in its row. write_successor: a row for the token that replaces this
	// one, live until `expires_at`. clear: remove the row. answer: the request is the account's. refuse: it
	// is nobody's.
	enum class ActionKind { write, write_successor, clear, answer, refuse };
	struct Action {
		ActionKind kind = ActionKind::refuse;
		int64_t expires_at = 0;
	};

	State state = State::none;
	std::string account;
	int64_t expires_at = 0;
	int64_t created_at = 0;
	// A gate's planted defect: a token that was renewed renews again.
	bool plant_renews_again = false;

	std::vector<Action> handle_event(const Event& event) {
		std::vector<Action> actions;
		if (event.kind == EventKind::sign_in) {
			if (state != State::none) {
				actions.push_back(Action{ ActionKind::refuse, 0 });
				return actions;
			}
			state = State::live;
			account = event.account;
			created_at = event.now;
			expires_at = event.now + SESSION_LIFETIME;
			actions.push_back(Action{ ActionKind::write, expires_at });
			actions.push_back(Action{ ActionKind::answer, expires_at });
			return actions;
		}
		// A row past its time is no session. It is left where it is: a refusal writes nothing.
		if (state == State::none || event.now >= expires_at) {
			state = State::none;
			actions.push_back(Action{ ActionKind::refuse, 0 });
			return actions;
		}
		switch (event.kind) {
		case EventKind::read:
			actions.push_back(Action{ ActionKind::answer, expires_at });
			break;
		case EventKind::renew:
			// A token is renewed once. Of two renewals at the same moment the cluster commits one, and the
			// other, tried again, finds the token renewed and is refused.
			if (state == State::renewed && !plant_renews_again) {
				actions.push_back(Action{ ActionKind::refuse, 0 });
				break;
			}
			actions.push_back(Action{ ActionKind::write_successor, event.now + SESSION_LIFETIME });
			if (state == State::live) {
				state = State::renewed;
				if (expires_at > event.now + SESSION_RENEWED_GRACE) {
					expires_at = event.now + SESSION_RENEWED_GRACE;
				}
				actions.push_back(Action{ ActionKind::write, expires_at });
			}
			actions.push_back(Action{ ActionKind::answer, event.now + SESSION_LIFETIME });
			break;
		case EventKind::sign_out:
			state = State::none;
			actions.push_back(Action{ ActionKind::clear, 0 });
			actions.push_back(Action{ ActionKind::answer, 0 });
			break;
		case EventKind::sign_in:
			break;
		}
		return actions;
	}
};

class DeviceGrantMachine {
public:
	// none: no row. pending: nobody has decided. approved: an account said yes, and the next poll is its
	// session. denied: somebody said no, and the next poll is told so.
	enum class State { none, pending, approved, denied };
	enum class EventKind { start, poll, look, approve, deny };
	struct Event {
		EventKind kind = EventKind::look;
		int64_t now = 0;
		std::string user_code; // start
		std::string client; // start; poll, when the device names one
		bool has_client = false; // poll
		std::string account; // approve
		bool account_locked = false; // poll of an approved grant
	};
	// write: put this machine's fields in its rows. clear: remove them. grant: the device is the account's;
	// make its session. answer: say `text`, which for a poll is RFC 8628's code and for the rest is `ok`.
	// refuse: say `text` and change nothing.
	enum class ActionKind { write, clear, grant, answer, refuse };
	struct Action {
		ActionKind kind = ActionKind::refuse;
		std::string text;
	};

	State state = State::none;
	std::string user_code;
	std::string client;
	std::string account;
	int64_t interval_seconds = DEVICE_GRANT_INTERVAL_SECONDS;
	int64_t polled_at = -1; // never
	int64_t expires_at = 0;
	// A gate's planted defects: a poll is never too soon; a code that was approved is approved again.
	bool plant_no_slow_down = false;
	bool plant_approves_again = false;

	std::vector<Action> handle_event(const Event& event) {
		std::vector<Action> actions;
		if (event.kind == EventKind::start) {
			if (state != State::none) {
				actions.push_back(Action{ ActionKind::refuse, "taken" });
				return actions;
			}
			state = State::pending;
			user_code = event.user_code;
			client = event.client;
			expires_at = event.now + DEVICE_GRANT_LIFETIME;
			actions.push_back(Action{ ActionKind::write, "" });
			actions.push_back(Action{ ActionKind::answer, "ok" });
			return actions;
		}
		if (event.kind == EventKind::poll) {
			// The order of these is the order a device is told of them.
			if (state == State::none) {
				actions.push_back(Action{ ActionKind::refuse, "invalid_grant" });
			} else if (event.has_client && event.client != client) {
				actions.push_back(Action{ ActionKind::refuse, "invalid_client" });
			} else if (event.now >= expires_at) {
				actions.push_back(Action{ ActionKind::refuse, "expired_token" });
			} else if (!plant_no_slow_down && polled_at >= 0 && event.now - polled_at < interval_seconds * 1000) {
				// RFC 8628 3.5: the interval grows by five seconds, for good.
				interval_seconds += 5;
				polled_at = event.now;
				actions.push_back(Action{ ActionKind::write, "" });
				actions.push_back(Action{ ActionKind::answer, "slow_down" });
			} else if (state == State::denied || (state == State::approved && event.account_locked)) {
				state = State::none;
				actions.push_back(Action{ ActionKind::clear, "" });
				actions.push_back(Action{ ActionKind::answer, "access_denied" });
			} else if (state == State::approved) {
				state = State::none;
				actions.push_back(Action{ ActionKind::clear, "" });
				actions.push_back(Action{ ActionKind::grant, "" });
				actions.push_back(Action{ ActionKind::answer, "ok" });
			} else {
				polled_at = event.now;
				actions.push_back(Action{ ActionKind::write, "" });
				actions.push_back(Action{ ActionKind::answer, "authorization_pending" });
			}
			return actions;
		}
		// A code is looked at and decided only while it waits, and decided once.
		bool waiting = state == State::pending ||
		               (plant_approves_again && state == State::approved && event.kind == EventKind::approve);
		if (!waiting || event.now >= expires_at) {
			actions.push_back(Action{ ActionKind::refuse, "not_found" });
			return actions;
		}
		if (event.kind == EventKind::approve) {
			state = State::approved;
			account = event.account;
			actions.push_back(Action{ ActionKind::write, "" });
		} else if (event.kind == EventKind::deny) {
			state = State::denied;
			actions.push_back(Action{ ActionKind::write, "" });
		}
		actions.push_back(Action{ ActionKind::answer, "ok" });
		return actions;
	}
};

} // namespace spatial_fabric

#endif
