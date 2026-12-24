# Front door

This page covers the landing site, the portals, and the certificates. Read [wire transport](transport.md)
first, and then [identity](identity.md).

> Decided, not yet built. The path `/cert-hash` exists today; see [wire transport](transport.md).

## What is decided

- The front door is an HTTP/1.1 site. It serves the hash of the certificate that the WebTransport listener
  uses, so a client can pin it.
- The certificate is rotated inside 14 days. A gate checks the age.
- The front door has three faces: the landing page and documentation, the user portal, and the staff portal.
  The thinnest form comes first: a static landing page and documentation, and each portal as sign-in plus one
  page.
- The same listener serves the sign-in routes of [identity](identity.md).

- The mint for that certificate exists: a small certificate authority that caps validity at 13 days. It's
  built and has no gate of its own. Its root has the same short life as its leaf, and rotation is off by
  default. See [session certificates](innovations_transport_and_hashing.md#session-certificates).
- The map host already has a listener on a real port, plain or with TLS. It's built and in no gate, and the
  map host's own design page still says no socket was opened. See
  [the listener](innovations_map_host.md#the-listener-on-a-real-port-with-tls).
- A security readiness document exists as prior art. See [the hidama line](prior_art_servers.md#the-hidama-line).

## WebSocket

The front door also speaks WebSocket. It's used for three things:

- The map host's session, which already runs over WebSocket.
- Live updates in the portals.
- A reliable fallback carrier for a client whose network blocks UDP, so the person still gets in.

Presence, tracked poses, and voice stay on WebTransport unreliable datagrams. Over the fallback they arrive
late and in order, which hurts presence, so the client says plainly when it's on the fallback.

## Deployment

- One deployment carries the whole front door, with the web editor unchanged: the editor's files are
  byte-identical.
- One command deploys it. Nothing deploys on a push. The release before is kept, and one command rolls back
  to it.
- The authority doesn't run at the front door for the first sessions. It runs on a desk beside the PC that
  streams to the headset, which is also the lowest latency.
- Whether a small machine can hold a cluster and its roles is measured, not assumed. If it can't, the landing
  pages are served as static files, and the numbers are recorded here.

## Gates

| Gate                                                                         | Planted control, which must fail      |
| ---------------------------------------------------------------------------- | ------------------------------------- |
| The listener serves the hash of the certificate in use, under 14 days old    | A certificate past 14 days passes     |
| The editor's files in the deployment are byte-identical                      | A changed editor file passes          |
