/*
 * directory_zone.h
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

// Where a zone is joined, as the map's directory holds it (layers/vsekaiCommons/design/directory.md).
//
// A zone is a map object whose resource reference is `zone:<number>`. That is written with the map's own
// actions and says which zone, not where: the process that holds the zone's lease announces where, and says so
// again every few seconds. An announcement runs out. A zone whose authority is lost is then no longer joined
// through the map, and nobody has to notice the loss first.
//
// A zone has one announcement. It is a machine whose state is its row, as a session is (account_machine.h),
// and the number of the lease decides between two holders: the later lease is the zone's, and the holder of an
// earlier one is told that it has lost it, however late it asks.
//
// The rows, under the map's prefix; the facts are what the rule directory_open reads:
//
//   ("directory", "zone", zone)       who announced it, under which lease, until when, and the address
//   directory_at(Zone, Address)       the address: a JSON object, {"url", "certificate_hash"}
//   directory_until(Zone, Until)      milliseconds, twenty digits
#ifndef FDBSERVER_SPATIAL_FABRIC_DIRECTORY_ZONE_H
#define FDBSERVER_SPATIAL_FABRIC_DIRECTORY_ZONE_H

#include "fdbserver/spatial_fabric/account_rows.h"
#include "fdbserver/spatial_fabric/map_host.h"
#include "fdbserver/spatial_fabric/map_rules.h"
#include "fdbserver/spatial_fabric/state_machine.h"

#include "flow/IRandom.h"
#include "flow/flow.h"

#include "rapidjson/document.h"

#include <cstdint>
#include <optional>
#include <string>
#include <string_view>
#include <vector>

namespace spatial_fabric {

// Milliseconds. Three announcements in a row may be late before a zone is taken for closed.
constexpr int64_t ZONE_ANNOUNCEMENT_LIFETIME = 20 * 1000;
constexpr double ZONE_ANNOUNCEMENT_PERIOD = 5.0; // seconds

struct ZoneAnnouncement {
	uint32_t zone = 0;
	std::string holder; // the process, by a name no other has
	int64_t lease = 0; // the number of the zone's lease; a later lease has a greater one
	std::string url; // where a client connects
	std::string certificate_hash; // SHA-256 of the certificate there, hexadecimal; empty when a public name vouches
};

inline std::string zone_address_text(const ZoneAnnouncement& announcement) {
	JsonObjectText address;
	address.string("certificate_hash", announcement.certificate_hash);
	address.string("url", announcement.url);
	return canonical_row(address);
}

class ZoneListing {
public:
	enum class State { none, announced };
	enum class EventKind { announce, withdraw };
	struct Event {
		EventKind kind = EventKind::announce;
		int64_t now = 0;
		std::string holder;
		int64_t lease = 0;
		std::string address;
	};
	enum class ActionKind { write, clear, lost };

	State state = State::none;
	std::string holder;
	int64_t lease = 0;
	int64_t until = 0;
	std::string address;

	std::vector<ActionKind> handle_event(const Event& event) {
		if (state == State::announced && (lease > event.lease || (lease == event.lease && holder != event.holder))) {
			return { ActionKind::lost };
		}
		if (event.kind == EventKind::withdraw) {
			if (state == State::none) {
				return {};
			}
			// The row stays, with nothing in it but the lease: an earlier holder is refused after it too.
			lease = event.lease;
			holder = event.holder;
			until = 0;
			address.clear();
			state = State::announced;
			return { ActionKind::clear };
		}
		state = State::announced;
		holder = event.holder;
		lease = event.lease;
		until = event.now + ZONE_ANNOUNCEMENT_LIFETIME;
		address = event.address;
		return { ActionKind::write };
	}
};

inline std::string directory_zone_key(std::string_view zone) {
	return netphys::releng::encodeTuple({ "directory", "zone", zone });
}

inline void change_zone_facts(MapTransaction* writer,
                              const std::string& zone,
                              const ZoneListing& listing,
                              bool present) {
	if (listing.address.empty()) {
		return;
	}
	std::vector<MapRow> facts;
	append_map_fact(facts, "directory_at", zone, listing.address);
	append_map_fact(facts, "directory_until", zone, account_decimal(listing.until));
	for (const MapRow& fact : facts) {
		if (present) {
			writer->set(fact.key, fact.value);
		} else {
			writer->clear(fact.key);
		}
	}
}

inline Future<Void> read_zone_listing(MapTransaction* reader, std::string zone, ZoneListing* listing) {
	std::optional<std::string> text = co_await reader->get(directory_zone_key(zone));
	listing->state = ZoneListing::State::none;
	if (text.has_value()) {
		rapidjson::Document document;
		document.Parse<JAVASCRIPT_PARSE>(text.value().data(), text.value().size());
		if (!document.HasParseError() && document.IsObject() && row_text(document, "holder", listing->holder) &&
		    row_text(document, "address", listing->address)) {
			listing->lease = row_integer(document, "lease", 0);
			listing->until = row_integer(document, "until", 0);
			listing->state = ZoneListing::State::announced;
		}
	}
	co_return;
}

// Announces a zone, or with `leaving` takes the announcement back. False when a later lease holds the zone.
// Doing it twice is the same as once, so a commit that may have landed is simply made again.
inline Future<bool> announce_zone(Database database, std::string prefix, ZoneAnnouncement announcement, bool leaving) {
	const std::string zone = std::to_string(announcement.zone);
	Transaction transaction(database);
	MapTransaction writer{ &transaction, prefix };
	for (;;) {
		int failure = 0;
		try {
			ZoneListing listing;
			co_await read_zone_listing(&writer, zone, &listing);
			const ZoneListing before = listing;
			ZoneListing::Event event;
			event.kind = leaving ? ZoneListing::EventKind::withdraw : ZoneListing::EventKind::announce;
			event.now = static_cast<int64_t>(now() * 1000.0);
			event.holder = announcement.holder;
			event.lease = announcement.lease;
			event.address = zone_address_text(announcement);
			for (ZoneListing::ActionKind action : listing.handle_event(event)) {
				if (action == ZoneListing::ActionKind::lost) {
					co_return false;
				}
				change_zone_facts(&writer, zone, before, false);
				change_zone_facts(&writer, zone, listing, true);
				JsonObjectText row;
				row.string("holder", listing.holder);
				row.integer("lease", listing.lease);
				row.integer("until", listing.until);
				row.string("address", listing.address);
				writer.set(directory_zone_key(zone), canonical_row(row));
				co_await writer.commit();
			}
			co_return true;
		} catch (Error& error) {
			if (error.code() == error_code_actor_cancelled) {
				throw;
			}
			failure = error.code();
		}
		co_await writer.onError(failure);
	}
}

// Keeps one zone announced for as long as its holder has it. It ends by itself when a later lease has the
// zone; `leave` in its mailbox ends it and takes the announcement back.
class ZoneAnnouncer {
public:
	enum class State { announcing, waiting, leaving, over };
	enum class EventKind { begin, announced, due, leave };
	struct Event {
		EventKind kind = EventKind::begin;
		bool held = true; // announced: the zone is still this holder's
	};
	enum class ActionKind { announce, withdraw, wait };
	struct Action {
		ActionKind kind = ActionKind::announce;
	};
	State state = State::announcing;

	std::vector<Action> handle_event(const Event& event) {
		if (state == State::over) {
			return {};
		}
		if (event.kind == EventKind::leave) {
			state = State::leaving;
			return { Action{ ActionKind::withdraw } };
		}
		if (event.kind == EventKind::announced) {
			if (state == State::leaving || !event.held) {
				state = State::over;
				return {};
			}
			state = State::waiting;
			return { Action{ ActionKind::wait } };
		}
		if (state == State::leaving) {
			return {};
		}
		state = State::announcing;
		return { Action{ ActionKind::announce } };
	}
	bool stopped() const { return state == State::over; }

	static bool timer_request(const Action& action, int& timer, double& seconds) {
		timer = 0;
		seconds = ZONE_ANNOUNCEMENT_PERIOD;
		return action.kind == ActionKind::wait;
	}
	static Event timeout_event(int) { return Event{ EventKind::due, true }; }
};

struct ZoneAnnouncerShell {
	Database database;
	std::string prefix; // the map's
	ZoneAnnouncement announcement;

	Future<Void> perform(const ZoneAnnouncer::Action& action, std::vector<ZoneAnnouncer::Event>& next) {
		const bool leaving = action.kind == ZoneAnnouncer::ActionKind::withdraw;
		bool held = co_await announce_zone(database, prefix, announcement, leaving);
		next.push_back(ZoneAnnouncer::Event{ ZoneAnnouncer::EventKind::announced, held });
	}
};

// The actor a zone's authority starts once it has the lease, and drops when it gives the zone up.
inline Future<Void> run_zone_announcer(Database database,
                                       std::string prefix,
                                       ZoneAnnouncement announcement,
                                       PromiseStream<ZoneAnnouncer::Event> mailbox) {
	ZoneAnnouncer machine;
	ZoneAnnouncerShell shell{ database, prefix, announcement };
	mailbox.send(ZoneAnnouncer::Event{ ZoneAnnouncer::EventKind::begin, true });
	co_await run_state_machine(&machine, mailbox.getFuture(), &shell);
}

} // namespace spatial_fabric

#endif
