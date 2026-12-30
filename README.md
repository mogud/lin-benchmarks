# lin-benchmarks

A standalone, reproducible cross-language benchmark suite comparing equivalent implementations across **Lin**, **Cangjie**, **Go**, and **Rust**.

All benchmark programs enforce identical algorithmic workloads and verify deterministic anti-DCE checksums (returning exit code `0` on exact match and non-zero on mismatch).

## Repository Layout

```text
lin-benchmarks/
├── lin/          # 8 core benchmarks + 4 @NoGc variants (.lin)
├── cangjie/      # 8 core benchmarks (.cj)
├── go/           # 8 core benchmarks (.go + go.mod)
├── rust/         # 8 core benchmarks (.rs)
└── scripts/
    └── run_benchmarks.py   # Cross-platform build, verify & interleaved timing harness
```

## Workloads & Checksum Contracts

| Benchmark | Workload Description | Verified Anti-DCE Contract |
|---|---|---|
| `fib` (`fib_nogc`) | Recursive `fib(40)` call/return throughput | `result=102334155` |
| `sieve` (`sieve_nogc`) | Sieve of Eratosthenes up to `2,000,000` | `primes=148933`, `sum=142913828922` |
| `matmul` (`matmul_nogc`) | `256x256` `f64` matrix multiply (scalar + explicit/auto SIMD pass) | `sum_scalar ≈ sum_simd ≈ 122730577.92` (`|diff| < 0.01`) |
| `binary_trees` (`binary_trees_nogc`) | Benchmarks Game `binary-trees` depth `16` (stretch `17`) | `stretch=262143`, `long=131071` |
| `gc_churn` | `2,000,000` short-lived 32B object allocations with a 64-slot ring | `checksum=2001789982848` |
| `gc_graph` | `200,000`-node live pointer graph + `500,000` temporary allocations | `graph_checksum=307162080`, `temp_checksum=125447649056`, `errors=0` |
| `file_io` | Sequential `64 MiB` (`1024 x 64 KiB`) write + read in OS temp directory | `bytes=67108864`, `write_checksum=8556445696`, `read_checksum=8556445696` |
| `tcp_echo` | Loopback TCP client/server echo (`20000 x 1 KiB` = `20,480,000 B`) | `total_bytes=20480000`, `server_bytes=20480000`, `checksum=2613977680` |

> **Note on `lin_nogc`**: The four `*_nogc.lin` files (`fib_nogc`, `sieve_nogc`, `matmul_nogc`, `binary_trees_nogc`) measure Lin's explicit manual-memory / `@NoGc` profile alongside default GC mode. Pass `--include-nogc` to include them in the report.

## Default Compilation Flags

The harness records exact compiler versions at runtime and compiles every language with standard release + native-CPU flags:

| Language | Auto-Discovery | Default Release Flags |
|---|---|---|
| **Lin** | `--lin`, `$LIN_BIN`, or `lin` on `PATH` | `lin build --opt speed --cpu native --no-cache` |
| **Cangjie** | `--cjc`, `$CANGJIE_HOME/bin/cjc`, or `cjc` on `PATH` | `cjc -O2 --experimental --target-cpu native` |
| **Go** | `--go` or `go` on `PATH` | `GOAMD64=v3 go build` (on x86-64; default on other arches) |
| **Rust** | `--rustc` or `rustc` on `PATH` | `rustc -C opt-level=3 -C target-cpu=native -C codegen-units=1` |

Any language whose toolchain is not installed is skipped automatically.

## Quick Start

Run the full suite (5 interleaved rounds + 1 warmup per binary):

```bash
python3 scripts/run_benchmarks.py
```

Include Lin's `@NoGc` variants:

```bash
python3 scripts/run_benchmarks.py --include-nogc
```

Run a quick single-benchmark smoke test:

```bash
python3 scripts/run_benchmarks.py --only fib --warmup 0 --runs 1 --include-nogc
```

Point to custom toolchain locations explicitly:

```bash
python3 scripts/run_benchmarks.py --lin /path/to/lin --cjc /path/to/cjc --runs 5 --json out/results.json
```

## Methodology & Contributions

- **Interleaved execution**: Each timed round runs all enabled languages for a benchmark back-to-back to minimize thermal and background-load skew, reporting the median `elapsed_ms` and median `Peak RSS` (`GetProcessMemoryInfo` on Windows; `wait4` `ru_maxrss` on Linux/macOS).
- **Fairness**: All implementations target idiomatic, algorithmically equivalent code (same problem sizes, same memory layouts/access orders, same verification checksums). Improvements to any language's equivalent implementation are welcome—please preserve the workload and checksum contracts above.
