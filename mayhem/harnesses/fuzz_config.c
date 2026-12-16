// AFL file-input target: libsurvive's JSON configuration file (survive_init --init-configfile <file>).
//
// Usage: fuzz_config <config.json>
// survive_init reads the file (survive_config.c config_read -> redist/json_helpers.c + jsmn), binds its
// typed values to the context's options and loads each lighthouse's stored calibration and pose
// (config_read_lighthouse); survive_startup then applies the options with a no-op driver
// (fuzz_null_driver.h) as the only driver, and survive_close tears everything down.
//
// Why AFL and not libFuzzer: any config file with no JSON token at all (empty, "\n", " ") hits a known
// upstream heap over-read in json_run_callbacks (json_helpers.c:214). libFuzzer reaches such an input
// on its first mutation and stops there; AFL keeps fuzzing past a crash, so the rest of the config
// parser is still explored while that defect is reported.
#define SURVIVE_ENABLE_FULL_API
#include <stdio.h>
#include <survive.h>

#include "fuzz_null_driver.h"

int main(int argc, char **argv) {
	if (argc != 2) {
		fprintf(stderr, "usage: %s <config.json>\n", argv[0]);
		return 2;
	}
	char *sargv[] = {"fuzz_config",
					 "--init-configfile", argv[1],
					 "--configfile", "/dev/null",
					 "--log", "/dev/null",
					 FUZZ_NULL_DRIVER_FLAG, // no-op driver: no hardware, and survive_close needs a started context
					 NULL};
	int sargc = (int)(sizeof(sargv) / sizeof(sargv[0])) - 1;

	SurviveContext *ctx = survive_init(sargc, sargv);
	if (ctx) {
		survive_startup(ctx);
		survive_close(ctx);
	}
	return 0;
}
