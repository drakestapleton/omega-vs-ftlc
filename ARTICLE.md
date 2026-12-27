# Fast Compilers You Can Ship: Benchmarking Omega 2.1.0 Against FTLC v0.4.28 and GCC 13.3 Across Physical AArch64, Bare-Metal x86-64, and Cloud x86-64

*Verified on 2026-12-27 (UTC). All raw measurements, compiler SHA-256 digests, test logs, and mutation kill records are published in this repository under `results/`.*

## What This Unlocks

On December 26, 2026, Daniel Lemire published ["A C++ compiler that is 40 times faster than GCC"](https://lemire.me/blog/2026/12/26/a-c-compiler-that-is-40-times-faster-than-gcc/), testing [FTLC](https://github.com/rysana-os/ftlc) v0.4.24 against GCC 16.2 (`-O3 -march=native`) on an Intel Xeon Gold 6548N. His numbers captured a genuine shift in how engineers and AI coding agents build software. Across 13 real C/C++ libraries, GCC took 169 seconds on one core while FTLC finished in 4.1 seconds (41x faster), with an average 8% runtime penalty. FTLC compiled its own 225,000-line codebase in 11.65 seconds using 1.44 GB of RAM on one core (2.32 seconds and 2.92 GB across all cores), compared to 483 seconds and 6.93 GB for GCC.

Lemire was equally clear about why he would not ship production binaries built with FTLC yet:

- **Partial test passes:** CRoaring passed 15/27 tests, `simdjson` 156/180, `ada` 386/462, `simdutf` 93/96, and `fast_float` 19/19.
- **Codegen regressions on hot loops:** `fast_float` executed 55% more instructions than GCC (1,190 MB/s vs 1,630 MB/s on `canada.txt`), and CRoaring intersection cardinality ran 20x slower (33 ms vs 1.6 ms) due to an SSE/AVX transition stall.
- **His closing question:** 40x faster compilation could transform developer and AI-agent loops if a fast compiler can also deliver correctness and reliable machine code.

We ran the follow-up experiment. We tested [Omega 2.1.0](https://interplane.io/drakestapleton/omega-mv) (a standalone, zero-dependency, MIT-licensed systems compiler grown from a 408-byte seed with a built-in `omega.agent.v1` JSON interface) alongside **FTLC v0.4.28** and **GCC 13.3 (`-O3 -march=native`)** on the core 8 benchmark workloads from Lemire's study, identical unchanged C99 files, full compiler self-builds, and independent mutation audits across three machines:

1. **Physical NVIDIA DGX Spark (`PHYSICAL`):** Linux aarch64, Grace 20-core CPU (single-core pinned to Arm Cortex-X925 @ 3.9 GHz via `taskset -c 5` / idle X925 CPU 9).
2. **Physical Apple Intel iMac (`PHYSICAL_AIENUX` / Linux `BLOCKED_OPERATOR`):** `iMac18,3`, Intel Core i5-7500 @ 3.40 GHz, currently booted into bare-metal Aienux ANB1 NetBoot (UEFI/NVRAM untouched).
3. **Cloud x86-64 VM (`CLOUD_X86_VM`):** Linux x86-64 KVM devbox (`INTEL(R) XEON(R) PLATINUM 8581C @ 2.10 GHz` AVX-512 and `Intel(R) Xeon(R) @ 2.30 GHz` AVX2, 4 vCPUs).

**Bottom line from the verified receipts:**
- Omega 2.1.0 compiles the Core 8 workloads in **54.2 ms** on Spark AArch64 (**468.8x faster than GCC `-O3`**) and **120.3 ms** on Cloud x86-64 (**305.4x faster than GCC `-O3`**, **15.2x faster than FTLC `-j 1`**), using **under 3.1 MB peak RAM**.
- On identical unchanged C99 source (`c-track/emit_c_bench.om`), `omc --mode c` compiles faster than FTLC on **7/7 files on Spark** and **5/5 files on Cloud x86-64** while using **5.75x to 6.7x less RAM** and matching GCC exit codes bit-for-bit.
- In 1-core compiler self-builds, Omega delivers **54.7x higher LOC/s and 158x less RAM** than FTLC on Spark (`1,391,193` vs `25,410 LOC/s`; `8.26 MB` vs `1,305 MB` RSS) and **43.3x higher LOC/s and 196.6x less RAM** on Cloud x86-64 (`541,847` vs `12,514 LOC/s`; `7.14 MB` vs `1,404 MB` RSS).
- Omega passes **100% of `--selftest` assertions (`1,887,584` checks across 8 kernels)**, kills **18/18 non-equivalent mutants (100%)**, and emits **byte-for-byte identical x86-64 ELF binaries** whether cross-compiled from Spark AArch64 or compiled natively on Cloud x86-64.
- **Where GCC and FTLC still win:** FTLC v0.4.28 made real progress on x86-64 (fixing v0.4.24's CRoaring 20x SSE/AVX stall on Emerald Rapids and beating GCC on `xor_singleheader` build and Cloud x86-64 `fastmod`), and hand-tuned C/C++ NEON and AVX-512 vector libraries compiled with GCC `-O3 -march=native` remain faster than Omega's Track B runtimes on heavy SIMD pipelines (`fast_float`, `simdutf`, `simdjson`, `streamvbyte` log-uniform) and across Omega's currently scalar x86-64 codegen. Every loss is printed alongside every win below.

---

## 1. Methodology and Two-Track Fairness

Comparing a C/C++ compiler (`FTLC`, `GCC`) against a native systems language compiler (`Omega 2.1.0`) requires separating source-compatibility comparisons from native-language comparisons so neither side gets an unexamined advantage:

1. **Compiler Self-Build:** Each compiler builds its own complete source tree from scratch (`--cache=off` for FTLC; two-stage SHA-256 fixpoint check for Omega 2.1.0). We measure 1-core and all-core wall time, lines per second (LOC/s), MB/s, peak RSS, and output binary size.
2. **Track A (Identical Unchanged C99 Source):** `c-track/emit_c_bench.om` emits 5 self-contained C99 benchmarks (`fastmod_bench.c`, `streamvbyte_bench.c`, `xor_filter_bench.c`, `base64_bench.c`, `bitmap_ops_bench.c`, plus `uncol_mix` and `uncol_gcd` on Spark). The exact same `.c` bytes are compiled unchanged by `gcc -O3 -march=native`, `ftlc --cache=off`, and `omc --mode c`, verifying identical exit codes.
3. **Track B (Native Omega 2.1.0 Kernels on Identical Datasets):** All 8 core workloads from Lemire's study (`CRoaring`, `streamvbyte`, `xor_singleheader`, `fastmod`, `fast_float`, `fastbase64`, `simdutf`, `simdjson`) are implemented in pure seeded Omega (`.om`) with zero hardcoded target directives, compiled for both `a64linux` and `x86linux`, run on identical upstream datasets (`canada.txt`, `twitter.json`, `citm_catalog.json`, `census1881`, `weather_sept_85`, and the 28-file `utf8_corpus/`), and checked for exact sink / 0-ULP / FNV-1a parity against the GCC C/C++ reference binaries.
4. **Independent Verification & Rule 24 Mutation Audit:** A dedicated verifier re-compiled every `.om` unit, cross-checked every checksum and SHA-256, injected deliberate bugs into isolated copies of every Track A, Track B, and chart-generator file, and required every non-equivalent mutant to be caught loudly before certifying the suite ([results/VERIFICATION.md](results/VERIFICATION.md), [results/MUTATION_REPORT.md](results/MUTATION_REPORT.md)).

Pinned compiler digests (`results/spark-a64/receipt.json`, `results/cloud-x86_64/receipt.json`, `results/imac-x86_64/receipt.json`):
- `omc-2.1.0-a64` (`omega-mv` commit `cfc914422c18f360aefca9f8a13630f96fbd0864`): `3b93b81339baf172f3a9a023f68c83ef50b4a545c84554d9c5c75c939bc87bd0`
- `omc-2.1.0.om` (`47,519` LOC, `925,150` B): `d822b484d1af0d7bc7f6ddc57a416ff6603d8870228f3bec50eeee5d541a6470`
- `omc-2.1.0-core-x86_64` (`1,849,463` B): `f640c4c9550a615007ab0864a11215c4964a9e51a2937a11444cff8cea6c4826`
- `ftlc-a64-linux` v0.4.28 (commit `17864652475cad8da4daf2b5b71571fd75eecd27`): `fec8eab0f11e528699080b9fb5a4b015d2828ad5bbcffb417e34193aec99351f`
- `ftlc-x64-linux` v0.4.28: `aa745a5c199ed656c109e4dc41fb6d251168a2a8b29cbc4eab0aae382271665c`
- `gcc` / `g++`: Ubuntu `13.3.0-6ubuntu2~24.04.1` (both Spark and Cloud x86-64)

---

## 2. Compiler Self-Build: Throughput, Peak RAM, and Fixpoint Determinism

A compiler's own self-build removes benchmark cherry-picking. Every compiler has to parse, type-check, lower, and emit machine code for its own full implementation.

*Receipts: [results/spark-a64/self_build.tsv](results/spark-a64/self_build.tsv), [results/cloud-x86_64/self_build.tsv](results/cloud-x86_64/self_build.tsv).*

![Compiler Self-Build Throughput and Peak Memory](charts/self_build_throughput.svg)

| Host (`Scope`) | Compiler | Source (LOC / Bytes) | Threads | Wall Time (s) | Throughput (LOC/s) | Throughput (MB/s) | Peak RSS (KB / MB) | Output ELF | Fixpoint / Status |
|---|---|---|---:|---:|---:|---:|---:|---:|---|
| Spark A64 (`PHYSICAL`) | `omc-2.1.0-a64` (Unified R6) | `omc-2.1.0.om` (`47,519` / `925 KB`) | 1 | `0.0342` | `1,391,193` | `27.09` | `8,456 KB` (`8.26 MB`) | `1.64 MB` | `PASS` (`f9008682...`) |
| Spark A64 (`PHYSICAL`) | `omc-2.1.0-r5` (Pure R5) | `omc-2.1.0.om` (`47,519` / `925 KB`) | 1 | `0.0451` | `1,053,683` | `20.51` | `6,120 KB` (`5.98 MB`) | `1.64 MB` | `PASS` (`f9008682...`) |
| Spark A64 (`PHYSICAL`) | `ftlc 0.4.28` (`--cache=off`) | `unity.cpp` (`225,423` / `10.81 MB`) | 1 | `8.8714` | `25,410` | `1.22` | `1,336,736 KB` (`1,305 MB`) | `21.12 MB` | `PASS` (`fec8eab0...`) |
| Spark A64 (`PHYSICAL`) | `ftlc 0.4.28` (`--cache=off`) | `unity.cpp` (`225,423` / `10.81 MB`) | 20 | `2.8185` | `79,979` | `3.83` | `1,700,508 KB` (`1,661 MB`) | `21.12 MB` | `PASS` (`fec8eab0...`) |
| Spark A64 (`PHYSICAL`) | `g++ 13.3.0` | `unity.cpp` (`225,423`) | 1 | FAIL | 0 | 0 | 0 | 0 | `FAIL` (`#error "GCC 14+ or Clang 18+ only"`) |
| Spark A64 (`PHYSICAL`) | `clang++ 18.1.3 -O3` | `unity.cpp` (`225,423`) | 1 | `22.97` (FAIL) | 0 | 0 | `2,451,848 KB` (`2,394 MB`) | 0 | `FAIL` (`__builtin_ia32_pause` undeclared on a64) |
| Cloud x86-64 (`CLOUD_X86_VM`) | `omc-2.1.0-core-x86_64` | `omc-2.1.0.om` (`47,520` / `925 KB`) | 1 | `0.0877` | `541,847` | `10.55` | `7,312 KB` (`7.14 MB`) | `1.85 MB` | `PASS` (`f640c4c9...`) |
| Cloud x86-64 (`CLOUD_X86_VM`) | `ftlc 0.4.28` (`--cache=off`) | `unity.cpp` (`243,707` / `11.57 MB`) | 1 | `19.4742` | `12,514` | `0.59` | `1,437,572 KB` (`1,404 MB`) | `26.48 MB` | `PASS` (`4013e4f9...`) |
| Cloud x86-64 (`CLOUD_X86_VM`) | `ftlc 0.4.28` (`--cache=off`) | `unity.cpp` (`243,707` / `11.57 MB`) | 4 | `7.5820` | `32,143` | `1.53` | `1,514,404 KB` (`1,479 MB`) | `26.48 MB` | `PASS` (`4013e4f9...`) |
| Cloud x86-64 (`CLOUD_X86_VM`) | `g++ 13.3.0` | `unity.cpp` (`243,707`) | 1 | `80.28` (FAIL) | 0 | 0 | `3,234,692 KB` (`3,159 MB`) | 0 | `FAIL` (`GCC 14+ or Clang 18+ only`) |
| Cloud x86-64 (`CLOUD_X86_VM`) | `clang++ 18.1.3 -O3` | `unity.cpp` (`243,707`) | 1 | `70.64` (FAIL) | 0 | 0 | `3,407,488 KB` (`3,328 MB`) | 0 | `FAIL` (ICE `SIGSEGV` in `EmitScalarExpr`) |
| Lemire Ref (Xeon 6548N) | `GCC 16.2` (published ref) | FTLC `225k` LOC | 1 | `483.0` | `467` | NA | `6.93 GB` (`7,096 MB`) | NA | Published Dec 26, 2026 baseline |

Three numbers stand out:

1. **Single-core compilation throughput:** Omega 2.1.0 sustains **1.39 million LOC/s** (`27.09 MB/s`) on a single Cortex-X925 core and **541,847 LOC/s** (`10.55 MB/s`) on one Cloud x86-64 vCPU. That is **54.7x faster per core than FTLC** on Spark (`73.2x` if counted on FTLC's `168,550` `-MD` included LOC) and **43.3x faster per core than FTLC** on Cloud x86-64.
2. **Memory footprint:** Omega self-builds inside **6.0 to 8.3 MB of peak RSS**. FTLC requires **1,305 to 1,404 MB** on one core (**158x to 196.6x more RAM**) and `1.44-1.62 GiB` across all cores.
3. **Bootstrap dependency chain:** On Ubuntu 24.04 (`g++ 13.3.0`, `clang++ 18.1.3`), neither default system C++ compiler could compile FTLC v0.4.28 out of the box (`g++ 13.3` failed FTLC's GCC 14+ guard; `clang++ 18.1` failed on `__builtin_ia32_pause` on AArch64 and crashed with an internal compiler `SIGSEGV` in `EmitScalarExpr` on x86-64). Omega 2.1.0 bootstraps from a 408-byte hex seed (`seed0 -> hex1 -> asm2 -> om4 -> omc`) with zero C++ compiler, zero LLVM, and zero libc dependency.

---

## 3. Core 8 Benchmarks: Compile Speed and Peak Memory

We timed compile latency (median of 3 runs for GCC/FTLC, median of 5 runs for Omega) and peak RSS across all 8 core workloads from Lemire's study.

*Receipts: [results/spark-a64/baseline_c_cpp.tsv](results/spark-a64/baseline_c_cpp.tsv), [results/spark-a64/track_b_core_c.tsv](results/spark-a64/track_b_core_c.tsv), [results/spark-a64/track_b_text_simd.tsv](results/spark-a64/track_b_text_simd.tsv), [results/cloud-x86_64/baseline_c_cpp.tsv](results/cloud-x86_64/baseline_c_cpp.tsv), [results/cloud-x86_64/track_b_core_c.tsv](results/cloud-x86_64/track_b_core_c.tsv), [results/cloud-x86_64/track_b_text_simd.tsv](results/cloud-x86_64/track_b_text_simd.tsv).*

![Compile Speedup Across Platforms](charts/compile_speedup.svg)

### Physical NVIDIA DGX Spark AArch64 (`PHYSICAL`, Cortex-X925)

| Workload | GCC `-O3` (ms / RSS) | GCC `-O0` (ms) | FTLC v0.4.28 `-j 1` (ms / RSS) | Omega 2.1.0 Track B (ms / RSS / ELF) | Omega Speedup vs GCC `-O3` |
|---|---:|---:|---:|---:|---:|
| `CRoaring` | `5,675.4 ms` / `281 MB` | `928.7 ms` | `129.2 ms` / `62 MB` (`43.9x`) | `13.03 ms` / `3.01 MB` / `37.3 KB` | `435.7x` |
| `streamvbyte` | `1,425.9 ms` / `60 MB` | `1,020.4 ms` | `FAIL` (`arm_neon.h` missing) | `7.44 ms` / `3.01 MB` / `19.4 KB` | `191.8x` |
| `xor_singleheader` | `572.7 ms` / `60 MB` | `108.5 ms` | `48.7 ms` / `29 MB` (`11.8x`) | `5.92 ms` / `3.01 MB` / `24.5 KB` | `96.7x` |
| `fastbase64` | `183.3 ms` / `30 MB` | `94.3 ms` | `21.3 ms` / `23 MB` (`8.6x`) | `3.68 ms` / `2.85 MB` / `14.2 KB` | `49.9x` |
| `fastmod` | `372.0 ms` / `110 MB` | `307.7 ms` | `30.7 ms` / `33 MB` (`12.1x`) | `9.43 ms` / `2.85 MB` / `17.8 KB` | `39.4x` |
| `fast_float` | `3,715.8 ms` / `258 MB` | `2,222.2 ms` | `FAIL` (`arm_neon.h` missing) | `4.60 ms` / `3.01 MB` / `24.4 KB` | `807.8x` |
| `simdutf` | `5,632.0 ms` / `331 MB` | `1,791.0 ms` | `FAIL` unpatched (`115.3 ms` scalar flag) | `4.79 ms` / `3.01 MB` / `23.9 KB` | `1,175.0x` |
| `simdjson` | `7,839.5 ms` / `368 MB` | `2,526.8 ms` | `FAIL` (`arm_neon.h` missing) | `5.33 ms` / `3.01 MB` / `37.1 KB` | `1,471.1x` |
| **Total (Core 8)** | **`25,416.6 ms`** | **`8,999.6 ms`** | **`229.9 ms` (4/8 libs only, `29.6x`)** | **`54.21 ms` (8/8 libs)** | **`468.8x`** |

### Cloud x86-64 VM (`CLOUD_X86_VM`, KVM)

| Workload | GCC `-O3` (ms / RSS) | FTLC `-j 1` (ms / RSS) | FTLC `-j 4` (ms) | Omega 2.1.0 Track B (ms / RSS / ELF) | Omega vs GCC `-O3` / vs FTLC `-j 1` |
|---|---:|---:|---:|---:|---:|
| `CRoaring` | `10,747.0 ms` / `283 MB` | `268.3 ms` / `82 MB` | `173.6 ms` | `20.00 ms` / `2.51 MB` / `56.0 KB` | `537.4x` / `13.4x` |
| `streamvbyte` | `2,114.1 ms` / `65 MB` | `70.5 ms` / `39 MB` | `49.2 ms` | `10.40 ms` / `2.39 MB` / `30.7 KB` | `203.4x` / `6.8x` |
| `xor_singleheader` (build+query) | `1,546.1 ms` / `50 MB` | `132.6 ms` / `32 MB` | `74.9 ms` | `17.03 ms` / `2.39 MB` / `47.0 KB` | `90.8x` / `7.8x` |
| `fastbase64` | `925.2 ms` / `59 MB` | `51.3 ms` / `39 MB` | `36.2 ms` | `11.58 ms` / `2.26 MB` / `19.8 KB` | `79.9x` / `4.4x` |
| `fastmod` | `590.7 ms` / `97 MB` | `53.7 ms` / `35 MB` | `41.1 ms` | `9.59 ms` / `2.26 MB` / `32.7 KB` | `61.6x` / `5.6x` |
| `fast_float` | `1,425.8 ms` / `126 MB` | `123.0 ms` / `53 MB` | `68.8 ms` | `16.04 ms` / `2.39 MB` / `38.0 KB` | `88.9x` / `7.7x` |
| `simdutf` | `8,441.9 ms` / `332 MB` | `450.0 ms` / `124 MB` | `322.5 ms` | `14.51 ms` / `2.51 MB` / `33.4 KB` | `581.8x` / `31.0x` |
| `simdjson` | `10,945.3 ms` / `372 MB` | `673.2 ms` / `153 MB` | `545.5 ms` | `21.13 ms` / `2.51 MB` / `57.3 KB` | `518.0x` / `31.9x` |
| **Total (Core 8)** | **`36,736.1 ms`** | **`1,822.6 ms` (`20.2x`)** | **`1,311.8 ms` (`28.0x`)** | **`120.28 ms` (8/8 libs)** | **`305.4x` / `15.2x`** |

Note on AArch64 FTLC (`ftlc-a64-linux` v0.4.28): FTLC marks its ARM64 backend experimental and currently omits `<arm_neon.h>`, causing 4 of the 8 upstream libraries (`streamvbyte`, `fast_float`, `simdutf`, `simdjson`) to fail unpatched at compile time. Only `simdutf` builds with a manual scalar flag (`-DSIMDUTF_IMPLEMENTATION_ARM64=0`), which drops `validate_utf8` throughput by `5.55x` (`3.96` vs `21.97 GB/s`). Omega 2.1.0 compiles all 8 kernels cleanly for both `a64linux` and `x86linux` from the same source files with zero flags or patches.

---

## 4. Runtime Performance Across the Core 8 Workloads

Fast compilation only matters if the generated machine code holds up. Below are the exact best-of-3 single-core runtime measurements and verified bit-exact checksums on both `PHYSICAL` Spark AArch64 and `CLOUD_X86_VM`.

*Receipts: [results/spark-a64/baseline_c_cpp.tsv](results/spark-a64/baseline_c_cpp.tsv), [results/spark-a64/track_b_core_c.tsv](results/spark-a64/track_b_core_c.tsv), [results/spark-a64/track_b_text_simd.tsv](results/spark-a64/track_b_text_simd.tsv), [results/cloud-x86_64/baseline_c_cpp.tsv](results/cloud-x86_64/baseline_c_cpp.tsv), [results/cloud-x86_64/track_b_core_c.tsv](results/cloud-x86_64/track_b_core_c.tsv), [results/cloud-x86_64/track_b_text_simd.tsv](results/cloud-x86_64/track_b_text_simd.tsv).*

![Runtime Speed Relative to GCC -O3 on Physical Spark AArch64](charts/runtime_vs_gcc.svg)

### Physical Spark AArch64 (`PHYSICAL`, Cortex-X925)

| Workload & Metric | GCC 13.3 `-O3 -march=native` | FTLC v0.4.28 (`-O3`) | Omega 2.1.0 Track B | Bit-Exact Parity Checksum |
|---|---:|---:|---:|---|
| `CRoaring` `census1881/or_successive` (lower better) | `264.8 us` | `170.3 us` (`1.55x` faster) | **`171.0 us` (`1.55x` faster)** | `sink=10038455` (EXACT) |
| `CRoaring` `weather_sept_85/and_cardinality` (lower better) | `3,621.1 us` (NEON) | `6,172.9 us` (`0.59x`) | `6,253.0 us` (`0.58x`) | `sink=3210095` (EXACT) |
| `CRoaring` `weather_sept_85/contains` (lower better) | `8,109.2 us` | `7,874.1 us` (`census-income`) | `15,195.0 us` (`0.53x`) | `sink=1118790` (EXACT) |
| `fastmod` 100M ops (vs hw `rem`/`mod`) | `88.04 ms` (`4.01x` vs hw `353.3 ms`) | `239.92 ms` (`1.50x` vs hw `359.8 ms`) | **`48.70 ms` u32 (`3.95x` vs hw `192.2 ms`); `34.50 ms` `fastdiv` (`4.47x`)** | `50007385008030` (EXACT) |
| `xor_filter` `binary_fuse8` build / query | `34.13 ns/key` (10M) | **`26.41 ns/key`** (10M) | `42.56 ns/key` (1M), query **`2.87 ns/q` (`348M q/s`)** | `found=501922` (EXACT) |
| `fastbase64` 32 KiB encode / decode | `7.73 / 5.37 GB/s` | `4.26 / 4.90 GB/s` | `2.97 / 3.15 GB/s` | `0xdc1e97e76a5972fc` / `0xe35829061d5e46ab` |
| `streamvbyte` `log_uniform` dec / `small_1byte` dec | `34.14 / 36.90 GB/s` (NEON) | `FAIL_BUILD` (`arm_neon.h`) | `2.67 / 11.30 GB/s` (`10.27 GB/s` small enc) | `compsize=1328117` / `625000` (EXACT) |
| `fast_float` `canada.txt` (111,126 f64) | `2,288.97 MB/s` | `FAIL_BUILD` (`arm_neon.h`) | `798.09 MB/s` (`45.86 Mfloat/s`, 0-ULP) | `xor=0x8030ae2ee7885824` (0-ULP EXACT) |
| `simdutf` `validate_ascii` / `validate_utf8` / `utf8->utf16le` | `124.55 / 21.97 / 5.60 GB/s` | `FAIL_BUILD` (`47.95 / 3.96 / 2.12` w/ scalar flag) | `30.96 / 1.97 / 2.08 GB/s` (`v16u8` NEON) | `u16_fnv_xor=0x4c22f580bb0f165b` (EXACT) |
| `simdjson` `twitter/partial_tweets` / `citm/minify` | `7.01 / 13.95 GB/s` | `FAIL_BUILD` (`arm_neon.h`) | `1.79 / 2.79 GB/s` | `13693999927316416512` / `500299 B` (EXACT) |

### Cloud x86-64 VM (`CLOUD_X86_VM`, KVM)

| Workload & Metric | GCC 13.3 `-O3 -march=native` | FTLC v0.4.28 (`-j 1`) | Omega 2.1.0 Track B (scalar x86-64) | Bit-Exact Parity Checksum |
|---|---:|---:|---:|---|
| `CRoaring` `census1881/or_successive` | `526.2 us` | **`298.9 us`** (`1.76x` faster) | **`410.0 us`** (`1.28x` faster than GCC) | `sink=10038455` (EXACT) |
| `CRoaring` `weather_sept_85/and_cardinality` | `2,045.2 us` | `2,225.9 us` (stall fixed!) | `11,632.0 us` | `sink=3210095` (EXACT) |
| `streamvbyte` `log_uniform` decode | `4,197.9 Mints/s` | `4,118.1 Mints/s` | `260.1 Mints/s` (`1.922 ms` / 500K) | `compsize=1328117` (EXACT) |
| `xor_filter` `binary_fuse8` build / query | `69.12 / 3.61 ns` | **`60.23`** `/ 3.75 ns` | `173.57 / 16.09 ns` (Xeon 2.30 GHz; `5.98 ns` on 8581C) | `found=501922` (EXACT) |
| `fastmod` (100M ops) | `2.824 ns/op` (u64) | **`1.875 ns/op`** (u64) | `2.795 ns/op` (`u32`, `1.29x` vs hw `rem`) | `50007385008030` (EXACT) |
| `fast_float` `canada.txt` | `1,304.80 MB/s` | `1,085.03 MB/s` (`-16.8%`) | `171.23 MB/s` (0-ULP) | `xor=0x8030ae2ee7885824` (EXACT) |
| `simdutf` `validate_utf8` / `utf8->utf16le` | `25.56 / 5.68 GB/s` (AVX-512) | `25.58 / 5.37 GB/s` (AVX-512) | `0.31 / 0.29 GB/s` (`1.41 GB/s` ASCII) | `0x4c22f580bb0f165b` (EXACT) |
| `simdjson` `twitter/partial_tweets` | `6.76 GB/s` (AVX-512) | `6.60 GB/s` (AVX-512) | `0.32 GB/s` (`0.53 GB/s` `citm/minify`) | `13693999927316416512` (EXACT) |

Two important observations emerge from the runtime numbers:

1. **Credit where FTLC improved:** Between Lemire's v0.4.24 run and our v0.4.28 run on x86-64 Emerald Rapids, FTLC eliminated the 20x CRoaring SSE/AVX transition stall (`weather_sept_85/and_cardinality` is now `2,225.9 us` vs GCC `2,045.2 us`, within 8.8%). FTLC v0.4.28 also beat GCC on `CRoaring` `census1881/or_successive` on both Spark (`170.3` vs `264.8 us`) and Cloud x86-64 (`298.9` vs `526.2 us`), beat GCC on `xor_singleheader` build (`26.41` vs `34.13 ns/key` on Spark; `60.23` vs `69.12 ns/key` on Cloud), and beat GCC on Cloud x86-64 `fastmod` (`1.875` vs `2.824 ns/op`).
2. **Where Omega's runtime stands today:** On `PHYSICAL` Spark AArch64, Omega 2.1.0 matches or beats GCC on `CRoaring` `census1881/or_successive` (`171 us` vs `264.8 us`, `1.55x` faster), matches GCC's `fastmod` speedup over hardware division (`3.95x` vs `hw_rem`, `4.47x` `fastdiv` vs `hw_div`), and reaches `11.30 GB/s` (`streamvbyte` small decode) and `30.96 GB/s` (`simdutf` ASCII validation via native `v16u8` NEON). On heavy hand-tuned SIMD libraries (`simdjson`, `simdutf`, `streamvbyte` log-uniform, `fast_float`), GCC's NEON/AVX-512 intrinsics remain `2.8x` to `12.8x` faster on Spark, and Omega's scalar x86-64 codegen is an explicit engineering target for the next compiler milestone.

---

## 5. Track A: Identical C99 Source Compiled by GCC, FTLC, and `omc --mode c`

To remove language differences completely, `c-track/emit_c_bench.om` emits 5 self-contained C99 benchmark programs (`fastmod_bench.c`, `streamvbyte_bench.c`, `xor_filter_bench.c`, `base64_bench.c`, `bitmap_ops_bench.c`). We compiled those exact unchanged `.c` files with `gcc -O3 -march=native`, `ftlc --cache=off`, and `omc --mode c`.

*Receipts: [results/spark-a64/track_a_c.tsv](results/spark-a64/track_a_c.tsv), [results/cloud-x86_64/track_a_c.tsv](results/cloud-x86_64/track_a_c.tsv).*

| Benchmark (Exit Code) | Host (`Scope`) | GCC `-O3` (Compile / RSS / Run) | FTLC `-j 1` (Compile / RSS / Run) | Omega `--mode c` (Compile / RSS / Run) | Parity |
|---|---|---:|---:|---:|---|
| `fastmod_bench` (`rc=21`) | Spark A64 (`PHYSICAL`) | `67.3 ms` / `26.3 MB` / `50.5 ms` | `6.4 ms` / `16.8 MB` / `49.8 ms` | **`4.9 ms`** / **`2.9 MB`** / `165.7 ms` | PASS |
| `streamvbyte_bench` (`rc=228`) | Spark A64 (`PHYSICAL`) | `49.8 ms` / `26.4 MB` / `130.0 ms` | `6.2 ms` / `16.8 MB` / `67.5 ms` | **`4.8 ms`** / **`2.9 MB`** / `279.5 ms` | PASS |
| `xor_filter_bench` (`rc=66`) | Spark A64 (`PHYSICAL`) | `43.7 ms` / `25.8 MB` / `24.0 ms` | `4.9 ms` / `16.8 MB` / `28.8 ms` | **`4.2 ms`** / **`2.9 MB`** / `67.9 ms` | PASS |
| `base64_bench` (`rc=195`) | Spark A64 (`PHYSICAL`) | `44.9 ms` / `26.3 MB` / `134.0 ms` | `5.9 ms` / `16.8 MB` / `109.5 ms` | **`4.7 ms`** / **`2.9 MB`** / `242.9 ms` | PASS |
| `bitmap_ops_bench` (`rc=43`) | Spark A64 (`PHYSICAL`) | `37.2 ms` / `25.7 MB` / `20.9 ms` | `5.8 ms` / `16.8 MB` / `20.8 ms` | **`4.9 ms`** / **`2.9 MB`** / `93.4 ms` | PASS |
| `uncol_mix` / `uncol_gcd` (`241`/`21`) | Spark A64 (`PHYSICAL`) | `44.6 / 30.0 ms` / `2.44 / 2.45 ms` | `6.8 / 6.1 ms` / `1.78 / 1.65 ms` | **`5.2 / 4.9 ms`** / `1.96 / 1.50 ms` | PASS |
| **5-File Total** | **Spark A64 (`PHYSICAL`)** | **`242.8 ms` / `26.4 MB` max** | **`29.2 ms` / `16.8 MB` max** | **`23.6 ms` / `2.9 MB` max** | **5/5** |
| **5-File Total** | **Cloud x86-64 (`CLOUD_X86_VM`)** | **`373.7 ms` / `19.1 MB` max** | **`36.0 ms` / `18.0 MB` max** | **`23.4 ms` / `2.6 MB` max** | **5/5** |

On identical C99 source, `omc --mode c` beat FTLC's compile time on **every single file on both architectures** (`23.6 ms` vs `29.2 ms` on Spark; `23.4 ms` vs `36.0 ms` on Cloud x86-64) while using **5.75x to 6.7x less RAM** (`2.6-2.9 MB` vs `16.8-18.0 MB`) and emitting tiny `388 B` to `3,494 B` static ELFs. The tradeoff is direct and visible in the table: `omc --mode c` currently emits un-inlined safe-bounds machine code without C-level loop optimization, running `1.8x-4.5x` slower than GCC `-O3` on Spark tight loops (`1.6x-10x` on Cloud x86-64, while beating GCC and FTLC on `uncol_gcd` at `1.496 ms`).

---

## 6. Correctness, Cross-Arch Determinism, and Mutation Audit

Lemire's core reservation about FTLC was shipping reliability: passing only part of a test suite is a non-starter for production infrastructure.

*Receipts: [results/spark-a64/tests_pass.tsv](results/spark-a64/tests_pass.tsv), [results/cloud-x86_64/tests_pass.tsv](results/cloud-x86_64/tests_pass.tsv), [results/VERIFICATION.md](results/VERIFICATION.md), [results/MUTATION_REPORT.md](results/MUTATION_REPORT.md).*

![Test Suite Pass Rate and Mutation Audit](charts/test_pass_rate.svg)

### Test Suite Pass Rates

| Suite & Platform | Omega 2.1.0 | FTLC v0.4.28 | GCC 13.3 |
|---|---:|---:|---:|
| Spark A64 Core 8 (unpatched) | **`100%`** (`8/8`, `1,887,584` checks) | `8.6%` (`28/327`; 4 NEON fail, `fastmod` 360s timeout) | `100%` (`327/327`) |
| Spark A64 Core 8 (`-DSIMDUTF_IMPLEMENTATION_ARM64=0`) | **`100%`** (`8/8`) | `37.6%` (`123/327`; +95 scalar `simdutf` tests) | `100%` (`327/327`) |
| Cloud x86-64 Core 8 | **`100%`** (`8/8`, `1,887,584` checks) | `69.6%` (`39/56`; CRoaring `0/12` `-lcmocka` fail) | `88.5%` (`46/52`; 5 `simdutf` C++20 / 1 link) |
| Track A Identical C99 (Spark / Cloud) | **`100%`** (`7/7` / `5/5`) | `100%` (`7/7` / `5/5`) | `100%` (`7/7` / `5/5`) |
| Self-Build Fixpoint (Spark + Cloud) | **`100%`** (`2/2`) | `100%` (`2/2`) | `0%` (`0/2`; needs GCC 14+) |

### Cross-Architecture Bit-Exact Binary Determinism (8/8 + Core Compiler)

Cross-compiling all 8 Track B kernels on **AArch64 Spark** (`omc-2.1.0-a64 --target x86linux`) produced **byte-for-byte identical SHA-256 ELF binaries** to native compilation on **x86-64 Cloud KVM** (`omc-2.1.0-x86_64`) across **8 of 8 kernels** (exact SHA-256 table in [results/VERIFICATION.md](results/VERIFICATION.md#L27-L38)). The self-hosted `1,849,463`-byte `omc-2.1.0-core-x86_64` compiler binary (`f640c4c9550a615007ab0864a11215c4964a9e51a2937a11444cff8cea6c4826`) also matched bit-for-bit across Spark cross-compilation, Cloud x86-64 self-build fixpoint, and bare-metal physical Intel Core i5-7500 execution.

### Rule 24 Mutation Self-Check (`18/18` Killed, 3 Real Test Gaps Found and Closed)

Passing 100% of self-tests proves nothing if the tests are weak. During independent verification, we injected deliberate bugs into isolated `/tmp/` copies of all 8 Track B `.om` kernels, all 5 Track A C99 benchmarks, and `tools/charts.om`.

The mutation audit caught **three real test gaps** where broken code initially returned `rc=0`:

1. **`om-track/xor_filter/bench.om` (`mulhi_u64_u32` carry drop):** Dropping the low-word carry passed the initial `244,443`-check `--selftest`, yet crashed the 1M benchmark with `POPULATE OR FN FAIL`. Adding 6 explicit carry-boundary unit vectors (`0x00000001ffffffff * 0x80000002 -> 1`) and a 200K-key carry-triggering check raised coverage to `444,450` checks and killed the mutant (`rc=10`).
2. **`om-track/simdjson/bench.om` (`parse_number_strict` leading-zero check):** Disabling RFC 8259 leading-zero rejection (`[01]`) survived the original `21/21` selftest. Adding direct `st_num_bad` negative controls (`"01"`, `"1."`, `"1.e5"`, `"1e+a"`) raised coverage to `29/29` and killed the mutant (`rc=1`, `28/29`).
3. **`om-track/simdjson/bench.om` (`parse_number_strict` fraction-digit check):** Allowing malformed decimals (`[1.]`, `[1.e5]`) also survived the original `21/21` selftest and was killed (`rc=1`, `27/29`) by the same test upgrade.

After closing all 3 gaps, **18/18 non-equivalent mutants were killed (100%)**, with 2 mathematically equivalent mutants analyzed and documented transparently in [results/MUTATION_REPORT.md](results/MUTATION_REPORT.md).

---

## 7. Physical Intel iMac x86-64 vs Cloud x86-64 VM vs Physical Spark AArch64

Benchmarking across physical bare metal and cloud VMs exposed two operational realities that single-host posts often hide.

*Receipts: [results/imac_vs_cloud.tsv](results/imac_vs_cloud.tsv), [results/imac-x86_64/receipt.json](results/imac-x86_64/receipt.json), [results/cloud-x86_64/receipt.json](results/cloud-x86_64/receipt.json).*

![Physical iMac vs Cloud x86-64 VM Comparison](charts/imac_vs_cloud.svg)

1. **Physical Intel iMac (`iMac18,3`, Core i5-7500 @ 3.40 GHz, `PHYSICAL_AIENUX`):** Our physical x86-64 iMac is currently booted into bare-metal Aienux ANB1 NetBoot (`aienux-netserve` live, zero Linux/glibc/SSH). Per hardware safety policy, we did not touch UEFI/NVRAM or reboot it, so Linux GCC, FTLC, and Linux timed benchmarks on the iMac are recorded honestly as **`BLOCKED_OPERATOR`**. However, we verified the exact `1,849,463`-byte `omc-2.1.0-core-x86_64` ELF (`f640c4c9...`) directly on bare-metal Apple Intel silicon via `aienux-verify-x86`: **`VERIFIED_PASS`** (`hello_compile_rc=0`, `hello_run_rc=0`, `hello_out_sha256=853ff937...`, negative control `neg_ctrl_rc=3`, `24` syscalls, zero Linux/glibc/LLVM; receipt `129a66f8...`). Neither GCC nor FTLC can execute in that bare-metal environment without a full OS and C++ runtime.
2. **Cloud x86-64 VM SKU Heterogeneity (`CLOUD_X86_VM`, KVM):** Two separate runs inside the same cloud KVM pool landed on different underlying Intel Xeon SKUs: **`INTEL(R) XEON(R) PLATINUM 8581C @ 2.10 GHz` (Emerald Rapids, AVX-512)** and **`Intel(R) Xeon(R) @ 2.30 GHz` (Haswell, AVX2)**. Measuring the exact same `xor_filter` binary across both cloud hosts showed a **`1.58x` compile-time swing** (`10.75 ms` vs `17.03 ms`) and a **`2.58x` to `2.69x` runtime swing** (`5.98 ms` vs `16.09 ms` for 1M `binary_fuse8` queries; `5.63 ms` vs `14.52 ms` for `xor8`). Cloud VMs are great for CI and x86-64 functional qualification, yet deterministic performance claims still require pinned physical silicon like our DGX Spark Cortex-X925 (`PHYSICAL`).

---

## 8. The AI-Agent Loop: `omega.agent.v1`

Lemire pointed out that fast compilation matters most for AI coding agents running tight generate-compile-test cycles. In practice, compiler latency is one half of that loop; the other half is context waste. Traditional compilers scatter CLI flags, language grammar, target names, and cryptic linker/template diagnostics across external documentation that goes stale as soon as a binary upgrades.

Omega 2.1.0 ships a machine-readable discovery protocol directly inside the standalone `omc` binary (`omc --agent`, schema `omega.agent.v1`):

```json
{
  "schema": "omega.agent.v1",
  "start": "Read --agent skill. Save the example as hello.om, compile it for the host, then verify stdout and exit status.",
  "target_spellings": ["a64linux", "a64macos", "a64efi", "x86linux", "..."],
  "mode_spellings": ["auto", "om1", "om2", "c", "python", "rust", "go", "zig", "js", "cuda", "lean", "..."],
  "cache_binding": {
    "key": "sha256(executable)",
    "note": "Compute SHA-256 of this executable before caching --agent output; invalidate whenever it changes."
  },
  "queries": {
    "--agent skill": "SKILL.md",
    "--agent explain CODE_OR_SITE": "JSON for omc code, irwasm:CODE, native trap (101..114) or D-prefixed site",
    "--agent lookup WORD": "JSON syntax, types, return, example, citations, excerpts and topics",
    "--agent errors": "JSON Lines catalog of compiler errors, traps and backend codes",
    "--agent spec": "full Omegese reference"
  }
}
```

When an agent hits a compile error or native runtime trap, it runs `omc --agent explain <CODE>` offline in under a millisecond, receives structured JSON grounded in the exact `sha256(executable)` it is invoking, patches the `.om` file, recompiles in `4-13 ms` using `3 MB` of RAM, and re-runs `--selftest`.

---

## 9. Where GCC and FTLC Currently Win (Honest Limits)

An empirical benchmark is only useful if it states its own limits plainly:

1. **Legacy C++23 / STL / Template Ecosystems:** FTLC and GCC compile large existing C++23 codebases (`simdjson`, `simdutf`, `fast_float`, `CRoaring`, `unity.cpp`) directly. Omega 2.1.0's `--mode c` frontend handles clean C99 subsets (`c-track/emit_c_bench.om`), while full production applications in Omega are written in pure `.om`.
2. **Hand-Tuned NEON and AVX-512 Vector Libraries:** On Spark AArch64, GCC `-O3 -march=native` compiling Lemire's hand-tuned NEON C/C++ libraries beats Omega Track B on `streamvbyte/log_uniform` decode (`34.14` vs `2.67 GB/s`), `fast_float` (`2,289` vs `798 MB/s`), `simdjson` (`7.01` vs `1.79 GB/s`), `simdutf/utf8_to_utf16le` (`5.60` vs `2.08 GB/s`), `fastbase64` (`7.73` vs `2.97 GB/s`), and `CRoaring` `weather_sept_85/and_cardinality` (`3.62` vs `6.25 ms`).
3. **x86-64 Backend Vectorization:** Omega 2.1.0's `x86linux` backend currently emits scalar instructions without AVX2/AVX-512 auto-vectorization or register-level SIMD lowering. As a result, Cloud x86-64 Track B runtimes trail GCC and FTLC AVX-512 substantially (`fast_float` `171 MB/s` vs `1,305 MB/s`, `simdjson` `0.32 GB/s` vs `6.76 GB/s`). Closing that x86-64 codegen gap is our top backend engineering target.
4. **Track A `--mode c` Runtime Overhead:** Emitted C99 programs compiled via `omc --mode c` compile faster than FTLC on 12/12 runs across Spark and Cloud, yet run `1.8x-4.5x` slower than GCC `-O3` on Spark (`1.6x-10x` on Cloud x86-64) because the C frontend prioritizes safe bounds and single-pass compilation over inlining and loop optimization.
5. **Physical iMac Linux Runs:** Until an operator boots the physical `iMac18,3` into Linux, its GCC/FTLC/timed Linux numbers remain `BLOCKED_OPERATOR` while its bare-metal `PHYSICAL_AIENUX` verification is `PASS`.

---

## 10. Reproduction and Receipt Index

Every claim, table, and SVG chart in this article can be reproduced directly on AArch64 or x86-64 Linux:

```sh
sh reproduce.sh info        # Host environment, virt check, compiler SHA-256 digests
sh reproduce.sh self-build  # Two-stage Omega 2.1.0 self-build SHA-256 fixpoint
sh reproduce.sh selftest    # Compile all 8 Track B .om kernels + run 1,887,584 --selftest checks
sh reproduce.sh track-a     # Emit & verify 5 identical C99 files across GCC, FTLC, omc --mode c
sh reproduce.sh track-b     # Run timed Track B benchmarks against pinned datasets
sh reproduce.sh charts      # Compile tools/charts.om and regenerate all 5 SVGs in charts/
```

**Receipt Index:**
- Physical Spark AArch64 (`PHYSICAL`): [results/spark-a64/receipt.json](results/spark-a64/receipt.json), [self_build.tsv](results/spark-a64/self_build.tsv), [baseline_c_cpp.tsv](results/spark-a64/baseline_c_cpp.tsv), [track_a_c.tsv](results/spark-a64/track_a_c.tsv), [track_b_core_c.tsv](results/spark-a64/track_b_core_c.tsv), [track_b_text_simd.tsv](results/spark-a64/track_b_text_simd.tsv), [tests_pass.tsv](results/spark-a64/tests_pass.tsv)
- Physical Intel iMac (`PHYSICAL_AIENUX` / `BLOCKED_OPERATOR`): [results/imac-x86_64/receipt.json](results/imac-x86_64/receipt.json), [status.tsv](results/imac-x86_64/status.tsv), [aienux_physical_core210_pass_receipt.txt](results/imac-x86_64/aienux_physical_core210_pass_receipt.txt)
- Cloud x86-64 VM (`CLOUD_X86_VM`): [results/cloud-x86_64/receipt.json](results/cloud-x86_64/receipt.json), [controls.tsv](results/cloud-x86_64/controls.tsv), [self_build.tsv](results/cloud-x86_64/self_build.tsv), [baseline_c_cpp.tsv](results/cloud-x86_64/baseline_c_cpp.tsv), [track_a_c.tsv](results/cloud-x86_64/track_a_c.tsv), [track_b_core_c.tsv](results/cloud-x86_64/track_b_core_c.tsv), [track_b_text_simd.tsv](results/cloud-x86_64/track_b_text_simd.tsv), [tests_pass.tsv](results/cloud-x86_64/tests_pass.tsv)
- Cross-platform & audit reports: [results/imac_vs_cloud.tsv](results/imac_vs_cloud.tsv), [results/VERIFICATION.md](results/VERIFICATION.md), [results/MUTATION_REPORT.md](results/MUTATION_REPORT.md)
