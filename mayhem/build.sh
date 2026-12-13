#!/usr/bin/env bash
#
# mayhem/build.sh — builds doxygen twice:
#   build-fuzz/   ASan+UBSan (halting) + SanCov, DWARF 3 → build-fuzz/bin/doxyfuzz, the file-input
#                 fuzz target (doxygen's own main behind mayhem/doxyfuzz/doxyfuzz_main.cpp)
#   build-oracle/ upstream's normal Release flags → build-oracle/bin/doxygen, run by mayhem/test.sh
#                 against upstream's testing/ suite
# Both build dirs match upstream's .gitignore (/build*), so `git clean -ffdX` removes them.
# Every dependency is bundled in deps/ upstream; nothing is fetched (air-gapped re-run safe).
set -euo pipefail
[ -n "${SOURCE_DATE_EPOCH:-}" ] || unset SOURCE_DATE_EPOCH

: "${SANITIZER_FLAGS=-fsanitize=address,undefined -fno-sanitize-recover=all -fno-omit-frame-pointer}"
: "${DEBUG_FLAGS:=-g -gdwarf-3}"
: "${CC:=clang}" ; : "${CXX:=clang++}" ; : "${LIB_FUZZING_ENGINE:=-fsanitize=fuzzer}"
: "${MAYHEM_JOBS:=$(nproc)}"
: "${COVERAGE_FLAGS=}"
export SANITIZER_FLAGS DEBUG_FLAGS CC CXX LIB_FUZZING_ENGINE MAYHEM_JOBS COVERAGE_FLAGS

cd "$SRC"

# SanCov edge instrumentation, scoped to doxygen's input parsers by mayhem/sancov_scope.cmake (the
# sanitizer runtime supplies the coverage callbacks; without a sanitizer there is none to link).
# Everything is still built with ASan+UBSan; only coverage is scoped, so the startup, config, deps
# and output-generator code does not fill Mayhem's coverage map.
COV_FLAGS=""
[ -n "$SANITIZER_FLAGS" ] && COV_FLAGS="-fsanitize=fuzzer-no-link"
FUZZ_FLAGS="-O1 $SANITIZER_FLAGS $DEBUG_FLAGS"

# 1) Sanitized fuzz build. CMAKE_BUILD_TYPE=None: only our flags, no -DNDEBUG, so doxygen's assert()s
#    and its asserting code paths (e.g. src/docparser_p.h AutoNodeStack) stay in. Not empty: the bundled
#    spdlog (deps/spdlog/CMakeLists.txt) force-sets an empty build type to Release (-O3 -DNDEBUG) for the
#    whole tree. Not Release (LTO, NDEBUG) and not Debug (turns on doxygen's tracing, src/CMakeLists.txt).
cmake -S . -B build-fuzz \
  -DCMAKE_BUILD_TYPE=None \
  -DCMAKE_INTERPROCEDURAL_OPTIMIZATION=OFF \
  -DCMAKE_PROJECT_doxygen_INCLUDE="$SRC/mayhem/sancov_scope.cmake" \
  -DDOXYFUZZ_SANCOV_FLAGS="$COV_FLAGS" \
  -DCMAKE_C_FLAGS="$FUZZ_FLAGS" \
  -DCMAKE_CXX_FLAGS="$FUZZ_FLAGS"
cmake --build build-fuzz -j"$MAYHEM_JOBS" --target doxygen

# 2) doxyfuzz = doxygen relinked with its main() renamed and our argv wrapper in front. Reuse
#    CMake's own link line for the doxygen target so the library list stays upstream's.
obj=build-fuzz/src/CMakeFiles/doxygen.dir/main.cpp.o
llvm-objcopy --redefine-sym main=doxygen_original_main "$obj" build-fuzz/doxygen_main_renamed.o
$CXX $FUZZ_FLAGS -DDOXYFUZZ_CFG_DIR="\"$SRC/mayhem/doxyfuzz\"" -c mayhem/doxyfuzz/doxyfuzz_main.cpp -o build-fuzz/doxyfuzz_main.o
$CXX $FUZZ_FLAGS -c mayhem/lsan_off.cc -o build-fuzz/lsan_off.o
link=$(cat build-fuzz/src/CMakeFiles/doxygen.dir/link.txt)
link=${link//CMakeFiles\/doxygen.dir\/main.cpp.o/$SRC/build-fuzz/doxygen_main_renamed.o $SRC/build-fuzz/doxyfuzz_main.o $SRC/build-fuzz/lsan_off.o}
link=${link//-o ..\/bin\/doxygen /-o ..\/bin\/doxyfuzz }
(cd build-fuzz/src && eval "$link")
test -x build-fuzz/bin/doxyfuzz

# 3) Oracle build with upstream's normal flags (Release, LTO off to keep the link fast).
cmake -S . -B build-oracle \
  -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_INTERPROCEDURAL_OPTIMIZATION=OFF \
  -DCMAKE_C_FLAGS="$COVERAGE_FLAGS" \
  -DCMAKE_CXX_FLAGS="$COVERAGE_FLAGS"
cmake --build build-oracle -j"$MAYHEM_JOBS" --target doxygen
test -x build-oracle/bin/doxygen
