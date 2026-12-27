/*
 * island_discovery.cpp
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

#include "fdbserver/islandauthority/island_discovery.h"

#include "fdbserver/islandauthority/island_relay.h"
#include "fdbserver/netphys/NetphysKeys.h"
#include "fdbserver/netphys/NetphysRoute.h"
#include "fdbserver/workloads/NetphysFlowTxn.h"
#include "flow/ActorCollection.h"
#include "flow/CoroUtils.h"
#include "flow/IConnection.h"
#include "flow/Trace.h"
#include "flow/serialize.h"

#include <openssl/bio.h>
#include <openssl/evp.h>
#include <openssl/pem.h>
#include <openssl/x509.h>

#include <cstdlib>
#include <optional>

namespace island_authority {

namespace {

constexpr double ANSWER_SECONDS_MOST = 5.0;
constexpr int CONNECTIONS_MOST = 64;
constexpr size_t REQUEST_BYTES_MOST = 2048;

struct AnswerBytes : SendBuffer {
	std::string bytes;
	explicit AnswerBytes(std::string p_bytes) : bytes(std::move(p_bytes)) {
		_data = (uint8_t*)bytes.data();
		bytes_written = (int)bytes.size();
		bytes_sent = 0;
		next = nullptr;
	}
};

Future<std::string> owner_answer(Database p_database, uint32_t p_zone) {
	uint64_t owner = 0;
	uint64_t epoch = 0;
	std::string endpoint;
	Transaction transaction(p_database);
	netphys::gate::FlowTxnAdapter adapter{ &transaction };
	for (;;) {
		Error failure;
		try {
			std::string lease = lease_key(p_zone);
			Optional<Value> raw = co_await transaction.get(StringRef(lease));
			std::optional<netphys::keys::LeaseRecord> record;
			if (raw.present()) {
				record = netphys::keys::parseLease(netphys::gate::toByteString(raw.get()));
			}
			if (record.has_value() && record->owner != 0) {
				owner = record->owner;
				epoch = record->epoch;
				std::optional<netphys::ByteString> row = co_await netphys::nodeEndpointRead(adapter, owner);
				endpoint = row.value_or(std::string());
			}
			break;
		} catch (Error& error) {
			failure = error;
		}
		co_await transaction.onError(failure);
	}
	co_return "{\"zone\":" + std::to_string(p_zone) + ",\"owner\":" + std::to_string(owner) +
	    ",\"epoch\":" + std::to_string(epoch) + ",\"endpoint\":\"" + endpoint + "\"}";
}

Future<Void> converse(Database p_database, Reference<IConnection> p_connection, const std::string* p_certificate_hash) {
	co_await p_connection->acceptHandshake();
	std::string request;
	uint8_t received[REQUEST_BYTES_MOST];
	while (request.find("\r\n\r\n") == std::string::npos && request.size() < REQUEST_BYTES_MOST) {
		int count = p_connection->read(received, received + sizeof received);
		if (count == 0) {
			co_await p_connection->onReadable();
			continue;
		}
		request.append((const char*)received, (size_t)count);
	}
	std::string line = request.substr(0, request.find("\r\n"));
	std::string status = "200 OK";
	std::string body;
	size_t zone_at = line.find("zone=");
	if (line.starts_with("GET /cert-hash")) {
		body = "{\"serverCertificateHashes\":[{\"algorithm\":\"sha-256\",\"value\":\"" + *p_certificate_hash +
		       "\"}],\"hash\":\"" + *p_certificate_hash + "\"}";
	} else if (line.starts_with("GET /owner?") && zone_at != std::string::npos) {
		body = co_await owner_answer(p_database, (uint32_t)std::strtoul(line.c_str() + zone_at + 5, nullptr, 10));
	} else {
		status = "404 Not Found";
		body = "{}";
	}
	AnswerBytes answer("HTTP/1.1 " + status +
	                   "\r\nContent-Type: application/json\r\nAccess-Control-Allow-Origin: *\r\nContent-Length: " +
	                   std::to_string(body.size()) + "\r\nConnection: close\r\n\r\n" + body);
	while (answer.bytes_unsent() > 0) {
		int count = p_connection->write(&answer);
		answer.bytes_sent += count;
		if (answer.bytes_unsent() > 0) {
			co_await p_connection->onWritable();
		}
	}
}

Future<Void> answer_connection(Database p_database,
                               Reference<IConnection> p_connection,
                               const std::string* p_certificate_hash,
                               int* r_open) {
	Future<Void> conversation = converse(p_database, p_connection, p_certificate_hash);
	try {
		co_await Choose()
		    .When(conversation, [](Void const&) {})
		    .When(delay(ANSWER_SECONDS_MOST), [](Void const&) {})
		    .run();
	} catch (Error& error) {
		if (error.code() == error_code_actor_cancelled) {
			p_connection->close();
			throw;
		}
	}
	conversation.cancel();
	p_connection->close();
	(*r_open)--;
}

} // namespace

std::string certificate_hash(const char* p_pem) {
	std::string hash;
	BIO* text = BIO_new_mem_buf(p_pem, -1);
	X509* certificate = text == nullptr ? nullptr : PEM_read_bio_X509(text, nullptr, nullptr, nullptr);
	unsigned char digest[EVP_MAX_MD_SIZE];
	unsigned int digest_bytes = 0;
	if (certificate != nullptr && X509_digest(certificate, EVP_sha256(), digest, &digest_bytes) == 1) {
		unsigned char encoded[2 * EVP_MAX_MD_SIZE];
		int length = EVP_EncodeBlock(encoded, digest, (int)digest_bytes);
		for (int index = 0; index < length && encoded[index] != '='; index++) {
			hash += encoded[index] == '+' ? '-' : encoded[index] == '/' ? '_' : (char)encoded[index];
		}
	}
	X509_free(certificate);
	BIO_free(text);
	return hash;
}

Future<Void> serve_discovery(Database p_database, NetworkAddress p_address, const std::string* p_certificate_hash) {
	int open = 0;
	ActorCollection conversations(false);
	Reference<IListener> listener = INetworkConnections::net()->listen(p_address);
	TraceEvent("IslandAuthority_DiscoveryServing").detail("Address", p_address.toString());
	for (;;) {
		Reference<IConnection> connection = co_await listener->accept();
		if (open >= CONNECTIONS_MOST) {
			connection->close();
			continue;
		}
		open++;
		conversations.add(answer_connection(p_database, connection, p_certificate_hash, &open));
	}
}

} // namespace island_authority
