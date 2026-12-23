/*
 * signed_fabric.h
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

// The signed form of a spatial fabric, a `.msf` file, as the Sneeze engine reads and writes it
// (MetaversalCorp/Sneeze at d54bba67, src/context/msf/MsfFile.cpp and Chain.cpp, Apache-2.0):
//
//   - RFC 7515 JWS compact serialization: base64url(header) . base64url(payload) . base64url(signature);
//   - header {"alg", "typ":"JWS", "x5c":[leaf, issuer, ...]}, each certificate standard-base64 DER;
//   - payload {"data": "<the fabric JSON, as one string>"};
//   - the signature is over the first two segments and their dot, checked with the leaf's public key;
//   - a file whose first character past a byte order mark and white space is { or [ is plain JSON, unsigned.
//
// Two departures from the engine, both on purpose. The certificate chain is checked against the roots the
// caller names and no others: the engine also trusts the operating system's store, which is somebody
// else's list. And the time the chain is judged at is an argument, so a check gives one answer under
// simulation and in a gate run next year.
#ifndef FDBSERVER_SPATIAL_FABRIC_SIGNED_FABRIC_H
#define FDBSERVER_SPATIAL_FABRIC_SIGNED_FABRIC_H

#include "fdbserver/spatial_fabric/byte_text.h"
#include "fdbserver/spatial_fabric/canonical_json.h"

#include "rapidjson/document.h"

#include <openssl/bio.h>
#include <openssl/bn.h>
#include <openssl/ec.h>
#include <openssl/ecdsa.h>
#include <openssl/evp.h>
#include <openssl/pem.h>
#include <openssl/sha.h>
#include <openssl/x509.h>
#include <openssl/x509_vfy.h>

#include <cstdint>
#include <memory>
#include <string>
#include <string_view>
#include <vector>

namespace spatial_fabric {

// The bytes of a text as the cryptography library takes them.
inline const unsigned char* unsigned_bytes(std::string_view text) {
	return reinterpret_cast<const unsigned char*>(text.data());
}

struct SignedFabric {
	bool is_signed = false;
	std::string algorithm;
	std::vector<std::string> certificates; // DER, the leaf first
	std::string signing_input; // the first two segments and their dot
	std::string signature; // as carried: raw r||s for the ES algorithms
	std::string payload; // the fabric JSON text
	std::string fingerprint; // lowercase hex SHA-256 of the leaf's SubjectPublicKeyInfo
	std::string organization;
	std::string organization_hash;
};

enum class ChainVerdict { trusted, expired, untrusted };
enum class TrustLevel { none, untrusted, unverified, expired, verified };

struct OpenSslFree {
	void operator()(X509* pointer) const { X509_free(pointer); }
	void operator()(EVP_PKEY* pointer) const { EVP_PKEY_free(pointer); }
	void operator()(EVP_MD_CTX* pointer) const { EVP_MD_CTX_free(pointer); }
	void operator()(BIO* pointer) const { BIO_free(pointer); }
	void operator()(X509_STORE* pointer) const { X509_STORE_free(pointer); }
	void operator()(X509_STORE_CTX* pointer) const { X509_STORE_CTX_free(pointer); }
	void operator()(ECDSA_SIG* pointer) const { ECDSA_SIG_free(pointer); }
	void operator()(STACK_OF(X509) * pointer) const { sk_X509_free(pointer); }
};

inline std::string sha256_hex(std::string_view bytes) {
	unsigned char digest[SHA256_DIGEST_LENGTH];
	SHA256(reinterpret_cast<const unsigned char*>(bytes.data()), bytes.size(), digest);
	return encode_hex(std::string_view(reinterpret_cast<const char*>(digest), sizeof(digest)));
}

inline std::unique_ptr<X509, OpenSslFree> decode_certificate(const std::string& der) {
	const unsigned char* cursor = unsigned_bytes(der);
	X509* certificate = d2i_X509(nullptr, &cursor, static_cast<long>(der.size()));
	// Bytes after the certificate would make two files with one fingerprint.
	if (certificate != nullptr && cursor != reinterpret_cast<const unsigned char*>(der.data()) + der.size()) {
		X509_free(certificate);
		certificate = nullptr;
	}
	return std::unique_ptr<X509, OpenSslFree>(certificate);
}

inline std::string read_bio(BIO* bio) {
	char* data = nullptr;
	long length = BIO_get_mem_data(bio, &data);
	return length > 0 ? std::string(data, static_cast<size_t>(length)) : std::string();
}

inline bool describe_leaf(const std::string& der, SignedFabric& fabric) {
	std::unique_ptr<X509, OpenSslFree> leaf = decode_certificate(der);
	if (!leaf) {
		return false;
	}
	unsigned char* key_der = nullptr;
	int key_length = i2d_X509_PUBKEY(X509_get_X509_PUBKEY(leaf.get()), &key_der);
	if (key_length <= 0) {
		return false;
	}
	fabric.fingerprint =
	    sha256_hex(std::string_view(reinterpret_cast<const char*>(key_der), static_cast<size_t>(key_length)));
	OPENSSL_free(key_der);

	X509_NAME* subject = X509_get_subject_name(leaf.get());
	int position = X509_NAME_get_index_by_NID(subject, NID_organizationName, -1);
	if (position >= 0) {
		unsigned char* text = nullptr;
		int length = ASN1_STRING_to_UTF8(&text, X509_NAME_ENTRY_get_data(X509_NAME_get_entry(subject, position)));
		if (length >= 0) {
			fabric.organization = std::string(reinterpret_cast<const char*>(text), static_cast<size_t>(length));
			OPENSSL_free(text);
		}
	}
	std::unique_ptr<BIO, OpenSslFree> line(BIO_new(BIO_s_mem()));
	X509_NAME_print_ex(line.get(), subject, 0, XN_FLAG_ONELINE & ~ASN1_STRFLGS_ESC_MSB);
	std::string subject_line = read_bio(line.get());
	fabric.organization_hash = subject_line.empty() ? std::string() : sha256_hex(subject_line);
	return true;
}

// `url` is where the file came from: an unsigned file has no key to be known by, so the engine names it
// by the hash of its address and content.
inline bool parse_signed_fabric(std::string_view input,
                                std::string_view url,
                                SignedFabric& fabric,
                                std::string& error) {
	fabric = SignedFabric();
	size_t start = 0;
	if (input.size() >= 3 && static_cast<uint8_t>(input[0]) == 0xEF && static_cast<uint8_t>(input[1]) == 0xBB &&
	    static_cast<uint8_t>(input[2]) == 0xBF) {
		start = 3;
	}
	size_t first = input.find_first_not_of(" \t\r\n", start);
	if (first == std::string_view::npos) {
		error = "empty file";
		return false;
	}
	if (input[first] == '{' || input[first] == '[') {
		rapidjson::Document document;
		document.Parse<JAVASCRIPT_PARSE>(input.data() + start, input.size() - start);
		if (document.HasParseError()) {
			error = "unsigned file is not JSON";
			return false;
		}
		fabric.payload = std::string(input.substr(start));
		std::string named(url);
		named.append(input);
		fabric.fingerprint = sha256_hex(named);
		fabric.organization_hash = url.empty() ? std::string() : sha256_hex(url);
		return true;
	}

	size_t last = input.find_last_not_of(" \t\r\n");
	std::string_view compact = input.substr(first, last - first + 1);
	size_t first_dot = compact.find('.');
	size_t second_dot = first_dot == std::string_view::npos ? first_dot : compact.find('.', first_dot + 1);
	if (second_dot == std::string_view::npos || compact.find('.', second_dot + 1) != std::string_view::npos) {
		error = "not three dot-separated segments";
		return false;
	}
	std::string header_text;
	std::string payload_text;
	if (!decode_base64(compact.substr(0, first_dot), true, header_text) ||
	    !decode_base64(compact.substr(first_dot + 1, second_dot - first_dot - 1), true, payload_text) ||
	    !decode_base64(compact.substr(second_dot + 1), true, fabric.signature)) {
		error = "a segment is not base64url";
		return false;
	}
	rapidjson::Document header;
	header.Parse<JAVASCRIPT_PARSE>(header_text.data(), header_text.size());
	if (header.HasParseError() || !header.IsObject() || !header.HasMember("alg") || !header["alg"].IsString()) {
		error = "header is not a JSON object naming an algorithm";
		return false;
	}
	fabric.algorithm = std::string(header["alg"].GetString(), header["alg"].GetStringLength());
	if (header.HasMember("x5c")) {
		const rapidjson::Value& chain = header["x5c"];
		if (!chain.IsArray()) {
			error = "x5c is not an array";
			return false;
		}
		for (rapidjson::SizeType index = 0; index < chain.Size(); index++) {
			std::string der;
			if (!chain[index].IsString() ||
			    !decode_base64(
			        std::string_view(chain[index].GetString(), chain[index].GetStringLength()), false, der)) {
				error = "an x5c entry is not base64";
				return false;
			}
			fabric.certificates.push_back(std::move(der));
		}
	}
	if (!fabric.certificates.empty() && !describe_leaf(fabric.certificates[0], fabric)) {
		error = "the leaf certificate does not decode";
		return false;
	}
	rapidjson::Document payload;
	payload.Parse<JAVASCRIPT_PARSE>(payload_text.data(), payload_text.size());
	if (payload.HasParseError() || !payload.IsObject() || !payload.HasMember("data") || !payload["data"].IsString()) {
		error = "payload has no data string";
		return false;
	}
	fabric.payload = std::string(payload["data"].GetString(), payload["data"].GetStringLength());
	fabric.signing_input = std::string(compact.substr(0, second_dot));
	fabric.is_signed = true;
	return true;
}

struct SignatureAlgorithm {
	bool elliptic = false;
	const EVP_MD* digest = nullptr;
	size_t coordinate_bytes = 0; // elliptic only: the width of r and of s
};

// The algorithm fixes the key type and, for a curve, the curve's size: a header cannot talk a verifier
// into reading one kind of key as another.
inline bool find_signature_algorithm(const std::string& name, SignatureAlgorithm& algorithm) {
	if (name.size() != 5 || (name.compare(0, 2, "RS") != 0 && name.compare(0, 2, "ES") != 0)) {
		return false;
	}
	algorithm.elliptic = name[0] == 'E';
	std::string bits = name.substr(2);
	if (bits == "256") {
		algorithm.digest = EVP_sha256();
		algorithm.coordinate_bytes = 32;
	} else if (bits == "384") {
		algorithm.digest = EVP_sha384();
		algorithm.coordinate_bytes = 48;
	} else if (bits == "512") {
		algorithm.digest = EVP_sha512();
		algorithm.coordinate_bytes = 66;
	} else {
		return false;
	}
	return true;
}

inline bool key_matches_algorithm(EVP_PKEY* key, const SignatureAlgorithm& algorithm) {
	if (!algorithm.elliptic) {
		return EVP_PKEY_base_id(key) == EVP_PKEY_RSA;
	}
	return EVP_PKEY_base_id(key) == EVP_PKEY_EC &&
	       static_cast<size_t>((EVP_PKEY_bits(key) + 7) / 8) == algorithm.coordinate_bytes;
}

inline bool verify_fabric_signature(const SignedFabric& fabric, std::string& error) {
	if (!fabric.is_signed || fabric.certificates.empty()) {
		error = "no certificates in the header";
		return false;
	}
	SignatureAlgorithm algorithm;
	if (!find_signature_algorithm(fabric.algorithm, algorithm)) {
		error = "unsupported algorithm: " + fabric.algorithm;
		return false;
	}
	std::unique_ptr<X509, OpenSslFree> leaf = decode_certificate(fabric.certificates[0]);
	if (!leaf) {
		error = "the leaf certificate does not decode";
		return false;
	}
	std::unique_ptr<EVP_PKEY, OpenSslFree> key(X509_get_pubkey(leaf.get()));
	if (!key || !key_matches_algorithm(key.get(), algorithm)) {
		error = "the leaf's key is not of the algorithm's kind";
		return false;
	}
	std::string signature = fabric.signature;
	if (algorithm.elliptic) {
		if (signature.size() != 2 * algorithm.coordinate_bytes) {
			error = "signature is not two coordinates wide";
			return false;
		}
		std::unique_ptr<ECDSA_SIG, OpenSslFree> pair(ECDSA_SIG_new());
		const unsigned char* raw = unsigned_bytes(signature);
		BIGNUM* first = BN_bin2bn(raw, static_cast<int>(algorithm.coordinate_bytes), nullptr);
		BIGNUM* second =
		    BN_bin2bn(raw + algorithm.coordinate_bytes, static_cast<int>(algorithm.coordinate_bytes), nullptr);
		if (!pair || first == nullptr || second == nullptr || ECDSA_SIG_set0(pair.get(), first, second) != 1) {
			BN_free(first);
			BN_free(second);
			error = "signature does not convert";
			return false;
		}
		unsigned char* der = nullptr;
		int length = i2d_ECDSA_SIG(pair.get(), &der);
		if (length <= 0) {
			error = "signature does not convert";
			return false;
		}
		signature.assign(reinterpret_cast<const char*>(der), static_cast<size_t>(length));
		OPENSSL_free(der);
	}
	std::unique_ptr<EVP_MD_CTX, OpenSslFree> context(EVP_MD_CTX_new());
	if (!context || EVP_DigestVerifyInit(context.get(), nullptr, algorithm.digest, nullptr, key.get()) != 1 ||
	    EVP_DigestVerify(context.get(),
	                     reinterpret_cast<const unsigned char*>(signature.data()),
	                     signature.size(),
	                     reinterpret_cast<const unsigned char*>(fabric.signing_input.data()),
	                     fabric.signing_input.size()) != 1) {
		error = "signature does not match";
		return false;
	}
	return true;
}

inline std::vector<std::unique_ptr<X509, OpenSslFree>> read_certificates(std::string_view pem) {
	std::vector<std::unique_ptr<X509, OpenSslFree>> certificates;
	std::unique_ptr<BIO, OpenSslFree> source(BIO_new_mem_buf(pem.data(), static_cast<int>(pem.size())));
	while (true) {
		X509* certificate = PEM_read_bio_X509(source.get(), nullptr, nullptr, nullptr);
		if (certificate == nullptr) {
			break;
		}
		certificates.emplace_back(certificate);
	}
	return certificates;
}

// `trusted_roots` are PEM texts, each holding one certificate or several. `unix_time` is when to judge.
inline ChainVerdict verify_fabric_chain(const SignedFabric& fabric,
                                        const std::vector<std::string>& trusted_roots,
                                        int64_t unix_time,
                                        std::string& error) {
	if (!fabric.is_signed || fabric.certificates.empty()) {
		error = "no certificates in the header";
		return ChainVerdict::untrusted;
	}
	std::vector<std::unique_ptr<X509, OpenSslFree>> chain;
	for (const std::string& der : fabric.certificates) {
		std::unique_ptr<X509, OpenSslFree> certificate = decode_certificate(der);
		if (!certificate) {
			error = "a certificate does not decode";
			return ChainVerdict::untrusted;
		}
		chain.push_back(std::move(certificate));
	}
	std::unique_ptr<X509_STORE, OpenSslFree> store(X509_STORE_new());
	std::vector<std::unique_ptr<X509, OpenSslFree>> roots;
	for (const std::string& pem : trusted_roots) {
		for (std::unique_ptr<X509, OpenSslFree>& root : read_certificates(pem)) {
			X509_STORE_add_cert(store.get(), root.get());
			roots.push_back(std::move(root));
		}
	}
	std::unique_ptr<STACK_OF(X509), OpenSslFree> intermediates(sk_X509_new_null());
	for (size_t index = 1; index < chain.size(); index++) {
		sk_X509_push(intermediates.get(), chain[index].get());
	}
	std::unique_ptr<X509_STORE_CTX, OpenSslFree> context(X509_STORE_CTX_new());
	if (!store || !context ||
	    X509_STORE_CTX_init(context.get(), store.get(), chain[0].get(), intermediates.get()) != 1) {
		error = "chain check could not start";
		return ChainVerdict::untrusted;
	}
	X509_VERIFY_PARAM_set_time(X509_STORE_CTX_get0_param(context.get()), static_cast<time_t>(unix_time));
	if (X509_verify_cert(context.get()) == 1) {
		return ChainVerdict::trusted;
	}
	int code = X509_STORE_CTX_get_error(context.get());
	error = X509_verify_cert_error_string(code);
	return code == X509_V_ERR_CERT_HAS_EXPIRED ? ChainVerdict::expired : ChainVerdict::untrusted;
}

inline TrustLevel fabric_trust_level(const SignedFabric& fabric,
                                     const std::vector<std::string>& trusted_roots,
                                     int64_t unix_time,
                                     std::string& error) {
	if (!fabric.is_signed) {
		return TrustLevel::none;
	}
	if (!verify_fabric_signature(fabric, error)) {
		return TrustLevel::untrusted;
	}
	switch (verify_fabric_chain(fabric, trusted_roots, unix_time, error)) {
	case ChainVerdict::trusted:
		return TrustLevel::verified;
	case ChainVerdict::expired:
		return TrustLevel::expired;
	default:
		return TrustLevel::unverified;
	}
}

// Signs `payload` (the fabric JSON text) with `private_key_pem`. `certificates_pem` holds the leaf first.
// Returns the compact serialization, or nothing with `error` set.
inline std::string sign_fabric(std::string_view payload,
                               std::string_view private_key_pem,
                               std::string_view certificates_pem,
                               const std::string& algorithm_name,
                               std::string& error) {
	SignatureAlgorithm algorithm;
	if (!find_signature_algorithm(algorithm_name, algorithm)) {
		error = "unsupported algorithm: " + algorithm_name;
		return std::string();
	}
	std::unique_ptr<BIO, OpenSslFree> key_source(
	    BIO_new_mem_buf(private_key_pem.data(), static_cast<int>(private_key_pem.size())));
	std::unique_ptr<EVP_PKEY, OpenSslFree> key(PEM_read_bio_PrivateKey(key_source.get(), nullptr, nullptr, nullptr));
	if (!key || !key_matches_algorithm(key.get(), algorithm)) {
		error = "the private key is not of the algorithm's kind";
		return std::string();
	}
	std::vector<std::unique_ptr<X509, OpenSslFree>> certificates = read_certificates(certificates_pem);
	if (certificates.empty()) {
		error = "no certificate to sign under";
		return std::string();
	}
	std::string header = "{\"alg\":\"" + algorithm_name + "\",\"typ\":\"JWS\",\"x5c\":[";
	for (size_t index = 0; index < certificates.size(); index++) {
		unsigned char* der = nullptr;
		int length = i2d_X509(certificates[index].get(), &der);
		if (length <= 0) {
			error = "a certificate does not encode";
			return std::string();
		}
		header += index == 0 ? "\"" : ",\"";
		header += encode_base64(
		    std::string_view(reinterpret_cast<const char*>(der), static_cast<size_t>(length)), false, true);
		header += "\"";
		OPENSSL_free(der);
	}
	header += "]}";
	std::string body = "{\"data\":";
	append_json_string(body, payload);
	body += "}";
	std::string signing_input = encode_base64(header, true, false) + "." + encode_base64(body, true, false);

	std::unique_ptr<EVP_MD_CTX, OpenSslFree> context(EVP_MD_CTX_new());
	size_t length = 0;
	const unsigned char* input = unsigned_bytes(signing_input);
	if (!context || EVP_DigestSignInit(context.get(), nullptr, algorithm.digest, nullptr, key.get()) != 1 ||
	    EVP_DigestSign(context.get(), nullptr, &length, input, signing_input.size()) != 1) {
		error = "signing could not start";
		return std::string();
	}
	std::string signature(length, '\0');
	if (EVP_DigestSign(
	        context.get(), reinterpret_cast<unsigned char*>(signature.data()), &length, input, signing_input.size()) !=
	    1) {
		error = "signing failed";
		return std::string();
	}
	signature.resize(length);
	if (algorithm.elliptic) {
		const unsigned char* cursor = unsigned_bytes(signature);
		std::unique_ptr<ECDSA_SIG, OpenSslFree> pair(
		    d2i_ECDSA_SIG(nullptr, &cursor, static_cast<long>(signature.size())));
		std::string raw(2 * algorithm.coordinate_bytes, '\0');
		if (!pair ||
		    BN_bn2binpad(ECDSA_SIG_get0_r(pair.get()),
		                 reinterpret_cast<unsigned char*>(raw.data()),
		                 static_cast<int>(algorithm.coordinate_bytes)) < 0 ||
		    BN_bn2binpad(ECDSA_SIG_get0_s(pair.get()),
		                 reinterpret_cast<unsigned char*>(raw.data()) + algorithm.coordinate_bytes,
		                 static_cast<int>(algorithm.coordinate_bytes)) < 0) {
			error = "signature does not convert";
			return std::string();
		}
		signature = raw;
	}
	return signing_input + "." + encode_base64(signature, true, false);
}

// A module's pin is "<sha256|sha384|sha512>-<digest>". The stock tools write the digest in hex; standard
// base64 is accepted too, since it names the same digest.
inline bool module_matches_pin(std::string_view pin, std::string_view bytes) {
	size_t dash = pin.find('-');
	if (dash == std::string_view::npos) {
		return false;
	}
	std::string_view name = pin.substr(0, dash);
	const EVP_MD* digest = name == "sha256"   ? EVP_sha256()
	                       : name == "sha384" ? EVP_sha384()
	                       : name == "sha512" ? EVP_sha512()
	                                          : nullptr;
	if (digest == nullptr) {
		return false;
	}
	unsigned char computed[EVP_MAX_MD_SIZE];
	unsigned int length = 0;
	if (EVP_Digest(bytes.data(), bytes.size(), computed, &length, digest, nullptr) != 1) {
		return false;
	}
	std::string_view raw(reinterpret_cast<const char*>(computed), length);
	std::string_view stated = pin.substr(dash + 1);
	return to_lowercase(stated) == encode_hex(raw) || stated == encode_base64(raw, false, true);
}

} // namespace spatial_fabric

#endif
