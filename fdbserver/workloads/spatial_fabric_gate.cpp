/*
 * spatial_fabric_gate.cpp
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

/*
 * The simulation gate of the spatial fabric map (fdbserver/spatial_fabric): its suites run the map's own code
 * against this cluster's storage and no other. `suite` names one:
 *
 *   rules                     the map's rules, run by the relational engine
 *   guest                     the map guest, through the host, on the interpreter
 *   web_socket                a client's session over the WebSocket carrier to the guest
 *   web_transport_unreliable  the same over real QUIC engines, with datagrams lost, repeated and reordered
 *   overlay                   one map laid over another as its upstream origin
 *   one_order                 two hubs on one map, and the one order their clients see
 *   hub                       what a hub must do whatever it is sent
 *   procedures                the Lean model's script of the stock procedures, replayed step by step
 *   accounts                  signing in over HTTP, the login with what that gave, and the device grant
 *   account_guards            what an account must be kept from: the upstream, a page, a socket left open, a flood
 *   accounts_hubs             the same accounts served by three hubs, each on a process of its own
 *   providers                 signing in through identity providers, each played by a script
 *   directory                 zones as map objects, and where a reader of the map joins one
 *   inventory                 a person's things and logic, as rows on their account
 *
 * A suite tallies checks, which must hold, and planted controls, which the code under test must refuse.
 * The run passes only if every check held and every control was caught. `plant` names a defect to run the
 * suite with; such a run must fail, and the gate script requires that it does.
 *
 * The guest is an rv64imac ELF the gate builds and names in `guestElf`, read from the run's directory as
 * FlowRVStore reads its guests.
 */

#include "fdbclient/NativeAPI.h"
#include "fdbserver/spatial_fabric/suites/account_guards_suite.h"
#include "fdbserver/spatial_fabric/suites/accounts_hubs_suite.h"
#include "fdbserver/spatial_fabric/suites/accounts_suite.h"
#include "fdbserver/spatial_fabric/suites/carrier_suite.h"
#include "fdbserver/spatial_fabric/suites/gate_support.h"
#include "fdbserver/spatial_fabric/suites/directory_suite.h"
#include "fdbserver/spatial_fabric/suites/guest_suite.h"
#include "fdbserver/spatial_fabric/suites/hub_suite.h"
#include "fdbserver/spatial_fabric/suites/inventory_suite.h"
#include "fdbserver/spatial_fabric/suites/order_suite.h"
#include "fdbserver/spatial_fabric/suites/overlay_suite.h"
#include "fdbserver/spatial_fabric/suites/procedures_suite.h"
#include "fdbserver/spatial_fabric/suites/providers_suite.h"
#include "fdbserver/spatial_fabric/suites/rules_suite.h"
#include "fdbserver/tester/workloads.h"
#include "flow/Trace.h"

#include <fstream>
#include <set>
#include <sstream>
#include <string>
#include <vector>

struct SpatialFabricGateWorkload : TestWorkload {
	static constexpr auto NAME = "spatial_fabric_gate";

	std::string suite;
	std::string plant;
	std::string guest_path;
	std::string stock_fabric_path;
	std::string rules_gold_path;
	std::string procedures_gold_path;
	bool verified = false;

	SpatialFabricGateWorkload(WorkloadContext const& context) : TestWorkload(context) {
		suite = getOption(options, "suite"_sr, "guest"_sr).toString();
		plant = getOption(options, "plant"_sr, ""_sr).toString();
		guest_path = getOption(options, "guestElf"_sr, "map_guest.elf"_sr).toString();
		stock_fabric_path = getOption(options, "stockFabric"_sr, "artemis.msf.json"_sr).toString();
		rules_gold_path = getOption(options, "rulesGold"_sr, "rules_gold.txt"_sr).toString();
		procedures_gold_path = getOption(options, "proceduresGold"_sr, "procedures_gold.txt"_sr).toString();
	}

	Future<Void> start(Database const& database) override {
		if (clientId == 0) {
			return run(this, database);
		}
		// The second and third testers of `accounts_hubs` each run a hub; the first drives all three.
		if (suite == "accounts_hubs" && clientId <= 2) {
			return spatial_fabric::run_accounts_hub_process(database, clientId, plant);
		}
		return Void();
	}
	Future<bool> check(Database const&) override { return clientId != 0 || verified; }
	void getMetrics(std::vector<PerfMetric>&) override {}

	static bool read_file(const std::string& path, std::string& bytes) {
		std::ifstream file(path, std::ios::binary);
		if (!file.is_open()) {
			return false;
		}
		std::ostringstream buffer;
		buffer << file.rdbuf();
		bytes = buffer.str();
		return true;
	}

	static Future<Void> run(SpatialFabricGateWorkload* self, Database database) {
		spatial_fabric::GateReport report;
		std::string elf;
		std::vector<uint8_t> guest;
		// A missing guest is a failed gate, never a skipped one.
		if (read_file(self->guest_path, elf) && elf.size() > 64) {
			guest.assign(elf.begin(), elf.end());
		}
		report.check("the guest ELF is readable", !guest.empty());
		if (guest.empty()) {
			// Nothing below can mean anything without it.
		} else if (self->suite == "guest") {
			co_await spatial_fabric::run_guest_suite(database, &guest, self->plant, &report);
		} else if (self->suite == "web_socket") {
			co_await spatial_fabric::run_web_socket_suite(database, &guest, self->plant, &report);
		} else if (self->suite == "web_transport_unreliable") {
			co_await spatial_fabric::run_web_transport_unreliable_suite(database, &guest, self->plant, &report);
		} else if (self->suite == "rules") {
			std::string stock;
			report.check("the stock fabric is readable", read_file(self->stock_fabric_path, stock));
			std::string gold;
			report.check("the model's gold file is readable", read_file(self->rules_gold_path, gold));
			co_await spatial_fabric::run_rules_suite(database, stock, gold, self->plant, &report);
		} else if (self->suite == "overlay") {
			co_await spatial_fabric::run_overlay_suite(database, &guest, self->plant, &report);
		} else if (self->suite == "one_order") {
			co_await spatial_fabric::run_order_suite(database, &guest, self->plant, &report);
		} else if (self->suite == "hub") {
			co_await spatial_fabric::run_hub_suite(database, &guest, self->plant, &report);
		} else if (self->suite == "accounts_hubs") {
			co_await spatial_fabric::run_accounts_hubs_suite(database, &guest, self->plant, self->clientCount, &report);
		} else if (self->suite == "accounts") {
			co_await spatial_fabric::run_accounts_suite(database, &guest, self->plant, &report);
		} else if (self->suite == "account_guards") {
			co_await spatial_fabric::run_account_guards_suite(database, &guest, self->plant, &report);
		} else if (self->suite == "providers") {
			co_await spatial_fabric::run_providers_suite(database, &guest, self->plant, &report);
		} else if (self->suite == "directory") {
			co_await spatial_fabric::run_directory_suite(database, &guest, self->plant, &report);
		} else if (self->suite == "inventory") {
			co_await spatial_fabric::run_inventory_suite(database, &guest, self->plant, &report);
		} else if (self->suite == "procedures") {
			std::string gold;
			report.check("the model's script of the procedures is readable",
			             read_file(self->procedures_gold_path, gold));
			co_await spatial_fabric::run_procedures_suite(database, &guest, gold, self->plant, &report);
		} else {
			report.check("the suite is one this gate has", false);
		}

		if (self->suite == "accounts_hubs") {
			// The other testers' hubs serve until this row is there.
			co_await spatial_fabric::put_map_rows(
			    database,
			    spatial_fabric::ACCOUNTS_HUBS_PREFIX,
			    { spatial_fabric::MapRow{ spatial_fabric::hub_process_done_key(), "over" } });
		}
		self->verified = report.passed();
		std::printf("spatial_fabric_gate %s%s%s: %zu checks, %zu failed; %zu planted controls, %zu not caught\n",
		            self->suite.c_str(),
		            self->plant.empty() ? "" : " planted ",
		            self->plant.c_str(),
		            report.checks,
		            report.failed,
		            report.controls,
		            report.controls_failed);
		std::printf("%s\n", self->verified ? "SPATIAL_FABRIC_GATE_PASS" : "SPATIAL_FABRIC_GATE_FAIL");
		TraceEvent(self->verified ? SevInfo : SevWarnAlways, "SpatialFabricGateResult")
		    .detail("Suite", self->suite)
		    .detail("Plant", self->plant)
		    .detail("Checks", report.checks)
		    .detail("Failed", report.failed)
		    .detail("Controls", report.controls)
		    .detail("ControlsNotCaught", report.controls_failed);
		// check() returning false does not fail a run on its own: the verdict has to be the process's.
		ASSERT(self->verified);
		co_return;
	}
};

WorkloadFactory<SpatialFabricGateWorkload> SpatialFabricGateWorkloadFactory(UntrustedMode::False);
