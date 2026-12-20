# sjc-leader-min — minimal fork FoundationDB leader on Fly

Parked 2026-12-20. The smallest running form of the §2 **leader datacenter**: single-node fork
FoundationDB **8.0.1** (protocol `fdb00b080000000`) on Fly, on a persistent volume. No netphysd, guest,
seed, or editor on this box yet — those are the next layers.

## What is live

- App `twelve-dollar-2core`, region `sjc`, `shared-cpu-2x` / 2 GB (the ~$12/mo 2-core box).
- FoundationDB single / `ssd-2`, `--locality-dcid=sjc-leader-29f7b1d3669f3499`.
- Persistent **10 GB** volume `fdb_data` mounted at `/data`; the cluster file, data dir and a
  `.configured` marker all live there, so a restart resumes the same database (no re-`configure new`).

## Files

- `entrypoint.sh` — starts `fdbserver` on loopback, configures `new single ssd` once (guarded by
  `/data/.configured`), waits for availability, prints `status`.
- `Dockerfile` — `debian:bookworm-slim` + `libstdc++6`; `COPY rootfs/ /` (staged by the build script).
- `fly.toml` — the app, the `/data` mount, the VM size.
- `build-and-deploy.sh` — stages `rootfs` (fork `fdbserver` nix closure + pinned `fdbcli`), builds with
  podman, pushes to `registry.fly.io`, and `flyctl deploy`s.

## Resume / next steps

- Run netphysd against this FDB (authority on :443, `/cert-hash`).
- Stand up the server-companion datacenter (`lab-server-0534671b8b13b33e`) and point it at this leader. The
  author companion (`lab-author-051bbedacf00604c`) is the editor's local authoring service, not a
  FoundationDB datacenter, so it joins as a client, not by DC replication.
- Replace the pinned `fdbcli` with a nix-built one; add FDB cross-DC replication (`fdbdr`, primary = leader)
  between the leader and the server-companion datacenter.
