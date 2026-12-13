#!/usr/bin/env bash
#
# mayhem/test.sh — run upstream's own regression suite (testing/runtests.py) against the oracle
# doxygen that mayhem/build.sh built in build-oracle/. Each numbered test in testing/ runs doxygen
# and diffs its XML output against the committed reference XML (xmllint-normalized), so a neutered
# doxygen fails every test. Counts come from the runner's TAP-style "ok - " / "not ok - " lines.
set -uo pipefail
[ -n "${SOURCE_DATE_EPOCH:-}" ] || unset SOURCE_DATE_EPOCH
: "${MAYHEM_JOBS:=$(nproc)}"
cd "$SRC"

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

DOXYGEN="$SRC/build-oracle/bin/doxygen"
if [ ! -x "$DOXYGEN" ]; then
  echo "test.sh: $DOXYGEN missing — run mayhem/build.sh first" >&2
  emit_ctrf doxygen-runtests 0 1
  exit 1
fi

out=$(mktemp -d "${TMPDIR:-/tmp}/doxytest.XXXXXX")
log="$out/runtests.log"
: > "$log"
rc=0
# runtests.py copies testing/dtd into its cwd, so each pass runs from its own dir under $out.
runtests() {
  local dir="$out/$1"; shift
  mkdir -p "$dir"
  (cd "$dir" && python3 "$SRC/testing/runtests.py" --pool "$MAYHEM_JOBS" \
    --doxygen "$DOXYGEN" --inputdir "$SRC/testing" --outputdir "$dir" "$@") >> "$log" 2>&1 || rc=1
}
# Pass 1: every test's XML output diffed against its committed reference.
# 012_cite needs perl + bibtex (CITE_BIB_FILES runs external tools), which the image does not ship.
runtests xml --xml --exclude_id 12
# Pass 2: the other output checks upstream CI runs (build_cmake.yml TEST_FLAGS, minus --pdf, which needs
# LaTeX): XML/XHTML/DocBook validated by xmllint --nonet against the shipped schemas, the RTF link check,
# man pages. 028_formula also renders its formulas with LaTeX for HTML, so it is in pass 1 only.
runtests formats --xmlxsd --xhtml --qhp --docbook --rtf --man --exclude_id 12 28
cat "$log"
passed=$(grep -c '^ok - ' "$log")
failed=$(grep -c '^not ok - ' "$log")
# A runner that crashed or ran nothing is a failure, not a pass.
if [ "$passed" -eq 0 ] || { [ "$rc" -ne 0 ] && [ "$failed" -eq 0 ]; }; then
  failed=$(( failed + 1 ))
fi
rm -rf "$out"
emit_ctrf doxygen-runtests "$passed" "$failed"
