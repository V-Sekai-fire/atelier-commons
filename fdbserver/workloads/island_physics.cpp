/*
 * island_physics.cpp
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

// The gate of the island authority's physics. The harness puts a guest, a scene of cubes and the row that names the
// guest into the database, and restarts the instance that holds zone 0. From then on it plays nobody: the instance
// that takes the island steps the world, and its process is restarted once more, so that another goes on from the rows.
//
// What every holder told its world, and what came back, is recorded by the role. Each holder's record is stepped again
// here from its start in one slice a step, which is netphysd's own path (role_step_differential holds the two alike),
// and must come out bit for bit. The rows of the committed span must be what the world was at the span's last tick, and
// a new holder must have begun from the committed rows and nothing else.
//   moving   one cube is in a hand, and the holder is lost while the others fall on it.
//   resting  the holder is lost when the pile sleeps. The new one steps nothing, and no cube moves. A viewer that comes
//            at any tick after that is handed every cube, at the place its row has.
//   late     a step takes longer than a tick's period. The island's ticks go on at their rate without it.
//
// Each option named plant_* plants a defect, and a run with one must fail.

#include "fdbclient/NativeAPI.h"
#include "fdbserver/core/Knobs.h"
#include "fdbserver/islandauthority/island_interest.h"
#include "fdbserver/islandauthority/island_physics.h"
#include "fdbserver/islandauthority/island_relay.h"
#include "fdbserver/islandauthority/island_world.h"
#include "fdbserver/netphys/NetphysKeys.h"
#include "fdbserver/netphys/RelEngine.h"
#include "fdbserver/tester/workloads.h"
#include "fdbrpc/SimulatorProcessInfo.h"
#include "fdbrpc/simulator.h"
#include "flow/Trace.h"

#include <cstdint>
#include <cstdio>
#include <fstream>
#include <iterator>
#include <map>
#include <memory>
#include <optional>
#include <set>
#include <string>
#include <vector>

using island_authority::GuestProgram;
using island_authority::IslandPhysics;
using island_authority::Observations;
using island_authority::WorldCommand;
using island_authority::WorldCube;
using island_authority::WorldStart;
using island_authority::WorldTick;

namespace {

constexpr uint32_t ZONE = 0;
constexpr uint32_t CUBES = 6;
constexpr uint32_t HELD = 1;
constexpr uint32_t PLAYER = 7;
constexpr size_t GUEST_CHUNK_BYTES = 1024;
constexpr size_t GUEST_CHUNKS_A_COMMIT = 64;
constexpr size_t STEPS_WANTED = 40;
constexpr double TICK_RATE_LEAST = 0.75; // of the full rate, while the world is late

Key key_of_text(std::string const& p_bytes) {
	return Key(StringRef((const uint8_t*)p_bytes.data(), (int)p_bytes.size()));
}

// What is committed of the island at one version.
struct Committed {
	uint64_t epoch = 0;
	uint64_t last_tick = 0;
	uint64_t digest = 0;
	std::map<uint32_t, std::string> poses;
};

} // namespace

struct IslandPhysicsWorkload : TestWorkload {
	static constexpr auto NAME = "IslandPhysics";

	std::string scenario;
	std::string guest_file;
	double phase_seconds;
	bool plant_input_changed;
	bool plant_step_left_out;
	bool plant_wrong_guest;
	bool plant_resting_stepped;
	bool plant_tick_waits;
	bool plant_sleeping_unsent;
	bool verified = false;

	IslandPhysicsWorkload(WorkloadContext const& p_context) : TestWorkload(p_context) {
		scenario = getOption(options, "scenario"_sr, "moving"_sr).toString();
		guest_file = getOption(options, "guest_file"_sr, "cube.elf"_sr).toString();
		phase_seconds = getOption(options, "phase_seconds"_sr, 120.0);
		plant_input_changed = getOption(options, "plant_input_changed"_sr, false);
		plant_step_left_out = getOption(options, "plant_step_left_out"_sr, false);
		plant_wrong_guest = getOption(options, "plant_wrong_guest"_sr, false);
		plant_resting_stepped = getOption(options, "plant_resting_stepped"_sr, false);
		plant_tick_waits = getOption(options, "plant_tick_waits"_sr, false);
		plant_sleeping_unsent = getOption(options, "plant_sleeping_unsent"_sr, false);
	}

	Future<Void> start(Database const& p_database) override {
		return clientId == 0 ? run(this, p_database) : Future<Void>(Void());
	}
	Future<bool> check(Database const&) override { return clientId != 0 || verified; }
	void getMetrics(std::vector<PerfMetric>&) override {}
	void disableFailureInjectionWorkloads(std::set<std::string>& r_out) const override { r_out.insert("Attrition"); }

	bool fail(std::string const& p_reason) const {
		std::printf("island_physics %s: FAIL: %s\n", scenario.c_str(), p_reason.c_str());
		return false;
	}

	static Future<Void> write_rows(Database p_database, std::vector<std::pair<std::string, std::string>> p_rows) {
		Transaction transaction(p_database);
		for (;;) {
			Error failure;
			try {
				for (std::pair<std::string, std::string> const& row : p_rows) {
					transaction.set(key_of_text(row.first), key_of_text(row.second));
				}
				co_await transaction.commit();
				co_return;
			} catch (Error& error) {
				failure = error;
			}
			co_await transaction.onError(failure);
		}
	}

	static Future<Committed> read_committed(Database p_database) {
		Transaction transaction(p_database);
		for (;;) {
			Error failure;
			try {
				Committed committed;
				Optional<Value> lease = co_await transaction.get(key_of_text(island_authority::lease_key(ZONE)));
				Optional<Value> span = co_await transaction.get(key_of_text(island_authority::span_key(ZONE)));
				Optional<Value> digest =
				    co_await transaction.get(key_of_text(island_authority::world_digest_key(ZONE)));
				RangeResult rows = co_await transaction.getRange(
				    KeyRangeRef(key_of_text(island_authority::pose_key(ZONE, 0)),
				                key_of_text(island_authority::pose_key(ZONE, 0xffffffffu))),
				    1000);
				if (span.present()) {
					std::optional<island_authority::CommittedSpan> parsed =
					    island_authority::parse_span(span.get().toString());
					committed.last_tick = parsed.has_value() ? parsed->last_tick : 0;
				}
				if (digest.present()) {
					committed.digest = netphys::keys::parseU64(digest.get().toString());
				}
				for (KeyValueRef const& row : rows) {
					if (row.key.size() == 9) {
						committed.poses[(uint32_t)netphys::keys::parseU64(row.key.substr(5, 4).toString())] =
						    row.value.toString();
					}
				}
				co_return committed;
			} catch (Error& error) {
				failure = error;
			}
			co_await transaction.onError(failure);
		}
	}

	// Restarts every process that hosts an instance, by the endpoint rows the instances wrote.
	static Future<Void> restart_instances(Database p_database) {
		Transaction transaction(p_database);
		RangeResult rows;
		for (;;) {
			Error failure;
			try {
				RangeResult read = co_await transaction.getRange(
				    KeyRangeRef(key_of_text(netphys::keys::authKey(netphys::keys::NODE_TAG, 0, 0)),
				                key_of_text(netphys::keys::authKey(netphys::keys::NODE_TAG, 0xffffffffu, 0xffffffffu))),
				    1000);
				rows = read;
				break;
			} catch (Error& error) {
				failure = error;
			}
			co_await transaction.onError(failure);
		}
		for (KeyValueRef const& row : rows) {
			Optional<NetworkAddress> edge = island_authority::parse_endpoint(row.value.toString());
			for (ISimulator::ProcessInfo* process : g_simulator->getAllProcesses()) {
				if (edge.present() && process->address.ip == edge.get().ip &&
				    island_authority::island_edge_port(process->address) == edge.get().port && !process->failed) {
					g_simulator->rebootProcess(process, ISimulator::KillType::Reboot);
				}
			}
		}
	}

	// The scene is written as the rows a holder left: cubes in the air over each other, one of them held or none.
	static std::vector<std::pair<std::string, std::string>> scene_rows(bool p_held) {
		std::vector<std::pair<std::string, std::string>> rows;
		for (uint32_t gid = 1; gid <= CUBES; gid++) {
			std::string value(island_authority::POSE_BYTES, '\0');
			int64_t position[3] = { (int64_t)(gid % 2) * 60000, 150000 + (int64_t)(gid - 1) * 230000, 0 };
			for (int axis = 0; axis < 3; axis++) {
				for (int byte = 0; byte < 8; byte++) {
					value[(size_t)(axis * 8 + byte)] = (char)(uint8_t)((uint64_t)position[axis] >> (8 * byte));
				}
			}
			rows.emplace_back(island_authority::pose_key(ZONE, gid), value);
		}
		if (p_held) {
			rows.emplace_back(island_authority::controller_key(ZONE, HELD), netphys::keys::valueU32(PLAYER));
		}
		return rows;
	}

	static Future<Void> seed(IslandPhysicsWorkload* p_self, Database p_database) {
		std::ifstream file(p_self->guest_file, std::ios::binary);
		std::vector<uint8_t> bytes((std::istreambuf_iterator<char>(file)), std::istreambuf_iterator<char>());
		GuestProgram program;
		program.append(bytes.data(), bytes.size());
		std::string name = program.name();
		if (p_self->plant_wrong_guest && !bytes.empty()) {
			bytes[bytes.size() / 2] ^= 1; // planted: the rows have another guest than the one they name
		}
		size_t chunks = (bytes.size() + GUEST_CHUNK_BYTES - 1) / GUEST_CHUNK_BYTES;
		for (size_t first = 0; first < chunks; first += GUEST_CHUNKS_A_COMMIT) {
			std::vector<std::pair<std::string, std::string>> rows;
			for (size_t chunk = first; chunk < std::min(first + GUEST_CHUNKS_A_COMMIT, chunks); chunk++) {
				size_t at = chunk * GUEST_CHUNK_BYTES;
				size_t count = std::min(GUEST_CHUNK_BYTES, bytes.size() - at);
				rows.emplace_back(netphys::releng::encodeTuple(
				                      { "asset", "mujoco-guest", name, netphys::keys::valueU64((uint64_t)chunk) }),
				                  std::string((const char*)bytes.data() + at, count));
			}
			co_await write_rows(p_database, rows);
		}
		std::vector<std::pair<std::string, std::string>> scene = scene_rows(p_self->scenario != "resting");
		scene.emplace_back(island_authority::guest_key(), name);
		co_await write_rows(p_database, scene);
		std::printf("island_physics %s: guest %s, %zu bytes\n", p_self->scenario.c_str(), name.c_str(), bytes.size());
	}

	static bool asleep(WorldTick const& p_tick) {
		for (WorldCube const& cube : p_tick.cubes) {
			if (!cube.asleep) {
				return false;
			}
		}
		return !p_tick.cubes.empty();
	}

	// Every holder's record, stepped again in one slice a step.
	static bool stepped_again_alike(IslandPhysicsWorkload* p_self, GuestProgram const& p_program) {
		std::unique_ptr<IslandPhysics> world;
		uint64_t owner = 0;
		uint64_t epoch = 0;
		uint64_t last_tick = 0;
		size_t count = 0;
		size_t worlds = 0;
		for (Observations::WorldStep const& step : island_authority::observations().world_steps) {
			if (world == nullptr || step.owner != owner || step.epoch != epoch) {
				world = std::make_unique<IslandPhysics>();
				if (!world->load(p_program, p_program.name()) ||
				    world->advance(IslandPhysics::RUN_INSTRUCTIONS_MOST) != IslandPhysics::Progress::done) {
					return p_self->fail("the check's own guest did not start");
				}
				owner = step.owner;
				epoch = step.epoch;
				last_tick = 0;
				worlds++;
			}
			if (step.tick <= last_tick) {
				return p_self->fail("a holder stepped its world twice for one tick");
			}
			last_tick = step.tick;
			IslandPhysics::Progress progress = world->begin_tick(step.commands, step.steps)
			                                       ? IslandPhysics::Progress::running
			                                       : IslandPhysics::Progress::failed;
			while (progress == IslandPhysics::Progress::running) {
				progress = world->advance(IslandPhysics::RUN_INSTRUCTIONS_MOST);
			}
			WorldTick again = world->result();
			if (progress != IslandPhysics::Progress::done || again.digest != step.stepped.digest ||
			    again.cubes != step.stepped.cubes) {
				return p_self->fail("the world is not the one its commands make, from step " + std::to_string(count) +
				                    " at tick " + std::to_string(step.tick));
			}
			count++;
		}
		std::printf("island_physics %s: stepped again: %zu steps of %zu holders, bit for bit\n",
		            p_self->scenario.c_str(),
		            count,
		            worlds);
		return true;
	}

	// Whether the committed poses are the cubes of a tick.
	static bool rows_are(Committed const& p_committed, WorldTick const& p_tick) {
		for (WorldCube const& cube : p_tick.cubes) {
			std::map<uint32_t, std::string>::const_iterator row = p_committed.poses.find(cube.gid);
			if (row == p_committed.poses.end()) {
				return false;
			}
			for (int axis = 0; axis < 3; axis++) {
				uint64_t position = 0;
				for (int byte = 0; byte < 8; byte++) {
					position |= (uint64_t)(uint8_t)row->second[(size_t)(axis * 8 + byte)] << (8 * byte);
				}
				if ((int64_t)position != cube.position[axis]) {
					return false;
				}
			}
		}
		return !p_tick.cubes.empty();
	}

	// The rows of a committed span are the world as it was in the span's last tick, or in the last step before it when
	// the world was late or rests.
	static bool rows_follow_world(IslandPhysicsWorkload* p_self, Committed const& p_committed) {
		for (Observations::WorldStep const& step : island_authority::observations().world_steps) {
			if (step.stepped.digest == p_committed.digest && step.tick <= p_committed.last_tick &&
			    rows_are(p_committed, step.stepped)) {
				std::printf("island_physics %s: rows: the span to tick %llu has the world of tick %llu\n",
				            p_self->scenario.c_str(),
				            (unsigned long long)p_committed.last_tick,
				            (unsigned long long)step.tick);
				return true;
			}
		}
		return p_self->fail("the committed rows are not the world at any tick of their span");
	}

	// A new holder starts its world where a step of the one before left it, and nowhere else.
	static bool goes_on_from_rows(IslandPhysicsWorkload* p_self) {
		std::vector<Observations::WorldStep> const& steps = island_authority::observations().world_steps;
		size_t starts = 0;
		for (size_t index = 1; index < steps.size(); index++) {
			if (steps[index].epoch == steps[index - 1].epoch) {
				continue;
			}
			std::map<uint32_t, netphys::EntityPacket> placed;
			for (WorldCommand const& command : steps[index].commands) {
				if (command.kind == WorldCommand::Kind::place) {
					placed[command.gid] = command.pose;
				}
			}
			bool found = false;
			for (size_t before = 0; before < index && !found; before++) {
				if (steps[before].epoch != steps[index - 1].epoch || steps[before].tick >= steps[index].tick) {
					continue;
				}
				bool alike = placed.size() == steps[before].stepped.cubes.size();
				for (WorldCube const& cube : steps[before].stepped.cubes) {
					for (int axis = 0; axis < 3 && alike; axis++) {
						alike = placed[cube.gid].posUm[axis] == cube.position[axis] &&
						        placed[cube.gid].rot[axis] == cube.rotation[axis];
					}
				}
				found = alike;
			}
			if (!found) {
				return p_self->fail("a new holder's world does not begin where the last one's was committed");
			}
			starts++;
		}
		std::printf("island_physics %s: hand-over: %zu worlds begun from the rows\n", p_self->scenario.c_str(), starts);
		return p_self->scenario == "resting" || starts > 0 ? true
		                                                   : p_self->fail("no new holder stepped the island's world");
	}

	// Whether somebody who comes into a sleeping island at any tick after p_tick sees all of it: stands them in the
	// scene, with nothing handed to them before, and asks the role's own interest at each tick it delivered.
	static bool newcomer_sees_all(IslandPhysicsWorkload* p_self, Committed const& p_committed, uint64_t p_tick) {
		size_t ticks = 0;
		for (island_authority::TickPositions const& tick : island_authority::observations().positions) {
			if (tick.zone != ZONE || tick.tick <= p_tick) {
				continue;
			}
			std::set<uint32_t> seen_before;
			std::vector<island_authority::CubeSeen> handed =
			    island_authority::island_sees(netphys::vischeck::Point{ 0, 0, 0 }, tick.cubes, seen_before);
			WorldTick shown;
			for (island_authority::CubeSeen const& cube : handed) {
				WorldCube place;
				place.gid = cube.gid;
				std::copy(std::begin(cube.position), std::end(cube.position), std::begin(place.position));
				shown.cubes.push_back(place);
			}
			if (handed.size() != CUBES || !rows_are(p_committed, shown)) {
				return p_self->fail("a newcomer to a sleeping island is handed " + std::to_string(handed.size()) +
				                    " of its cubes in place at tick " + std::to_string(tick.tick));
			}
			ticks++;
		}
		std::printf("island_physics resting: a newcomer is handed all %u cubes at each of %zu ticks\n", CUBES, ticks);
		return ticks >= STEPS_WANTED || p_self->fail("too few ticks of the sleeping island were delivered");
	}

	static Future<bool> judge(IslandPhysicsWorkload* p_self, Database p_database, GuestProgram const* p_program) {
		std::vector<Observations::WorldStep> const& steps = island_authority::observations().world_steps;
		bool rests = p_self->scenario == "resting";
		double deadline = now() + p_self->phase_seconds;
		while (now() < deadline && (steps.size() < STEPS_WANTED || (rests && !asleep(steps.back().stepped)))) {
			co_await delay(0.5);
		}
		if (steps.size() < STEPS_WANTED) {
			co_return p_self->fail("no holder stepped the island's world");
		}
		if (rests && !asleep(steps.back().stepped)) {
			co_return p_self->fail("the pile did not come to rest");
		}
		co_await delay(2.0); // the rows are written behind
		if (p_self->scenario == "late") {
			Committed from = co_await read_committed(p_database);
			double began = now();
			size_t steps_before = steps.size();
			co_await delay(10.0);
			Committed to = co_await read_committed(p_database);
			double rate = (double)(to.last_tick - from.last_tick) / (now() - began);
			std::printf("island_physics late: %.1f ticks a second, and %.1f steps of the world\n",
			            rate,
			            (double)(steps.size() - steps_before) / (now() - began));
			if (rate < TICK_RATE_LEAST * (double)island_authority::TICK_HZ) {
				co_return p_self->fail("the island's ticks waited for its world");
			}
		}
		uint64_t epoch = steps.back().epoch;
		size_t stepped_before = steps.size();
		Committed before = co_await read_committed(p_database);
		co_await restart_instances(p_database);
		deadline = now() + p_self->phase_seconds;
		if (rests) {
			Committed after = before;
			while (now() < deadline && after.last_tick < before.last_tick + 2 * STEPS_WANTED) {
				co_await delay(0.5);
				Committed read = co_await read_committed(p_database);
				after = read;
			}
			if (after.last_tick < before.last_tick + 2 * STEPS_WANTED) {
				co_return p_self->fail("no holder took the island after the restart");
			}
			if (steps.size() != stepped_before || after.poses != before.poses) {
				co_return p_self->fail("a new holder moved an island that nobody had touched");
			}
			if (!newcomer_sees_all(p_self, after, before.last_tick)) {
				co_return false;
			}
			std::printf("island_physics resting: %llu ticks after the pile slept, no step and no row changed\n",
			            (unsigned long long)(after.last_tick - before.last_tick));
		} else {
			size_t again = 0;
			while (now() < deadline && again < STEPS_WANTED) {
				co_await delay(0.5);
				again = 0;
				for (Observations::WorldStep const& step : steps) {
					again += step.epoch > epoch ? 1 : 0;
				}
			}
			if (again < STEPS_WANTED) {
				co_return p_self->fail("no holder stepped the island's world after the restart");
			}
		}
		Committed committed = co_await read_committed(p_database);
		co_return stepped_again_alike(p_self, *p_program) && goes_on_from_rows(p_self) &&
		    rows_follow_world(p_self, committed);
	}

	static Future<Void> run(IslandPhysicsWorkload* p_self, Database p_database) {
		std::ifstream file(p_self->guest_file, std::ios::binary);
		std::vector<uint8_t> bytes((std::istreambuf_iterator<char>(file)), std::istreambuf_iterator<char>());
		GuestProgram program;
		program.append(bytes.data(), bytes.size());
		if (bytes.empty()) {
			p_self->fail("there is no guest at " + p_self->guest_file);
			co_return;
		}
		island_authority::PlantedDefects& defects = island_authority::planted_defects();
		defects.world_input_changed = p_self->plant_input_changed;
		defects.world_step_left_out = p_self->plant_step_left_out;
		defects.resting_world_stepped = p_self->plant_resting_stepped;
		defects.tick_waits_for_world = p_self->plant_tick_waits;
		defects.sleeping_cubes_unsent = p_self->plant_sleeping_unsent;
		defects.world_step_seconds = p_self->scenario == "late" ? 0.125 : 0;

		co_await seed(p_self, p_database);
		if (p_self->plant_wrong_guest) {
			defects.took_effect("wrong_guest");
		}
		co_await delay(5.0);
		co_await restart_instances(p_database);
		island_authority::observations().recording = true;
		bool passed = co_await judge(p_self, p_database, &program);
		if (passed) {
			std::printf("island_physics %s: PASS\n", p_self->scenario.c_str());
		}
		for (std::pair<const std::string, uint64_t> const& effect : defects.effects) {
			std::printf("island_physics %s: effect: the planted %s changed what the role did %llu times\n",
			            p_self->scenario.c_str(),
			            effect.first.c_str(),
			            (unsigned long long)effect.second);
		}
		// The tester clears the database next. As island_relay.cpp does: nothing is recruited again to write a lease.
		const_cast<ServerKnobs*>(SERVER_KNOBS)->ISLAND_AUTHORITY_ENABLED = false;
		island_authority::planted_defects() = island_authority::PlantedDefects{};
		island_authority::planted_defects().standbys_wait = true;
		island_authority::observations() = Observations{};
		TraceEvent("IslandPhysicsResult").detail("Scenario", p_self->scenario).detail("Passed", passed);
		p_self->verified = passed;
	}
};

WorkloadFactory<IslandPhysicsWorkload> IslandPhysicsWorkloadFactory(UntrustedMode::False);
