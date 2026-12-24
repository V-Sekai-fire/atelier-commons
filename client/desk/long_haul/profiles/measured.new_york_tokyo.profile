# measured.new_york_tokyo.profile -- New York and Tokyo over a provider's backbone, replayed from traces.
#
# Not from the distance page: every figure here was measured on 24 December 2026 between temporary machines
# in a deployment platform's regions, over its private network (profiles/measured/README.md). It is the
# backbone a deployment there would see between an edge and an authority. It is not a home connection: there
# is no access link, no rate, and almost no loss. The platform has no region in New York; Ashburn, Virginia,
# about 330 km away, stands for it. Use it with --engine departure, which replays the series.
#
# delay_ms and jitter_ms are the median and the standard deviation of the trace, for the check to compare
# with; the delay a packet gets is the trace's own. Loss is what the trace saw in its half hour, which for
# most pairs is none.
site new_york
site tokyo
site authority
site database

# The database beside the authority: not measured, the distance page's 2 ms round trip inside one region.
link authority database delay_ms 1
link database authority delay_ms 1
link new_york tokyo delay_ms 82.23 jitter_ms 0.21 series measured/virginia.tokyo.2026-12-24.series.gz series_slot_ms 31.25
link tokyo new_york delay_ms 82.35 jitter_ms 0.20 series measured/tokyo.virginia.2026-12-24.series.gz series_slot_ms 31.25

# The authority in Virginia, beside the first participant (1 ms each way, not measured).
placement near
link new_york authority delay_ms 1
link authority new_york delay_ms 1
link tokyo authority delay_ms 82.35 jitter_ms 0.20 series measured/tokyo.virginia.2026-12-24.series.gz series_slot_ms 31.25
link authority tokyo delay_ms 82.23 jitter_ms 0.21 series measured/virginia.tokyo.2026-12-24.series.gz series_slot_ms 31.25

# The authority in San Jose, California, midway.
placement midway
link new_york authority delay_ms 40.57 jitter_ms 0.32 series measured/virginia.san_jose.2026-12-24.series.gz series_slot_ms 31.25
link authority new_york delay_ms 40.76 jitter_ms 0.31 series measured/san_jose.virginia.2026-12-24.series.gz series_slot_ms 31.25
link tokyo authority delay_ms 54.29 jitter_ms 1.35 loss_percent 0.0017 series measured/tokyo.san_jose.2026-12-24.series.gz series_slot_ms 31.25
link authority tokyo delay_ms 52.46 jitter_ms 0.34 series measured/san_jose.tokyo.2026-12-24.series.gz series_slot_ms 31.25

# The authority in Frankfurt, far from both.
placement far
link new_york authority delay_ms 42.51 jitter_ms 0.26 series measured/virginia.frankfurt.2026-12-24.series.gz series_slot_ms 31.25
link authority new_york delay_ms 42.61 jitter_ms 0.23 series measured/frankfurt.virginia.2026-12-24.series.gz series_slot_ms 31.25
link tokyo authority delay_ms 125.46 jitter_ms 0.27 series measured/tokyo.frankfurt.2026-12-24.series.gz series_slot_ms 31.25
link authority tokyo delay_ms 124.98 jitter_ms 0.34 series measured/frankfurt.tokyo.2026-12-24.series.gz series_slot_ms 31.25
