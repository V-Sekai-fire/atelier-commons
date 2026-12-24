#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""route_series.py -- turn what route_probe.py recorded into delay series and a table of figures.

    route_series.py <directory of route_probe_*.bin.gz> <output directory> <date> [<city>=<seconds> ...]

A city followed by a number of seconds keeps only that much of the run, from its start, for every pair the
city is in: for a machine that stalled part of the way through.

For each ordered pair of cities it writes <from>.<to>.<date>.series.gz: the one-way delay of the 32-a-second
stream in milliseconds, one line for each 31.25 ms, which long_haul.sh replays. A lost datagram repeats the
delay before it. It prints one line of figures for each pair and stream.

Two machines' clocks differ, so a one-way delay is not measured outright. What is measured is the round trip,
by one clock, and for each direction the far arrival less the send time, which is the one-way delay plus the
clocks' difference. The difference is taken to be the one that makes the smallest delay equal in the two
directions, and its drift over the run is taken out as a straight line through the minimum of each minute.
So the two directions of a pair share one floor by assumption, and differ in everything above it.
"""
import array
import gzip
import json
import os
import statistics
import sys


def load(directory):
    records = {}
    for name in sorted(os.listdir(directory)):
        if not name.startswith("route_probe_"):
            continue
        with gzip.open(os.path.join(directory, name), "rb") as source:
            description = json.loads(source.readline())
            body = source.read()
        position = 0
        for entry in description["arrays"]:
            count = entry["count"]
            trips = array.array("H")
            trips.frombytes(body[position : position + 2 * count])
            outward = array.array("h")
            outward.frombytes(body[position + 2 * count : position + 4 * count])
            position += 4 * count
            records[description["own"], entry["peer"], entry["stream"]] = {
                "trips": trips,
                "outward": outward,
                "rate": description["streams"][entry["stream"]][0],
            }
        for entry in description["arrivals"]:
            records.setdefault(
                ("arrivals", entry["from"], description["own"], entry["stream"]), entry
            )
    return records


def without_drift(values, rate):
    """Raw outward figures (10 microseconds, None where no echo) less a line through each minute's minimum."""
    window = int(60 * rate)
    points = []
    for start in range(0, len(values), window):
        present = [v for v in values[start : start + window] if v is not None]
        if present:
            points.append((start + window / 2, min(present)))
    if len(points) < 2:
        return values, 0.0
    mean_x = sum(x for x, _ in points) / len(points)
    mean_y = sum(y for _, y in points) / len(points)
    slope = sum((x - mean_x) * (y - mean_y) for x, y in points) / sum(
        (x - mean_x) ** 2 for x, _ in points
    )
    flat = [
        None if v is None else v - slope * (index - mean_x)
        for index, v in enumerate(values)
    ]
    return flat, slope * rate * 60 * 10  # drift in microseconds a minute


def percentile(ordered, share):
    return ordered[min(len(ordered) - 1, int(len(ordered) * share))]


def runs(missing):
    lengths = []
    for index, number in enumerate(missing):
        if index and number == missing[index - 1] + 1:
            lengths[-1] += 1
        else:
            lengths.append(1)
    return lengths


def main():
    directory, output, date = sys.argv[1], sys.argv[2], sys.argv[3]
    kept = {
        city: float(seconds)
        for city, seconds in (item.split("=") for item in sys.argv[4:])
    }
    records = load(directory)
    os.makedirs(output, exist_ok=True)
    pairs = sorted({(key[0], key[1]) for key in records if key[0] != "arrivals"})
    print(
        "from to stream sent round_trip_min_ms round_trip_median_ms round_trip_p95_ms round_trip_p99_ms "
        "round_trip_max_ms one_way_median_ms one_way_p95_ms one_way_deviation_ms neighbour_correlation "
        "loss_percent loss_runs mean_run longest_run out_of_order drift_us_per_minute"
    )
    for origin, target in pairs:
        if (target, origin, 0) not in records:
            continue
        for stream in (0, 1):
            there = records[origin, target, stream]
            back = records[target, origin, stream]
            rate = there["rate"]
            count = len(there["trips"])
            if origin in kept or target in kept:
                count = int(rate * min(kept.get(origin, 1e9), kept.get(target, 1e9)))
            there_trips, back_trips = there["trips"][:count], back["trips"][:count]
            raw = [
                None if trip == 0 else value
                for trip, value in zip(there_trips, there["outward"])
            ]
            raw_back = [
                None if trip == 0 else value
                for trip, value in zip(back_trips, back["outward"])
            ]
            flat, drift = without_drift(raw, rate)
            flat_back, _ = without_drift(raw_back, back["rate"])
            floor = min(v for v in flat if v is not None)
            trips = sorted(trip for trip in there_trips if trip)
            trips_back = sorted(trip for trip in back_trips if trip)
            # The smallest round trip, seen from either end, split evenly: the floor both directions share.
            half = min(trips[0], trips_back[0]) / 2
            one_way = [
                None if v is None else (v - floor + half) / 100 for v in flat
            ]  # milliseconds
            present = [v for v in one_way if v is not None]
            ordered = sorted(present)
            neighbours = [
                (a, b)
                for a, b in zip(one_way, one_way[1:])
                if a is not None and b is not None
            ]
            mean = statistics.fmean(present)
            variance = statistics.pvariance(present)
            correlation = (
                (
                    sum((a - mean) * (b - mean) for a, b in neighbours)
                    / len(neighbours)
                    / variance
                )
                if variance
                else 0
            )
            arrival = records.get(
                ("arrivals", origin, target, stream), {"missing": [], "out_of_order": 0}
            )
            missing = [number for number in arrival["missing"] if number < count]
            lost = runs(missing)
            print(
                origin,
                target,
                stream,
                len(raw),
                "%.2f" % (trips[0] / 100),
                "%.2f" % (percentile(trips, 0.5) / 100),
                "%.2f" % (percentile(trips, 0.95) / 100),
                "%.2f" % (percentile(trips, 0.99) / 100),
                "%.2f" % (trips[-1] / 100),
                "%.2f" % percentile(ordered, 0.5),
                "%.2f" % percentile(ordered, 0.95),
                "%.3f" % variance**0.5,
                "%.3f" % correlation,
                "%.4f" % (100 * len(missing) / len(raw)),
                len(lost),
                "%.2f" % (sum(lost) / len(lost) if lost else 0),
                max(lost, default=0),
                arrival["out_of_order"],
                "%.1f" % drift,
            )
            if stream == 0:
                previous = ordered[len(ordered) // 2]
                with gzip.open(
                    os.path.join(output, "%s.%s.%s.series.gz" % (origin, target, date)),
                    "wt",
                    compresslevel=9,
                ) as series:
                    series.write(
                        "# one-way delay, milliseconds, one line for each 31.25 ms\n"
                    )
                    for value in one_way:
                        previous = previous if value is None else value
                        series.write("%.1f\n" % previous)


main()
