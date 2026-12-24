// SPDX-License-Identifier: MIT OR GPL-2.0-only
/*
 * long_haul_departure.bpf.c -- the latency matrix of long_haul.sh as one traffic-control program.
 *
 * It runs at the egress of each of the router's links. For a packet from site S to site D it looks up the
 * directed pair (S, D) in one map and sets the packet's earliest departure time; the fq queue under it holds
 * the packet until then. The delay of a pair is a constant plus, when the pair has a series, the sample of
 * that series for the present time, on a straight line between two samples: a recorded or generated delay
 * trace is replayed against the clock, so two packets sent close together get nearly the same delay, as on a
 * real path. A pair is one path, so a packet never leaves before the one sent ahead of it.
 * Loss is a two-state Gilbert-Elliott chain for each pair. A rate, when set, spaces a pair's packets.
 *
 * Every figure is in the map, so the matrix changes while a session runs (long_haul.sh set). The state of a
 * pair is written without a lock: two processors that forward the same pair at once may each count a packet
 * the other does not see, which moves a counter and never a delay.
 *
 * The program calls a helper that the kernel gives only to code under a licence compatible with the GPL, so
 * it declares both; the file is under either, at the reader's choice. It includes no header but the kernel's
 * own interface headers.
 */
#include <linux/bpf.h>
#include <linux/pkt_cls.h>

#define SECTION(name) __attribute__((section(name), used))
#define ALWAYS_INLINE inline __attribute__((always_inline))

static void* (*bpf_map_lookup_elem)(void* map, const void* key) = (void*)BPF_FUNC_map_lookup_elem;
static __u64 (*bpf_ktime_get_ns)(void) = (void*)BPF_FUNC_ktime_get_ns;
static __u32 (*bpf_get_prandom_u32)(void) = (void*)BPF_FUNC_get_prandom_u32;
static long (*bpf_skb_load_bytes)(const void* skb, __u32 offset, void* to, __u32 length) = (void*)
    BPF_FUNC_skb_load_bytes;
static long (*bpf_skb_set_tstamp)(struct __sk_buff* skb,
                                  __u64 tstamp,
                                  __u32 tstamp_type) = (void*)BPF_FUNC_skb_set_tstamp;

#define LONG_HAUL_SITES 8 /* a site's number is the third byte of its address, 1 to 7 */
#define LONG_HAUL_SERIES_SAMPLES 524288 /* long_haul.sh holds the same number */

/* Every field is 64 bits wide, so long_haul.sh writes a pair as fifteen little-endian words. */
struct long_haul_pair {
	__u64 enabled;
	__u64 delay_nanoseconds;
	__u64 series_offset; /* first sample of this pair's series in long_haul_series */
	__u64 series_length; /* 0: no series */
	__u64 slot_nanoseconds; /* how long one sample of the series lasts */
	__u64 to_bad; /* chance, of 2^32, that a good state turns bad at a packet */
	__u64 to_good; /* chance, of 2^32, that a bad state turns good at a packet */
	__u64 loss_in_bad; /* chance, of 2^32, that a packet is dropped in the bad state */
	__u64 loss_in_good;
	__u64 rate_bits_per_second; /* 0: no rate */
	__u64 state_bad;
	__u64 next_free_nanoseconds;
	__u64 packets;
	__u64 dropped;
	__u64 last_departure_nanoseconds;
};

struct {
	int (*type)[BPF_MAP_TYPE_ARRAY];
	int (*max_entries)[LONG_HAUL_SITES * LONG_HAUL_SITES];
	__u32* key;
	struct long_haul_pair* value;
} long_haul_pairs SECTION(".maps");

struct {
	int (*type)[BPF_MAP_TYPE_ARRAY];
	int (*max_entries)[LONG_HAUL_SERIES_SAMPLES];
	__u32* key;
	__u32* value; /* microseconds added to the pair's delay during this slot */
} long_haul_series SECTION(".maps");

/* The network prefix of the sites, in the order the bytes are on the wire; long_haul.sh uses the same two. */
#define LONG_HAUL_PREFIX_FIRST 10
#define LONG_HAUL_PREFIX_SECOND 203
#define ETHERNET_HEADER_BYTES 14
#define ETHERNET_PROTOCOL_IPV4_NETWORK_ORDER 0x0008
#define IPV4_SOURCE_OFFSET 12

SECTION("tc")
int long_haul_departure(struct __sk_buff* skb) {
	__u8 addresses[8];
	__u32 key;
	__u32 sample_key;
	__u32 next_key;
	__u64 slot;
	__u64 departure;
	__u64 first;
	__u64 second;
	__u64 part;
	__u32* next;
	__u64 now;
	__u64 delay;
	__u64 start;
	struct long_haul_pair* pair;
	__u32* sample;

	if (skb->protocol != ETHERNET_PROTOCOL_IPV4_NETWORK_ORDER)
		return TC_ACT_OK;
	if (bpf_skb_load_bytes(skb, ETHERNET_HEADER_BYTES + IPV4_SOURCE_OFFSET, addresses, sizeof(addresses)) < 0)
		return TC_ACT_OK;
	if (addresses[0] != LONG_HAUL_PREFIX_FIRST || addresses[1] != LONG_HAUL_PREFIX_SECOND ||
	    addresses[4] != LONG_HAUL_PREFIX_FIRST || addresses[5] != LONG_HAUL_PREFIX_SECOND)
		return TC_ACT_OK;
	if (addresses[2] >= LONG_HAUL_SITES || addresses[6] >= LONG_HAUL_SITES)
		return TC_ACT_OK;
	key = (__u32)addresses[2] * LONG_HAUL_SITES + addresses[6];
	pair = bpf_map_lookup_elem(&long_haul_pairs, &key);
	if (!pair || !pair->enabled)
		return TC_ACT_OK;

	pair->packets += 1;
	if (pair->state_bad) {
		if ((__u64)bpf_get_prandom_u32() < pair->to_good)
			pair->state_bad = 0;
	} else if ((__u64)bpf_get_prandom_u32() < pair->to_bad) {
		pair->state_bad = 1;
	}
	if ((__u64)bpf_get_prandom_u32() < (pair->state_bad ? pair->loss_in_bad : pair->loss_in_good)) {
		pair->dropped += 1;
		return TC_ACT_SHOT;
	}

	now = bpf_ktime_get_ns();
	delay = pair->delay_nanoseconds;
	if (pair->series_length && pair->slot_nanoseconds) {
		slot = (now / pair->slot_nanoseconds) % pair->series_length;
		sample_key = (__u32)(pair->series_offset + slot);
		next_key = (__u32)(pair->series_offset + (slot + 1) % pair->series_length);
		sample = bpf_map_lookup_elem(&long_haul_series, &sample_key);
		next = bpf_map_lookup_elem(&long_haul_series, &next_key);
		if (sample && next) {
			first = (__u64)*sample * 1000;
			second = (__u64)*next * 1000;
			part = now % pair->slot_nanoseconds;
			if (second >= first)
				delay += first + (second - first) * part / pair->slot_nanoseconds;
			else
				delay += first - (first - second) * part / pair->slot_nanoseconds;
		}
	}
	start = now;
	if (pair->rate_bits_per_second) {
		if (pair->next_free_nanoseconds > start)
			start = pair->next_free_nanoseconds;
		pair->next_free_nanoseconds = start + (__u64)skb->len * 8000000000ull / pair->rate_bits_per_second;
	}
	departure = start + delay;
	if (departure < pair->last_departure_nanoseconds)
		departure = pair->last_departure_nanoseconds;
	pair->last_departure_nanoseconds = departure;
	bpf_skb_set_tstamp(skb, departure, BPF_SKB_TSTAMP_DELIVERY_MONO);
	return TC_ACT_OK;
}

char long_haul_license[] SECTION("license") = "Dual MIT/GPL";
