// libFuzzer target: libsurvive's text recording playback (survive-cli --playback <file>).
//
// The input is a recording as written by `survive-cli --record`: one event per line,
// "<time> <device> <op> ...", e.g. CONFIG (the device's HTC JSON config), L/R raw light captures,
// B/Y/W sweeps and syncs, I/i IMU samples, LH_POSE, POSE, EXTERNAL_POSE, ... (driver_playback.c
// playback_pump_msg). Replaying it drives device-config parsing, the light disambiguator, OOTX
// decoding, the Kalman trackers and the MPFIT poser — the same pipeline a live device feeds.
#define SURVIVE_ENABLE_FULL_API
#include <survive.h>

#include "fuzz_common.h"

int LLVMFuzzerTestOneInput(const uint8_t *data, size_t size) {
	char path[4096];
	// ".rec": driver_playback hands any file name containing ".pcap" to the usbmon driver instead.
	fuzz_write_tmp(path, sizeof(path), ".rec", data, size);

	char *argv[] = {"fuzz_playback",
					"--playback", path,
					"--playback-factor", "0", // replay as fast as possible (no real-time sleeps)
					"--init-configfile", NO_INIT_CONFIG,
					"--configfile", "/dev/null",
					"--no-threaded-posers",
					"--no-gss-threaded",
					"--log", "/dev/null",
					NULL};
	int argc = (int)(sizeof(argv) / sizeof(argv[0])) - 1;

	SurviveContext *ctx = survive_init(argc, argv);
	if (ctx) {
		if (survive_startup(ctx) == 0) {
			while (survive_poll(ctx) == 0) {
			}
		}
		survive_close(ctx);
	}
	unlink(path);
	return 0;
}
