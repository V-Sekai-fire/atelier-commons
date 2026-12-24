# check_asymmetric.profile -- not a route. One pair whose two directions differ, for long_haul_check.sh: a
# setup that gives both directions one delay must fail against it.
site alpha
site beta
link alpha beta delay_ms 120
link beta alpha delay_ms 30
