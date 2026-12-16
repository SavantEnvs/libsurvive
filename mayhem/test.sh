#!/usr/bin/env bash
#
# mayhem/test.sh — RUN this repo's OWN functional test suite (already built by mayhem/build.sh).
# exit 0 = pass. EDIT per repo. PATCH-grade oracle: after an agent patches the source, the grader
# rebuilds (build.sh) then runs this. DELETE this file if the repo has no meaningful tests.
#
# IMPORTANT:
#  * Must assert BEHAVIOR/OUTPUT, not just exit status. The oracle has to check asserted values /
#    golden-output diffs / known-answer results — so a PATCH that "fixes" a bug by making the program
#    exit(0) (or any no-op) FAILS here. Running inputs and checking only "exit 0 / didn't crash" is
#    NOT a functional test (it's trivially reward-hackable) — use the project's real assertion suite.
#  * Do NOT build here — mayhem/build.sh already compiled the test suite (with the project's normal
#    flags). This script only RUNS the pre-built tests and reports counts. If the test runner is
#    missing, that's a build.sh bug — fail loudly rather than silently rebuilding.
#  * REQUIRED OUTPUT — a CTRF (https://ctrf.io) summary so Mayhem/the PATCH grader reads the counts:
#      - writes a CTRF JSON report to ${CTRF_REPORT:-$SRC/ctrf-report.json}, and
#      - prints a one-line `CTRF {...}` marker to stdout (same JSON, compact).
#    Only `results.summary` (with tests/passed/failed/pending/skipped/other) is required.
#    Use the emit_ctrf helper below; it computes tests = passed+failed+skipped and sets the exit
#    code (0 iff failed==0). Map your framework's output to passed/failed/skipped.
set -uo pipefail
[ -n "${SOURCE_DATE_EPOCH:-}" ] || unset SOURCE_DATE_EPOCH
: "${MAYHEM_JOBS:=$(nproc)}"   # build parallelism; env-overridable, falls back to nproc (use -j"$MAYHEM_JOBS")
cd "$SRC"

# emit_ctrf <tool> <passed> <failed> [skipped] [pending] [other]
# Writes a CTRF report (file + stdout `CTRF {...}` marker) and returns non-zero iff failed>0.
emit_ctrf() {
  local tool="$1" passed="$2" failed="$3" skipped="${4:-0}" pending="${5:-0}" other="${6:-0}"
  local tests=$(( passed + failed + skipped + pending + other ))
  cat > "${CTRF_REPORT:-$SRC/ctrf-report.json}" <<JSON
{
  "results": {
    "tool": { "name": "$tool" },
    "summary": {
      "tests": $tests,
      "passed": $passed,
      "failed": $failed,
      "pending": $pending,
      "skipped": $skipped,
      "other": $other
    }
  }
}
JSON
  printf 'CTRF {"results":{"tool":{"name":"%s"},"summary":{"tests":%d,"passed":%d,"failed":%d,"pending":%d,"skipped":%d,"other":%d}}}\n' \
    "$tool" "$tests" "$passed" "$failed" "$pending" "$skipped" "$other"
  [ "$failed" -eq 0 ]
}

# Runs (never builds) the suite mayhem/build.sh produced in build-tests/ with the project's normal flags:
#  * upstream's unit tests (src/test_cases: reprojection, generated code, barycentric SVD, optimizer,
#    angular velocity, config export, watchman packet decoding), plus redist's lintest (linmath: pose
#    invert/apply, Kabsch, quaternions, angular velocity) and libs/cnmatrix's cnmatrix_test (the matrix
#    backend) — each binary assert()s its results and returns non-zero on failure;
#  * upstream's test_replays on the recordings in mayhem/replays/ (below);
#  * mayhem/selftest — a known-answer check of the device-config parser and config export, which must
#    print "SELFTEST <passed> <failed>" with every check passing.
B="$SRC/build-tests"
passed=0; failed=0
for t in test-reproject test-check_generated test-barycentric_svd test-optimizer test-rotate_angvel \
         test-export_config test-watchman lintest cnmatrix_test; do
  exe=$(find "$B" -type f -name "$t" -perm -u+x | head -n1)
  if [ -z "$exe" ]; then echo "MISSING $t (build.sh should have built it)"; failed=$((failed+1)); continue; fi
  if (cd "$B" && "$exe" >"/tmp/$t.log" 2>&1); then echo "PASS $t"; passed=$((passed+1));
  else echo "FAIL $t"; tail -n 20 "/tmp/$t.log"; failed=$((failed+1)); fi
done

# Upstream's test_replays (the ctest entries src/test_cases/CMakeLists.txt registers per recording) on the
# recordings vendored in mayhem/replays/ (see its README.md). Each replay runs the recording through the
# playback / usbmon -> driver_vive -> disambiguator -> poser/tracker pipeline. test_replays returns
# non-zero when the solved lighthouse or object poses deviate from the recorded ground truth, when a
# lighthouse is left unsolved, or when an unknown or out-of-range button/axis event appears. A recording with
# a ground-truth .json must also print its lighthouse comparison ("... err: <rot> <pos>").
# LIBSURVIVE_IGNORE_MISMATCH_TESTS=1 would turn pose mismatches into passes, so it is cleared.
unset LIBSURVIVE_IGNORE_MISMATCH_TESTS
R="$SRC/mayhem/replays"
for rec in lh2_test_cal.rec.gz lh2_test_cal.pcap.gz wireless-tracker.pcap.gz tracker-gen2-wired-buttons.pcap.gz; do
  if [ ! -x "$B/test_replays" ] || [ ! -f "$R/$rec" ]; then
    echo "MISSING replay $rec (test_replays or recording)"; failed=$((failed+1)); continue
  fi
  log="/tmp/replay-$rec.log"
  if (cd "$B" && ./test_replays "$R/$rec" >"$log" 2>&1); then rc=0; else rc=$?; fi
  if [ "$rc" -eq 0 ] && { [ ! -f "$R/$rec.json" ] || grep -qE 'err: [0-9.]+ [0-9.]+$' "$log"; }; then
    echo "PASS replay $rec"; passed=$((passed+1))
  else
    echo "FAIL replay $rec (rc=$rc)"; grep -E 'TEST FAILED|err: ' "$log" | tail -n 20; failed=$((failed+1))
  fi
done

if [ -x "$B/selftest" ]; then
  out=$(cd "$B" && ./selftest 2>&1); rc=$?
  echo "$out" | grep -E '^(PASS|FAIL|SELFTEST) '
  line=$(echo "$out" | grep -E '^SELFTEST [0-9]+ [0-9]+$' | tail -n1)
  sp=$(echo "$line" | awk '{print $2}'); sf=$(echo "$line" | awk '{print $3}')
  # Exactly 9 known-answer checks; anything else (no output, fewer checks, rc!=0) is a failure.
  if [ "$rc" -eq 0 ] && [ "${sp:-0}" -eq 9 ] && [ "${sf:-1}" -eq 0 ]; then passed=$((passed+sp));
  else echo "FAIL selftest (rc=$rc, line='$line')"; failed=$((failed+1+${sf:-0})); passed=$((passed+${sp:-0})); fi
else
  echo "MISSING selftest"; failed=$((failed+1))
fi

emit_ctrf "libsurvive-unit+replays+selftest" "$passed" "$failed" 0
