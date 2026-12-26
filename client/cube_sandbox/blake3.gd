# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends RefCounted
## BLAKE3 of at most 1,024 bytes, which is one chunk: the engine has no BLAKE3, and what the client hashes is short.
## tests/cube_sandbox/build_test.gd holds it to the reference answers in contrib/blake3/test/test_vectors.json.

const BYTES_MOST := 1024
const BLOCK_BYTES := 64
const MASK := 0xffffffff
const CHUNK_START := 1
const CHUNK_END := 2
const ROOT := 8
const INITIAL: Array[int] = [0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a, 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19]
const PERMUTATION: Array[int] = [2, 6, 3, 10, 7, 0, 4, 13, 1, 11, 12, 5, 9, 14, 15, 8]
## The four words of each mix: the columns, then the diagonals.
const MIXES: Array[Array] = [[0, 4, 8, 12], [1, 5, 9, 13], [2, 6, 10, 14], [3, 7, 11, 15],
		[0, 5, 10, 15], [1, 6, 11, 12], [2, 7, 8, 13], [3, 4, 9, 14]]


## The digest as 64 hex digits, or "" when there are more bytes than this takes.
static func hex(p_bytes: PackedByteArray) -> String:
	if p_bytes.size() > BYTES_MOST:
		return ""
	var chain := INITIAL.duplicate()
	var blocks := maxi(1, ceili(p_bytes.size() / float(BLOCK_BYTES)))
	for index in blocks:
		var block := p_bytes.slice(index * BLOCK_BYTES, (index + 1) * BLOCK_BYTES)
		var length := block.size()
		block.resize(BLOCK_BYTES) # with zeros
		var flags := (CHUNK_START if index == 0 else 0) | (CHUNK_END | ROOT if index == blocks - 1 else 0)
		chain = _compress(chain, block, length, flags)
	var digest := PackedByteArray()
	digest.resize(32)
	for index in 8:
		digest.encode_u32(4 * index, chain[index])
	return digest.hex_encode()


static func _compress(p_chain: Array[int], p_block: PackedByteArray, p_length: int, p_flags: int) -> Array[int]:
	var words: Array[int] = []
	for index in 16:
		words.append(p_block.decode_u32(4 * index))
	var state: Array[int] = p_chain + INITIAL.slice(0, 4) + ([0, 0, p_length, p_flags] as Array[int])
	for turn in 7:
		for index in 8:
			var mix: Array = MIXES[index]
			_mix(state, mix[0], mix[1], mix[2], mix[3], words[2 * index], words[2 * index + 1])
		var permuted: Array[int] = []
		for index in PERMUTATION:
			permuted.append(words[index])
		words = permuted
	var chain: Array[int] = []
	for index in 8:
		chain.append(state[index] ^ state[index + 8])
	return chain


static func _mix(r_state: Array[int], a: int, b: int, c: int, d: int, p_first: int, p_second: int) -> void:
	for half: Array in [[p_first, 16, 12], [p_second, 8, 7]]:
		r_state[a] = (r_state[a] + r_state[b] + int(half[0])) & MASK
		r_state[d] = _turned(r_state[d] ^ r_state[a], half[1])
		r_state[c] = (r_state[c] + r_state[d]) & MASK
		r_state[b] = _turned(r_state[b] ^ r_state[c], half[2])


static func _turned(p_word: int, p_count: int) -> int:
	return ((p_word >> p_count) | (p_word << (32 - p_count))) & MASK
