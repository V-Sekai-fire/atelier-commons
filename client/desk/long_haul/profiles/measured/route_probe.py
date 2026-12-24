#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""route_probe.py -- what a route does to datagrams at the wire's own cadence, measured from both ends.

One copy runs on a machine in each city. Each copy echoes what the others send it, and sends each other copy
two streams: 32 datagrams a second of 100 bytes (the entity packet's size) and 50 a second of 80 bytes (a
20 ms voice frame at 32 kbit/s). A datagram carries its stream, its number and its send time; the echo adds
the time it arrived. So each sender learns the round trip by its own clock, and the difference between the
two machines' clocks plus the delay of the outward leg; the far end keeps which numbers arrived, so a
datagram lost on the way out is told from an echo lost on the way back.

    route_probe.py <own_label> <start_epoch_seconds> <seconds> <port> <label>=<host> ...

It writes /tmp/route_probe_<own_label>.bin.gz: one JSON line that describes the arrays, then the arrays. For
each peer and stream, for each datagram in order: the round trip in units of 10 microseconds as an unsigned
16-bit number (0: no echo came), then the far arrival less the send time, less its first value, in the same
unit as a signed 16-bit number. It uses nothing but the standard library.
"""
import array
import gzip
import json
import selectors
import socket
import struct
import sys
import time

HEADER = struct.Struct(
    "!BBBxIqq"
)  # kind, stream, sender, number, send time, far arrival time (nanoseconds)
STREAMS = ((32, 100), (50, 80))  # (datagrams a second, bytes)
PROBE, ECHO = 0, 1
HELLO = 255  # a stream number that is only echoed


def resolve(host, port, client):
    """The address behind a name that answers an echo, or None for now: a name may cover other machines."""
    try:
        found = {
            item[4]
            for item in socket.getaddrinfo(
                host, port, socket.AF_INET6, socket.SOCK_DGRAM
            )
        }
    except OSError:
        return None
    for address in found:
        client.sendto(HEADER.pack(PROBE, HELLO, 0, 0, 0, 0), address)
    deadline = time.time() + 0.5
    while time.time() < deadline:
        try:
            data, source = client.recvfrom(2048)
        except OSError:
            time.sleep(0.02)
            continue
        if len(data) >= HEADER.size and HEADER.unpack_from(data)[:2] == (ECHO, HELLO):
            for address in found:
                if address[0] == source[0]:
                    return address
    return None


def main():
    own, start, seconds, port = (
        sys.argv[1],
        float(sys.argv[2]),
        float(sys.argv[3]),
        int(sys.argv[4]),
    )
    peers = [item.split("=", 1) for item in sys.argv[5:]]
    labels = [own] + [label for label, _ in peers]
    server = socket.socket(socket.AF_INET6, socket.SOCK_DGRAM)
    server.bind(("::", port))
    server.setblocking(False)
    client = socket.socket(socket.AF_INET6, socket.SOCK_DGRAM)
    client.bind(("::", 0))
    client.setblocking(False)
    selector = selectors.DefaultSelector()
    selector.register(server, selectors.EVENT_READ)
    selector.register(client, selectors.EVENT_READ)

    addresses = [None] * len(peers)
    while None in addresses:  # echo for the others while finding them
        for key, _ in selector.select(0.2):
            if key.fileobj is server:
                try:
                    data, source = server.recvfrom(2048)
                except OSError:
                    continue
                if len(data) >= HEADER.size and HEADER.unpack_from(data)[:2] == (
                    PROBE,
                    HELLO,
                ):
                    server.sendto(HEADER.pack(ECHO, HELLO, 0, 0, 0, 0), source)
        if time.time() >= start - 90:
            index = (addresses.index(None) + int(time.time())) % len(addresses)
            while addresses[index] is not None:
                index = (index + 1) % len(addresses)
            addresses[index] = resolve(peers[index][1], port, client)
    counts = [int(seconds * rate) for rate, _ in STREAMS]
    round_trip = {}
    outward = {}
    outward_base = {}
    for peer in range(len(peers)):
        for stream, count in enumerate(counts):
            round_trip[peer, stream] = array.array("H", bytes(2 * count))
            outward[peer, stream] = array.array("h", bytes(2 * count))
    arrived = (
        {}
    )  # (sender label, stream) -> [bitmap of numbers, arrivals out of order, newest number]
    sent = [0] * len(STREAMS)
    payloads = [bytes(size - HEADER.size) for _, size in STREAMS]
    own_index = 0
    end = start + seconds
    while True:
        now = time.time()
        if now >= end + 3:
            break
        due = end + 3
        for stream, (rate, _) in enumerate(STREAMS):
            while sent[stream] < counts[stream] and start + sent[stream] / rate <= now:
                for peer, address in enumerate(addresses):
                    packet = HEADER.pack(
                        PROBE, stream, own_index, sent[stream], time.time_ns(), 0
                    )
                    try:
                        client.sendto(packet + payloads[stream], address)
                    except OSError:
                        pass
                sent[stream] += 1
            if sent[stream] < counts[stream]:
                due = min(due, start + sent[stream] / rate)
        for key, _ in selector.select(max(0.0, due - time.time())):
            while True:
                try:
                    data, source = key.fileobj.recvfrom(2048)
                except OSError:
                    break
                stamp = time.time_ns()
                if len(data) < HEADER.size:
                    continue
                kind, stream, sender, number, send_time, far_time = HEADER.unpack_from(
                    data
                )
                if key.fileobj is server and kind == PROBE:
                    server.sendto(
                        HEADER.pack(ECHO, stream, sender, number, send_time, stamp)
                        + data[HEADER.size :],
                        source,
                    )
                    if stream >= len(STREAMS):
                        continue
                    record = arrived.setdefault(
                        (source[0], stream), [bytearray(counts[stream]), 0, -1]
                    )
                    if number < counts[stream]:
                        record[0][number] = 1
                        if number < record[2]:
                            record[1] += 1
                        else:
                            record[2] = number
                elif (
                    key.fileobj is client
                    and kind == ECHO
                    and stream < len(STREAMS)
                    and number < counts[stream]
                ):
                    peer = next(
                        (
                            i
                            for i, address in enumerate(addresses)
                            if address[0] == source[0]
                        ),
                        None,
                    )
                    if peer is None:
                        continue
                    trip = min(65535, max(1, (stamp - send_time) // 10000))
                    round_trip[peer, stream][number] = trip
                    base = outward_base.setdefault((peer, stream), far_time - send_time)
                    outward[peer, stream][number] = max(
                        -32768, min(32767, (far_time - send_time - base) // 10000)
                    )

    # The far end's record of what arrived is keyed by address; name it by the peer that has that address.
    by_address = {
        address[0]: labels[index + 1] for index, address in enumerate(addresses)
    }
    description = {
        "own": own,
        "start": start,
        "seconds": seconds,
        "streams": STREAMS,
        "arrays": [],
        "arrivals": [],
    }
    body = bytearray()
    for (peer, stream), values in sorted(round_trip.items()):
        description["arrays"].append(
            {
                "peer": peers[peer][0],
                "stream": stream,
                "count": len(values),
                "outward_base_nanoseconds": outward_base.get((peer, stream), 0),
            }
        )
        body += values.tobytes() + outward[peer, stream].tobytes()
    for (address, stream), (bitmap, out_of_order, _) in sorted(arrived.items()):
        missing = [number for number, seen in enumerate(bitmap) if not seen]
        description["arrivals"].append(
            {
                "from": by_address.get(address, "unknown"),
                "stream": stream,
                "out_of_order": out_of_order,
                "missing": missing,
            }
        )
    with gzip.open("/tmp/route_probe_%s.bin.gz" % own, "wb") as output:
        output.write(json.dumps(description).encode() + b"\n" + bytes(body))
    print("route_probe: done", own, flush=True)
    while True:
        time.sleep(60)


main()
