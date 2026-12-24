# Trim silence

`sh harness/trim-silence/build.sh` runs two offline checks without an output device.
The macOS DSP check reconstructs cuts from the output and checks speech, music beds,
crossfades, the reported clock, short queues, bypass, draining, seeks and forbidden
render calls. The Catalyst check drives the production mixer chain and player hooks
with a test clock, native episode rates, speed edits, pauses, seeks, network stalls,
late reports and Connect handoff.
