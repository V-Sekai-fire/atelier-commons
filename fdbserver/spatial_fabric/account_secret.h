/*
 * account_secret.h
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

// The things an account's secrets rest on, each behind one function so that each changes in one place:
//
//   account_token_digest   what the cluster keeps of a token: BLAKE3
//   account_code_challenge what a provider or a client is shown of a verifier: RFC 7636's S256
//   account_random_bytes   where secret bytes come from: OpenSSL, and in the simulator the seeded generator
//   derive_password_key    what the cluster keeps of a password: PBKDF2-HMAC-SHA256 (RFC 8018)
//
// A password's key is derived on the run loop in slices, with the loop given its turn between them.
#ifndef FDBSERVER_SPATIAL_FABRIC_ACCOUNT_SECRET_H
#define FDBSERVER_SPATIAL_FABRIC_ACCOUNT_SECRET_H

#include "contrib/blake3/blake3.h"
#include "fdbserver/spatial_fabric/byte_text.h"

#include "flow/IRandom.h"
#include "flow/flow.h"
#include "flow/network.h"

#include <openssl/crypto.h>
#include <openssl/evp.h>
#include <openssl/rand.h>
#include <openssl/sha.h>

#include <cstdint>
#include <cstring>
#include <string>
#include <string_view>

namespace spatial_fabric {

inline std::string account_token_digest(std::string_view token) {
	uint8_t digest[32];
	blake3::digest(token.data(), token.size(), digest);
	return encode_hex(std::string_view(reinterpret_cast<const char*>(digest), sizeof(digest)));
}

// RFC 7636 fixes the digest: SHA-256, in base64url with no padding.
inline std::string account_code_challenge(std::string_view verifier) {
	unsigned char digest[SHA256_DIGEST_LENGTH];
	SHA256(reinterpret_cast<const unsigned char*>(verifier.data()), verifier.size(), digest);
	return encode_base64(std::string_view(reinterpret_cast<const char*>(digest), sizeof(digest)), true, false);
}

inline std::string account_random_bytes(size_t count) {
	std::string bytes(count, '\0');
	if (g_network->isSimulated()) {
		deterministicRandom()->randomBytes(reinterpret_cast<uint8_t*>(&bytes[0]), static_cast<int>(count));
	} else {
		// A generator that cannot give bytes leaves nothing safe to do.
		ASSERT(RAND_bytes(reinterpret_cast<unsigned char*>(&bytes[0]), static_cast<int>(count)) == 1);
	}
	return bytes;
}

// A device code, a state or a one-time code: 32 random bytes in base64url, unpadded.
inline std::string account_random_token() {
	return encode_base64(account_random_bytes(32), true, false);
}

// Begins every session token this host gives, so that a text can be told to be one, whether or not it is still
// good. Nothing that holds it is sent to an upstream origin.
constexpr std::string_view ACCOUNT_SESSION_MARK = "fabric_session_";

inline std::string account_session_token() {
	return std::string(ACCOUNT_SESSION_MARK) + account_random_token();
}

inline bool holds_session_token(std::string_view text) {
	return text.find(ACCOUNT_SESSION_MARK) != std::string_view::npos;
}

// Eight of twenty consonants: no vowel, so no word, and no letter that reads as a digit.
inline std::string account_random_user_code() {
	const std::string_view alphabet = "BCDFGHJKLMNPQRSTVWXZ";
	std::string code;
	while (code.size() < 8) {
		// 240 is twelve alphabets: a byte at or above it would favour the first sixteen letters.
		for (char drawn : account_random_bytes(16)) {
			uint8_t byte = static_cast<uint8_t>(drawn);
			if (byte < 240 && code.size() < 8) {
				code += alphabet[byte % alphabet.size()];
			}
		}
	}
	return code;
}

// A version 4 UUID as text.
inline std::string account_random_identifier() {
	std::string bytes = account_random_bytes(16);
	bytes[6] = static_cast<char>((static_cast<uint8_t>(bytes[6]) & 0x0F) | 0x40);
	bytes[8] = static_cast<char>((static_cast<uint8_t>(bytes[8]) & 0x3F) | 0x80);
	std::string hex = encode_hex(bytes);
	return hex.substr(0, 8) + "-" + hex.substr(8, 4) + "-" + hex.substr(12, 4) + "-" + hex.substr(16, 4) + "-" +
	       hex.substr(20, 12);
}

inline bool account_secret_equal(std::string_view left, std::string_view right) {
	return left.size() == right.size() && CRYPTO_memcmp(left.data(), right.data(), left.size()) == 0;
}

// HMAC-SHA256 under one key, with the two keyed states made once.
class KeyedSha256 {
public:
	explicit KeyedSha256(std::string_view key)
	  : inner(EVP_MD_CTX_new()), outer(EVP_MD_CTX_new()), working(EVP_MD_CTX_new()) {
		unsigned char block[64] = {};
		if (key.size() > sizeof(block)) {
			SHA256(reinterpret_cast<const unsigned char*>(key.data()), key.size(), block);
		} else {
			std::memcpy(block, key.data(), key.size());
		}
		unsigned char padded[64];
		for (size_t index = 0; index < sizeof(block); index++) {
			padded[index] = block[index] ^ 0x36;
		}
		ASSERT(EVP_DigestInit_ex(inner, EVP_sha256(), nullptr) == 1 &&
		       EVP_DigestUpdate(inner, padded, sizeof(padded)) == 1);
		for (size_t index = 0; index < sizeof(block); index++) {
			padded[index] = block[index] ^ 0x5c;
		}
		ASSERT(EVP_DigestInit_ex(outer, EVP_sha256(), nullptr) == 1 &&
		       EVP_DigestUpdate(outer, padded, sizeof(padded)) == 1);
	}
	KeyedSha256(const KeyedSha256&) = delete;
	~KeyedSha256() {
		EVP_MD_CTX_free(inner);
		EVP_MD_CTX_free(outer);
		EVP_MD_CTX_free(working);
	}

	void compute(const unsigned char* message, size_t length, unsigned char* digest) {
		unsigned char first[SHA256_DIGEST_LENGTH];
		ASSERT(EVP_MD_CTX_copy_ex(working, inner) == 1 && EVP_DigestUpdate(working, message, length) == 1 &&
		       EVP_DigestFinal_ex(working, first, nullptr) == 1);
		ASSERT(EVP_MD_CTX_copy_ex(working, outer) == 1 && EVP_DigestUpdate(working, first, sizeof(first)) == 1 &&
		       EVP_DigestFinal_ex(working, digest, nullptr) == 1);
	}

private:
	EVP_MD_CTX* inner;
	EVP_MD_CTX* outer;
	EVP_MD_CTX* working;
};

constexpr int PASSWORD_KEY_SLICE = 1000;
constexpr const char* PASSWORD_SCHEME = "pbkdf2_sha256";
constexpr int PASSWORD_ITERATIONS = 600000;

// PBKDF2's first block, which is all of a 32-byte key. The loop has its turn after every slice.
inline Future<std::string> derive_password_key(std::string password, std::string salt, int iterations) {
	KeyedSha256 keyed(password);
	unsigned char last[SHA256_DIGEST_LENGTH];
	unsigned char key[SHA256_DIGEST_LENGTH];
	std::string first = salt + std::string("\x00\x00\x00\x01", 4);
	keyed.compute(reinterpret_cast<const unsigned char*>(first.data()), first.size(), last);
	std::memcpy(key, last, sizeof(key));
	for (int done = 1; done < iterations;) {
		int end = done + PASSWORD_KEY_SLICE < iterations ? done + PASSWORD_KEY_SLICE : iterations;
		for (; done < end; done++) {
			keyed.compute(last, sizeof(last), last);
			for (size_t index = 0; index < sizeof(key); index++) {
				key[index] ^= last[index];
			}
		}
		co_await yield();
	}
	co_return std::string(reinterpret_cast<const char*>(key), sizeof(key));
}

} // namespace spatial_fabric

#endif
