// Shared helpers for the libsurvive fuzz harnesses.
//
// libsurvive reads its untrusted inputs from FILES named on the command line (survive_init argv):
// --playback <recording>, --usbmon-playback <capture.pcap> (and the device config blob inside them). The harnesses
// therefore stage the fuzz input as a scratch file under $TMPDIR (mkstemps, so each input gets its own
// file and the suffix the library dispatches on is kept) and drive the library through its public API
// (survive_init / survive_startup / survive_poll / survive_close), exactly like survive-cli does.
//
// State kept across inputs: none on purpose. Every input gets a fresh SurviveContext that is closed
// (survive_close) before returning; the config file written back on close goes to /dev/null.
#pragma once

// Initial config for the targets that do not fuzz it: a file that does not exist, so survive_init starts
// from the built-in defaults. (Not /dev/null: an EMPTY config file makes json_run_callbacks read past
// jsmn's empty token pool: an upstream defect the config target finds, not one to hit on every input.)
#define NO_INIT_CONFIG "libsurvive-fuzz-no-such-init-config.json"
#include <errno.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

// Writes buf to a fresh scratch file "<TMPDIR>/libsurvive-fuzz-XXXXXX<suffix>"; path receives the name.
static int fuzz_write_tmp(char *path, size_t path_len, const char *suffix, const uint8_t *buf, size_t len) {
	const char *dir = getenv("TMPDIR");
	if (dir == NULL || *dir == 0)
		dir = "/tmp";
	snprintf(path, path_len, "%s/libsurvive-fuzz-XXXXXX%s", dir, suffix);
	int fd = mkstemps(path, (int)strlen(suffix));
	if (fd < 0) {
		perror("mkstemps");
		abort();
	}
	size_t off = 0;
	while (off < len) {
		ssize_t w = write(fd, buf + off, len - off);
		if (w < 0) {
			if (errno == EINTR)
				continue;
			perror("write");
			abort();
		}
		off += (size_t)w;
	}
	close(fd);
	return 0;
}
