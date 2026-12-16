#!/usr/bin/env bash
# mayhem/build.sh — build libsurvive's fuzz harnesses (sanitized) and its functional tests (normal flags).
# Runs as `mayhem` in /mayhem; re-runnable and offline (Eigen, libusb, libpcap, zlib come from apt).
set -euo pipefail
[ -n "${SOURCE_DATE_EPOCH:-}" ] || unset SOURCE_DATE_EPOCH
: "${SANITIZER_FLAGS=-fsanitize=address,undefined -fno-sanitize-recover=all -fno-omit-frame-pointer}"
: "${DEBUG_FLAGS:=-g -gdwarf-3}"
: "${CC:=clang}" ; : "${CXX:=clang++}" ; : "${LIB_FUZZING_ENGINE:=-fsanitize=fuzzer}"
: "${MAYHEM_JOBS:=$(nproc)}"
: "${COVERAGE_FLAGS=}"
export SANITIZER_FLAGS DEBUG_FLAGS CC CXX LIB_FUZZING_ENGINE MAYHEM_JOBS COVERAGE_FLAGS
cd "$SRC"

# Common configure options. BUILD_STATIC links the drivers/posers/disambiguators as static archives
# that register themselves from link-time constructors, so every binary below links them with
# --whole-archive. DOWNLOAD_EIGEN=OFF: Eigen comes from libeigen3-dev (cnmatrix would clone it).
CMAKE_COMMON=(-DBUILD_STATIC=ON -DBUILD_APPLICATIONS=OFF -DDOWNLOAD_EIGEN=OFF -DUSE_EIGEN=ON
              -DUSE_ASAN=OFF -DUSE_MSAN=OFF -DENABLE_driver_gatt=OFF -DENABLE_driver_openvr=OFF)

# Link a binary against libsurvive + every plugin archive of build tree $1.
# Upstream ships each plugin as its own dlopen()ed .so, so a global symbol two plugins both define stays
# private to each. Linked statically, they collide: poser_mpfit.c and poser_barycentric_svd.c each define a
# different `solve_global_scene`, and the linker would bind MPFIT's call to the SVD one (a crash in every
# global-scene solve). So the plugins are linked from copies in which each such symbol is made local to its
# own archive (objcopy --localize-symbol), which matches the per-.so behaviour. --allow-multiple-definition
# then only covers barycentric_svd.c, which is compiled into both libsurvive and the SVD plugin.
plugin_archives() { # <build dir>: (re)make $1/mayhem-plugins/ and print its archives
  local b="$1" L="$1/mayhem-plugins" a s plugins=() loc=()
  rm -rf "$L"; mkdir -p "$L"
  for a in "$b"/src/lib*.a; do [ "$(basename "$a")" = libsurvive.a ] || plugins+=("$a"); done
  for s in $(for a in "${plugins[@]}"; do nm -g --defined-only "$a" | awk 'NF==3 && $2 ~ /^[TDBR]$/ {print $3}' | sort -u; done | sort | uniq -d); do
    loc+=(--localize-symbol="$s")
  done
  for a in "${plugins[@]}"; do
    cp "$a" "$L/"
    [ "${#loc[@]}" -eq 0 ] || objcopy "${loc[@]}" "$L/$(basename "$a")"
  done
  ls "$L"/*.a
}
link_survive() { # <build dir> <compiler driver + flags...> -- <objects...> -o <out>
  local b="$1"; shift
  local list plugins=()
  list=$(plugin_archives "$b")
  mapfile -t plugins <<< "$list"
  "$@" -Wl,--allow-multiple-definition -Wl,--whole-archive "${plugins[@]}" -Wl,--no-whole-archive \
    "$b/src/libsurvive.a" "$b/redist/libmpfit.a" "$b/libs/cnkalman/src/libcnkalman.a" \
    "$b/libs/cnmatrix/src/libcnmatrix.a" "$b/src/libsurvive.a" \
    -lusb-1.0 -lpcap -lz -lpthread -ldl -lm
}

# 1) The library + plugins, instrumented (ASan+UBSan+SanCov) with DWARF 3.
FUZZ_FLAGS="$SANITIZER_FLAGS -fsanitize=fuzzer-no-link $DEBUG_FLAGS -O1"
cmake -S . -B build-fuzz "${CMAKE_COMMON[@]}" -DCMAKE_BUILD_TYPE=None \
  -DCMAKE_C_FLAGS="$FUZZ_FLAGS" -DCMAKE_CXX_FLAGS="$FUZZ_FLAGS"
cmake --build build-fuzz -j"$MAYHEM_JOBS" --target survive_plugins survive mpfit cnkalman cnmatrix

# 2) Harnesses: libFuzzer binary + standalone reproducer each.
# Compile the harnesses with libsurvive's own include paths and defines, read from CMake's flags.make.
survive_cflags() { # <build dir>
  sed -n -e 's/^C_DEFINES = //p' -e 's/^C_INCLUDES = //p' "$1/src/CMakeFiles/survive.dir/flags.make" | tr '\n' ' '
}
read -r -a HFLAGS <<< "$(survive_cflags build-fuzz) -I$SRC/src"
$CC $SANITIZER_FLAGS $DEBUG_FLAGS -c mayhem/lsan_off.c -o build-fuzz/lsan_off.o
$CC $SANITIZER_FLAGS $DEBUG_FLAGS -c "$STANDALONE_FUZZ_MAIN" -o build-fuzz/standalone_main.o
for h in fuzz_playback fuzz_usbmon_playback fuzz_device_config; do
  $CC $SANITIZER_FLAGS -fsanitize=fuzzer-no-link $DEBUG_FLAGS -O1 "${HFLAGS[@]}" \
    -c "mayhem/harnesses/$h.c" -o "build-fuzz/$h.o"
  link_survive build-fuzz $CXX $SANITIZER_FLAGS $DEBUG_FLAGS $LIB_FUZZING_ENGINE \
    "build-fuzz/$h.o" build-fuzz/lsan_off.o -o "$SRC/$h"
  link_survive build-fuzz $CXX $SANITIZER_FLAGS $DEBUG_FLAGS \
    build-fuzz/standalone_main.o "build-fuzz/$h.o" build-fuzz/lsan_off.o -o "$SRC/$h-standalone"
done

# 2b) The config-file target is an AFL file-input binary (see mayhem/harnesses/fuzz_config.c for why):
#     a second instrumented build of the library with afl-clang-fast, same sanitizers and DWARF 3.
#     CC/CXX are given to CMake from the environment, never as -DCMAKE_<LANG>_COMPILER.
AFL_FLAGS="$SANITIZER_FLAGS $DEBUG_FLAGS -O1"
CC=afl-clang-fast CXX=afl-clang-fast++ cmake -S . -B build-afl "${CMAKE_COMMON[@]}" -DCMAKE_BUILD_TYPE=None \
  -DCMAKE_C_FLAGS="$AFL_FLAGS" -DCMAKE_CXX_FLAGS="$AFL_FLAGS"
cmake --build build-afl -j"$MAYHEM_JOBS" --target survive_plugins survive mpfit cnkalman cnmatrix
read -r -a AFLINC <<< "$(survive_cflags build-afl)"
afl-clang-fast $AFL_FLAGS "${AFLINC[@]}" -c mayhem/harnesses/fuzz_config.c -o build-afl/fuzz_config.o
afl-clang-fast $SANITIZER_FLAGS $DEBUG_FLAGS -c mayhem/lsan_off.c -o build-afl/lsan_off.o
link_survive build-afl afl-clang-fast++ $SANITIZER_FLAGS $DEBUG_FLAGS \
  build-afl/fuzz_config.o build-afl/lsan_off.o -o "$SRC/fuzz_config"

# 3) Functional tests with the project's normal flags: upstream's unit tests, its test_replays recording
#    check, and the known-answer selftest. CMAKE_BUILD_TYPE=None, not Release: Release adds -DNDEBUG, which
#    compiles out the assert()s that several upstream tests (optimizer, barycentric_svd, rotate_angvel)
#    check their results with. -O2 keeps the speed.
#    ENABLE_TESTS would git-clone the replay recordings at configure time unless the directory exists;
#    an empty directory keeps the build offline. test.sh replays the subset vendored in mayhem/replays/.
mkdir -p build-tests/src/test_cases/libsurvive-extras-data
cmake -S . -B build-tests "${CMAKE_COMMON[@]}" -DENABLE_TESTS=ON -DCMAKE_BUILD_TYPE=None \
  -DCMAKE_C_FLAGS="-O2 $COVERAGE_FLAGS" -DCMAKE_CXX_FLAGS="-O2 $COVERAGE_FLAGS"
# lintest (redist/, linmath) and cnmatrix_test (libs/cnmatrix/tests/) are the other two offline ctests
# upstream registers under ENABLE_TESTS; both check results with assert().
UNIT_TESTS=(test-reproject test-check_generated test-barycentric_svd test-optimizer test-rotate_angvel
            test-export_config test-watchman lintest cnmatrix_test)
cmake --build build-tests -j"$MAYHEM_JOBS" --target survive_plugins "${UNIT_TESTS[@]}" test_replays
read -r -a TFLAGS <<< "$(survive_cflags build-tests) -I$SRC/src"
$CC -O2 $COVERAGE_FLAGS "${TFLAGS[@]}" -c mayhem/selftest.c -o build-tests/selftest.o
link_survive build-tests $CXX $COVERAGE_FLAGS build-tests/selftest.o -o build-tests/selftest
# CMake's test_replays has no plugins in a static build (it links only libsurvive); relink its object with them.
link_survive build-tests $CXX $COVERAGE_FLAGS \
  build-tests/src/test_cases/CMakeFiles/test_replays.dir/test_replays.c.o -o build-tests/test_replays
