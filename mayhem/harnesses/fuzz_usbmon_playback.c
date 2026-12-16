// libFuzzer target: libsurvive's USB capture replay (survive-cli --usbmon-playback <capture.pcap>).
//
// driver_usbmon replays a usbmon/USBPcap libpcap capture of a Vive/Index device's USB traffic and feeds
// every packet to driver_vive's packet parsers (light captures, IMU, watchman/RF, buttons, the chunked
// zlib device-config download), then the tracking pipeline. Playback also reads the side file
// "<capture>.usbdevs" (one "<vid> <pid> <bus> <addr> <codename>" line per USB device in the capture).
//
// Input layout: a 2-byte little-endian length L, then L bytes of .usbdevs text, then the pcap capture.
// Inputs shorter than the 2-byte header are rejected (-1): they carry no capture at all.
#define SURVIVE_ENABLE_FULL_API
#include <survive.h>

#include "fuzz_common.h"

int LLVMFuzzerTestOneInput(const uint8_t *data, size_t size) {
	if (size < 2)
		return -1;
	size_t devs_len = (size_t)data[0] | ((size_t)data[1] << 8);
	data += 2;
	size -= 2;
	if (devs_len > size)
		devs_len = size;

	char path[4096];
	fuzz_write_tmp(path, sizeof(path), ".pcap", data + devs_len, size - devs_len);
	char devs_path[4200];
	snprintf(devs_path, sizeof(devs_path), "%s.usbdevs", path);
	FILE *f = fopen(devs_path, "wb");
	if (f == NULL) {
		perror("fopen usbdevs");
		abort();
	}
	fwrite(data, 1, devs_len, f);
	fclose(f);

	char *argv[] = {"fuzz_usbmon_playback",
					"--usbmon-playback", path,
					"--playback-factor", "0",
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
	unlink(devs_path);
	unlink(path);
	return 0;
}
