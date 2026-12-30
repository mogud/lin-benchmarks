# lin-benchmarks

A standalone, reproducible cross-language benchmark suite comparing 1:1 equivalent implementations across **Lin** (GC + `@NoGc`), **Cangjie** (plus optional self-hosted **`cjcj`**), **Go**, **Rust**, and **C# (.NET 10 NativeAOT)**.

All 15 benchmarks enforce identical algorithmic workloads and verify deterministic anti-DCE checksums (returning exit code `0` on exact match and non-zero on mismatch).

## Repository Layout

```text
lin-benchmarks/
├── lin/          # 15 core benchmarks + 7 @NoGc variants (22 .lin files)
├── cangjie/      # 15 core benchmarks (15 .cj files)
├── go/           # 15 core benchmarks (15 .go files + go.mod)
├── rust/         # 15 core benchmarks (13 std .rs + crates_bench for json/crypto)
├── csharp/       # 15 core benchmarks (15 standalone .NET 10 NativeAOT projects)
├── results/      # Published benchmark result snapshots (JSON)
└── scripts/
    └── run_benchmarks.py   # Cross-platform build, verify & interleaved timing harness
```

## Latest Results

Host: **Windows 11 AMD64**, `Intel(R) Core(TM) i5-14400 (10C/16T)`, `warmup = 1`, `runs = 5` interleaved medians (`elapsed_ms / Peak RSS`). Raw JSON snapshot: [`results/windows-amd64-latest.json`](results/windows-amd64-latest.json).

- **`lin`** / **`lin_nogc`**: `lin 0.23.0-dev (x86_64-windows)` (`df044a4`, Stage2) — `--opt speed --cpu native`
- **`cangjie`**: `Cangjie Compiler: 1.2.1 (cjnative)` — `-O2 --experimental --target-cpu native`
- **`cjcj`**: `Cangjie Compiler: 0.0.8 (cjcj)` — `-O2 --experimental --target-cpu native`
- **`go`**: `go1.27.3 windows/amd64` — `GOAMD64=v3`
- **`rust`**: `rustc 1.99.0` — `-C opt-level=3 -C target-cpu=native -C codegen-units=1`
- **`csharp_aot`**: `.NET 10.0.116 NativeAOT (win-x64)` — `PublishAot=true OptimizationPreference=Speed IlcInstructionSet=native`

| Benchmark | `lin` (`df044a4`) | `lin_nogc` (`df044a4`) | `cangjie` (`1.2.1`) | `cjcj` (`0.0.8`) | `go` (`1.27.3`) | `rust` (`1.99.0`) | `csharp_aot` (`.NET 10`) |
|---|---:|---:|---:|---:|---:|---:|---:|
| `fib` | 238 ms / 6.5 MiB | **204 ms** / 6.5 MiB | 323 ms / 10.1 MiB | 261 ms / 9.2 MiB | 450 ms / 5.9 MiB | 206 ms / 4.3 MiB | 446 ms / 8.0 MiB |
| `sieve` | 6 ms / 8.1 MiB | 5 ms / 7.6 MiB | 5 ms / 10.0 MiB | 8 ms / 8.6 MiB | 5 ms / 7.8 MiB | **3 ms** / 5.7 MiB | 5 ms / 9.8 MiB |
| `matmul` | 9 ms (s=4/v=5) / 8.2 MiB | 9 ms (s=4/v=4) / 8.2 MiB | 10 ms (s=5/v=4) / 10.2 MiB | 5 ms (s=3/v=2) / 8.7 MiB | 18 ms (s=9/v=9) / 7.9 MiB | **3 ms** (s=1/v=2) / 5.9 MiB | 14 ms (s=12/v=2) / 10.0 MiB |
| `binary_trees` | 181 ms / 17.0 MiB | **116 ms** / 9.7 MiB | 167 ms / 270.2 MiB | 139 ms / 192.7 MiB | 221 ms / 17.2 MiB | 541 ms / 12.1 MiB | 159 ms / 34.8 MiB |
| `gc_churn` | 22 ms / 10.8 MiB | — | 16 ms / 65.5 MiB | 16 ms / 74.6 MiB | 22 ms / 11.9 MiB | 62 ms / 4.3 MiB | **12 ms** / 18.0 MiB |
| `gc_graph` | 22 ms / 26.9 MiB | — | 14 ms / 40.2 MiB | **11 ms** / 35.4 MiB | 19 ms / 24.6 MiB | 25 ms / 14.6 MiB | 34 ms / 38.7 MiB |
| `file_io` | 40 ms (w=21/r=19) / 6.7 MiB | — | 53 ms (w=21/r=32) / 10.1 MiB | 55 ms (w=22/r=32) / 9.3 MiB | 50 ms (w=20/r=29) / 6.1 MiB | **37 ms** (w=21/r=16) / 4.4 MiB | 55 ms (w=21/r=34) / 8.2 MiB |
| `tcp_echo` | **494 ms** / 7.3 MiB | — | 802 ms / 9.7 MiB | N/A (`SocketException 22`) | 589 ms / 7.2 MiB | 624 ms / 5.0 MiB | 668 ms / 8.7 MiB |
| `fannkuch` | 176 ms / 6.5 MiB | 166 ms / 6.5 MiB | 181 ms / 8.1 MiB | 174 ms / 6.7 MiB | 186 ms / 5.9 MiB | **160 ms** / 4.3 MiB | 169 ms / 8.0 MiB |
| `nbody` | **201 ms** / 6.6 MiB | **193 ms** / 6.6 MiB | 228 ms / 8.1 MiB | 747 ms / 6.8 MiB | 339 ms / 5.8 MiB | 211 ms / 4.3 MiB | 231 ms / 7.9 MiB |
| `chan_ring` | **10 ms** / 7.3 MiB | **761 us** / 6.5 MiB | 178 ms / 30.8 MiB | N/A (`timeout >45s`) | 26 ms / 6.9 MiB | 411 ms / 6.3 MiB | 29 ms / 8.3 MiB |
| `sched_contention` | **36 ms** / 23.8 MiB | — | 257 ms / 177.3 MiB | 4158 ms / 108.4 MiB | 521 ms / 20.0 MiB | 3915 ms / 16.1 MiB | 434 ms / 18.9 MiB |
| `map_str` | 65 ms / 31.3 MiB | — | 104 ms / 75.6 MiB | 80 ms / 76.7 MiB | **58 ms** / 22.8 MiB | 72 ms / 20.0 MiB | 65 ms / 46.8 MiB |
| `json` | 37 ms / 22.2 MiB | — | 54 ms / 78.3 MiB | 35 ms / 47.0 MiB | 97 ms / 17.3 MiB | 36 ms / 12.6 MiB | **21 ms** / 15.9 MiB |
| `crypto` | **103 ms** / 39.2 MiB | — | 1847 ms / 270.2 MiB | 5123 ms / 123.9 MiB | 160 ms / 39.5 MiB | 139 ms / 36.1 MiB | 177 ms / 40.7 MiB |

> `lin` sub-timings (median): `sched_contention` `ws=15/pp=9/y=11`; `map_str` `bulk=49/short=6/str=9`; `json` `pg=12/sg=4/pe=4/sk=14`; `crypto` `sha256=17/aes128=25/aes256=28/chacha=31`. `cjcj` ran the identical `cangjie/*.cj` sources unmodified (13/15 passed; 2 failed as noted).

## Workloads & Checksum Contracts (15 Benchmarks)

| # | Benchmark | Workload Description | Verified Anti-DCE Contract |
|---:|---|---|---|
| 1 | `fib` (`fib_nogc`) | Recursive `fib(40)` call/return throughput | `result=102334155` |
| 2 | `sieve` (`sieve_nogc`) | Sieve of Eratosthenes up to `2,000,000` | `primes=148933`, `sum=142913828922` |
| 3 | `matmul` (`matmul_nogc`) | `256x256` `f64` matrix multiply (scalar + explicit/auto SIMD pass) | `sum_scalar ≈ sum_simd ≈ 122730577.92` (`\|diff\| < 0.01`) |
| 4 | `binary_trees` (`binary_trees_nogc`) | Benchmarks Game `binary-trees` depth `16` (stretch `17`) | `stretch=262143`, `long=131071` |
| 5 | `gc_churn` | `2,000,000` short-lived 32B object allocations with a 64-slot ring | `checksum=2001789982848` |
| 6 | `gc_graph` | `200,000`-node live pointer graph + `500,000` temporary allocations | `graph_checksum=307162080`, `temp_checksum=125447649056`, `errors=0` |
| 7 | `file_io` | Sequential `64 MiB` (`1024 x 64 KiB`) write + read in OS temp directory | `bytes=67108864`, `write_checksum=8556445696`, `read_checksum=8556445696` |
| 8 | `tcp_echo` | Loopback TCP client/server echo (`20000 x 1 KiB` = `20,480,000 B`) | `total_bytes=20480000`, `server_bytes=20480000`, `checksum=2613977680` |
| 9 | `fannkuch` (`fannkuch_nogc`) | Benchmarks Game `fannkuch-redux` (`N = 10`) | `checksum=73196`, `max_flips=38` |
| 10 | `nbody` (`nbody_nogc`) | Benchmarks Game 5-body solar system (`5,000,000` steps, `dt = 0.01`) | `e0 ≈ -0.169075163828524`, `e1 ≈ -0.169083133978919` (`< 1e-11`) |
| 11 | `chan_ring` (`chan_ring_nogc`) | 100-node token ring passing a token `100,000` hops (`1,000` laps) | `nodes=100`, `hops=100000`, `final=0` |
| 12 | `sched_contention` | 3-phase multi-core scheduler stress (`worksteal` 128×P×48 + `pingpong` P×24k + `yield` 4P×25k) | Exact per-`procs` deterministic sums for all 3 phases |
| 13 | `map_str` | `Map[String, I64]` 200k bulk + 50k miss + 500k short-key + 100k concat + 2k `StringBuilder` | `checksum=59957699496` |
| 14 | `json` | Dynamic JSON DOM parse/stringify (`2000` records × 5) + escape-heavy parse + short-key batch/single | `checksum=1745113832` |
| 15 | `crypto` | `32 MiB` SHA-256 + `32 MiB` (`512 x 64 KiB`) AES-128-GCM, AES-256-GCM, and ChaCha20-Poly1305 Seal/Open | Exact SHA-256 digest + 3 AEAD 128-bit tags |

> **Note on `lin_nogc`**: The 7 `*_nogc.lin` files (`fib_nogc`, `sieve_nogc`, `matmul_nogc`, `binary_trees_nogc`, `fannkuch_nogc`, `nbody_nogc`, `chan_ring_nogc`) measure Lin's explicit manual-memory / `@NoGc` profile alongside default GC mode. Pass `--include-nogc` to include them. Note `chan_ring_nogc` uses an atomic ring (`core.atomic.I64`, sub-millisecond reported in `us`).

## Standard Library & Implementation Scope Notes

To keep cross-language comparisons transparent and honest, differences in what each language ships in its base standard library are documented explicitly:

- **Lin**: All 15 benchmarks use Lin's built-in `core.*` and `std.*` libraries (`std.json`, `std.crypto`, M:N `spawn`/`Channel`, zero third-party dependencies).
- **Cangjie** (and optional **`cjcj`**): Base SDK (`std.*`) does not include `stdx` (`stdx.encoding.json`, `stdx.crypto.*`) by default. Accordingly, `cangjie/json.cj` and `cangjie/crypto.cj` are zero-dependency pure-Cangjie software implementations (RFC 8259 DOM parser/serializer; FIPS 180-4 SHA-256, T-table AES-128/256-GCM, and RFC 8439 ChaCha20-Poly1305); the other 13 benchmarks use `std.*` directly (`spawn` coroutines, `ArrayBlockingQueue`, `std.net`, `std.fs`). The optional `cjcj` column compiles the exact same `cangjie/*.cj` sources in an isolated SDK environment, probes the strongest supported optimization flags automatically, and records `N/A (<reason>)` for any benchmark unsupported by that `cjcj` build without altering `cangjie/*.cj`.
- **Go**: All 15 benchmarks are zero-dependency standard library implementations (`encoding/json`, `crypto/sha256`, `crypto/aes`, `crypto/cipher.NewGCM`, goroutines + channels). Because Go's standard library does not include `golang.org/x/crypto/chacha20poly1305`, `go/crypto.go` embeds a zero-dependency pure-Go RFC 8439 ChaCha20-Poly1305 implementation.
- **Rust**: 13 benchmarks are single-file pure `std` programs compiled directly with `rustc` (`chan_ring.rs` and `sched_contention.rs` use OS threads via `std::thread` + `std::sync::mpsc::sync_channel`, transparently reflecting pure-`std` OS thread scheduling vs M:N runtimes). Because Rust `std` has no built-in JSON or crypto modules, `rust/json.rs` and `rust/crypto.rs` are built via `rust/crates_bench/Cargo.toml` using the standard ecosystem crates (`serde_json`, `sha2`, `aes-gcm`, `chacha20poly1305`).
- **C# (.NET 10 NativeAOT)**: All 15 benchmarks are standalone zero-NuGet NativeAOT projects using built-in .NET 10 BCL APIs (`System.Threading.Channels`, `ThreadPool` `Task`, reflection-free `System.Text.Json.JsonDocument`/`Utf8JsonWriter`, and built-in `SHA256`, `AesGcm`, `ChaCha20Poly1305`).

## Default Compilation Flags

The harness records exact compiler versions at runtime and compiles every language with standard release + native-CPU flags:

| Column | Auto-Discovery | Default Release Flags |
|---|---|---|
| **`lin`** / **`lin_nogc`** | `--lin`, `$LIN_BIN`, or `lin` on `PATH` | `lin build --opt speed --cpu native --no-cache` |
| **`cangjie`** | `--cjc`, `$CANGJIE_HOME/bin/cjc`, or `cjc` on `PATH` | `cjc -O2 --experimental --target-cpu native` |
| **`cjcj`** *(optional)* | `--cjcj` or `$CJCJ_HOME` (auto-skipped if unset) | Auto-probed best supported flags (prefers `-O2 --experimental --target-cpu native`, falls back to `-O2`), reusing `cangjie/*.cj` |
| **`go`** | `--go` or `go` on `PATH` | `GOAMD64=v3 go build` (on x86-64; default on other arches) |
| **`rust`** | `--rustc`, `--cargo`, or `PATH` | `rustc -C opt-level=3 -C target-cpu=native -C codegen-units=1` (`cargo build --release` + `RUSTFLAGS="-C target-cpu=native"` for `json`/`crypto`) |
| **`csharp_aot`** | `--dotnet` or `dotnet` on `PATH` | `dotnet publish -c Release -r <rid>` (`PublishAot=true`, `OptimizationPreference=Speed`, `IlcInstructionSet=native`) |

Any language whose toolchain is not installed is skipped automatically.

## Quick Start

Run the full 15-benchmark suite across all available languages (5 interleaved rounds + 1 warmup):

```bash
python3 scripts/run_benchmarks.py --include-nogc
```

Run a subset of benchmarks or languages:

```bash
python3 scripts/run_benchmarks.py --only fib,matmul,json,crypto --langs lin,go,rust,csharp_aot --runs 3
```

Point to custom toolchain locations explicitly (including optional `cjcj`):

```bash
python3 scripts/run_benchmarks.py --lin /path/to/lin --cjc /path/to/cjc --cjcj /path/to/cjcj --include-nogc --runs 5 --json out/results.json
```

## Methodology & Contributions

- **Interleaved execution**: Each timed round runs all enabled languages for a benchmark back-to-back to minimize thermal and background-load skew, reporting median `elapsed_ms` (or `us` for sub-millisecond workloads) and median `Peak RSS` (`GetProcessMemoryInfo` on Windows; `wait4` `ru_maxrss` on Linux/macOS).
- **Clean source tree**: All compiled binaries, Cargo target directories, and .NET `obj/`/`bin/` intermediates are directed to `build/` and automatically removed upon completion (pass `--keep-build` to inspect binaries).
- **Fairness**: All implementations target idiomatic, algorithmically equivalent code (same problem sizes, same memory layouts/access orders, same verification checksums). Improvements to any language's equivalent implementation are welcome—please preserve the workload and checksum contracts above.
