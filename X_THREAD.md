# X Thread Draft (Quoting https://x.com/lemire/status/2136901692126118051)

Verified on 2026-12-27 (UTC). Live public repository: https://github.com/drakestapleton/omega-vs-ftlc

## Post 1 (Quote Tweet of https://x.com/lemire/status/2136901692126118051)

Great benchmark @lemire. Testing FTLC on real C/C++ libraries showed why 40x faster builds transform dev and AI-agent loops, and why partial test passes block shipping.

We ran the same core 8 workloads + self-build comparing Omega 2.1.0 (MIT, 408-byte seed, zero deps), FTLC v0.4.28, and GCC 13.3 across physical Spark AArch64, Cloud x86-64 KVM, and bare-metal Intel iMac:

- Core 8 total compile: 54.2 ms on Spark (468.8x vs GCC) & 120.3 ms on Cloud x86-64 (305.4x vs GCC, 15.2x vs FTLC -j 1)
- Peak RAM: <= 3.0 MB (vs 150-372 MB)
- Test pass rate: 100% (1,887,584 checks) + 18/18 mutants killed

Full receipts, charts & repro: https://github.com/drakestapleton/omega-vs-ftlc
Compiler: https://interplane.io/drakestapleton/omega-mv

## Post 2 (Self-Build: LOC/s and Peak RAM)

Compiler self-build head-to-head (1 core, --cache=off, verified SHA-256 fixpoints):

Physical DGX Spark AArch64 (Cortex-X925):
- Omega 2.1.0 R6 (47.5k LOC): 34.2 ms | 1,391,193 LOC/s | 8.26 MB RSS (pure R5: 45.1 ms, 5.98 MB)
- FTLC v0.4.28 (225k LOC): 8.87 s | 25,410 LOC/s | 1,305 MB RSS (20 cores: 2.82 s, 1,661 MB)
- Omega: 54.7x higher 1-core LOC/s, 158x less RAM.

Cloud x86-64 KVM:
- Omega 2.1.0 Core: 87.7 ms | 541,847 LOC/s | 7.14 MB RSS
- FTLC v0.4.28 (244k LOC): 19.47 s | 12,514 LOC/s | 1,404 MB RSS
- Omega: 43.3x higher 1-core LOC/s, 196.6x less RAM.
- Both Ubuntu 24.04 g++ 13.3 and clang++ 18.1 failed to compile FTLC (GCC 14+ guard / Clang ICE SIGSEGV).

## Post 3 (Same C99 Files + Core 8 Problem Kernels)

To keep it fair we tested two tracks:

Track A (identical unchanged C99 files):
`omc --mode c` compiled faster than FTLC on 7/7 files on Spark (23.6 ms vs 29.2 ms vs GCC 242.8 ms) and 5/5 on Cloud x86-64 (23.4 ms vs 36.0 ms vs GCC 373.7 ms), using 5.75x-6.7x less RAM (2.6-2.9 MB vs 16.8-18.0 MB), with 100% bit-exact exit codes.

Track B (native .om on exact Lemire datasets):
- CRoaring census1881/or_successive: 171 us on Spark (1.55x faster than GCC -O3 NEON 264.8 us), exact sink 10038455
- fastmod u32: 0.487 ns/op (3.95x faster than hw rem), fastdiv 0.345 ns/op (4.47x vs hw div)
- fast_float canada.txt: 0-ULP bit-exact parity across all 111,126 floats (xor=0x8030ae2ee7885824)
- Credit to FTLC v0.4.28: fixed v0.4.24's 20x CRoaring SSE/AVX stall on x86-64 (2,226 us vs GCC 2,045 us) and beat GCC on xor_singleheader build.

## Post 4 (Correctness, Determinism & Mutation Audit)

Where shipping reliability diverges:

- Spark AArch64 upstream tests: GCC 327/327 (100%) vs FTLC v0.4.28 unpatched 28/327 (8.6%, 4/8 libs fail due to missing arm_neon.h; 37.6% with scalar simdutf flag) vs Omega 8/8 (100%, 1,887,584 checks).
- Cloud x86-64 tests: FTLC 39/56 (69.6%, CRoaring 0/12 on -lcmocka) vs Omega 8/8 (100%).
- Cross-arch determinism: 8/8 Track B x86linux ELFs cross-compiled on Spark AArch64 matched Cloud x86-64 native builds byte-for-byte (identical SHA-256).
- Mutation audit: 18/18 non-equivalent mutants killed (100%), catching and closing 3 real test gaps in xor_filter and simdjson before publication.

## Post 5 (Physical Silicon vs Cloud KVM Variance)

Testing across physical hardware and cloud VMs surfaced two big lessons:

1. Bare-metal x86-64: the exact 1.85 MB `omc-2.1.0-core-x86_64` ELF (SHA f640c4c9...) ran natively on our physical Intel Core i5-7500 iMac under bare-metal Aienux with zero Linux, zero glibc, and zero LLVM (24 syscalls, VERIFIED_PASS; Linux suite marked BLOCKED_OPERATOR without touching UEFI/NVRAM).
2. Cloud VM SKU drift: two KVM runs in the same cloud pool landed on Xeon Platinum 8581C (AVX-512) vs Xeon 2.30 GHz (AVX2), shifting xor_filter compile time by 1.58x and query latency by 2.58x-2.69x.

## Post 6 (Agent Loop + Honest Limits)

Compile speed is half of the AI-agent loop. Omega 2.1.0 also embeds `omc --agent` (`omega.agent.v1`): offline JSON discovery for syntax, targets, error codes, and traps inside the compiler binary itself, keyed to `sha256(executable)`.

Honest limits today:
- GCC -O3 hand-tuned NEON/AVX-512 C/C++ libraries still beat Omega Track B on heavy vector pipelines (fast_float 2,289 vs 798 MB/s on Spark; simdjson 7.01 vs 1.79 GB/s; streamvbyte log decode 34.14 vs 2.67 GB/s).
- Omega's x86-64 backend is currently scalar (no AVX2/AVX-512 codegen yet), and `--mode c` runs 1.8x-4.5x slower on tight Spark loops due to un-inlined safe bounds.

Every win, loss, receipt TSV, and pure-Omega SVG chart is open MIT: https://github.com/drakestapleton/omega-vs-ftlc
