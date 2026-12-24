# Wire transport

This page covers how a client reaches the authority. Read [PROTOCOL.md](PROTOCOL.md) first. The landing site
that serves the certificate hash is in [front door](front_door.md).

## Transport

A client reaches the authority over QUIC, through one wrapper (`cube_sandbox_transport.gd`) that picks a
backend by platform. QUIC carries framing, reliability, ordering, and congestion control. The entity packet is
the fixed payload on top of it.

- On a native platform—a desktop or a standalone headset—the wrapper uses picoquic directly, vendored under
  `contrib/fz/`. This is the path the client uses.
- On the web, the wrapper uses WebTransport over HTTP/3 when `OS.has_feature("web")` is true. No client uses
  this path at this stage.
- The certificate is pinned. The client fetches the hash of the server's certificate from `/cert-hash` and
  pins it, rather than trusting a certificate authority chain. On the web path that's
  `serverCertificateHashes`, and picoquic has its equivalent. So the front door needs no install, and the
  authority is still authenticated.
- The same QUIC runs underneath both paths, and the same packet stream runs above, so the wrapper branches only
  on which backend opens the connection.

- Prior art: a relay that reads no frame, and Lean models of connection states and of the concurrency of the
  transport. None is in this tree. See [relays and transports](prior_art_servers.md#relays-and-transports).

- A client connects in two ways, and both stand, each for its service: entity packets on the authority's
  WebTransport edge, and Socket.IO for the map host.
