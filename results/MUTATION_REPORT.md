<!-- SPDX-License-Identifier: MIT -->
<!-- Copyright (c) 2026 Drake Stapleton <drake@aienos.com> -->
# Independent Mutation Self-Check Report (Rule 24)

**Verified on:** 2026-12-27 (UTC)
**Host:** NVIDIA DGX Spark (`PHYSICAL`, Linux aarch64, Arm Cortex-X925)
**Compiler:** `omc-2.1.0-a64` (`sha256: 3b93b81339baf172f3a9a023f68c83ef50b4a545c84554d9c5c75c939bc87bd0`)
**Result:** **18/18 non-equivalent mutants KILLED (100%)** after strengthening 3 real test gaps discovered during audit (1 in `xor_filter`, 2 in `simdjson`). All real repository files were verified clean and unchanged after every isolated `/tmp/` mutation test, and the full test suite was re-run green.

## Summary of Real Test Gaps Caught and Closed

Independent mutation testing exposed three genuine gaps where broken production code still passed `--selftest` with exit code `0`:

1. **`om-track/xor_filter/bench.om` (`mulhi_u64_u32` carry drop):** Dropping the low-word carry (`ret shr add mul hi n shr mul lo n 32 32` -> `ret shr mul hi n 32`) passed the original `--selftest` (`244,443` checks, `rc=0`) yet failed the 1M benchmark with `POPULATE OR FN FAIL`. Author (`@om-core-c`) removed dead `fn mod3`, added 6 direct carry-boundary unit vectors (including `0x00000001ffffffff * 0x80000002 -> 1`) plus a 200K-key carry-triggering `bf8` end-to-end check (`444,450` checks). On re-test, the identical mutant was KILLED (`rc=10`, `SELFTEST FAIL xor_filter`).
2. **`om-track/simdjson/bench.om` (`parse_number_strict` leading-zero check, line 398):** Changing `if lt d 10` to `if lt d 0` (accepting RFC 8259 invalid leading zeros like `[01]`) survived the original `--selftest` (`21/21`, `rc=0`). Author (`@om-text-simd`) added direct `st_num_bad` unit tests (`"01"`, `"1."`, `"1.e5"`, `"1e+a"`) and `st_invalid` cases (`29/29` checks). On re-test, the mutant was KILLED (`rc=1`, `SELFTEST FAIL 28/29`).
3. **`om-track/simdjson/bench.om` (`parse_number_strict` fraction-digit check, line 426):** Changing `if ge sub ulong get g_json p 48 10` to `255` (accepting malformed decimals like `[1.]` and `[1.e5]`) survived the original `--selftest` (`21/21`, `rc=0`). After the fix above, the mutant was KILLED (`rc=1`, `SELFTEST FAIL 27/29`).

## Track B: Pure Seeded Omega 2.1.0 Kernels (8/8 Verified)

Every mutant was applied to an isolated copy in `/tmp/verify-mut*`, compiled with `omc-2.1.0-a64 --target a64linux`, and executed against `--selftest`.

| Target File | Mutant ID | Injected Bug | Initial Result | Final Result | Exit Code / Output |
|---|---|---|---|---|---|
| `om-track/croaring/bench.om` | `croaring_popcnt_shift` | `popcnt64`: `shr mul c M01 56` -> `55` (1-bit SWAR popcount shift error) | KILLED | **KILLED** | `rc=4` (`SELFTEST FAIL croaring`) |
| `om-track/streamvbyte/bench.om` | `streamvbyte_mask3` | `code_mask`: 3-byte mask `16777215` -> `16777214` (LSB truncation) | KILLED | **KILLED** | `rc=6` (`SELFTEST FAIL streamvbyte`) |
| `om-track/xor_filter/bench.om` | `xor_filter_mulhi_carry` | `mulhi_u64_u32`: drop low-word carry `shr mul lo n 32` | SURVIVED (`rc=0`, broke 1M bench) | **KILLED** (after #20 fix) | `rc=10` (`SELFTEST FAIL xor_filter`) |
| `om-track/fastmod/bench.om` | `fastmod_mul128_carry` | `mul128_u32`: drop low-word carry `shr mul lo d 32` | KILLED | **KILLED** | `rc=1` (`SELFTEST FAIL fastmod`) |
| `om-track/fastmod/bench.om` | `fastmod_divisible_broken` | `is_divisible_u32`: `sub m 1` -> `mul m 2` | KILLED | **KILLED** | `rc=1` (`SELFTEST FAIL fastmod`) |
| `om-track/fast_float/bench.om` | `fast_float_exp_bias` | `compute_float_f64`: exponent bias `long 962` -> `long 961` | KILLED | **KILLED** | `rc=1` (`SELFTEST FAIL 16/35`) |
| `om-track/fast_float/bench.om` | `fast_float_trunc` | `compute_float_f64`: round-nearest `shr add mant and mant 1 1` -> `shr mant 1` | KILLED | **KILLED** | `rc=1` (`SELFTEST FAIL 28/35`) |
| `om-track/fastbase64/bench.om` | `fastbase64_canon_pad2` | `b64_decode`: disable single-`=` canonical pad bit check (`0xc0` -> `0`) | KILLED | **KILLED** | `rc=1` (`SELFTEST FAIL 22/23`) |
| `om-track/fastbase64/bench.om` | `fastbase64_mid_pad` | `b64_decode`: disable stray mid-quantum `=` check (`eq c2 61` -> `62`) | KILLED | **KILLED** | `rc=1` (`SELFTEST FAIL 19/23`) |
| `om-track/simdutf/bench.om` | `simdutf_overlong_3b` | `validate_utf8`: disable 3-byte overlong check (`0xa0` -> `0x80`) | KILLED | **KILLED** | `rc=1` (`SELFTEST FAIL 29/31`) |
| `om-track/simdutf/bench.om` | `simdutf_overlong_4b` | `validate_utf8`: disable 4-byte overlong check (`0x90` -> `0x80`) | KILLED | **KILLED** | `rc=105` (runtime trap caught) |
| `om-track/simdjson/bench.om` | `simdjson_lead0` | `parse_number_strict` L398: `if lt d 10` -> `if lt d 0` (allow `[01]`) | SURVIVED (`rc=0`, 21/21) | **KILLED** (after #22 fix) | `rc=1` (`SELFTEST FAIL 28/29`) |
| `om-track/simdjson/bench.om` | `simdjson_frac_digit` | `parse_number_strict` L426: fraction digit check `< 10` -> `< 255` | SURVIVED (`rc=0`, 21/21) | **KILLED** (after #22 fix) | `rc=1` (`SELFTEST FAIL 27/29`) |

## Track A: Identical-C Benchmarks (`c-track/emit_c_bench.om`, 5/5 Verified)

Each emitted C99 file was mutated in `/tmp/verify-track-a-mut/`, compiled with `omc-2.1.0-a64 --mode c --target a64linux`, and checked against the bit-exact GCC `-O3` reference exit code.

| Benchmark | Mutant | Expected GCC Ref RC | Mutant RC | Result |
|---|---|---:|---:|---|
| `fastmod_bench.c` | `mulhi_u64_u32(lowbits, d)` -> `d + 1` | `21` | `126` | **KILLED** |
| `streamvbyte_bench.c` | checksum fold `(r1 << 1)` -> `(r1 << 2)` | `228` | `204` | **KILLED** |
| `xor_filter_bench.c` | `>> 32` -> `>> 31` in bucket hash reduction | `66` | `251` | **KILLED** |
| `base64_bench.c` | output fold `(c1 << 8)` -> `(c1 << 7)` | `195` | `90` | **KILLED** |
| `bitmap_ops_bench.c` | popcount shift `>> 56` -> `>> 55` | `43` | `86` | **KILLED** |

## Tooling: Pure-Omega SVG Chart Generator (`tools/charts.om`, 1/1 Verified)

| Target File | Mutant | Injected Bug | Result | Exit Code / Output |
|---|---|---|---|---|
| `tools/charts.om` | `charts_xml_amp` | `ob_xml_in`: replace `ob_str t_amp` with raw `ob_put c` | **KILLED** | `rc=36` (`SELFTEST FAIL`) |

## Equivalent Mutants Analyzed (Excluded from Denominator)

Two mutations initially survived and were proven mathematically equivalent for all valid inputs:

1. **`fastmod/bench.om` (`is_divisible_u32`: `le` -> `lt` on `mul a m <= m - 1`):** For any 32-bit unsigned `a` and `d >= 2`, `M = floor((2^64-1)/d) + 1`, so `d * M = 2^64 + r` with `1 <= r < d`. Any multiple `a = k * d <= 2^32 - 1` has `(a * M) mod 2^64 = k * r < 2^32 < M - 1`. For `d = 1`, `M = 0`, `a * M = 0 < 2^64 - 1 = M - 1`. Equality `a * M == M - 1` is impossible in `u32`, making `le` and `lt` strictly equivalent. Non-equivalent mutant `fastmod_divisible_broken` was immediately killed (`rc=1`).
2. **`fast_float/bench.om` (`compute_float_f64`: `shr add mant and mant 1 1` -> `shr add mant 1 1`):** For every non-negative integer `m`, `floor((m + (m & 1)) / 2) == floor((m + 1) / 2)` for both even `m = 2k` (`k == k`) and odd `m = 2k + 1` (`k + 1 == k + 1`). Non-equivalent truncation mutant `fast_float_trunc` (`shr mant 1`) was immediately killed (`rc=1`, `28/35`).

## Post-Mutation Clean Verification

After all `/tmp/` mutation tests completed and temp directories were deleted, every clean repository `.om` file was compiled from scratch and passed `--selftest` 100%:
- `croaring`: `SELFTEST PASS croaring checks=17`
- `streamvbyte`: `SELFTEST PASS streamvbyte checks=267`
- `xor_filter`: `SELFTEST PASS xor_filter checks=444450`
- `fastmod`: `SELFTEST PASS fastmod checks=1442732`
- `fast_float`: `SELFTEST PASS 35/35`
- `fastbase64`: `SELFTEST PASS 23/23`
- `simdutf`: `SELFTEST PASS 31/31`
- `simdjson`: `SELFTEST PASS 29/29`
- `tools/charts.om`: `SELFTEST PASS (6/6)` + `CHARTS PASS (5/5)`

`Effect: 100% (18 of 18 non-equivalent mutants killed; 9 of 9 clean suites passing)`
