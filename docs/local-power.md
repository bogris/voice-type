# Local dictation and power on M5 Pro

Measured on 1 January 2027, macOS 27.3.1, 48 GB, on AC power. On this Mac `sysctl hw.perflevel0 hw.perflevel1` reports five Super cores and ten Performance cores. [Apple describes the two groups here](https://www.apple.com/newsroom/2026/03/apple-debuts-m5-pro-and-m5-max-to-supercharge-the-most-demanding-pro-workflows/). macOS assigns threads. A background QoS request cannot guarantee a particular core.

## What changed

- A sample of the idle app showed the inference worker asleep and a separate Metal thread calling `usleep`. The [whisper.cpp v1.9.6 residency loop](https://github.com/ggml-org/whisper.cpp/blob/v1.9.6/ggml/src/ggml-metal/ggml-metal-device.m#L893-L940) wakes every 5 ms, even after it stops requesting residency. The app sets `GGML_METAL_NO_RESIDENCY=1` before loading Whisper. Metal still runs the model. Recheck this flag and the idle trace on the next backend upgrade.
- The app uses background QoS for local inference and word timing. The keyboard and audio paths retain their existing priority. Four threads and the q8_0 model stay the same.
- Each preview uses up to the latest 12 seconds of audio. No new samples or a new peak below 0.002 skips preview inference. The app checks for new audio every 0.5 seconds while no preview is running. It needs at least 0.8 seconds of audio for the first preview, regardless of power source or Low Power Mode. Serious or critical thermal pressure suspends previews. The final pass still sees the complete recording and makes its own language decision.
- Restoring the standard model triggers a retry on the existing two-second housekeeping tick. The check runs only while waiting for the model. The installer checks the full SHA-256. The running app checks file type, size and magic, which cannot detect every kind of corruption.

## Measurement method

For idle, take two samples of `proc_pid_rusage(RUSAGE_INFO_V6)` on the installed launchd PID 30 seconds apart. Keep the menu closed and do not dictate. Compare the deltas in `ri_interrupt_wkups`, user plus system time and `ri_energy_nj`. An interrupt wakeup is a process counter. It does not imply the entire chip woke from sleep.

The original app registered 5,047 interrupt wakeups, 52.93 ms CPU and 8.73 mJ in 30 seconds. The first optimized build registered 40 wakeups, 10.65 ms CPU and 2.50 mJ. The final installed build registered 48 wakeups, 13.98 ms CPU and 2.50 mJ. The latter run overlapped a separate synthetic speech check.

For inference, use a temporary release harness linked to the app's InferenceWorker and WhisperEngine. Warm on half a second of silence, then run the Romanian and English synthetic phrases from [compare-local.swift](../native/scripts/compare-local.swift) twice each through beginFinal, run and endFinal. Use automatic language, no prompt and the same model for all runs. Alternate blocks in the order A, B, C, C, B, A with one benchmark process at a time. A uses the original user-initiated worker with residency, B the shipped background worker without residency, C user-initiated without residency. Eight decodes per configuration produced the same words, including Romanian diacritics.

| Per clip | A | B | C |
| --- | ---: | ---: | ---: |
| Mean kernel P time, ms | 31.09 | 6.97 | 27.75 |
| Mean total CPU time, ms | 36.82 | 65.09 | 38.94 |
| Mean process energy estimate, mJ | 61.60 | 35.47 | 58.60 |
| Median elapsed time, ms | 1124 | 1087.5 | 1055 |

P time sums `ri_user_ptime` and `ri_system_ptime` converted with the Mach timebase. It provides a scheduling signal, without identifying individual cores. CPU time rose while the energy estimate fell. The estimate excludes whole-device battery costs such as the display and does not measure total GPU energy.

## Limits

With two benchmark contexts loaded at once under changing system load, B took 2.09 s median versus 1.62 s for A, and the energy estimate rose to 59 mJ versus 41 mJ. One of the temporary workers also encountered a ggml residency assertion at teardown after returning its results. The single-process comparison uses the app's immediate exit path. These short runs establish no universal latency improvement. Test long dictations under memory pressure and on battery before making battery-life claims. Automated tests simulate power conditions and handover. They do not operate the microphone, keyboard or clipboard.
