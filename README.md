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
└── scripts/
    └── run_benchmarks.py   # Cross-platform build, verify & interleaved timing harness
```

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
