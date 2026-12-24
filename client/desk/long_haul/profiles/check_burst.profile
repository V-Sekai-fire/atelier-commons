# check_burst.profile -- not a route. Loss heavy enough to count its runs in a minute, for long_haul_check.sh:
# one packet in ten lost, five in a row on average. Loss that falls on each packet by itself at the same rate
# comes in runs of 1.1, and must fail against it.
site alpha
site beta
link alpha beta delay_ms 20 loss_percent 10 burst_packets 5
link beta alpha delay_ms 20
