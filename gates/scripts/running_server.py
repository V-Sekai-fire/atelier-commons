#!/usr/bin/env python3
"""Say which program answers on a UDP port now, by the kernel's word: its sha256, its start, and its settings.

    running_server.py PORT > before.json

It asks the kernel who holds the port, not a log or a process id that somebody wrote down. The file is written also
when nobody does, with "program" null, so that a judge that reads it can say NO RESULT.
"""

import hashlib
import json
import os
import re
import sys
from pathlib import Path


def holder_of(port: int) -> int | None:
    inodes = set()
    for table in ("/proc/net/udp", "/proc/net/udp6"):
        if not Path(table).exists():
            continue
        for line in Path(table).read_text().splitlines()[1:]:
            fields = line.split()
            if int(fields[1].rsplit(":", 1)[1], 16) == port:
                inodes.add(f"socket:[{fields[9]}]")
    for process in Path("/proc").iterdir():
        if not process.name.isdigit():
            continue
        try:
            if any(
                os.readlink(descriptor) in inodes
                for descriptor in (process / "fd").iterdir()
            ):
                return int(process.name)
        except OSError:
            continue  # it ended, or it is another user's
    return None


def drops_of(port: int) -> int:
    """The packets that the kernel dropped at the sockets of a port, because their buffer was full."""
    lines = Path("/proc/net/udp").read_text().splitlines()[1:]
    return sum(
        int(line.split()[-1])
        for line in lines
        if int(line.split()[1].rsplit(":", 1)[1], 16) == port
    )


def udp_of_machine() -> dict[str, int]:
    names, values = (
        line.split()[1:]
        for line in Path("/proc/net/snmp").read_text().splitlines()
        if line.startswith("Udp:")
    )
    counts = dict(zip(names, map(int, values)))
    return {
        name: counts[name]
        for name in ("InDatagrams", "OutDatagrams", "RcvbufErrors", "SndbufErrors")
    }


def describe(port: int) -> dict:
    process = holder_of(port)
    if process is None:
        return {"port": port, "program": None}
    try:
        with open(f"/proc/{process}/exe", "rb") as program:
            digest = hashlib.file_digest(program, "sha256").hexdigest()
        # The 20th field after the name in brackets: the start, in clock ticks since the machine's boot.
        started = (
            Path(f"/proc/{process}/stat").read_text().rsplit(")", 1)[1].split()[19]
        )
        # Nanoseconds on a processor, and waiting for one, of its first thread, which is the one that steps.
        ran, waited = (
            int(field)
            for field in Path(f"/proc/{process}/schedstat").read_text().split()[:2]
        )
        environment = (
            Path(f"/proc/{process}/environ")
            .read_bytes()
            .decode(errors="replace")
            .split("\0")
        )
    except OSError:
        return {"port": port, "program": None}
    settings = dict(
        entry.split("=", 1)
        for entry in environment
        if re.match(r"NETPHYS[A-Z_]*=", entry)
    )
    return {
        "port": port,
        "program": digest,
        "process": process,
        "started": int(started),
        "ran_ns": ran,
        "waited_ns": waited,
        "drops": drops_of(port),
        "udp": udp_of_machine(),
        "settings": settings,
    }


if __name__ == "__main__":
    print(json.dumps(describe(int(sys.argv[1]))))
