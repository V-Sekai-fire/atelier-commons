/*
 * tick_lanes_main.c
 *
 * This source file is part of the FoundationDB open source project
 *
 * Copyright 2013-2026 Apple Inc. and the FoundationDB project authors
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
 * Runs the work-item-loop prints of the tick's AOI kernels (TickLanes.lean) and prints "<kernel> <buffer>
 * <fnv1a>", one line per buffer in the order tick_lanes_gold.txt lists them, then one planted-defect line
 * ("zorder_ghost_mutated code <fnv1a>") whose hash must differ from the gold's zorder_ghost/code. Builds
 * natively, and freestanding for rv64imac (no libc). Seeds match TickLanes.inputs through MicroCKernel.generate.
 */
#include <stdint.h>

#include "common.h"
#include "tick_lanes_gen.c"

#ifdef FREESTANDING
static long systemCall(long number, long a, long b, long c) {
	register long a7 __asm__("a7") = number;
	register long a0 __asm__("a0") = a;
	register long a1 __asm__("a1") = b;
	register long a2 __asm__("a2") = c;
	__asm__ volatile("ecall" : "+r"(a0) : "r"(a1), "r"(a2), "r"(a7) : "memory");
	return a0;
}
static void writeText(const char* text, long length) {
	systemCall(64, 1, (long)text, length);
}
#else
#include <unistd.h>
static void writeText(const char* text, long length) {
	(void)!write(1, text, (size_t)length);
}
#endif

static void printLine(const char* kernel, const char* buffer, uint64_t hash) {
	char line[128];
	long length = 0;
	for (const char* cursor = kernel; *cursor; cursor++) {
		line[length++] = *cursor;
	}
	line[length++] = ' ';
	for (const char* cursor = buffer; *cursor; cursor++) {
		line[length++] = *cursor;
	}
	line[length++] = ' ';
	for (int shift = 60; shift >= 0; shift -= 4) {
		line[length++] = "0123456789abcdef"[(hash >> shift) & 0xf];
	}
	line[length++] = '\n';
	writeText(line, length);
}

static void fill(uint32_t* words, uint32_t count, int key) {
	for (uint32_t index = 0; index < count; index++) {
		words[index] = key < 0 ? 0u : generateWord((uint32_t)key, index);
	}
}

/* aoi_node_scan: each group one leaf LBVH node (a viewer), each lane one FRNN pair. */
static uint32_t viewx[4], viewy[4], peerx[256], peery[256], peerdue[256], ao_out[256];
/* Z-order feeders */
static uint32_t rowx[256], rowy[256], zg_code[256];
static uint32_t slotx[256], sloty[256], alive[256], keyb[256];
static uint32_t perm[256], payload[256], rg_out[256];
/* within-node stream compaction */
static uint32_t input[256], sc_output[1];
/* planted printer defect */
static uint32_t codeMut[256];

static int runAll(void) {
	/* aoi_node_scan -- the FRNN awareness pairs, partitioned across LBVH nodes (groups) */
	fill(viewx, 4, 20);
	fill(viewy, 4, 21);
	fill(peerx, 256, 22);
	fill(peery, 256, 23);
	fill(peerdue, 256, 24);
	fill(ao_out, 256, -1);
	aoi_node_scan_run(viewx, viewy, peerx, peery, peerdue, ao_out);
	printLine("aoi_node_scan", "viewx", fnv1a(viewx, 4));
	printLine("aoi_node_scan", "viewy", fnv1a(viewy, 4));
	printLine("aoi_node_scan", "peerx", fnv1a(peerx, 256));
	printLine("aoi_node_scan", "peery", fnv1a(peery, 256));
	printLine("aoi_node_scan", "peerdue", fnv1a(peerdue, 256));
	printLine("aoi_node_scan", "out", fnv1a(ao_out, 256));

	/* zorder_ghost */
	fill(rowx, 256, 10);
	fill(rowy, 256, 11);
	fill(zg_code, 256, -1);
	zorder_ghost_run(rowx, rowy, zg_code);
	printLine("zorder_ghost", "rowx", fnv1a(rowx, 256));
	printLine("zorder_ghost", "rowy", fnv1a(rowy, 256));
	printLine("zorder_ghost", "code", fnv1a(zg_code, 256));

	/* zorder_key */
	fill(slotx, 256, 12);
	fill(sloty, 256, 13);
	fill(alive, 256, 14);
	fill(keyb, 256, -1);
	zorder_key_run(slotx, sloty, alive, keyb);
	printLine("zorder_key", "slotx", fnv1a(slotx, 256));
	printLine("zorder_key", "sloty", fnv1a(sloty, 256));
	printLine("zorder_key", "alive", fnv1a(alive, 256));
	printLine("zorder_key", "key", fnv1a(keyb, 256));

	/* radix_gather */
	fill(perm, 256, 15);
	fill(payload, 256, 16);
	fill(rg_out, 256, -1);
	radix_gather_run(perm, payload, rg_out);
	printLine("radix_gather", "perm", fnv1a(perm, 256));
	printLine("radix_gather", "payload", fnv1a(payload, 256));
	printLine("radix_gather", "out", fnv1a(rg_out, 256));

	/* stream_compaction -- the within-node keep-list prefix sum */
	fill(input, 256, 17);
	fill(sc_output, 1, -1);
	stream_compaction_run(input, sc_output);
	printLine("stream_compaction", "input", fnv1a(input, 256));
	printLine("stream_compaction", "output", fnv1a(sc_output, 1));

	/* the planted defect: | printed as & in zorder_ghost; its code hash must differ from the gold's. */
	fill(rowx, 256, 10);
	fill(rowy, 256, 11);
	fill(codeMut, 256, -1);
	zorder_ghost_mutated_run(rowx, rowy, codeMut);
	printLine("zorder_ghost_mutated", "code", fnv1a(codeMut, 256));
	return 0;
}

#ifdef FREESTANDING
void _start(void) {
	systemCall(93, runAll(), 0, 0);
	for (;;) {
	}
}
#else
int main(void) {
	return runAll();
}
#endif
