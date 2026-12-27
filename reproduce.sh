#!/bin/sh
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Drake Stapleton <drake@aienos.com>
#
# Reproduces the Omega 2.1.0 vs FTLC vs GCC benchmark suite, compiler self-build
# fixpoint check, Track A (c-track/emit_c_bench.om), Track B selftests & timed
# runs, and pure-Omega SVG chart generation on AArch64 or x86-64 Linux.
set -eu

REPO_ROOT="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
ARCH="$(uname -m)"
OS="$(uname -s)"

if [ "$OS" != "Linux" ]; then
  echo "ERROR: reproduce.sh expects Linux (got $OS)" >&2
  exit 2
fi

case "$ARCH" in
  aarch64|arm64)
    OM_TARGET="a64linux"
    DEFAULT_OMC="$HOME/work/ftlc-bench-env/bin/omc-2.1.0-a64"
    DEFAULT_FTLC="$HOME/work/ftlc-bench-env/bin/ftlc-a64-linux"
    ;;
  x86_64|amd64)
    OM_TARGET="x86linux"
    DEFAULT_OMC="$HOME/work/ftlc-bench-env/bin/omc-2.1.0-x86_64"
    DEFAULT_FTLC="$HOME/work/ftlc-bench-env/bin/ftlc-x64-linux"
    ;;
  *)
    echo "ERROR: unsupported architecture: $ARCH" >&2
    exit 2
    ;;
esac

OMC_BIN="${OMC_BIN:-$DEFAULT_OMC}"
OMC_SRC="${OMC_SRC:-$HOME/work/ftlc-bench-env/src/omc-2.1.0.om}"
FTLC_BIN="${FTLC_BIN:-$DEFAULT_FTLC}"
DATA_DIR="${DATA_DIR:-$HOME/work/ftlc-bench-env/data}"
BUILD_DIR="${BUILD_DIR:-$REPO_ROOT/build/repro-$ARCH}"
PIN_CPU="${PIN_CPU:-}"

MODE="all"
if [ "$#" -gt 0 ]; then
  MODE="$1"
fi

usage() {
  cat <<'EOF'
Usage: sh reproduce.sh [MODE]

Modes:
  all         Run compiler info, self-build fixpoint, Track B selftests, Track A, Track B, and charts (default)
  info        Print host environment, virtualization detection, and compiler SHA-256 digests
  self-build  Run Omega 2.1.0 two-stage self-build fixpoint check and timing
  selftest    Compile all 8 Track B Pure-Omega kernels and run --selftest on each
  track-a     Emit and verify 5 Track A identical-C99 benchmarks across GCC, FTLC, and omc --mode c
  track-b     Compile and run timed Track B Pure-Omega benchmarks
  charts      Compile tools/charts.om, run its selftest, and regenerate SVG charts in charts/

Environment overrides:
  OMC_BIN     Path to omc 2.1.0 binary
  OMC_SRC     Path to omc-2.1.0.om source
  FTLC_BIN    Path to ftlc binary
  DATA_DIR    Path to benchmark dataset directory
  BUILD_DIR   Output directory for temporary binaries
  PIN_CPU     Optional CPU core index for taskset -c (e.g. PIN_CPU=5)
EOF
}

if [ "$MODE" = "-h" ] || [ "$MODE" = "--help" ]; then
  usage
  exit 0
fi

sha256_file() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$1" | awk '{print $1}'
  else
    shasum -a 256 "$1" | awk '{print $1}'
  fi
}

run_pinned() {
  if [ -n "$PIN_CPU" ] && command -v taskset >/dev/null 2>&1; then
    taskset -c "$PIN_CPU" "$@"
  else
    "$@"
  fi
}

require_omc() {
  if [ ! -x "$OMC_BIN" ]; then
    echo "ERROR: omc binary not found or not executable at $OMC_BIN" >&2
    echo "Set OMC_BIN=/path/to/omc and retry." >&2
    exit 1
  fi
}

step_info() {
  echo "=== Host Environment ==="
  echo "utc_date: $(date -u +%Y-%m-%dT%H:%M:%SZ)"
  echo "uname: $(uname -a)"
  echo "arch: $ARCH (om_target=$OM_TARGET)"
  if command -v systemd-detect-virt >/dev/null 2>&1; then
    virt="$(systemd-detect-virt 2>/dev/null || true)"
    echo "virt: ${virt:-none}"
  else
    echo "virt: unknown"
  fi
  if [ -x "$OMC_BIN" ]; then
    echo "omc_bin: $OMC_BIN"
    echo "omc_sha256: $(sha256_file "$OMC_BIN")"
  else
    echo "omc_bin: MISSING ($OMC_BIN)"
  fi
  if [ -f "$OMC_SRC" ]; then
    echo "omc_src: $OMC_SRC"
    echo "omc_src_sha256: $(sha256_file "$OMC_SRC")"
  fi
  if [ -x "$FTLC_BIN" ]; then
    echo "ftlc_bin: $FTLC_BIN"
    echo "ftlc_sha256: $(sha256_file "$FTLC_BIN")"
  else
    echo "ftlc_bin: MISSING ($FTLC_BIN)"
  fi
  if command -v gcc >/dev/null 2>&1; then
    echo "gcc: $(gcc --version | head -n 1)"
  fi
}

step_self_build() {
  require_omc
  if [ ! -f "$OMC_SRC" ]; then
    echo "SKIP self-build: OMC_SRC not found at $OMC_SRC" >&2
    return 0
  fi
  mkdir -p "$BUILD_DIR/self-build"
  echo "=== Omega 2.1.0 Self-Build Fixpoint ($OM_TARGET) ==="
  run_pinned /usr/bin/time -f "stage1 wall=%es maxrss=%MKB" \
    sh -c '"$1" --target "$2" < "$3" > "$4"' _ \
    "$OMC_BIN" "$OM_TARGET" "$OMC_SRC" "$BUILD_DIR/self-build/omc-stage1"
  chmod +x "$BUILD_DIR/self-build/omc-stage1"
  if [ "$OM_TARGET" = "a64linux" ]; then
    run_pinned /usr/bin/time -f "stage2 wall=%es maxrss=%MKB" \
      sh -c '"$1" < "$2" > "$3"' _ \
      "$BUILD_DIR/self-build/omc-stage1" "$OMC_SRC" "$BUILD_DIR/self-build/omc-stage2"
  else
    run_pinned /usr/bin/time -f "stage2 wall=%es maxrss=%MKB" \
      sh -c '{ printf "target %s\n" "$2"; cat "$3"; } | "$1" > "$4"' _ \
      "$BUILD_DIR/self-build/omc-stage1" "$OM_TARGET" "$OMC_SRC" "$BUILD_DIR/self-build/omc-stage2"
  fi
  chmod +x "$BUILD_DIR/self-build/omc-stage2"
  h1="$(sha256_file "$BUILD_DIR/self-build/omc-stage1")"
  h2="$(sha256_file "$BUILD_DIR/self-build/omc-stage2")"
  echo "stage1_sha256=$h1"
  echo "stage2_sha256=$h2"
  if [ "$h1" != "$h2" ]; then
    echo "FAIL: self-build fixpoint mismatch" >&2
    exit 1
  fi
  echo "PASS: self-build fixpoint bit-exact ($h1)"
}

KERNELS="croaring streamvbyte xor_filter fastmod fast_float fastbase64 simdutf simdjson"

step_selftest() {
  require_omc
  mkdir -p "$BUILD_DIR/om-track"
  echo "=== Track B Pure-Omega Compile + --selftest ($OM_TARGET) ==="
  passed=0
  total=0
  for k in $KERNELS; do
    src="$REPO_ROOT/om-track/$k/bench.om"
    if [ ! -f "$src" ]; then
      echo "MISSING: $src" >&2
      exit 1
    fi
    total=$((total + 1))
    bin="$BUILD_DIR/om-track/$k"
    run_pinned "$OMC_BIN" --target "$OM_TARGET" --out "$bin" < "$src"
    chmod +x "$bin"
    run_pinned "$bin" --selftest
    passed=$((passed + 1))
  done
  echo "PASS: Track B selftests ($passed/$total)"
}

step_track_b() {
  require_omc
  mkdir -p "$BUILD_DIR/om-track"
  echo "=== Track B Pure-Omega Benchmarks ($OM_TARGET) ==="
  for k in $KERNELS; do
    src="$REPO_ROOT/om-track/$k/bench.om"
    bin="$BUILD_DIR/om-track/$k"
    if [ ! -f "$src" ]; then
      echo "MISSING: $src" >&2
      exit 1
    fi
    run_pinned /usr/bin/time -f "compile $k wall=%es maxrss=%MKB" \
      "$OMC_BIN" --target "$OM_TARGET" --out "$bin" < "$src"
    chmod +x "$bin"
    case "$k" in
      croaring)
        if [ -d "$DATA_DIR/croaring_realdata" ]; then
          run_pinned "$bin" "$DATA_DIR/croaring_realdata"
        else
          echo "SKIP runtime $k: missing $DATA_DIR/croaring_realdata"
        fi
        ;;
      fast_float)
        if [ -f "$DATA_DIR/canada.txt" ]; then
          run_pinned "$bin" "$DATA_DIR/canada.txt"
        else
          echo "SKIP runtime $k: missing $DATA_DIR/canada.txt"
        fi
        ;;
      simdutf)
        if [ -d "$DATA_DIR/utf8_corpus" ]; then
          run_pinned "$bin" "$DATA_DIR/utf8_corpus"
        else
          echo "SKIP runtime $k: missing $DATA_DIR/utf8_corpus"
        fi
        ;;
      simdjson)
        if [ -f "$DATA_DIR/twitter.json" ] && [ -f "$DATA_DIR/citm_catalog.json" ]; then
          run_pinned "$bin" "$DATA_DIR/twitter.json" "$DATA_DIR/citm_catalog.json"
        else
          echo "SKIP runtime $k: missing twitter.json or citm_catalog.json in $DATA_DIR"
        fi
        ;;
      *)
        run_pinned "$bin"
        ;;
    esac
  done
}

expected_rc_track_a() {
  case "$1" in
    fastmod_bench)     echo 21 ;;
    streamvbyte_bench) echo 228 ;;
    xor_filter_bench)  echo 66 ;;
    base64_bench)      echo 195 ;;
    bitmap_ops_bench)  echo 43 ;;
    *)                 echo 0 ;;
  esac
}

run_expect_rc() {
  want="$1"
  label="$2"
  shift 2
  set +e
  run_pinned "$@"
  got=$?
  set -e
  if [ "$got" -ne "$want" ]; then
    echo "FAIL Track A parity ($label): expected rc=$want got rc=$got" >&2
    exit 1
  fi
  echo "  $label: rc=$got (PASS, expected=$want)"
}

step_track_a() {
  require_omc
  emitter_src="$REPO_ROOT/c-track/emit_c_bench.om"
  if [ ! -f "$emitter_src" ]; then
    echo "SKIP track-a: $emitter_src not present"
    return 0
  fi
  mkdir -p "$BUILD_DIR/c-track/src" "$BUILD_DIR/c-track/bin"
  echo "=== Track A Identical-C99 Benchmarks ($OM_TARGET) ==="
  "$OMC_BIN" --target "$OM_TARGET" --out "$BUILD_DIR/c-track/emit_c_bench" < "$emitter_src"
  chmod +x "$BUILD_DIR/c-track/emit_c_bench"
  "$BUILD_DIR/c-track/emit_c_bench" "$BUILD_DIR/c-track/src"

  for name in fastmod_bench streamvbyte_bench xor_filter_bench base64_bench bitmap_ops_bench; do
    src="$BUILD_DIR/c-track/src/${name}.c"
    want="$(expected_rc_track_a "$name")"
    echo "--- $name (expected rc=$want) ---"
    if command -v gcc >/dev/null 2>&1; then
      run_pinned /usr/bin/time -f "gcc-O3 $name wall=%es maxrss=%MKB" \
        gcc -O3 -o "$BUILD_DIR/c-track/bin/${name}_gcc" "$src"
      run_expect_rc "$want" "gcc-O3" "$BUILD_DIR/c-track/bin/${name}_gcc"
    fi
    if [ -x "$FTLC_BIN" ]; then
      run_pinned /usr/bin/time -f "ftlc $name wall=%es maxrss=%MKB" \
        "$FTLC_BIN" --cache=off -o "$BUILD_DIR/c-track/bin/${name}_ftlc" "$src"
      run_expect_rc "$want" "ftlc" "$BUILD_DIR/c-track/bin/${name}_ftlc"
    fi
    run_pinned /usr/bin/time -f "omc-c $name wall=%es maxrss=%MKB" \
      "$OMC_BIN" --mode c --target "$OM_TARGET" --out "$BUILD_DIR/c-track/bin/${name}_omc" < "$src"
    chmod +x "$BUILD_DIR/c-track/bin/${name}_omc"
    run_expect_rc "$want" "omc-c" "$BUILD_DIR/c-track/bin/${name}_omc"
  done
  echo "PASS: Track A identical-C99 parity (5/5)"
}

step_charts() {
  require_omc
  if [ ! -f "$REPO_ROOT/tools/charts.om" ]; then
    echo "SKIP charts: tools/charts.om not present"
    return 0
  fi
  mkdir -p "$BUILD_DIR/tools" "$REPO_ROOT/charts"
  echo "=== Pure-Omega SVG Chart Generator ==="
  "$OMC_BIN" --target "$OM_TARGET" --out "$BUILD_DIR/tools/charts" < "$REPO_ROOT/tools/charts.om"
  chmod +x "$BUILD_DIR/tools/charts"
  "$BUILD_DIR/tools/charts" --selftest
  (cd "$REPO_ROOT" && "$BUILD_DIR/tools/charts")
}

case "$MODE" in
  all)
    step_info
    step_self_build
    step_selftest
    step_track_a
    step_track_b
    step_charts
    ;;
  info)       step_info ;;
  self-build) step_self_build ;;
  selftest)   step_selftest ;;
  track-a)    step_track_a ;;
  track-b)    step_track_b ;;
  charts)     step_charts ;;
  *)
    echo "ERROR: unknown mode '$MODE'" >&2
    usage >&2
    exit 2
    ;;
esac
