# new_york_tokyo.typical.profile -- New York and Tokyo, the typical condition, for long_haul.sh.
#
# Every figure is from layers/vsekaiCommons/design/distance.md, by the table named beside it, unless the line
# says "assumed here". A delay is one way, in milliseconds: half of the page's round trip.
#
#   access         15 ms added to each participant's round trip    "The two conditions the budget uses"
#   jitter         5 ms                                           the same table
#   loss           0.1 percent, each way                              the same table
#   jitter_ms      1.52: the page gives one jitter figure and no distribution. Assumed here: the one-way
#                  delay is normal about the page's delay, and the page's figure is the spread from its 5th
#                  to its 95th percentile, so the standard deviation is the figure divided by 3.29.
#   correlation    25 percent between one delay and the next: assumed here; the page gives none.
#   burst_packets  2 lost in a row on average: assumed here. The page gives a loss rate only, and says
#                  that only a real route shows how loss comes in runs.
#   rate_mbit      20 up from a participant and 100 down to one: assumed here; the page gives no rate.
#   the database   1 ms each way, no jitter, no loss               "The legs", inside one region, 2 ms
#
# The two participants' own pair is here for a path that does not pass the authority (voice by the shortest
# path, proposal 5 of the page). City to city it is 174 ms:
# "The routes", the latest run.
# With both access links that is 204 ms of round trip. Arithmetic here: two access links, so the
# jitter is the square root of two times one link's and the loss is both links' together.
site new_york
site tokyo
site authority
site database

link authority database delay_ms 1
link database authority delay_ms 1
link new_york tokyo delay_ms 102 jitter_ms 2.15 correlation_percent 25 loss_percent 0.1999 burst_packets 2 rate_mbit 20
link tokyo new_york delay_ms 102 jitter_ms 2.15 correlation_percent 25 loss_percent 0.1999 burst_packets 2 rate_mbit 20

# The authority in New York, beside A. "What each participant experiences": rt(A) 17 ms, rt(B) 189 ms.
placement near
link new_york authority delay_ms 8.5 jitter_ms 1.52 correlation_percent 25 loss_percent 0.1 burst_packets 2 rate_mbit 20
link authority new_york delay_ms 8.5 jitter_ms 1.52 correlation_percent 25 loss_percent 0.1 burst_packets 2 rate_mbit 100
link tokyo authority delay_ms 94.5 jitter_ms 1.52 correlation_percent 25 loss_percent 0.1 burst_packets 2 rate_mbit 20
link authority tokyo delay_ms 94.5 jitter_ms 1.52 correlation_percent 25 loss_percent 0.1 burst_packets 2 rate_mbit 100

# The authority in Los Angeles, midway. "What each participant experiences": rt(A) 82 ms, rt(B) 115 ms.
placement midway
link new_york authority delay_ms 41 jitter_ms 1.52 correlation_percent 25 loss_percent 0.1 burst_packets 2 rate_mbit 20
link authority new_york delay_ms 41 jitter_ms 1.52 correlation_percent 25 loss_percent 0.1 burst_packets 2 rate_mbit 100
link tokyo authority delay_ms 57.5 jitter_ms 1.52 correlation_percent 25 loss_percent 0.1 burst_packets 2 rate_mbit 20
link authority tokyo delay_ms 57.5 jitter_ms 1.52 correlation_percent 25 loss_percent 0.1 burst_packets 2 rate_mbit 100

# The authority in Frankfurt, far from both. "What each participant experiences": rt(A) 101 ms, rt(B) 252 ms.
placement far
link new_york authority delay_ms 50.5 jitter_ms 1.52 correlation_percent 25 loss_percent 0.1 burst_packets 2 rate_mbit 20
link authority new_york delay_ms 50.5 jitter_ms 1.52 correlation_percent 25 loss_percent 0.1 burst_packets 2 rate_mbit 100
link tokyo authority delay_ms 126 jitter_ms 1.52 correlation_percent 25 loss_percent 0.1 burst_packets 2 rate_mbit 20
link authority tokyo delay_ms 126 jitter_ms 1.52 correlation_percent 25 loss_percent 0.1 burst_packets 2 rate_mbit 100
