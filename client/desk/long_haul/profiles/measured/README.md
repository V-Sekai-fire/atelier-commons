# Measured routes, 24 December 2026

One-way delay traces between six cities, for `long_haul.sh` to replay (`--engine departure`), and the two
programs that took and reduced them. They sit beside the profiles built from the distance page's figures and
are named apart from them: `measured.*.profile` uses these, and the other profiles use none of this.

## What they are

- Taken on 24 December 2026, from about 06:45 to 07:15 UTC, a Thursday: night in the Americas, morning in
  Europe, afternoon in Asia. One run of 30 minutes.
- Between temporary machines of the smallest shared size, one in each of six regions of the deployment
  platform the project already uses, over that platform's private network between its own machines.
- Each machine ran `route_probe.py` and nothing else. To each of its peers it sent two streams of UDP
  datagrams: 32 a second of 100 bytes, the entity packet's size and the tick's cadence, and 50 a second of 80
  bytes, a 20 ms voice frame. Every datagram was echoed. Each carried its number and its send time, and the
  echo carried the time it arrived.
- `route_series.py` reduced the records to the files here. A file `<from>.<to>.<date>.series.gz` is the
  one-way delay of the 32-a-second stream from one city to another, in milliseconds, one line for each
  31.25 ms. A lost datagram repeats the delay before it.

| City in the file names | Region used             | Stands for                 | How far from it  |
| ---------------------- | ----------------------- | -------------------------- | ---------------- |
| `virginia`             | Ashburn, Virginia       | New York                   | About 330 km     |
| `tokyo`                | Tokyo                   | Tokyo                      | In the city      |
| `london`               | London                  | London                     | In the city      |
| `san_jose`             | San Jose, California    | Los Angeles, midway        | About 490 km     |
| `frankfurt`            | Frankfurt               | Frankfurt, far from both   | In the city      |
| `singapore`            | Singapore               | Singapore, midway          | In the city      |

The platform has no region in New York and none in Australia. Its nearest to Sydney is Singapore, about
6,300 km away, which stands for nothing but itself. So there's no trace of the London and Sydney route here,
only of London's own legs.

## What was measured

The 32-a-second stream. Round trips are by one machine's clock. The one-way figures rest on the assumption
below. Each row is 30 minutes, or the first 18 minutes and 20 seconds where the row has Virginia in it.

| From      | To        | Round trip: least, median, 95th, 99th (ms) | One way: median, deviation (ms) | Lost     | Out of order |
| --------- | --------- | ------------------------------------------ | ------------------------------- | -------- | ------------ |
| Virginia  | Tokyo     | 163.93, 164.25, 164.58, 165.68             | 82.23, 0.21                     | 0        | 0            |
| Tokyo     | Virginia  | 163.97, 164.25, 164.57, 165.62             | 82.35, 0.20                     | 0        | 0            |
| Virginia  | San Jose  | 80.55, 80.97, 81.55, 83.04                 | 40.57, 0.32                     | 0        | 0            |
| San Jose  | Virginia  | 80.46, 80.97, 81.55, 83.07                 | 40.76, 0.31                     | 0        | 0            |
| San Jose  | Tokyo     | 104.12, 106.70, 108.39, 109.05             | 52.46, 0.34                     | 0        | 0            |
| Tokyo     | San Jose  | 104.26, 106.73, 108.42, 109.04             | 54.29, 1.35                     | 1 of 57,600 | 0         |
| Virginia  | Frankfurt | 84.29, 84.58, 85.01, 86.06                 | 42.51, 0.26                     | 0        | 0            |
| Frankfurt | Virginia  | 84.30, 84.54, 84.89, 85.85                 | 42.61, 0.23                     | 0        | 0            |
| Frankfurt | Tokyo     | 249.43, 249.63, 249.94, 251.01             | 124.98, 0.34                    | 0        | 0            |
| Tokyo     | Frankfurt | 249.31, 249.71, 250.07, 251.05             | 125.46, 0.27                    | 0        | 0            |
| London    | Singapore | 161.27, 161.61, 162.05, 163.25             | 81.14, 0.26                     | 2 of 57,600, apart | 0  |
| Singapore | London    | 161.26, 161.59, 162.09, 163.34             | 81.13, 0.37                     | 0        | 0            |
| London    | Virginia  | 90.92, 91.14, 91.51, 92.65                 | 45.80, 0.22                     | 0        | 0            |
| Virginia  | London    | 90.87, 91.19, 91.55, 92.62                 | 45.67, 0.20                     | 0        | 0            |

- The 50-a-second stream agreed with these to about a tenth of a millisecond, and lost 5 datagrams of
  980,000: 4 from London to Singapore, two of them together, and 1 from Tokyo to San Jose.
- The largest round trip was 33 ms over its pair's median. No datagram arrived out of order.
- An ICMP round trip taken after the run, ten pings a pair, agreed: 164.4 ms Virginia to Tokyo, 81.3 to San
  Jose, 84.9 to Frankfurt, 91.5 to London, 108.7 Tokyo to San Jose, 250.0 Tokyo to Frankfurt, and 161.7
  London to Singapore.
- Tokyo and San Jose is the one pair with structure: its round trip moves between about 104 and 109 ms, and
  from Tokyo the delay wanders slowly, with a deviation of 1.35 ms and neighbouring samples alike (0.93).

## How the one-way delay was taken

Two machines' clocks differ, so a one-way delay isn't measured outright. What is measured is the round trip,
by the sender's clock, and for each direction the far machine's arrival time less the send time, which is the
one-way delay plus the difference of the two clocks. The difference is taken to be the one that makes the
smallest delay the same in both directions, and its drift over the run, up to 47 microseconds a minute, is
taken out as a straight line through each minute's minimum. So the two directions of a pair share one floor
by assumption, and differ in everything above it.

## The Virginia machine stalled

From 22 to 27.5 minutes into the run, the machine in Virginia stopped keeping up: it lost about one datagram
in nine of what it sent to all four of its peers at once, in the same runs, and its echoes came back up to
half a second late. The other machines' pairs with each other were untouched in those minutes. That's the
machine, not a route: it had four peers where the others had one to three, on a shared processor. So every
row with Virginia in it uses the first 18 minutes and 20 seconds only, and no figure here is taken from the
stall. Why it stalled then and not earlier wasn't found.

## What they are evidence of, and what they aren't

- They're a provider's backbone between its own regions: what a deployment on that platform would see between
  an edge and an authority. Their jitter is a third of a millisecond, and their loss is under one in ten
  thousand.
- They aren't a home connection in any of these cities. There's no access link in them, no wireless hop, and
  no rate. The public-internet figures of the distance page stay as the other reference, and the profiles
  built from that page keep their access link, jitter, and loss.
- They're half an hour of one day. A run of 24 hours would add the daily swing, the rare runs of loss that a
  half hour holds two or three of, and a route change such as the one Tokyo and San Jose hints at.
- The delay floor of a pair is split evenly between its two directions by assumption. A route that's longer
  one way than the other would not show.

## What it cost

Six machines of the smallest shared size for 42 minutes, and two short false starts: about 4.5 machine-hours.
At the platform's published price for that size, US$2.19 a month in its cheapest regions, that's about
1.4 US cents, and more where a region's price is higher. The probes moved about 0.56 GB between regions on
the private network, which at the published US$0.006 to US$0.015 a gigabyte is under one cent. This is
arithmetic, not a bill.

## To take them again

```
python3 route_probe.py <own_city> <start_epoch_seconds> 1800 9000 <city>=<host> ...   # on each machine
python3 route_series.py <directory of the machines' files> <output directory> <date> [<city>=<seconds>]
```

Give each machine fewer peers than four, or a larger size than the smallest.
