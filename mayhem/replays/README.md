Replay recordings for upstream's `test_replays` check (`src/test_cases/test_replays.c`), run by `mayhem/test.sh`.

Copied unchanged from https://github.com/jdavidberger/libsurvive-extras-data (`tests/`, commit
`1d5bdc744743daa3cf15a96489b1e6a7785767e2`, MIT licence in `LICENSE`). That is the repository upstream's
`src/test_cases/CMakeLists.txt` clones at configure time. None of the files is on upstream's
`TEST_EXCLUSION_LIST`. Each `<recording>.json` is the ground-truth config `test_replays` reads next to its recording. Each
`<capture>.pcap.gz.usbdevs` is the USB device listing the usbmon driver reads next to its capture.

- `lh2_test_cal.rec.gz`: text playback, two LH2 base stations. Checks the solved LH poses and the replayed object poses.
- `lh2_test_cal.pcap.gz`: the same scene as a usbmon capture (driver_usbmon then driver_vive). Checks the solved LH poses.
- `wireless-tracker.pcap.gz`: usbmon capture of a wireless tracker. Checks the solved LH poses.
- `tracker-gen2-wired-buttons.pcap.gz`: usbmon capture of a wired Tracker 2.0's buttons. Every
  button and axis event must be one libsurvive knows, and each axis value must be in range.
