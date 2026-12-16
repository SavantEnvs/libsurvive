// A no-op device driver for the harnesses that need a started context but no device input.
//
// survive_close crashes (sem_post on a NULL semaphore) unless survive_startup ran, and survive_startup
// loads the HTC Vive USB driver unless some other driver was enabled. This driver is that other driver:
// it registers nothing, reads nothing and never stops, enabled with the "--fuzznull" flag
// (survive_startup derives the flag name from "DriverReg" + suffix, lower-cased).
//
// Why not "--playback /dev/null": upstream survive_add_threaded_driver (src/survive.c) starts the
// driver thread before it returns &keep_running, and DriverRegPlayback only stores that pointer
// afterwards. On an empty recording the thread hits EOF at once and writes "*keepRunning = false"
// through a still-NULL pointer (driver_playback.c:565): a startup race unrelated to the fuzzed data.
#pragma once
#define SURVIVE_ENABLE_FULL_API
#include <survive.h>

#define FUZZ_NULL_DRIVER_FLAG "--fuzznull"

static int fuzz_null_driver_poll(struct SurviveContext *ctx, void *driver) { return 0; }
static int fuzz_null_driver_close(struct SurviveContext *ctx, void *driver) { return 0; }

static int DriverRegFuzzNull(SurviveContext *ctx) {
	survive_add_driver(ctx, NULL, fuzz_null_driver_poll, fuzz_null_driver_close);
	return SURVIVE_DRIVER_NORMAL;
}
REGISTER_LINKTIME(DriverRegFuzzNull)
