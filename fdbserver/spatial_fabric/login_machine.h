/*
 * login_machine.h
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

// The machine of one sign-in through an identity provider: from the address the person is sent to, through
// the provider's callback, to the account the identity ends on. In the manner of account_machine.h: its
// fields are its row, whoever serves a request hands it one event inside a transaction, and the time is in
// the event. No store, no socket and no Flow here.
//
// A sign-in is asked for in one of two ways. A browser holds a cookie, and only the browser that asked may
// finish. A native client has no cookie in the browser it opens, so it states the challenge of a verifier it
// keeps (RFC 7636); what the browser brings back to it is a code that only the verifier redeems.
//
// The provider is asked outside a transaction, and it answers for a code once. So the callback is taken in
// two events: `callback` claims the sign-in, and `settle` ends it with what the provider said. A hub that is
// lost between the two leaves a sign-in nobody can finish. It runs out, and the person asks again; it never
// makes an account or a session twice.
#ifndef FDBSERVER_SPATIAL_FABRIC_LOGIN_MACHINE_H
#define FDBSERVER_SPATIAL_FABRIC_LOGIN_MACHINE_H

#include <cstdint>
#include <string>
#include <vector>

namespace spatial_fabric {

// Times are milliseconds.
constexpr int64_t LOGIN_LIFETIME = 600 * 1000;
constexpr int64_t LOGIN_CODE_LIFETIME = 60 * 1000;

class LoginMachine {
public:
	// none: no row. waiting: the person is at the provider. claimed: a callback came, and one hub is asking the
	// provider about it. handed: a native client was given a code and has not redeemed it yet.
	enum class State { none, waiting, claimed, handed };
	enum class EventKind { start, callback, settle, abandon, redeem };
	struct Event {
		EventKind kind = EventKind::callback;
		int64_t now = 0;
		std::string provider; // start, callback
		std::string proof; // callback: the digest of the browser's cookie. redeem: the verifier's challenge
		std::string claim; // callback, settle, abandon: the name of the request that asks
		std::string holder; // settle: the account that holds the identity, or empty
		bool asker_stands = false; // settle: the account that asked is still one that may sign in
	};
	// write: put this machine's fields in its row. clear: remove it. ask_provider: this request is the one to
	// ask. link: the identity becomes `account`'s. make: a new account is made and holds the identity. sign_in:
	// the person is `account`, or the account just made. hand_code: the native client is given a code. refuse:
	// say `text`; whatever else is in the list is still done.
	enum class ActionKind { write, clear, ask_provider, link, make, sign_in, hand_code, refuse };
	struct Action {
		ActionKind kind = ActionKind::refuse;
		std::string text;
	};

	State state = State::none;
	std::string provider;
	bool native = false;
	std::string proof; // what the one who asked must show: a cookie's digest, or a verifier's challenge
	std::string asker; // the account signed in when it was asked for: the identity is to be that account's
	std::string account; // handed: whose the code is
	std::string claim;
	std::string verifier; // shown to the provider with its code (RFC 7636)
	int port = 0; // native: where the client listens on the person's own machine
	int64_t expires_at = 0;
	// A gate's planted defects: the one who asked is forgotten, so an identity nobody holds always makes an
	// account; a callback need not come from the browser that asked.
	bool plant_forgets_asker = false;
	bool plant_unbound = false;

	std::vector<Action> handle_event(const Event& event) {
		std::vector<Action> actions;
		if (event.kind == EventKind::start) {
			state = State::waiting;
			expires_at = event.now + LOGIN_LIFETIME;
			actions.push_back(Action{ ActionKind::write, "" });
			return actions;
		}
		if (state == State::none || event.now >= expires_at) {
			actions.push_back(Action{ ActionKind::refuse, "invalid_state" });
			return actions;
		}
		switch (event.kind) {
		case EventKind::callback:
			if (state == State::claimed && claim == event.claim) {
				// This request's own claim, whose commit it was not told of.
				actions.push_back(Action{ ActionKind::ask_provider, "" });
				break;
			}
			if (state != State::waiting || provider != event.provider ||
			    (!native && proof != event.proof && !plant_unbound)) {
				actions.push_back(Action{ ActionKind::refuse, "invalid_state" });
				break;
			}
			state = State::claimed;
			claim = event.claim;
			actions.push_back(Action{ ActionKind::write, "" });
			actions.push_back(Action{ ActionKind::ask_provider, "" });
			break;
		case EventKind::settle:
			settle(event, actions);
			break;
		case EventKind::abandon:
			if (state == State::claimed && claim == event.claim) {
				state = State::none;
				actions.push_back(Action{ ActionKind::clear, "" });
			}
			break;
		case EventKind::redeem:
			if (state != State::handed || proof != event.proof) {
				actions.push_back(Action{ ActionKind::refuse, "invalid_grant" });
				break;
			}
			state = State::none;
			actions.push_back(Action{ ActionKind::clear, "" });
			actions.push_back(Action{ ActionKind::sign_in, "" });
			break;
		case EventKind::start:
			break;
		}
		return actions;
	}

private:
	void settle(const Event& event, std::vector<Action>& actions) {
		if (state != State::claimed || claim != event.claim) {
			actions.push_back(Action{ ActionKind::refuse, "invalid_state" });
			return;
		}
		const std::string owner = plant_forgets_asker ? std::string() : asker;
		state = State::none;
		// An identity is one account's. It is never moved, and two accounts are never made one: the person signs
		// in to the account that holds it, and may decide there.
		if (!owner.empty() && !event.holder.empty() && event.holder != owner) {
			actions.push_back(Action{ ActionKind::clear, "" });
			actions.push_back(Action{ ActionKind::refuse, "identity_taken" });
			return;
		}
		if (!owner.empty() && !event.asker_stands) {
			actions.push_back(Action{ ActionKind::clear, "" });
			actions.push_back(Action{ ActionKind::refuse, "access_denied" });
			return;
		}
		if (!event.holder.empty()) {
			account = event.holder;
		} else if (!owner.empty()) {
			account = owner;
			actions.push_back(Action{ ActionKind::link, "" });
		} else {
			account.clear();
			actions.push_back(Action{ ActionKind::make, "" });
		}
		if (native) {
			state = State::handed;
			expires_at = event.now + LOGIN_CODE_LIFETIME;
			actions.push_back(Action{ ActionKind::hand_code, "" });
		} else {
			actions.push_back(Action{ ActionKind::clear, "" });
			actions.push_back(Action{ ActionKind::sign_in, "" });
		}
	}
};

} // namespace spatial_fabric

#endif
