# FoundationDB and netphysd on Windows

The Windows programs are cross-built on Linux with [llvm-mingw](https://github.com/mstorsjo/llvm-mingw). No Windows
machine and no MSVC takes part in the build. This folder has the port, and the scripts that register the programs as
Windows services through [nssm](https://nssm.cc/) (the Non-Sucking Service Manager).

## 1. Build the programs (on a Linux host with Nix)

```sh
nix build .#fdb-windows         # -> result/bin/{fdbserver,fdbcli,netphysd,seed}.exe and fdb_c.dll
nix build .#libfdb_c-windows    # -> result/lib/fdb_c.dll, its import library and the C headers
```

`.#fdbserver-windows` and `.#netphysd-windows` hold one program each, taken from the first output. The programs need
only DLLs that Windows 10 and later have, and `fdb_c.dll` beside `netphysd.exe` and `seed.exe`. Copy the contents of
`result/bin` into one folder on the Windows desk, for example `C:\fdb`.

`nix run .#gates -- windows-cross` builds all of it and runs a cluster of the programs under Wine.

### How the port is kept

- `llvm-mingw.patch` changes upstream's files. Upstream has Windows code, but `flow/Platform.h` accepts no compiler
  except MSVC. Only the Windows outputs apply the patch, so it does not change the Linux outputs or their cache
  entries. When an upstream update moves the patched lines, the Windows build stops with a rejected hunk.
- The V-Sekai code has its Windows parts in place: `fdbserver/netphys/NetphysHost.h` (sockets, entropy, timer),
  `NetphysDrive.h` (the event loop, on `WSAPoll`) and `contrib/fz/src/win32/`.

### What is different on Windows

- fdbserver is built without RocksDB. Use the `ssd` or `memory` engine.
- SQLite's coroutines use Boost.Context, as on macOS. The older fiber code stops at its first switch.
- There is no `fdbmonitor`: nssm restarts the services.
- netphysd has no `SIGHUP`. `NETPHYSD_RELOAD_SECONDS` rotates the certificate.

## 2. Get nssm (a Windows .exe, not built by Nix)

Download `nssm-2.24.zip` from <https://nssm.cc/release/nssm-2.24.zip> (or build from
<https://git.nssm.cc/>), and put the **win64** `nssm.exe` on `PATH`, or pass its full path to the
installer via the `NSSM` environment variable.

## 3. Install the services

From an **elevated** Command Prompt:

```bat
set FDB_HOME=C:\fdb
install-services.cmd %FDB_HOME%
net start fdbserver
```

`install-services.cmd` registers `fdbserver` (auto-start) with data and log dirs under `FDB_HOME`, and rotated
stdout/stderr logs. If `netphysd.exe` is present it also registers `netphysd`, which starts after `fdbserver`.
`uninstall-services.cmd` removes both.

A new cluster has no database. Create it one time:

```bat
C:\fdb\fdbcli.exe -C %PROGRAMDATA%\netphys\fdb.cluster --exec "configure new single ssd"
```

netphysd loads its physics guest from the cluster. Put the guest there with `seed.exe <cluster file> <guest.elf>`, and
set `NETPHYSD_GUEST_SHA` to the SHA-256 of the guest before you run the installer.

Tunables (export before running, or edit the top of `install-services.cmd`): `NETPHYS_CONFIG_DIR`,
`NETPHYSD_GUEST_SHA`, `FDB_PORT` (`127.0.0.1:4700`), `NETPHYS_PORT` (`4710`), `DATADIR`, `LOGDIR`.

## Config is external and reloadable (no baked-in secrets)

No cert, key, FDB cluster file or token is baked into the nix-built binary or into the service
definition. The services are pointed at a **runtime config directory outside the artifact** — by
default `%PROGRAMDATA%\netphys` (override with `NETPHYS_CONFIG_DIR`). That directory holds:

- `fdb.cluster`: the FDB cluster descriptor (`-C` for fdbserver, `NETPHYSD_CLUSTER_FILE` for netphysd),
- `ca-seed.b64`: the CA signing seed. Without it netphysd makes a new CA at each start,
- the WebTransport cert and key that netphysd writes and terminates with.

netphysd takes no command-line arguments. The installer passes these paths as `NETPHYSD_*` environment variables
(nssm `AppEnvironmentExtra`).

**Rotating a cert or changing config** is a file drop into `%PROGRAMDATA%\netphys` followed by a
service restart (`nssm restart netphysd`) — never a rebuild or reinstall. If/when the binary gains a
reload-on-signal path, the restart becomes a reload. Keep `FDB_HOME` (the binaries) and
`NETPHYS_CONFIG_DIR` (the secrets/config) as separate directories so redeploying a binary never
touches the certs and rotating a cert never touches the binary.
