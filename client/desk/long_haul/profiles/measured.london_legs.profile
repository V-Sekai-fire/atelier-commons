# measured.london_legs.profile -- London's legs over a provider's backbone, replayed from traces.
#
# Not from the distance page, and not the London and Sydney route: the deployment platform the traces were
# taken on has no region in Australia, and its nearest, Singapore, is about 6,300 km from Sydney. So this
# profile has the first participant's leg only, for two of the page's placements, measured on 24 December
# 2026 (profiles/measured/README.md). The far participant's leg stays with london_sydney.*.profile. It is a
# backbone between data centers: no access link, no rate, and almost no loss. Use it with --engine departure.
site london
site authority
site database

link authority database delay_ms 1
link database authority delay_ms 1

# The authority in Singapore, the page's midway placement.
placement midway
link london authority delay_ms 81.14 jitter_ms 0.26 loss_percent 0.0035 series measured/london.singapore.2026-12-24.series.gz series_slot_ms 31.25
link authority london delay_ms 81.13 jitter_ms 0.37 series measured/singapore.london.2026-12-24.series.gz series_slot_ms 31.25

# The authority in Virginia, for the page's placement in New York, far from both.
placement far
link london authority delay_ms 45.80 jitter_ms 0.22 series measured/london.virginia.2026-12-24.series.gz series_slot_ms 31.25
link authority london delay_ms 45.67 jitter_ms 0.20 series measured/virginia.london.2026-12-24.series.gz series_slot_ms 31.25
