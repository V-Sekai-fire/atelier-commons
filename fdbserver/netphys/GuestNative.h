/*
 * GuestNative.h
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

#ifndef FDBSERVER_NETPHYS_GUEST_NATIVE_H
#define FDBSERVER_NETPHYS_GUEST_NATIVE_H

// What the C++ that tools/guest_translator.cpp writes from a guest's ELF is made of. A translated function does what
// FlowRV::step() does for each of its instructions and counts them alike. It leaves by out: with every register in the
// machine, at an instruction it has not begun, and the interpreter goes on from there: at a call or a return, at an
// access outside the arena or a write below the guest's data, at an instruction with no translation, and where the
// slice's budget might end before the next place it can stop at.

#include "fdbserver/netphys/FlowRV.h"

#if !defined(__FMA__) || !defined(__SSE4_1__)
#error "a translated guest is compiled with -mfma -msse4.1: FlowRV fuses once, and rounds without a flag"
#endif

namespace netphys::guest_native {

inline float single_of(uint32_t p_bits) {
	float value;
	std::memcpy(&value, &p_bits, 4);
	return value;
}
inline uint32_t bits_of(float p_value) {
	uint32_t bits;
	std::memcpy(&bits, &p_value, 4);
	return bits;
}
inline double double_of(uint64_t p_bits) {
	double value;
	std::memcpy(&value, &p_bits, 8);
	return value;
}
inline uint64_t bits_of(double p_value) {
	uint64_t bits;
	std::memcpy(&bits, &p_value, 8);
	return bits;
}
// An operation's NaN is the canonical one. A translated function leaves the host's NaN in place and does this only
// where the bits can be seen.
inline float canonical(float p_value) {
	return __builtin_expect(__builtin_isnan(p_value), 0) ? single_of(FlowRV::FP_CANONICAL_NAN_32) : p_value;
}
inline double canonical(double p_value) {
	return __builtin_expect(__builtin_isnan(p_value), 0) ? double_of(FlowRV::FP_CANONICAL_NAN_64) : p_value;
}
inline double box(float p_value) {
	return double_of(FlowRV::FP_SINGLE_BOX | bits_of(p_value));
}
inline bool boxed(double p_register) {
	return (bits_of(p_register) >> 32) == 0xffffffffu;
}
inline float low_single(double p_register) {
	return single_of((uint32_t)bits_of(p_register));
}
inline float unbox(double p_register) {
	return boxed(p_register) ? low_single(p_register) : single_of(FlowRV::FP_CANONICAL_NAN_32);
}
// Keeps an operation whose result nothing reads: it may have raised a flag.
template <class T>
inline void keep(T const& p_value) {
	asm volatile("" : : "x"(p_value));
}

template <class T>
inline T load(uint8_t const* p_at) {
	T value;
	std::memcpy(&value, p_at, sizeof(T));
	return value;
}
template <class T>
inline void store(uint8_t* r_at, T p_value) {
	std::memcpy(r_at, &p_value, sizeof(T));
}

inline float lesser(FlowRV& r_machine, float p_one, float p_other) {
	return __builtin_isless(p_one, p_other) ? p_one
	       : __builtin_isgreater(p_one, p_other)
	           ? p_other
	           : r_machine.minMaxSingle(p_one, p_other, false, bits_of(p_one), bits_of(p_other));
}
inline float greater(FlowRV& r_machine, float p_one, float p_other) {
	return __builtin_isgreater(p_one, p_other) ? p_one
	       : __builtin_isless(p_one, p_other)
	           ? p_other
	           : r_machine.minMaxSingle(p_one, p_other, true, bits_of(p_one), bits_of(p_other));
}
inline double lesser(FlowRV& r_machine, double p_one, double p_other) {
	return __builtin_isless(p_one, p_other)      ? p_one
	       : __builtin_isgreater(p_one, p_other) ? p_other
	                                             : r_machine.minMaxDouble(p_one, p_other, false);
}
inline double greater(FlowRV& r_machine, double p_one, double p_other) {
	return __builtin_isgreater(p_one, p_other) ? p_one
	       : __builtin_isless(p_one, p_other)  ? p_other
	                                           : r_machine.minMaxDouble(p_one, p_other, true);
}
// FlowRV::convertFloatToInt() for the values C's cast covers when it rounds towards zero.
inline uint64_t to_integer(FlowRV& r_machine, double p_value, uint32_t p_rounding, bool p_unsigned, bool p_wide) {
	if (p_rounding == 1 && !p_unsigned && __builtin_isless(__builtin_fabs(p_value), p_wide ? 0x1p62 : 0x1p31)) {
		return (uint64_t)(int64_t)__builtin_trunc(p_value);
	}
	return (uint64_t)r_machine.convertFloatToInt(p_value, p_rounding, p_unsigned, p_wide);
}

inline uint64_t high_signed(uint64_t a, uint64_t b) {
	return (uint64_t)(((__int128)(int64_t)a * (__int128)(int64_t)b) >> 64);
}
inline uint64_t high_mixed(uint64_t a, uint64_t b) {
	return (uint64_t)(((__int128)(int64_t)a * (__int128)b) >> 64);
}
inline uint64_t high_unsigned(uint64_t a, uint64_t b) {
	return (uint64_t)(((unsigned __int128)a * (unsigned __int128)b) >> 64);
}
inline uint64_t divide(uint64_t a, uint64_t b) {
	return b == 0 ? ~0ull : b == ~0ull ? 0 - a : (uint64_t)((int64_t)a / (int64_t)b);
}
inline uint64_t remain(uint64_t a, uint64_t b) {
	return b == 0 ? a : b == ~0ull ? 0 : (uint64_t)((int64_t)a % (int64_t)b);
}
inline uint64_t divide_unsigned(uint64_t a, uint64_t b) {
	return b == 0 ? ~0ull : a / b;
}
inline uint64_t remain_unsigned(uint64_t a, uint64_t b) {
	return b == 0 ? a : a % b;
}
inline uint64_t word(uint32_t p_value) {
	return (uint64_t)(int64_t)(int32_t)p_value;
}
inline uint64_t divide_word(uint32_t a, uint32_t b) {
	return b == 0 ? ~0ull : word(b == ~0u ? 0 - a : (uint32_t)((int32_t)a / (int32_t)b));
}
inline uint64_t remain_word(uint32_t a, uint32_t b) {
	return b == 0 ? word(a) : b == ~0u ? 0 : word((uint32_t)((int32_t)a % (int32_t)b));
}
inline uint64_t divide_word_unsigned(uint32_t a, uint32_t b) {
	return b == 0 ? ~0ull : word(a / b);
}
inline uint64_t remain_word_unsigned(uint32_t a, uint32_t b) {
	return b == 0 ? word(a) : word(a % b);
}

} // namespace netphys::guest_native

#endif
