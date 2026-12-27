<!-- SPDX-License-Identifier: MIT -->
<!-- Copyright (c) 2026 Drake Stapleton <drake@aienos.com> -->
# Independent Verification Report (`omega-vs-ftlc`)

**Verified on:** 2026-12-27 (UTC)
**Scope Labels Checked:** `PHYSICAL` (NVIDIA DGX Spark AArch64), `PHYSICAL_AIENUX` (Bare-metal Apple Intel Core i5-7500 iMac18,3), `BLOCKED_OPERATOR` (iMac Linux suite), `CLOUD_X86_VM` (KVM Xeon Platinum 8581C & Xeon 2.30 GHz)
**Overall Verdict:** **PASS** (100% pure `.om` compliance, 100% dual-target compilation, 8/8 cross-architecture bit-exact x86-64 binary determinism, 100% checksum parity across all platforms, 18/18 non-equivalent mutants killed, 5/5 pure-Omega SVG charts generated, `receipt-lint-cli.js` 0 errors / 0 warnings).

## 1. Pure-Omega & License Audit

All first-party code under `om-track/`, `c-track/`, and `tools/` was audited directly:
- **Zero C, Python, Node, or shell scaffolding** inside `om-track/`, `c-track/`, or `tools/` (`find ... ! -name '*.om'` returned 0 files).
- **10/10 `.om` source files** carry `SPDX-License-Identifier: MIT` headers.
- **10/10 `.om` source files** compile cleanly with zero warnings or errors for BOTH `a64linux` (`--target a64linux`) and `x86linux` (`--target x86linux`) without hardcoded `target` directives.

| File | LOC | Source SHA-256 | `a64linux` Build | `x86linux` Build | `--selftest` |
|---|---:|---|---|---|---|
| `om-track/croaring/bench.om` | 2,046 | `41d9f4ba685a4cdaf9a501a16214645c0ec60de567913f0915ba3b9b5de2d71e` | PASS (37,308 B) | PASS (55,967 B) | PASS (`17` checks) |
| `om-track/streamvbyte/bench.om` | 1,072 | `a231f74bd2ea1efeb198ec1838df6de3e226ca518d00f3678de43c33a57db847` | PASS (19,440 B) | PASS (30,655 B) | PASS (`267` checks) |
| `om-track/xor_filter/bench.om` | 1,001 | `c6638696374569c41598e2ac5aed859950f845a7c02440987b7382e26a21af01` | PASS (24,536 B) | PASS (47,032 B) | PASS (`444,450` checks) |
| `om-track/fastmod/bench.om` | 808 | `928b7aeac297363e2b8cc67c79e363e40280e8e1e8cf842ad438a76cfd7c30d5` | PASS (17,756 B) | PASS (32,654 B) | PASS (`1,442,732` checks) |
| `om-track/fast_float/bench.om` | 1,460 | `3901fd1444aaeb23285075e38e9513c7993981aa382cf6139b892714a80a1259` | PASS (24,400 B) | PASS (37,993 B) | PASS (`35/35`) |
| `om-track/fastbase64/bench.om` | 740 | `dac7e740eaf81604a82fe8dc243e906e68a119eface875f57d6043f9feb5cdcb` | PASS (14,216 B) | PASS (19,803 B) | PASS (`23/23`) |
| `om-track/simdutf/bench.om` | 1,258 | `1b23a1b249ee1387f33100017a06dc8a6a3fe1514220571b4cf3ad6f56626fea` | PASS (23,872 B) | PASS (33,370 B) | PASS (`31/31`) |
| `om-track/simdjson/bench.om` | 1,548 | `3a3dfc49559904c859dc0bf4384ba7db8e827f4d1a199f80f2487386886344c9` | PASS (37,112 B) | PASS (57,255 B) | PASS (`29/29`) |
| `c-track/emit_c_bench.om` | 121 | `b52117173e9c2222f340920b8cc4806e5a848d50f8289ac4dbd6a1ed596bb244` | PASS | PASS | 5/5 Track A parity PASS |
| `tools/charts.om` | 1,403 | `fcef0b7a84acd0a5d63ecc6ad71f5b48c6235a89c79c2c1e94f5bbc9b50b048a` | PASS | PASS | PASS (`6/6`) + 5/5 SVGs |

## 2. Cross-Architecture Bit-Exact Determinism (8/8 Track B + Compiler Core)

Cross-compiling all 8 Track B kernels on **AArch64 Spark** (`omc-2.1.0-a64 --target x86linux`) produced **byte-for-byte identical SHA-256 ELF binaries** to native compilation on **x86-64 Cloud KVM** (`omc-2.1.0-x86_64`) across **8 of 8 kernels**:

| Kernel | Spark AArch64 Cross-Compile `x86linux` SHA-256 | Cloud x86-64 Native Compile SHA-256 | Match |
|---|---|---|---|
| `croaring` | `b9ba4d89df90e0d3cbad5543c483653e27255d3d19114e095a67dc9b843e5243` | `b9ba4d89df90e0d3cbad5543c483653e27255d3d19114e095a67dc9b843e5243` | **EXACT** |
| `streamvbyte` | `552ece400824311cd12f55b259579f671b058d81b4d7c0b5254d7169256f61bc` | `552ece400824311cd12f55b259579f671b058d81b4d7c0b5254d7169256f61bc` | **EXACT** |
| `xor_filter` | `bc666f017a7516228214032350bb93c7245821318427bf58523fa26829ea3cad` | `bc666f017a7516228214032350bb93c7245821318427bf58523fa26829ea3cad` | **EXACT** |
| `fastmod` | `0f3d163bcac481e646f529c2866433f61220c78d4e3ee0ee88e7061e41184263` | `0f3d163bcac481e646f529c2866433f61220c78d4e3ee0ee88e7061e41184263` | **EXACT** |
| `fast_float` | `265b25c124e5ba254fc2e1bed3f85edc62ea65b10e6983f256e56d5e8a8ce270` | `265b25c124e5ba254fc2e1bed3f85edc62ea65b10e6983f256e56d5e8a8ce270` | **EXACT** |
| `fastbase64` | `fe4c73c325f42cb298028c6e510136ad5e5a5c71e5abff7a9de7b7cb3db558ca` | `fe4c73c325f42cb298028c6e510136ad5e5a5c71e5abff7a9de7b7cb3db558ca` | **EXACT** |
| `simdutf` | `609fff5bc2c681b6389885392f42d0ba26adc556fcc0b21b4f362ac5862c6a3a` | `609fff5bc2c681b6389885392f42d0ba26adc556fcc0b21b4f362ac5862c6a3a` | **EXACT** |
| `simdjson` | `58a81ca28508f77fe1270edd3ea12b545e2d0a0a3cba8d0d2f0fef803762702b` | `58a81ca28508f77fe1270edd3ea12b545e2d0a0a3cba8d0d2f0fef803762702b` | **EXACT** |

Additionally, the self-hosted `omc-2.1.0-core-x86_64` compiler ELF (`1,849,463 B`, SHA-256 `f640c4c9550a615007ab0864a11215c4964a9e51a2937a11444cff8cea6c4826`) matched bit-for-bit across Spark cross-compile, Cloud x86-64 KVM self-build fixpoint, and bare-metal physical Intel Core i5-7500 iMac (`PHYSICAL_AIENUX`).

## 3. Independent Checksum & Parity Re-Verification

Every Track A and Track B benchmark was independently compiled and re-executed on Spark AArch64 and cross-checked against GCC C/C++ reference outputs (`results/spark-a64/receipt.json`) and Cloud x86-64 receipts (`results/cloud-x86_64/track_b_*.tsv`):

- **`croaring`:** `census1881` (`or=10038455`, `and=115`, `and_card=115`, `contains=1661720`) and `weather_sept_85` (`or=123645010`, `and=3210095`, `and_card=3210095`, `contains=1118790`) match CRoaring C bit-exact across Spark A64 and Cloud x86-64.
- **`streamvbyte`:** All 6 distributions match exact `compsize` (`1328117`, `2123029`, `2125000`, `625000`) and FNV-1a 64-bit round-trip hashes across Spark A64 and Cloud x86-64.
- **`xor_filter`:** `binary_fuse8` (`found=501922`, `arrlen=1130496`, `fnv64=14782620747107599554`) and `xor8` (`found=502010`, `arrlen=1230030`, `fnv64=3746791529776044426`) match C `binaryfusefilter.h` bit-exact across Spark A64 and Cloud x86-64.
- **`fastmod`:** `fastmod_u32_var` (`50007385008030`) and `fastdiv_u32_const` (`6243267530`) match hardware `rem`/`div` bit-exact across Spark A64 and Cloud x86-64.
- **`fast_float`:** All `111,126` IEEE-754 binary64 values in `canada.txt` match C++ `fast_float` at 0 ULP (`max_bits=0x4054c749be8ff330`, `xor=0x8030ae2ee7885824`, `fnv=0x0c342bd83ba25019`) across Spark A64 and Cloud x86-64.
- **`fastbase64`:** 32 KiB xorshift64 encode (`0xdc1e97e76a5972fc`) and decode (`0xe35829061d5e46ab`) match C++ `simdutf` bit-exact across Spark A64 and Cloud x86-64.
- **`simdutf`:** 28/28 `utf8_corpus/` files valid (`7,816,327` UTF-8 bytes -> `6,657,988` UTF-16LE code units, `u16_fnv_xor=0x4c22f580bb0f165b`), plus Base64 bit-exact match across Spark A64 and Cloud x86-64.
- **`simdjson`:** `twitter.json` (`partial_tweets=13693999927316416512`, `minified=466906 B`, `tape=55263`) and `citm_catalog.json` (`minified=500299 B`, `tape=135990`) match C++ `simdjson` bit-exact across Spark A64 and Cloud x86-64.
- **Track A Identical C99 (`emit_c_bench.om`):** Independently emitted 5 C99 benchmarks and compiled unchanged with GCC `-O3 -march=native`, FTLC v0.4.28 `--cache=off`, and `omc-2.1.0-a64 --mode c`. All 3 compilers matched bit-exact exit codes (`fastmod=21`, `streamvbyte=228`, `xor_filter=66`, `base64=195`, `bitmap_ops=43`).

## 4. Cross-Receipt Consistency Audit & Discrepancies Resolved

1. **`croaring` GCC `-O3` baseline discrepancy (RESOLVED):** `results/spark-a64/track_b_core_c.tsv` initially cited contended/non-native GCC CRoaring times (`487.6 us`, `10,415.5 us`) in its `metric_detail` notes, conflicting with canonical `results/spark-a64/baseline_c_cpp.tsv` (`264.8 us`, `3,621.1 us`). Independent re-execution of `croaring_gcc_O3` (`-O3 -march=native` NEON) on idle Cortex-X925 CPU 5 confirmed `273.4 us` (`census1881 or_successive`) and `3,987.5 us` (`weather_sept_85 and_cardinality`). `@om-core-c` corrected `track_b_core_c.tsv` to cite the canonical `baseline_c_cpp.tsv` baselines honestly (`1.55x` faster on `census1881/or_successive`, `0.58x` of GCC NEON on `weather_sept_85/and_cardinality`, roughly tied with FTLC `6,172.9 us`).
2. **Environment & Hardware Labeling (VERIFIED):**
   - `results/spark-a64/receipt.json`: labeled `PHYSICAL` (NVIDIA DGX Spark Grace Cortex-X925, CPU 5/9).
   - `results/imac-x86_64/receipt.json`: labeled `PHYSICAL_AIENUX` for bare-metal `aienux-verify-x86` (`PASS`, internal `receipt_sha256=129a66f8...`, file SHA-256 `16200039...`), and `BLOCKED_OPERATOR` for Linux GCC/FTLC/timed benchmarks because the iMac is booted into bare-metal Aienux ANB1 NetBoot (UEFI/NVRAM untouched).
   - `results/cloud-x86_64/receipt.json`: labeled `CLOUD_X86_VM` (`virtualization=kvm`, `hypervisor_flag=true`), explicitly documenting both Xeon SKUs observed in the cloud pool (`Xeon Platinum 8581C @ 2.10GHz` AVX-512 and `Xeon @ 2.30GHz` AVX2) and the measured `1.58x` compile / `2.58x-2.69x` runtime variance in `results/imac_vs_cloud.tsv`.
3. **Honest Accounting of Wins and Losses (VERIFIED):**
   - **Where Omega 2.1.0 leads decisively:** Compile speed (`468.8x` vs GCC on Spark Core 8 in `54.2 ms` total; `305.4x` vs GCC / `15.2x` vs FTLC `-j 1` on Cloud x86-64 in `120.3 ms` total; faster than FTLC on `7/7` Spark and `5/5` Cloud Track A identical C99 files), self-build throughput (`54.7x` higher 1-core LOC/s on Spark and `43.3x` on Cloud vs FTLC), memory footprint (`158x-197x` less peak RSS on self-build: `6.0-8.3 MB` vs `1.31-1.40 GB`; `5.75x-6.7x` less RSS on Track A), test pass rate (`100%` across all platforms vs FTLC `8.6%` unpatched / `37.6%` scalar-flag on Spark a64 and `69.6%` on Cloud x86-64), zero-OS bare-metal execution on physical Intel iMac, and 100% cross-arch binary determinism.
   - **Where GCC `-O3 -march=native` (and x86-64 FTLC) currently lead:** Hand-tuned C/C++ NEON and AVX-512/AVX2 runtime throughput on heavy vector pipelines (`fast_float` 798 vs 2,289 MB/s on Spark; `simdutf` `utf8_to_utf16le` 2.08 vs 5.60 GB/s; `simdjson` `twitter/partial_tweets` 1.80 vs 7.01 GB/s; `streamvbyte` `log_uniform` 2.67 vs 34.14 GB/s), Track A `--mode c` un-inlined safe-bounds runtime overhead (`1.8x-4.5x` on Spark, `1.6x-10x` on Cloud x86-64), and Omega's current scalar x86-64 codegen (`171 MB/s` `fast_float`, `0.32-0.53 GB/s` `simdjson` vs GCC AVX-512). All of these are preserved transparently in the TSVs and SVG charts.

## 5. Pure-Omega SVG Chart Verification (`tools/charts.om`)

All 5 SVG charts in `charts/` were generated by executing `sh reproduce.sh charts` (compiling `tools/charts.om` with `omc-2.1.0-a64` and running the native binary with zero external dependencies):

| Chart File | Source TSV Spec | Bytes | SHA-256 |
|---|---|---:|---|
| `charts/compile_speedup.svg` | `charts/data/compile_speedup.tsv` | 5,957 | `1939b674c46a7a6aa3d2d2f79f2e0fae2ee090cc54a79b34a61592856d9c272b` |
| `charts/self_build_throughput.svg` | `charts/data/self_build_throughput.tsv` | 8,730 | `412c7ac5ce5b9861f28c6ac29252f14727fc188b59559fcda46882b9e0de8405` |
| `charts/runtime_vs_gcc.svg` | `charts/data/runtime_vs_gcc.tsv` | 8,366 | `3da23b75f750d4aa9613add20d78960bc004aed20b04be26c918553212fac6af` |
| `charts/imac_vs_cloud.svg` | `charts/data/imac_vs_cloud.tsv` | 6,317 | `69f22fa8b60df542a914952eb2ea4dfc90d273b3069dfa134353b28c2c34d894` |
| `charts/test_pass_rate.svg` | `charts/data/test_pass_rate.tsv` | 8,442 | `ee4c8c5ba971645b53c2f6e5b32a029f596bc145741a8d64798e721b69502e39` |

## 6. Audit Receipt Linter (`omega-receipt-lint`)

Command executed:
```sh
node ~/workspace/omega-harness/cli/dist/receipt-lint-cli.js check \
  results/spark-a64/receipt.json \
  results/imac-x86_64/receipt.json \
  results/cloud-x86_64/receipt.json \
  results/VERIFICATION.md \
  results/MUTATION_REPORT.md --json
```
Result: `ok: true`, `errorCount: 0`, `warnCount: 0`.

`Effect: 100% (10 of 10 .om units verified dual-target; 8 of 8 cross-arch binary SHAs exact; 18 of 18 non-equivalent mutants killed; 5 of 5 SVGs generated; 3 of 3 platform receipts lint-clean)`
