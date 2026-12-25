/*
 * island_discovery.h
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

// What a client reads over HTTP before it connects to an island's edge, in the bytes netphysd serves:
//   GET /cert-hash       {"serverCertificateHashes":[{"algorithm":"sha-256","value":HASH}],"hash":HASH}
//   GET /owner?zone=N    {"zone":N,"owner":ID,"epoch":E,"endpoint":ROW}, the zone's lease and its holder's endpoint
#ifndef FDBSERVER_ISLANDAUTHORITY_ISLAND_DISCOVERY_H
#define FDBSERVER_ISLANDAUTHORITY_ISLAND_DISCOVERY_H

#include "fdbclient/NativeAPI.h"
#include "flow/flow.h"
#include "flow/network.h"

#include <string>

namespace island_authority {

// SHA-256 of the certificate's DER bytes, in base64url with no padding: the hash that a browser pins a
// WebTransport session's certificate by. Empty when the text holds no certificate.
std::string certificate_hash(const char* p_pem);

// Serves until it is cancelled, or the address can't be listened on.
// The hash is read for each answer, and must outlive the actor.
Future<Void> serve_discovery(Database p_database, NetworkAddress p_address, const std::string* p_certificate_hash);

} // namespace island_authority

#endif
