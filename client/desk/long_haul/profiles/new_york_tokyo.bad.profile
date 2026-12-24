# new_york_tokyo.bad.profile -- New York and Tokyo, the bad condition, for long_haul.sh.
#
# Every figure is from layers/vsekaiCommons/design/distance.md, by the table named beside it, unless the line
# says "assumed here". A delay is one way, in milliseconds: half of the page's round trip.
#
#   access         50 ms added to each participant's round trip    "The two conditions the budget uses"
#   jitter         30 ms                                           the same table
#   loss           2 percent, each way                              the same table
#   jitter_ms      9.12: the page gives one jitter figure and no distribution. Assumed here: the one-way
#                  delay is normal about the page's delay, and the page's figure is the spread from its 5th
#                  to its 95th percentile, so the standard deviation is the figure divided by 3.29.
#   correlation    25 percent between one delay and the next: assumed here; the page gives none.
#   burst_packets  4 lost in a row on average: assumed here. The page gives a loss rate only, and says
#                  that only a real route shows how loss comes in runs.
#   rate_mbit      5 up from a participant and 20 down to one: assumed here; the page gives no rate.
#   the database   1 ms each way, no jitter, no loss               "The legs", inside one region, 2 ms
#
# The two participants' own pair is here for a path that does not pass the authority (voice by the shortest
# path, proposal 5 of the page). City to city it is 191 ms:
# "The routes", the worst single ping, which the budget's bad row uses.
# With both access links that is 291 ms of round trip. Arithmetic here: two access links, so the
# jitter is the square root of two times one link's and the loss is both links' together.
site new_york
site tokyo
site authority
site database

link authority database delay_ms 1
link database authority delay_ms 1
link new_york tokyo delay_ms 145.5 jitter_ms 12.90 correlation_percent 25 loss_percent 3.96 burst_packets 4 rate_mbit 5
link tokyo new_york delay_ms 145.5 jitter_ms 12.90 correlation_percent 25 loss_percent 3.96 burst_packets 4 rate_mbit 5

# The authority in New York, beside A. "What each participant experiences": rt(A) 52 ms, rt(B) 241 ms.
placement near
link new_york authority delay_ms 26 jitter_ms 9.12 correlation_percent 25 loss_percent 2 burst_packets 4 rate_mbit 5
link authority new_york delay_ms 26 jitter_ms 9.12 correlation_percent 25 loss_percent 2 burst_packets 4 rate_mbit 20
link tokyo authority delay_ms 120.5 jitter_ms 9.12 correlation_percent 25 loss_percent 2 burst_packets 4 rate_mbit 5
link authority tokyo delay_ms 120.5 jitter_ms 9.12 correlation_percent 25 loss_percent 2 burst_packets 4 rate_mbit 20

# The authority in Los Angeles, midway. "What each participant experiences": rt(A) 148 ms, rt(B) 197 ms.
placement midway
link new_york authority delay_ms 74 jitter_ms 9.12 correlation_percent 25 loss_percent 2 burst_packets 4 rate_mbit 5
link authority new_york delay_ms 74 jitter_ms 9.12 correlation_percent 25 loss_percent 2 burst_packets 4 rate_mbit 20
link tokyo authority delay_ms 98.5 jitter_ms 9.12 correlation_percent 25 loss_percent 2 burst_packets 4 rate_mbit 5
link authority tokyo delay_ms 98.5 jitter_ms 9.12 correlation_percent 25 loss_percent 2 burst_packets 4 rate_mbit 20

# The authority in Frankfurt, far from both. "What each participant experiences": rt(A) 140 ms, rt(B) 301 ms.
placement far
link new_york authority delay_ms 70 jitter_ms 9.12 correlation_percent 25 loss_percent 2 burst_packets 4 rate_mbit 5
link authority new_york delay_ms 70 jitter_ms 9.12 correlation_percent 25 loss_percent 2 burst_packets 4 rate_mbit 20
link tokyo authority delay_ms 150.5 jitter_ms 9.12 correlation_percent 25 loss_percent 2 burst_packets 4 rate_mbit 5
link authority tokyo delay_ms 150.5 jitter_ms 9.12 correlation_percent 25 loss_percent 2 burst_packets 4 rate_mbit 20
