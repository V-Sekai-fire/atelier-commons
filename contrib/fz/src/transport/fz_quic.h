// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// QUIC with mutual TLS and a WebTransport session over HTTP/3, driven by datagrams the host relays
// and the time it passes in: no sockets, no threads, no clock of its own. Both ends present a
// certificate from ca.elf and accept only that root. Addresses are IPv4 in host byte order.
#pragma once

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

enum {
	FZ_QUIC_IDLE = 0,
	FZ_QUIC_HANDSHAKE = 1,
	FZ_QUIC_READY = 2,
	FZ_QUIC_CLOSED = 3,
};

#define FZ_QUIC_ALPN "h3"
#define FZ_WT_PATH "/zone"
#define FZ_WT_DATAGRAM_MAX 1200

enum {
	FZ_WT_NONE = 0,
	FZ_WT_UP = 1,
	FZ_WT_REFUSED = 2,
	FZ_WT_CLOSED = 3,
};

typedef struct fz_quic fz_quic;

fz_quic *fz_quic_new(int p_is_server, const char *p_cert_pem, const char *p_key_pem, const char *p_root_pem,
		uint64_t p_now_us);
void fz_quic_free(fz_quic *p_quic);
// Ends the connection. The next fz_quic_prepare has the packet that tells the peer; the state is FZ_QUIC_CLOSED at once.
void fz_quic_close(fz_quic *p_quic);
int fz_quic_connect(fz_quic *p_quic, uint32_t p_ip, uint16_t p_port, const char *p_server_name, uint64_t p_now_us);
int fz_quic_incoming(fz_quic *p_quic, const uint8_t *p_bytes, size_t p_count, uint32_t p_from_ip, uint16_t p_from_port,
		uint32_t p_to_ip, uint16_t p_to_port, uint64_t p_now_us);
int fz_quic_prepare(fz_quic *p_quic, uint64_t p_now_us, uint8_t *r_out, size_t p_capacity, size_t *r_count,
		uint32_t *r_to_ip, uint16_t *r_to_port);
// Browser-facing mode: a browser WebTransport client presents NO client certificate, so a server that
// must accept browsers turns mutual-TLS off and relies on serverCertificateHashes pinning + app-layer
// auth. Call after fz_quic_new on a server engine, before the handshake. Default (never called) is
// mutual TLS on, the server-to-server / sim posture.
void fz_quic_set_require_client_cert(fz_quic *p_quic, int p_require);

// The path of the WebTransport session, FZ_WT_PATH unless set: the one a server engine accepts a CONNECT on and
// refuses every other, and the one a client engine asks for. Call after fz_quic_new and before the handshake
// (before fz_quic_connect on a client). Any length. Returns -1, changing nothing, for a path that does not
// start with '/'.
int fz_quic_set_path(fz_quic *p_quic, const char *p_path);

// Once the connection closes, a server engine drops it (picoquic deletes it) and reports FZ_QUIC_CLOSED
// and FZ_WT_CLOSED from then on; it refuses datagrams and takes no new connection, so free it.
int fz_quic_state(const fz_quic *p_quic);
uint64_t fz_quic_error(const fz_quic *p_quic);
// What limits the connection now: the congestion window and what is under way in it, in bytes, the smoothed round trip
// in microseconds, and the packets sent and lost so far. Zeros without a connection.
typedef struct {
	uint64_t window;
	uint64_t under_way;
	uint64_t round_trip_us;
	uint64_t sent;
	uint64_t lost;
	uint64_t wrongly_lost; // of those, the ones that were acknowledged after all
	uint64_t timeouts; // losses that a timer said
} fz_quic_limits;
fz_quic_limits fz_quic_read_limits(const fz_quic *p_quic);
uint64_t fz_quic_next_wake(fz_quic *p_quic, uint64_t p_now_us);

// The WebTransport session on FZ_WT_PATH over the connection, and datagrams on it (one queued each way).
int fz_quic_session(const fz_quic *p_quic);
// How many sessions have come up on this engine. A server's engine is one address's, so a peer that connects again
// from its address, before its old connection has ended, is a new session on the same engine.
uint64_t fz_quic_sessions_opened(const fz_quic *p_quic);
int fz_quic_send_datagram(fz_quic *p_quic, const uint8_t *p_bytes, size_t p_count);
size_t fz_quic_take_datagram(fz_quic *p_quic, uint8_t *r_out, size_t p_capacity);

// Every incoming datagram to the host, in the order of its frames: once set, fz_quic_incoming calls
// p_receiver for each DATAGRAM frame, so frames that arrive together are not overwritten, and
// fz_quic_take_datagram has nothing to take.
typedef void (*fz_datagram_receiver)(void *p_context, const uint8_t *p_bytes, size_t p_count);
void fz_quic_set_datagram_receiver(fz_quic *p_quic, fz_datagram_receiver p_receiver, void *p_context);

// Outgoing datagrams pulled when the connection can send them, so none waits in fz to be overwritten: once
// set, each packet that may carry a datagram, and has none from fz_quic_send_datagram, asks p_source for
// one of at most p_capacity bytes. The source writes it to r_out and returns its length (0: none that
// fits), and sets *r_more while it holds another. A packet carries as many of them as fit.
typedef size_t (*fz_datagram_source)(void *p_context, uint64_t p_now_us, uint8_t *r_out, size_t p_capacity,
		int *r_more);
void fz_quic_set_datagram_source(fz_quic *p_quic, fz_datagram_source p_source, void *p_context);
// Off, each packet carries one of the source's datagrams, and not as many as fit. On unless set.
void fz_quic_set_bundling(fz_quic *p_quic, int p_on);
// What became of each datagram that was sent, by its bytes: the peer acknowledged its packet, or the packet is taken to
// be lost. One that was said to be lost may be said to have arrived later. It is told inside fz_quic_incoming and
// fz_quic_prepare, and nothing is told of what was under way when the connection ended.
typedef void (*fz_datagram_fate)(void *p_context, const uint8_t *p_bytes, size_t p_count, int p_arrived);
void fz_quic_set_datagram_fate(fz_quic *p_quic, fz_datagram_fate p_fate, void *p_context);

// Streams with both directions, on the session. Every piece that comes on one goes to the receiver, in order; p_ended:
// it was the last, or the peer has given the stream up. With no receiver each is refused.
typedef void (*fz_stream_receiver)(void *p_context, uint64_t p_stream, const uint8_t *p_bytes, size_t p_count, int p_ended);
void fz_quic_set_stream_receiver(fz_quic *p_quic, fz_stream_receiver p_receiver, void *p_context);
// UINT64_MAX when there is no session or the peer allows no more.
uint64_t fz_quic_open_stream(fz_quic *p_quic);
// All of it is kept until it can go. Not 0: there is no such stream.
int fz_quic_send_on_stream(fz_quic *p_quic, uint64_t p_stream, const uint8_t *p_bytes, size_t p_count);
// Neither end sends anything more on it.
void fz_quic_end_stream(fz_quic *p_quic, uint64_t p_stream);

// The connection ends when nothing has come for so long; the smaller of what the two ends say counts. Call before the
// handshake.
void fz_quic_set_idle_time(fz_quic *p_quic, uint64_t p_milliseconds);

// The source holds a datagram: the connection asks for it, and for the next, as fast as it may send.
int fz_quic_datagram_ready(fz_quic *p_quic);

#ifdef __cplusplus
}
#endif
