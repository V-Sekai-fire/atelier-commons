#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
# SPDX-License-Identifier: Apache-2.0
"""late_store.py PORT STORE_PORT ORDERS -- a store that answers late, or not at all for a while.

Passes every connection on 127.0.0.1:PORT to 127.0.0.1:STORE_PORT, where an fdbserver listens that gives PORT as its
address (`-p 127.0.0.1:PORT -l 127.0.0.1:STORE_PORT`). The file ORDERS changes what happens to the store's answers from
then on: `late MS` holds each one back so long, and `silent MS` holds back everything until that time is over.
Requests always pass at once, so what the store commits is durable before anyone hears of it.
"""

import asyncio
import os
import sys
import time

late = 0.0
silent_until = 0.0


async def follow(orders):
    global late, silent_until
    seen = None
    while True:
        try:
            stamp = os.stat(orders).st_mtime_ns
            if stamp != seen:
                words = open(orders).read().split()
                if len(words) == 2:
                    seen = stamp
                    if words[0] == "late":
                        late = float(words[1]) / 1000
                    elif words[0] == "silent":
                        silent_until = time.monotonic() + float(words[1]) / 1000
                    print(*words, flush=True)
        except FileNotFoundError:
            pass
        await asyncio.sleep(0.005)


async def requests(reader, writer):
    while data := await reader.read(1 << 16):
        writer.write(data)
        await writer.drain()


async def answers(reader, writer):
    held = asyncio.Queue()

    async def release():
        while (item := await held.get()) is not None:
            due, data = item
            while (wait := max(due, silent_until) - time.monotonic()) > 0:
                await asyncio.sleep(wait)
            writer.write(data)
            await writer.drain()

    releasing = asyncio.create_task(release())
    while data := await reader.read(1 << 16):
        held.put_nowait((time.monotonic() + late, data))
    held.put_nowait(None)
    await releasing


async def serve(store_port, reader, writer):
    try:
        store_reader, store_writer = await asyncio.open_connection("127.0.0.1", store_port)
    except OSError:
        writer.close()
        return
    ways = [asyncio.create_task(requests(reader, store_writer)), asyncio.create_task(answers(store_reader, writer))]
    await asyncio.wait(ways, return_when=asyncio.FIRST_COMPLETED)
    for way in ways:
        way.cancel()
    await asyncio.gather(*ways, return_exceptions=True)
    store_writer.close()
    writer.close()


async def main():
    port, store_port, orders = int(sys.argv[1]), int(sys.argv[2]), sys.argv[3]
    server = await asyncio.start_server(lambda r, w: serve(store_port, r, w), "127.0.0.1", port)
    await asyncio.gather(server.serve_forever(), follow(orders))


if __name__ == "__main__":
    asyncio.run(main())
