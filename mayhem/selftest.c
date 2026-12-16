// Known-answer functional test for libsurvive's device-config parser and config export (built with
// the project's normal flags by mayhem/build.sh; run by mayhem/test.sh). Prints one "PASS <name>" /
// "FAIL <name>" line per check and a final "SELFTEST <passed> <failed>" line that test.sh parses.
#define SURVIVE_ENABLE_FULL_API
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <survive.h>

#include "../src/survive_default_devices.h"
#include "harnesses/fuzz_common.h"
#include "harnesses/fuzz_null_driver.h"

static int passed, failed;
static void check(int ok, const char *name) {
	printf("%s %s\n", ok ? "PASS" : "FAIL", name);
	if (ok)
		passed++;
	else
		failed++;
}

static const char *CONF =
	"{\"device_class\":\"generic_tracker\",\"device_serial_number\":\"LHR-SELFTEST\","
	"\"imu\":{\"acc_bias\":[0.25,-0.5,1.5],\"acc_scale\":[1,1,1],\"gyro_bias\":[0.01,0.02,0.03],"
	"\"gyro_scale\":[1,1,1],\"position\":[0,0,0],\"plus_x\":[1,0,0],\"plus_z\":[0,0,1]},"
	"\"lighthouse_config\":{\"channelMap\":[0,1,2],"
	"\"modelNormals\":[[0,0,1],[0,1,0],[1,0,0]],"
	"\"modelPoints\":[[0.0,0.0,0.0],[0.1,0.0,0.0],[0.0,0.2,0.0]]}}";

int main(void) {
	char *argv[] = {"selftest", "--init-configfile", NO_INIT_CONFIG, "--configfile", "/dev/null",
					"--log", "/dev/null",
					FUZZ_NULL_DRIVER_FLAG, NULL}; // no-op driver: no hardware; survive_close needs a started context
	SurviveContext *ctx = survive_init((int)(sizeof(argv) / sizeof(argv[0])) - 1, argv);
	if (ctx)
		survive_startup(ctx);
	check(ctx != NULL, "survive_init");
	if (!ctx)
		goto out;

	SurviveObject *so = survive_create_device(ctx, "TST", NULL, "T20", NULL);
	check(so != NULL, "create_device");
	if (!so)
		goto out;

	char *buf = strdup(CONF);
	int r = survive_default_config_process(so, buf, (int)strlen(buf));
	check(r == 0, "config_process_rc");
	check(so->sensor_ct == 3, "sensor_ct==3");
	check(so->sensor_locations && fabs(so->sensor_locations[3] - 0.1) < 1e-9 &&
			  fabs(so->sensor_locations[7] - 0.2) < 1e-9,
		  "model_points");
	check(so->sensor_normals && fabs(so->sensor_normals[2] - 1.0) < 1e-9 && fabs(so->sensor_normals[6] - 1.0) < 1e-9,
		  "model_normals");
	// Tracker accelerometer biases are given in milli-g in the HTC config and stored in g.
	check(fabs(so->acc_bias[0] - 0.00025) < 1e-12 && fabs(so->acc_bias[1] + 0.0005) < 1e-12 &&
			  fabs(so->acc_bias[2] - 0.0015) < 1e-12,
		  "acc_bias");
	check(strcmp(so->serial_number, "LHR-SELFTEST") == 0, "serial_number");

	char *exp = survive_export_config(so);
	check(exp && strstr(exp, "generic_tracker") && strstr(exp, "\"acc_bias\": [ 0.000250, -0.000500, 0.001500]") &&
			  strstr(exp, "\"gyro_bias\": [ 0.010000, 0.020000, 0.030000]"), "export_config");
	free(exp);

	survive_add_object(ctx, so);
	survive_close(ctx);
	ctx = NULL;
out:
	printf("SELFTEST %d %d\n", passed, failed);
	return failed ? 1 : 0;
}
