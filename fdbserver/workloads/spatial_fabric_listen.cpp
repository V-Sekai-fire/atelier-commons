/*
 * spatial_fabric_listen.cpp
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

// A map hub on a real port, for a real client to be pointed at: `fdbserver -r test -C <cluster file> -f
// spatial_fabric_listen.toml`. It seeds the map under its prefix if it is empty, loads the files of a
// directory into it, and serves until its time is up, printing every file asked for and every action run.
//
// It is not for the simulator, which lets a process listen on its own port and no other. It stands where the
// WebOrigin role will: what it runs (map_listener.h) is what that role runs.
#include "fdbclient/NativeAPI.h"
#include "fdbserver/spatial_fabric/map_listener.h"
#include "fdbserver/spatial_fabric/suites/gate_support.h"
#include "fdbserver/tester/workloads.h"
#include "flow/Trace.h"
#include "flow/flow.h"

#include <cstdio>
#include <filesystem>
#include <fstream>
#include <iterator>
#include <string>
#include <vector>

namespace {

std::string content_type_of(const std::string& path) {
	struct Known {
		const char* ending;
		const char* type;
	};
	static const Known known[] = { { ".json", "application/json" }, { ".msf", "application/jose" },
		                           { ".wasm", "application/wasm" }, { ".jpg", "image/jpeg" },
		                           { ".png", "image/png" },         { ".glb", "model/gltf-binary" },
		                           { ".html", "text/html" },        { ".js", "text/javascript" },
		                           { ".css", "text/css" },          { ".txt", "text/plain" } };
	for (const Known& one : known) {
		std::string ending = one.ending;
		if (path.size() >= ending.size() && path.compare(path.size() - ending.size(), ending.size(), ending) == 0) {
			return one.type;
		}
	}
	return "application/octet-stream";
}

bool read_whole_file(const std::string& path, std::string& bytes) {
	std::ifstream file(path, std::ios::binary);
	if (!file) {
		return false;
	}
	bytes.assign(std::istreambuf_iterator<char>(file), std::istreambuf_iterator<char>());
	return true;
}

// The first line of the file. The tester writes every option in its trace, so a password comes by its path.
std::string password_of_file(const std::string& path) {
	std::string bytes;
	if (!path.empty() && read_whole_file(path, bytes)) {
		bytes = bytes.substr(0, bytes.find_first_of("\r\n"));
	}
	return bytes;
}

} // namespace

struct SpatialFabricListenWorkload : TestWorkload {
	static constexpr auto NAME = "spatial_fabric_listen";

	std::string prefix;
	std::string guest_path;
	std::string admin_key_file;
	std::string file_root;
	int listen_port;
	bool listen_tls;
	double duration;
	std::string upstream_host;
	std::string upstream_service;
	bool upstream_tls;
	std::string public_base;
	std::string address_header;
	spatial_fabric::AccountSeed account;
	spatial_fabric::UpstreamOrigin origin;
	spatial_fabric::MapHub hub;

	explicit SpatialFabricListenWorkload(WorkloadContext const& context) : TestWorkload(context) {
		prefix = getOption(options, "prefix"_sr, "map/"_sr).toString();
		guest_path = getOption(options, "guestElf"_sr, "map_guest.elf"_sr).toString();
		// A file and not the key itself: the tester writes every option of a test file to the trace log.
		admin_key_file = getOption(options, "adminKeyFile"_sr, ""_sr).toString();
		file_root = getOption(options, "fileRoot"_sr, ""_sr).toString();
		listen_port = getOption(options, "listenPort"_sr, 8480);
		listen_tls = getOption(options, "listenTls"_sr, false);
		duration = getOption(options, "duration"_sr, 86400.0);
		// An origin this map is laid over: what the map does not hold is asked of it. None when the host is empty.
		upstream_host = getOption(options, "upstreamHost"_sr, ""_sr).toString();
		upstream_service = getOption(options, "upstreamService"_sr, "443"_sr).toString();
		upstream_tls = getOption(options, "upstreamTls"_sr, true);
		// Signing in is served when the host is told the address people reach it at. One account is made, if its
		// name is given and not yet taken.
		public_base = getOption(options, "publicBase"_sr, ""_sr).toString();
		account.username = getOption(options, "accountUsername"_sr, ""_sr).toString();
		account.email = getOption(options, "accountEmail"_sr, ""_sr).toString();
		account.password = password_of_file(getOption(options, "accountPasswordFile"_sr, ""_sr).toString());
		address_header = getOption(options, "addressHeader"_sr, ""_sr).toString();
		account.is_admin = getOption(options, "accountIsAdmin"_sr, false);
	}

	Future<Void> setup(Database const&) override { return Void(); }
	Future<Void> start(Database const& database) override { return clientId == 0 ? serve(this, database) : Void(); }
	Future<bool> check(Database const&) override { return true; }
	void getMetrics(std::vector<PerfMetric>&) override {}

	static Future<Void> serve(SpatialFabricListenWorkload* self, Database database) {
		std::string guest_bytes;
		if (!read_whole_file(self->guest_path, guest_bytes)) {
			std::printf("spatial_fabric_listen: cannot read the guest %s\n", self->guest_path.c_str());
			co_return;
		}
		std::vector<uint8_t> guest(guest_bytes.begin(), guest_bytes.end());

		// The rules and the table are the same rows each time. The seed makes root 1 once and is refused after.
		co_await spatial_fabric::put_map_rows(database, self->prefix, spatial_fabric::map_rule_rows());
		co_await spatial_fabric::put_map_rows(database, self->prefix, spatial_fabric::map_table_rows());
		spatial_fabric::MapOutcome seeded = co_await spatial_fabric::act_on_map(
		    database, self->prefix, &guest, "msf:seed", "{}", 0, spatial_fabric::MapLimits());
		std::printf("spatial_fabric_listen: seed answered %s\n", seeded.result.c_str());

		std::vector<spatial_fabric::MapRow> files;
		if (!self->file_root.empty()) {
			std::filesystem::path root(self->file_root);
			for (const std::filesystem::directory_entry& entry : std::filesystem::recursive_directory_iterator(root)) {
				if (!entry.is_regular_file()) {
					continue;
				}
				std::string bytes;
				std::string name = "/" + std::filesystem::relative(entry.path(), root).generic_string();
				if (!read_whole_file(entry.path().string(), bytes)) {
					std::printf("spatial_fabric_listen: not loaded (unreadable): %s\n", name.c_str());
					continue;
				}
				for (std::pair<std::string, std::string>& row :
				     spatial_fabric::map_file_rows(name, content_type_of(name), bytes)) {
					files.push_back(spatial_fabric::MapRow{ std::move(row.first), std::move(row.second) });
				}
				std::printf("spatial_fabric_listen: file %s, %zu bytes\n", name.c_str(), bytes.size());
			}
		}
		// One row a transaction: a row may be most of a value.
		for (const spatial_fabric::MapRow& file : files) {
			std::vector<spatial_fabric::MapRow> one = { file };
			co_await spatial_fabric::put_map_rows(database, self->prefix, one);
		}

		self->hub.database = database;
		self->hub.prefix = self->prefix;
		self->hub.guest = guest;
		if (!self->admin_key_file.empty()) {
			if (!read_whole_file(self->admin_key_file, self->hub.admin_key)) {
				std::printf("spatial_fabric_listen: cannot read the admin key file %s\n", self->admin_key_file.c_str());
				co_return;
			}
			while (!self->hub.admin_key.empty() &&
			       (self->hub.admin_key.back() == '\n' || self->hub.admin_key.back() == '\r')) {
				self->hub.admin_key.pop_back();
			}
		}
		if (!self->public_base.empty()) {
			self->hub.accounts.enabled = true;
			self->hub.accounts.set_public_base(self->public_base);
			self->hub.accounts.address_header = self->address_header;
			if (!self->account.username.empty() && !self->account.password.empty()) {
				bool made = co_await spatial_fabric::seed_account(database, self->prefix, self->account);
				std::printf("spatial_fabric_listen: account %s %s\n",
				            self->account.username.c_str(),
				            made ? "made" : "was there already");
			}
			std::printf("spatial_fabric_listen: signing in is served at %s\n", self->hub.accounts.public_base.c_str());
		}
		if (!self->upstream_host.empty()) {
			self->origin.host = self->upstream_host;
			self->origin.timeout_seconds = 60.0;
			std::string host = self->upstream_host;
			std::string service = self->upstream_service;
			bool tls = self->upstream_tls;
			self->origin.connect = [host, service, tls](spatial_fabric::Address<std::string> from_origin) {
				return std::shared_ptr<spatial_fabric::ByteLink>(
				    std::make_shared<spatial_fabric::ConnectionLink>(host, service, tls, std::move(from_origin)));
			};
			self->hub.upstream = &self->origin;
			std::printf("spatial_fabric_listen: laid over %s:%s\n", host.c_str(), service.c_str());
		}
		self->hub.observe = [](std::string line) {
			std::printf("spatial_fabric_listen: %s\n", line.c_str());
			std::fflush(stdout);
			TraceEvent("SpatialFabricListen").detail("What", line.substr(0, 400));
		};
		NetworkAddress address(IPAddress(0), static_cast<uint16_t>(self->listen_port), true, self->listen_tls);
		std::printf("spatial_fabric_listen: serving the map under \"%s\" on port %d%s\n",
		            self->prefix.c_str(),
		            self->listen_port,
		            self->listen_tls ? " with TLS" : "");
		std::fflush(stdout);
		co_await timeout(spatial_fabric::listen_for_map(&self->hub, address, spatial_fabric::SessionOptions()),
		                 self->duration,
		                 Void());
		co_return;
	}
};

WorkloadFactory<SpatialFabricListenWorkload> SpatialFabricListenWorkloadFactory(UntrustedMode::False);
