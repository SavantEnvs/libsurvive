// libFuzzer target: the per-device HTC JSON config blob (survive_default_config_process).
//
// Every tracked device (HMD, controller, tracker) ships a JSON config — downloaded over USB/RF by
// driver_vive, or read from a recording's CONFIG line — that libsurvive parses with
// survive_default_config_process: sensor model points/normals, channel map, IMU bias/scale, head and
// IMU poses, device class. That is the exported entry point drivers use for it; the harness creates a
// device the way a driver does (survive_create_device) and hands it the blob.
//
// The blob must be NUL-terminated (the drivers NUL-terminate what they read before parsing), so the
// harness copies the input into a NUL-terminated heap buffer of exactly size+1 bytes.
#define SURVIVE_ENABLE_FULL_API
#include <survive.h>

#include "../../src/survive_default_devices.h"
#include "fuzz_common.h"
#include "fuzz_null_driver.h"

int LLVMFuzzerTestOneInput(const uint8_t *data, size_t size) {
	if (size > INT32_MAX - 1)
		return -1;
	char *argv[] = {"fuzz_device_config",
					"--init-configfile", NO_INIT_CONFIG,
					"--configfile", "/dev/null",
					"--log", "/dev/null",
					FUZZ_NULL_DRIVER_FLAG, // a no-op driver (fuzz_null_driver.h) as the only driver: no hardware, and survive_close needs a started context
					NULL};
	int argc = (int)(sizeof(argv) / sizeof(argv[0])) - 1;

	SurviveContext *ctx = survive_init(argc, argv);
	if (ctx == NULL)
		return 0;
	survive_startup(ctx);

	char *buf = malloc(size + 1);
	memcpy(buf, data, size);
	buf[size] = 0;

	SurviveObject *so = survive_create_device(ctx, "FUZ", NULL, "T20", NULL);
	if (so) {
		// survive_default_config_process takes ownership of the buffer (it stores it in so->conf).
		survive_default_config_process(so, buf, (int)size);
		buf = NULL;
		// Round-trip what was parsed back out, as survive-cli's config export does.
		free(survive_export_config(so));
		survive_add_object(ctx, so);
	}
	free(buf);
	survive_close(ctx);
	return 0;
}
