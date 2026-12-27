#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Drake Stapleton <drake@aienos.com>
#
# Shared x86-64 benchmark runner for Omega 2.1.0 vs FTLC v0.4.28 vs GCC.
# Supports both PHYSICAL_X86_64 (e.g. Intel iMac running Linux) and CLOUD_X86_VM
# (e.g. Antigravity remote x86-64 KVM devbox). Never mislabels VM as PHYSICAL.
set -euo pipefail

LABEL="AUTO"
WORKDIR="${HOME}/ftlc-bench-x86"
OUTDIR=""
PHASE="all"
PIN_CPU="0"
OMC_BIN=""
OMC_CORE_BIN=""
OMC_SRC=""
FTLC_BIN=""
DATA_DIR=""
OM_TRACK_DIR=""
C_TRACK_DIR=""

usage() {
  cat <<'EOF'
Usage: run_x86_suite.sh [options]
  --label <PHYSICAL_X86_64|CLOUD_X86_VM|AUTO>
  --workdir <dir>        Staging/build directory (default: ~/ftlc-bench-x86)
  --outdir <dir>         Output directory for TSVs and receipt.json (required)
  --phase <1|2|all>      1=self-build+Core8 C/C++, 2=Track A+B, all=both
  --pin-cpu <id>         CPU core for taskset -c single-core runs (default: 0)
  --omc <path>           Path to Unified Rung-6 omc-x86_64 binary
  --omc-core <path>      Path to Rung-5 omc-2.1.0-core-x86_64 binary
  --omc-src <path>       Path to omc-2.1.0.om source
  --ftlc <path>          Path to ftlc-x64-linux binary
  --data <dir>           Path to shared datasets directory
  --om-track <dir>       Path to om-track/ directory (Phase 2)
  --c-track <dir>        Path to c-track/ directory (Phase 2)
EOF
}

while [ $# -gt 0 ]; do
  case "$1" in
    --label) LABEL="$2"; shift 2 ;;
    --workdir) WORKDIR="$2"; shift 2 ;;
    --outdir) OUTDIR="$2"; shift 2 ;;
    --phase) PHASE="$2"; shift 2 ;;
    --pin-cpu) PIN_CPU="$2"; shift 2 ;;
    --omc) OMC_BIN="$2"; shift 2 ;;
    --omc-core) OMC_CORE_BIN="$2"; shift 2 ;;
    --omc-src) OMC_SRC="$2"; shift 2 ;;
    --ftlc) FTLC_BIN="$2"; shift 2 ;;
    --data) DATA_DIR="$2"; shift 2 ;;
    --om-track) OM_TRACK_DIR="$2"; shift 2 ;;
    --c-track) C_TRACK_DIR="$2"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown arg: $1" >&2; exit 2 ;;
  esac
done

[ -n "$OUTDIR" ] || { echo "ERROR: --outdir is required" >&2; exit 2; }
mkdir -p "$WORKDIR" "$WORKDIR/bin" "$WORKDIR/src" "$WORKDIR/build" "$OUTDIR"

ARCH="$(uname -m)"
if [ "$ARCH" != "x86_64" ]; then
  echo "ERROR: run_x86_suite.sh requires native x86_64 host (got $ARCH)" >&2
  exit 1
fi

VIRT="$(systemd-detect-virt 2>/dev/null || echo unknown)"
HV_FLAG="$(grep -m1 -o 'hypervisor' /proc/cpuinfo 2>/dev/null || true)"
if [ "$LABEL" = "AUTO" ]; then
  if [ "$VIRT" = "none" ] && [ -z "$HV_FLAG" ]; then
    LABEL="PHYSICAL_X86_64"
  else
    LABEL="CLOUD_X86_VM"
  fi
fi

NPROC="$(nproc)"
CPU_MODEL="$(lscpu 2>/dev/null | awk -F: '/Model name:/{gsub(/^[ \t]+/, "", $2); print $2; exit}')"
UNAME_SM="$(uname -sm)"
UNAME_A="$(uname -a)"
GCC_VER="$(gcc --version 2>/dev/null | head -n 1 || echo missing)"
GPP_VER="$(g++ --version 2>/dev/null | head -n 1 || echo missing)"
UTC_NOW="$(date -u +%Y-%m-%dT%H:%M:%SZ)"

OMC_BIN="${OMC_BIN:-$WORKDIR/bin/omc-x86_64}"
OMC_CORE_BIN="${OMC_CORE_BIN:-$WORKDIR/bin/omc-2.1.0-core-x86_64}"
OMC_SRC="${OMC_SRC:-$WORKDIR/src/omc-2.1.0.om}"
FTLC_BIN="${FTLC_BIN:-$WORKDIR/bin/ftlc-x64-linux}"
DATA_DIR="${DATA_DIR:-$WORKDIR/data}"

# Measure one command: prints "wall_s\tmaxrss_kb\texit_rc"
measure_cmd() {
  local tf="$WORKDIR/build/.time.$$"
  local rc=0
  /usr/bin/time -f "%e\t%M" -o "$tf" "$@" >/dev/null 2>"$WORKDIR/build/.err.$$" || rc=$?
  local line
  line="$(tail -n 1 "$tf" 2>/dev/null || printf '0.00\t0')"
  rm -f "$tf"
  printf '%s\t%d\n' "$line" "$rc"
}

# Median of whitespace-separated numeric list
median_val() {
  printf '%s\n' "$@" | sort -g | awk '
    { a[NR] = $1 }
    END {
      if (NR == 0) print "0";
      else if (NR % 2 == 1) print a[(NR + 1) / 2];
      else printf "%.4f\n", (a[NR / 2] + a[NR / 2 + 1]) / 2.0;
    }'
}

run_pinned() {
  if command -v taskset >/dev/null 2>&1; then
    taskset -c "$PIN_CPU" "$@"
  else
    "$@"
  fi
}

echo "=== Host Summary ==="
echo "label=$LABEL uname=$UNAME_SM virt=$VIRT hypervisor=${HV_FLAG:-none} cpu=$CPU_MODEL nproc=$NPROC"
echo "gcc=$GCC_VER"
echo "g++=$GPP_VER"

# Controls (positive + negative)
run_controls() {
  local ctrl_tsv="$OUTDIR/controls.tsv"
  printf 'control\tkind\ttool\texit_rc\toutput_sha256\tstatus\tnote\n' > "$ctrl_tsv"

  cat > "$WORKDIR/build/pos_hello.om" <<'EOF'
target x86linux
text msg "hello, world\n"
fn main to int
k = write 1 msg 0 len msg
if ne k long len msg
ret 1
end
ret 0
end
EOF
  cat > "$WORKDIR/build/neg_bad.om" <<'EOF'
target x86linux
fn main to int
ret nope
end
EOF
  cat > "$WORKDIR/build/pos_hello.c" <<'EOF'
#include <stdio.h>
int main(void) { puts("hello, world"); return 0; }
EOF
  cat > "$WORKDIR/build/neg_bad.c" <<'EOF'
int main(void) { return nope; }
EOF

  local want_sha="853ff93762a06ddbf722c4ebe9ddd66d8f63ddaea97f521c3ecc20da7c976020"

  if [ -x "$OMC_CORE_BIN" ]; then
    "$OMC_CORE_BIN" < "$WORKDIR/build/pos_hello.om" > "$WORKDIR/build/pos_hello_om"
    chmod +x "$WORKDIR/build/pos_hello_om"
    local got_sha
    got_sha="$("$WORKDIR/build/pos_hello_om" | sha256sum | awk '{print $1}')"
    local st="FAIL"
    [ "$got_sha" = "$want_sha" ] && st="PASS"
    printf 'omc_core_hello\tpositive\tomc-2.1.0-core-x86_64\t0\t%s\t%s\thello_world_sha256_match\n' "$got_sha" "$st" >> "$ctrl_tsv"

    local nrc=0
    "$OMC_CORE_BIN" < "$WORKDIR/build/neg_bad.om" > /dev/null 2>&1 || nrc=$?
    st="FAIL"
    [ "$nrc" -ne 0 ] && st="PASS"
    printf 'omc_core_invalid\tnegative\tomc-2.1.0-core-x86_64\t%d\tnone\t%s\tinvalid_ident_rejected\n' "$nrc" "$st" >> "$ctrl_tsv"
  fi

  if [ -x "$FTLC_BIN" ]; then
    "$FTLC_BIN" --cache=off "$WORKDIR/build/pos_hello.c" -o "$WORKDIR/build/pos_hello_ftlc"
    local got_sha
    got_sha="$("$WORKDIR/build/pos_hello_ftlc" | sha256sum | awk '{print $1}')"
    local st="FAIL"
    [ "$got_sha" = "$want_sha" ] && st="PASS"
    printf 'ftlc_hello\tpositive\tftlc-0.4.28\t0\t%s\t%s\thello_world_sha256_match\n' "$got_sha" "$st" >> "$ctrl_tsv"

    local nrc=0
    "$FTLC_BIN" --cache=off "$WORKDIR/build/neg_bad.c" -o /dev/null >/dev/null 2>&1 || nrc=$?
    st="FAIL"
    [ "$nrc" -ne 0 ] && st="PASS"
    printf 'ftlc_invalid\tnegative\tftlc-0.4.28\t%d\tnone\t%s\tinvalid_c_rejected\n' "$nrc" "$st" >> "$ctrl_tsv"
  fi
}

# Phase 1A: Compiler Self-Build
run_self_build() {
  local sb_tsv="$OUTDIR/self_build.tsv"
  printf 'compiler\tmode\tcores\tloc\tsrc_bytes\twall_s_median\tmaxrss_kb\tbin_bytes\tloc_per_s\tmb_per_s\tfixpoint_sha256\tstatus\n' > "$sb_tsv"

  if [ -x "$OMC_CORE_BIN" ] && [ -f "$OMC_SRC" ]; then
    local om_loc om_bytes
    om_loc="$(wc -l < "$OMC_SRC" | tr -d ' ')"
    om_bytes="$(wc -c < "$OMC_SRC" | tr -d ' ')"
    { printf 'target x86linux\n'; cat "$OMC_SRC"; } > "$WORKDIR/build/omc-2.1.0-x86src.om"

    local walls=() rss_max=0 rc=0
    for i in 1 2 3 4 5; do
      local out="$WORKDIR/build/omc_sb_s1_${i}"
      local res
      res="$(run_pinned measure_cmd sh -c "\"$OMC_CORE_BIN\" < \"$WORKDIR/build/omc-2.1.0-x86src.om\" > \"$out\"")"
      local w m r
      w="$(printf '%s' "$res" | cut -f1)"
      m="$(printf '%s' "$res" | cut -f2)"
      r="$(printf '%s' "$res" | cut -f3)"
      walls+=("$w")
      [ "$m" -gt "$rss_max" ] && rss_max="$m"
      [ "$r" -ne 0 ] && rc="$r"
    done
    chmod +x "$WORKDIR/build/omc_sb_s1_1"
    "$WORKDIR/build/omc_sb_s1_1" < "$WORKDIR/build/omc-2.1.0-x86src.om" > "$WORKDIR/build/omc_sb_s2"
    local h1 h2 bsz st
    h1="$(sha256sum "$WORKDIR/build/omc_sb_s1_1" | awk '{print $1}')"
    h2="$(sha256sum "$WORKDIR/build/omc_sb_s2" | awk '{print $1}')"
    bsz="$(wc -c < "$WORKDIR/build/omc_sb_s1_1" | tr -d ' ')"
    st="PASS"
    [ "$h1" = "$h2" ] || st="FAIL_FIXPOINT"
    [ "$rc" -eq 0 ] || st="FAIL"
    local wmed lps mbs
    wmed="$(median_val "${walls[@]}")"
    lps="$(awk -v l="$om_loc" -v t="$wmed" 'BEGIN{if(t>0) printf "%.0f", l/t; else print 0}')"
    mbs="$(awk -v b="$om_bytes" -v t="$wmed" 'BEGIN{if(t>0) printf "%.2f", (b/1048576.0)/t; else print 0}')"
    printf 'omega-2.1.0-core\tself-build\t1\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' \
      "$om_loc" "$om_bytes" "$wmed" "$rss_max" "$bsz" "$lps" "$mbs" "$h1" "$st" >> "$sb_tsv"
  fi

  if [ -x "$OMC_BIN" ] && [ -f "$OMC_SRC" ]; then
    local om_loc om_bytes
    om_loc="$(wc -l < "$OMC_SRC" | tr -d ' ')"
    om_bytes="$(wc -c < "$OMC_SRC" | tr -d ' ')"
    local walls=() rss_max=0 rc=0
    for i in 1 2 3 4 5; do
      local out="$WORKDIR/build/omc_u6_s1_${i}"
      local res
      res="$(run_pinned measure_cmd sh -c "\"$OMC_BIN\" --target x86linux < \"$OMC_SRC\" > \"$out\"")"
      local w m r
      w="$(printf '%s' "$res" | cut -f1)"
      m="$(printf '%s' "$res" | cut -f2)"
      r="$(printf '%s' "$res" | cut -f3)"
      walls+=("$w")
      [ "$m" -gt "$rss_max" ] && rss_max="$m"
      [ "$r" -ne 0 ] && rc="$r"
    done
    local h1 bsz st
    h1="$(sha256sum "$WORKDIR/build/omc_u6_s1_1" | awk '{print $1}')"
    bsz="$(wc -c < "$WORKDIR/build/omc_u6_s1_1" | tr -d ' ')"
    st="PASS"
    [ "$rc" -eq 0 ] || st="FAIL"
    local wmed lps mbs
    wmed="$(median_val "${walls[@]}")"
    lps="$(awk -v l="$om_loc" -v t="$wmed" 'BEGIN{if(t>0) printf "%.0f", l/t; else print 0}')"
    mbs="$(awk -v b="$om_bytes" -v t="$wmed" 'BEGIN{if(t>0) printf "%.2f", (b/1048576.0)/t; else print 0}')"
    printf 'omega-2.0.4-uni6\tcompile-omc-2.1.0\t1\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' \
      "$om_loc" "$om_bytes" "$wmed" "$rss_max" "$bsz" "$lps" "$mbs" "$h1" "$st" >> "$sb_tsv"
  fi
}

# Phase 2: Track A & Track B execution on x86-64
run_phase2() {
  if [ -n "$OM_TRACK_DIR" ] && [ -d "$OM_TRACK_DIR" ]; then
    local tb_tsv="$OUTDIR/track_b_omega.tsv"
    printf 'kernel\tcompiler\tcompile_s_median\tmaxrss_kb\tbin_bytes\tselftest_status\truntime_metric\truntime_value\tchecksum\n' > "$tb_tsv"
    for k in croaring streamvbyte xor_filter fastmod fast_float fastbase64 simdutf simdjson; do
      local src="$OM_TRACK_DIR/$k/bench.om"
      [ -f "$src" ] || continue
      local bin="$WORKDIR/build/om_${k}"
      local comp="$OMC_BIN"
      local flags="--target x86linux"
      if [ ! -x "$comp" ] && [ -x "$OMC_CORE_BIN" ]; then
        comp="$OMC_CORE_BIN"
        flags=""
      fi
      local walls=() rss_max=0 rc=0
      for i in 1 2 3 4 5; do
        local res
        if [ -n "$flags" ]; then
          res="$(run_pinned measure_cmd sh -c "\"$comp\" $flags < \"$src\" > \"$bin\"")"
        else
          res="$(run_pinned measure_cmd sh -c "{ printf 'target x86linux\n'; cat \"$src\"; } | \"$comp\" > \"$bin\"")"
        fi
        walls+=("$(printf '%s' "$res" | cut -f1)")
        local m="$(printf '%s' "$res" | cut -f2)"
        local r="$(printf '%s' "$res" | cut -f3)"
        [ "$m" -gt "$rss_max" ] && rss_max="$m"
        [ "$r" -ne 0 ] && rc="$r"
      done
      chmod +x "$bin"
      local bsz="$(wc -c < "$bin" | tr -d ' ')"
      local wmed="$(median_val "${walls[@]}")"
      local st="PASS"
      if [ "$rc" -ne 0 ] || ! run_pinned "$bin" --selftest >/dev/null 2>&1; then
        st="FAIL"
      fi
      local out_txt=""
      if [ "$st" = "PASS" ]; then
        out_txt="$(run_pinned "$bin" "$DATA_DIR" 2>&1 || run_pinned "$bin" 2>&1 || true)"
      fi
      printf '%s\t%s\t%s\t%s\t%s\t%s\traw\t0\t%s\n' \
        "$k" "$(basename "$comp")" "$wmed" "$rss_max" "$bsz" "$st" "$(printf '%s' "$out_txt" | tr '\n' '|' | cut -c1-180)" >> "$tb_tsv"
    done
  fi
}

run_controls
if [ "$PHASE" = "1" ] || [ "$PHASE" = "all" ]; then
  run_self_build
fi
if [ "$PHASE" = "2" ] || [ "$PHASE" = "all" ]; then
  run_phase2
fi

echo "RUN_X86_SUITE_DONE outdir=$OUTDIR label=$LABEL"
