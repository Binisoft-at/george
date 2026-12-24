# Hera fixture (George → Hera fitness file, format v1)

`fitness.json` is the file George writes to `<group.at.binisoft.shared>/George/hera/fitness.json`, byte for
byte: one line, compact, keys sorted, slashes not escaped, **no trailing newline** (the test strips one if an
editor adds it). The format and a reader to copy verbatim:
`Packages/GeorgeCore/Sources/GeorgeCore/HeraFitnessFormat.swift`. Values invented but consistent: three days
of the full score "gfs-1" with the goal `fitness` – 20 Dec. without a body measurement (coverage 80 %), 21 and
22 Dec. with one (85 %). The day scores 71, 72 and 74 show smoothed as 71, 71 and 72; the baseline 68 is given
to the builder.

`HeraFitnessFormatTests.swift` builds the same file from hand-made results (`FitnessScore.heraFile`) and
compares the bytes. When `FitnessScore.version` or the smoothing changes, recompute the days here and update
`scoreVersion`.
