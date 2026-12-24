# QUIC-LB study notes (24 December 2026) — read-only study, nothing changed in any repository

Tree read at `origin/main` = 12aff55bfaeb05b4a09a685fe782bc8fd2524d4b (via `git show`, no checkout).

## Files in this directory
- `dl/draft22.txt` — draft-ietf-quic-load-balancers-22 as fetched from www.ietf.org/archive/id/ (23 October 2026).
- `dl/rfc9000.txt` — RFC 9000 as fetched from rfc-editor.org.
- `scripts/quic_lb_vectors.py` — a pure implementation of the three encodings, checked against the draft's
  worked example (5.4.2.4) and appendix B, with one planted control. Run in WSL: `python3 -I quic_lb_vectors.py`.

## Draft facts (all from dl/draft22.txt; section numbers of -22)
- Status: Internet-Draft, QUIC WG document, "I-D Exists", intended Proposed Standard, expires 26 April 2027.
  Not in last call, not in the RFC Editor queue, no RFC number. (datatracker page, fetched 24 Dec 2026.)
- First octet: 3 bits config rotation, 5 bits "CID Len or Random Bits" (3, 3.1, 3.3, 3.4). 0b111 reserved =
  "no active config" = always unroutable (3.2); such servers SHOULD issue one CID only and SHOULD send
  disable_active_migration.
- CID = first octet | server ID (>= 1 octet) | nonce (>= 4 octets) | optional server-use octets (5.2, 5.3).
  server ID + nonce <= 19 for QUIC v1/v2 (5.3).
- Three algorithms (2): plaintext (no key); single-pass AES-128-ECB when server ID + nonce == 16 (5.4.1);
  four-pass Feistel with AES-128-ECB as the round function for every other length 5..19 (5.4.2).
  Load balancer needs 3 passes when nonce >= server ID length, else 4 (5.5.2).
- Routing order at the balancer (4.2): routable CID -> long-header (4-tuple + SCID) table -> DCID table ->
  4-tuple table -> fallback algorithm. Baseline fallback takes only the 4-tuple (4.3.1). Advanced fallback may
  parse Initial packets (SNI) and then MUST be able to buffer (4.3.2).
- Unroutable = unknown config bits, too short, or server ID not active (4.1).
- Plaintext mode: SHOULD only be used for the server's first CID and SHOULD NOT send NEW_CONNECTION_ID (8).
- Moving a connection between servers: state transfer out of scope; a server "could issue CIDs that map to the
  new server via a NEW_CONNECTION_ID frame, and retire CIDs associated with the old server" (6.5).
- Process demultiplexing on one host (6.4), non-normative: process ID in the server ID; "toss" misdelivered
  packets to the right process; register CIDs with the demultiplexer.
- Retry service: removed from this draft at -13 ("Separated Retry Service design into a separate draft", E.10).
- Stateless reset: deterministic routing by DCID is "a sufficient means of avoiding an Oracle" (8.5).
- Config distribution: out of scope (1); YANG model in appendix A; balancers get config before servers (3.1).

## Test vectors: what my script found (VERIFIED by running)
```
ok       5.4.2.4 example
ok       B.1 cr0
ok       B.2 cr0 encode / decode
ok       B.2 cr1 encode / decode        (four-pass, 15 octets, server ID longer than nonce)
ok       B.2 cr2 encode / decode        (single-pass, 16 octets)
MISMATCH B.2 cr3 encode: got 72 5779c9cc86beb3a3a4a3ca96fce4bfe0cdbc, draft prints 12 5779...  (decode ok)
ok       control same_pass (the pass number left out of the round input does not reproduce the vector)
```
- The fourth B.2 row's first octet in the draft is 0x12; with cr_bits = 3 and length 18 the format of 3.4 gives
  (3 << 5) | 18 = 0x72. The 18 octets after it match. I read this as a misprint in the draft (inferred).
- The second B.1 row (`1 350d28b420 3487d970b 20a350d28b4203487d970b`) has odd-length hex fields and cannot be
  a byte string as printed (inferred misprint). Do not copy B.1 row 2 or B.2 row 4's first octet into a corpus
  without a note.

## This tree (file:line at origin/main)
- Session demultiplexing is by SOURCE ADDRESS, not by connection ID, and there is one picoquic context per
  source address: `fdbserver/netphys/NetphysFeed.cpp:73-92` (`key = (ip << 16) | port`, `fz_quic_new` per new
  key), `fdbserver/netphys/NetphysFeed.h:205`, `fdbserver/netphys/NetphysCore.h:385,637,706`,
  `fdbserver/netphys/netphysd_main.cpp:15-16` ("one fz_quic server engine per browser peer (demuxed by source
  address)").
- The engine is built with no connection-ID callback and the default 8-octet CID:
  `contrib/fz/src/transport/fz_quic.cpp:296-297` (`picoquic_create(8, ..., nullptr /*cnx_id_callback*/, ...)`);
  default length `contrib/fz/thirdparty/picoquic/picoquic/quicctx.c:665`.
- picoquic itself matches by CID: `contrib/fz/thirdparty/picoquic/picoquic/packet.c:261,364,387,420,1017`
  (`picoquic_cnx_by_id`), falling back to `picoquic_cnx_by_net` only when the local CID length is 0.
- picoquic's QUIC-LB file is vendored and compiled (the cmake globs `picoquic/*.c`):
  `contrib/fz/thirdparty/picoquic/picoquic/picoquic_lb.{c,h}`, `contrib/fz/cmake/fz_picoquic.cmake:7`.
  It is NOT called from anywhere in `contrib/fz/src`, `fdbserver/netphys` or `packaging` (git grep: no hits).
  It implements an OLD draft: 2 rotation bits shifted by 6 (`picoquic_lb.c:46,49-50`), methods
  clear / stream cipher / block cipher (`picoquic_lb.h:41-45`), no four-pass. Upstream master is the same
  (raw.githubusercontent.com/private-octopus/picoquic/master/picoquic/picoquic_lb.c, fetched 24 Dec 2026).
  PICOQUIC_VERSION "1.1.47.0" (`picoquic.h:43`).
  Inferred from the code, not run: with rotation 0 and `first_byte_encodes_length`, its clear mode and its
  block-cipher mode at CID length 17 produce the same octets as -22 plaintext and -22 single-pass with config 0.
- Sockets: netphysd opens one UDP socket, `recvfrom`/`sendto` one datagram per call
  (`fdbserver/netphys/netphysd_main.cpp:197-216,236-249`); the Flow edge uses `createUDPSocket` + `bind`
  (`packaging/netphys-flow/NetphysdFlow.cpp:157-158`) and one `sendTo` in flight
  (`packaging/netphys-flow/NetphysFlowEdge.h:52-70`).
- Discovery and redirect: `/owner?zone=N` reads the lease and the owner's endpoint row
  (`netphysd_main.cpp:1826-1869`); `OUT_REDIRECT = 5` (`:352`), `sendRedirect` (`:1474-1500`).
- Roles: `Edge` and `WebOrigin` are reserved recruitment roles (`fdbserver/core/WorkerSupport.cpp:249,256`,
  `fdbserver/core/include/fdbserver/core/ProcessClassRecruitment.h:58,65`); IslandAuthority is recruited
  (`fdbserver/clustercontroller/ClusterController.cpp:1199-1211`).
- Design: visibility is world-space halo 0 = 50 m at 64 Hz (`layers/vsekaiCommons/design/presence.md:10-19`);
  "Nothing is localized" (`world.md:10-13`, `limits.md:10`); lease term 3000 ms, margin 750 ms
  (`tick.md:136`); `transport.md` is 17 lines and says nothing about connection IDs, migration or redirect.
- The game layer already batches: `layers/vsekaiCommons/game/udp/udp.cpp:174` (recvmmsg), `:620` (UDP_SEGMENT),
  `:630` (sendmmsg) — with fan-out threads (`udp.hpp:63`), so not a Flow pattern.
- `flow/` and `fdbrpc/` are not in this tree at origin/main (top level: client cmake contrib editor fdbserver
  gates guests layers packaging ...), so whether Net2's UDP socket exposes its file descriptor or
  `SO_REUSEPORT` could NOT be checked here.

## Fly.io (docs.fly.io/networking/udp-and-tcp, fetched 24 Dec 2026)
- Bind `fly-global-services`; dedicated IPv4 only; no public IPv6 UDP; port is not rewritten.
- "UDP services don't do per-flow load balancing"; "packets from the same flow can reach different Machines".
- "QUIC isn't explicitly supported through Fly.io UDP services right now."

## Surveys by two sub-workers (web, 24 Dec 2026) — "(mem)" = not verified from a fetched page
### Implementations
- Full QUIC-LB at the current layout (3 config bits): Google quiche `quiche/quic/load_balancer/` (LoadBalancerConfig,
  LoadBalancerEncoder, FourPassEncrypt); Envoy `envoy.quic.connection_id_generator.quic_lb` (adds a trailing worker byte).
- QUIC-LB-shaped: AWS NLB QUIC passthrough (Nov 2025): 8-byte QuicServerId, CID 17-20 octets, first 3 bits = key slot
  (0 plaintext, 1-6 AES-128-ECB over octets 1-16, 7 flow hash); nghttpx (17-octet CID, 3-bit config, AES-ECB, own keying,
  reuseport eBPF `bpf/reuseport_kern.c`, forwards misdelivered packets between workers).
- Old drafts: picoquic (2 rotation bits, stream/block cipher), MsQuic (`QUIC_PARAM_GLOBAL_LOAD_BALACING_MODE`, draft -04,
  plaintext only), F5 quic-lb library (draft -12, last commit Nov 2022).
- Own schemes: mvfst + Katran (2 version bits, host ID), NGINX `quic_bpf` (first 8 octets = sockmap key), HAProxy (thread from DCID).
- Hook only: quic-go `ConnectionIDGenerator`, s2n-quic `connection::id::Generator`, quinn `ConnectionIdGenerator`, lsquic `ea_generate_scid`.
- None found: Cilium, Google Cloud passthrough NLB, Azure, Fastly, Cloudflare Unimog.
- draft-ietf-quic-retry-offload: -00, 25 May 2022, expired, "Parked WG Document".
### Linux
- SO_REUSEPORT (3.9) hashes the 4-tuple: a rebinding client re-hashes. SO_ATTACH_REUSEPORT_CBPF/EBPF (UDP 4.5).
  BPF_PROG_TYPE_SK_REUSEPORT + BPF_MAP_TYPE_REUSEPORT_SOCKARRAY + bpf_sk_select_reuseport (4.19): works for UDP, payload
  readable (`reuse_md->data` starts at the UDP header). CAP_BPF since 5.8 (mem). Connected UDP sockets bypass the group (mem).
- sk_lookup (5.9 mem): no payload in its context -> cannot read a connection ID.
- UDP_SEGMENT 4.18, UDP_GRO 5.0, recvmmsg 2.6.33 / sendmmsg 3.0 (mem), SO_TXTIME 4.19 (mem), io_uring multishot recvmsg 6.0 (mem),
  SEND_ZC 6.0; zcrx 6.15 documented for TCP only. AF_XDP 4.18 (mem): takes over a NIC queue and the UDP/IP stack.
- In-kernel QUIC (Xin Long): v11 24 Mar 2026 (LWN 1064665, verified); news sites report v19 applied to net-next 30 Nov 2026
  for Linux 7.5 (NOT confirmed from the list: lore returned 403). Experimental, handshake in userspace, no GSO.
  2022 "net: support QUIC crypto" UDP ULP: never merged (mem). NIC QUIC crypto offload: none shipping found.
- Fly: unprivileged eBPF on in guest kernel (community post 22 May 2024); XDP attach failed in a Machine, staff: "TC BPF
  should work fine, but XDP probably won't" (11 Jul 2022). No statement on reuseport BPF: must be tested there.
