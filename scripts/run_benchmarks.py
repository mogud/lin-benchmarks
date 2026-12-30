#!/usr/bin/env python3
"""Cross-platform benchmark runner for lin-benchmarks (Lin, Cangjie, Go, Rust).

Discovers installed toolchains automatically via CLI flags, environment variables,
or PATH (zero hardcoded local paths), builds each benchmark with documented release
flags, verifies exit code == 0 and anti-DCE checksums, measures elapsed time and
peak RSS across interleaved rounds, and emits a Markdown summary table plus JSON.
"""

from __future__ import annotations

import argparse
import ctypes
import json
import os
import platform
import re
import shutil
import statistics
import subprocess
import sys
from datetime import datetime, timezone
from pathlib import Path
from typing import Any

REPO_ROOT = Path(__file__).resolve().parent.parent
IS_WINDOWS = os.name == "nt"
IS_MACOS = sys.platform == "darwin"
EXE_SUFFIX = ".exe" if IS_WINDOWS else ""

CORE_BENCHMARKS = [
    "fib",
    "sieve",
    "matmul",
    "binary_trees",
    "gc_churn",
    "gc_graph",
    "file_io",
    "tcp_echo",
]

NOGC_BENCHMARKS = {
    "fib": "fib_nogc",
    "sieve": "sieve_nogc",
    "matmul": "matmul_nogc",
    "binary_trees": "binary_trees_nogc",
}

ALL_LANGS = ["lin", "lin_nogc", "cangjie", "go", "rust"]


if IS_WINDOWS:
    class _ProcessMemoryCounters(ctypes.Structure):
        _fields_ = [
            ("cb", ctypes.c_uint32),
            ("PageFaultCount", ctypes.c_uint32),
            ("PeakWorkingSetSize", ctypes.c_size_t),
            ("WorkingSetSize", ctypes.c_size_t),
            ("QuotaPeakPagedPoolUsage", ctypes.c_size_t),
            ("QuotaPagedPoolUsage", ctypes.c_size_t),
            ("QuotaPeakNonPagedPoolUsage", ctypes.c_size_t),
            ("QuotaNonPagedPoolUsage", ctypes.c_size_t),
            ("PagefileUsage", ctypes.c_size_t),
            ("PeakPagefileUsage", ctypes.c_size_t),
        ]

    _psapi = ctypes.WinDLL("psapi")
    _psapi.GetProcessMemoryInfo.argtypes = [
        ctypes.c_void_p,
        ctypes.POINTER(_ProcessMemoryCounters),
        ctypes.c_uint32,
    ]
    _psapi.GetProcessMemoryInfo.restype = ctypes.c_int


def _which_candidate(explicit: str | None, env_var: str | None, exe_name: str) -> Path | None:
    if explicit:
        p = Path(os.path.abspath(os.path.expanduser(explicit)))
        if p.is_file():
            return p
        found = shutil.which(explicit)
        return Path(os.path.abspath(found)) if found else None
    if env_var:
        val = os.environ.get(env_var, "").strip()
        if val:
            p = Path(os.path.abspath(os.path.expanduser(val)))
            if p.is_file():
                return p
            cand = p / "bin" / f"{exe_name}{EXE_SUFFIX}"
            if cand.is_file():
                return cand
    found = shutil.which(exe_name)
    return Path(os.path.abspath(found)) if found else None


def _run_version(cmd: list[str], env: dict[str, str] | None = None) -> str:
    try:
        cp = subprocess.run(
            cmd,
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            text=True,
            encoding="utf-8",
            errors="replace",
            env=env,
            timeout=15,
        )
        lines = [ln.strip() for ln in cp.stdout.splitlines() if ln.strip()]
        return lines[0] if lines else "unknown"
    except Exception as exc:
        return f"unknown ({exc})"


def _cangjie_env(cjc_path: Path) -> dict[str, str]:
    env = os.environ.copy()
    cj_home_env = env.get("CANGJIE_HOME", "").strip()
    cj_home = Path(cj_home_env).expanduser().resolve() if cj_home_env else cjc_path.resolve().parent.parent
    if cj_home.is_dir():
        env["CANGJIE_HOME"] = str(cj_home)
    lib_dirs: list[str] = []
    rt_lib_root = cj_home / "runtime" / "lib"
    if rt_lib_root.is_dir():
        for child in sorted(rt_lib_root.iterdir()):
            if child.is_dir():
                lib_dirs.append(str(child))
    for extra in (
        cj_home / "bin",
        cj_home / "tools" / "lib",
        cj_home / "third_party" / "llvm" / "bin",
    ):
        if extra.is_dir():
            lib_dirs.append(str(extra))
    if lib_dirs:
        if IS_WINDOWS:
            env["PATH"] = os.pathsep.join(lib_dirs + [env.get("PATH", "")])
        elif IS_MACOS:
            prev = env.get("DYLD_LIBRARY_PATH", "")
            env["DYLD_LIBRARY_PATH"] = os.pathsep.join(lib_dirs + ([prev] if prev else []))
        else:
            prev = env.get("LD_LIBRARY_PATH", "")
            env["LD_LIBRARY_PATH"] = os.pathsep.join(lib_dirs + ([prev] if prev else []))
    return env


def _go_env() -> dict[str, str]:
    env = os.environ.copy()
    arch = platform.machine().lower()
    if arch in ("x86_64", "amd64") and "GOAMD64" not in env:
        env["GOAMD64"] = "v3"
    return env


def _lin_cpu_profile(lin_path: Path, requested: str) -> str:
    if requested != "native":
        return requested
    help_text = _run_version([str(lin_path), "build", "--help"])
    # Check full help output for '--cpu' support of 'native' (0.23+ supports native; 0.22 uses x86-64-v3).
    try:
        cp = subprocess.run(
            [str(lin_path), "build", "--help"],
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            text=True,
            encoding="utf-8",
            errors="replace",
            timeout=15,
        )
        full_help = cp.stdout
    except Exception:
        full_help = help_text
    if re.search(r"--cpu[^\n]*\bnative\b", full_help):
        return "native"
    arch = platform.machine().lower()
    if arch in ("x86_64", "amd64"):
        return "x86-64-v3"
    return "baseline"


def _discover_toolchains(args: argparse.Namespace) -> dict[str, dict[str, Any]]:
    toolchains: dict[str, dict[str, Any]] = {}

    lin_path = _which_candidate(args.lin, "LIN_BIN", "lin")
    if lin_path:
        ver = _run_version([str(lin_path), "--version"])
        lin_cpu = _lin_cpu_profile(lin_path, args.lin_cpu)
        lin_env = os.environ.copy()
        # If running an in-tree dev compiler (<repo>/.lin/bin/lin), set LIN_TOOLCHAIN=local
        # only when not explicitly set by the caller.
        if (
            "LIN_TOOLCHAIN" not in lin_env
            and lin_path.parent.name == "bin"
            and lin_path.parent.parent.name == ".lin"
            and (lin_path.parent.parent.parent / "std").is_dir()
        ):
            lin_env["LIN_TOOLCHAIN"] = "local"
        toolchains["lin"] = {
            "bin": lin_path,
            "version": ver,
            "cpu": lin_cpu,
            "flags": f"--opt speed --cpu {lin_cpu}",
            "env": lin_env,
        }
        if args.include_nogc:
            toolchains["lin_nogc"] = {
                "bin": lin_path,
                "version": ver,
                "cpu": lin_cpu,
                "flags": f"--opt speed --cpu {lin_cpu} (@NoGc)",
                "env": lin_env,
            }

    cjc_path = _which_candidate(args.cjc, "CANGJIE_HOME", "cjc")
    if cjc_path:
        cj_env = _cangjie_env(cjc_path)
        toolchains["cangjie"] = {
            "bin": cjc_path,
            "version": _run_version([str(cjc_path), "--version"], env=cj_env),
            "flags": "-O2 --experimental --target-cpu native",
            "env": cj_env,
        }

    go_path = _which_candidate(args.go, None, "go")
    if go_path:
        go_env = _go_env()
        go_flag_note = f"GOAMD64={go_env['GOAMD64']}" if "GOAMD64" in go_env else "default"
        toolchains["go"] = {
            "bin": go_path,
            "version": _run_version([str(go_path), "version"], env=go_env),
            "flags": go_flag_note,
            "env": go_env,
        }

    rustc_path = _which_candidate(args.rustc, None, "rustc")
    if rustc_path:
        toolchains["rust"] = {
            "bin": rustc_path,
            "version": _run_version([str(rustc_path), "--version"]),
            "flags": "-C opt-level=3 -C target-cpu=native -C codegen-units=1",
            "env": os.environ.copy(),
        }

    return toolchains


def _source_for(lang: str, bench: str) -> Path | None:
    if lang == "lin":
        p = REPO_ROOT / "lin" / f"{bench}.lin"
    elif lang == "lin_nogc":
        nogc_name = NOGC_BENCHMARKS.get(bench)
        if not nogc_name:
            return None
        p = REPO_ROOT / "lin" / f"{nogc_name}.lin"
    elif lang == "cangjie":
        p = REPO_ROOT / "cangjie" / f"{bench}.cj"
    elif lang == "go":
        p = REPO_ROOT / "go" / f"{bench}.go"
    elif lang == "rust":
        p = REPO_ROOT / "rust" / f"{bench}.rs"
    else:
        return None
    return p if p.is_file() else None


def _build_binary(
    lang: str,
    bench: str,
    src: Path,
    tc: dict[str, Any],
    build_dir: Path,
) -> Path:
    out_dir = build_dir / lang
    out_dir.mkdir(parents=True, exist_ok=True)
    out_exe = out_dir / f"{bench}{EXE_SUFFIX}"
    bin_path = str(tc["bin"])
    env = tc["env"]
    cwd = REPO_ROOT

    if lang in ("lin", "lin_nogc"):
        cmd = [
            bin_path,
            "build",
            "--opt",
            "speed",
            "--cpu",
            tc["cpu"],
            "--no-cache",
            "-o",
            str(out_exe),
            str(src),
        ]
    elif lang == "cangjie":
        cmd = [
            bin_path,
            "-O2",
            "--experimental",
            "--target-cpu",
            "native",
            str(src),
            "-o",
            str(out_exe),
        ]
    elif lang == "go":
        cwd = REPO_ROOT / "go"
        cmd = [bin_path, "build", "-o", str(out_exe), src.name]
    elif lang == "rust":
        cmd = [
            bin_path,
            "-C",
            "opt-level=3",
            "-C",
            "target-cpu=native",
            "-C",
            "codegen-units=1",
            str(src),
            "-o",
            str(out_exe),
        ]
    else:
        raise ValueError(f"Unsupported language: {lang}")

    cp = subprocess.run(
        cmd,
        cwd=str(cwd),
        env=env,
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        text=True,
        encoding="utf-8",
        errors="replace",
    )
    if cp.returncode != 0 or not out_exe.is_file():
        raise RuntimeError(
            f"Build failed for {lang}/{bench} (rc={cp.returncode}):\n"
            f"cmd: {' '.join(cmd)}\n{cp.stdout}"
        )
    return out_exe


def _verify_output(bench: str, out: str) -> None:
    if bench == "fib":
        if not re.search(r"\bresult=102334155\b", out):
            raise RuntimeError(f"fib checksum mismatch: {out.strip()}")
    elif bench == "sieve":
        if not (
            re.search(r"\bprimes=148933\b", out)
            and re.search(r"\bsum=142913828922\b", out)
        ):
            raise RuntimeError(f"sieve checksum mismatch: {out.strip()}")
    elif bench == "matmul":
        ms = re.search(r"\bsum_scalar=([0-9]+(?:\.[0-9]+)?)", out)
        mv = re.search(r"\bsum_simd=([0-9]+(?:\.[0-9]+)?)", out)
        if not ms or not mv:
            raise RuntimeError(f"matmul missing checksums: {out.strip()}")
        vs = float(ms.group(1))
        vv = float(mv.group(1))
        if abs(vs - 122730577.92) > 0.05 or abs(vs - vv) > 0.01:
            raise RuntimeError(
                f"matmul checksum mismatch (scalar={vs}, simd={vv}): {out.strip()}"
            )
    elif bench == "binary_trees":
        has_stretch = bool(
            re.search(r"(?:stretch tree of depth 17\s+check:\s*262143|\bstretch=262143\b)", out)
        )
        has_long = bool(
            re.search(r"(?:long lived tree of depth 16\s+check:\s*131071|\blong=131071\b)", out)
        )
        if not (has_stretch and has_long):
            raise RuntimeError(f"binary_trees checksum mismatch: {out.strip()}")
    elif bench == "gc_churn":
        if not re.search(r"\bchecksum=2001789982848\b", out):
            raise RuntimeError(f"gc_churn checksum mismatch: {out.strip()}")
    elif bench == "gc_graph":
        if not (
            re.search(r"\bgraph_checksum=307162080\b", out)
            and re.search(r"\btemp_checksum=125447649056\b", out)
            and re.search(r"\berrors=0\b", out)
        ):
            raise RuntimeError(f"gc_graph checksum mismatch: {out.strip()}")
    elif bench == "file_io":
        if not (
            re.search(r"\bbytes=67108864\b", out)
            and re.search(r"\bwrite_checksum=8556445696\b", out)
            and re.search(r"\bread_checksum=8556445696\b", out)
        ):
            raise RuntimeError(f"file_io checksum mismatch: {out.strip()}")
    elif bench == "tcp_echo":
        if not (
            re.search(r"\btotal_bytes=20480000\b", out)
            and re.search(r"\bserver_bytes=20480000\b", out)
            and re.search(r"\bchecksum=2613977680\b", out)
        ):
            raise RuntimeError(f"tcp_echo checksum mismatch: {out.strip()}")


def _run_once(bench: str, exe: Path, env: dict[str, str]) -> dict[str, Any]:
    rss_bytes = 0
    if IS_WINDOWS:
        proc = subprocess.Popen(
            [str(exe)],
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
            encoding="utf-8",
            errors="replace",
            env=env,
        )
        out, err = proc.communicate()
        rc = proc.returncode
        pmc = _ProcessMemoryCounters()
        pmc.cb = ctypes.sizeof(_ProcessMemoryCounters)
        if _psapi.GetProcessMemoryInfo(int(proc._handle), ctypes.byref(pmc), pmc.cb):
            rss_bytes = int(pmc.PeakWorkingSetSize)
    else:
        proc = subprocess.Popen(
            [str(exe)],
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
            encoding="utf-8",
            errors="replace",
            env=env,
        )
        assert proc.stdout is not None and proc.stderr is not None
        out = proc.stdout.read()
        err = proc.stderr.read()
        _, status, rusage = os.wait4(proc.pid, 0)
        rc = os.waitstatus_to_exitcode(status)
        proc.returncode = rc
        rss_bytes = int(rusage.ru_maxrss) if IS_MACOS else int(rusage.ru_maxrss) * 1024

    if rc != 0:
        raise RuntimeError(f"Execution failed for {exe} (rc={rc}):\nstdout:\n{out}\nstderr:\n{err}")

    _verify_output(bench, out)

    m_el = re.search(r"\belapsed_ms=(\d+)\b", out)
    if not m_el:
        raise RuntimeError(f"Missing elapsed_ms in output of {exe}:\n{out}")

    rec: dict[str, Any] = {
        "elapsed_ms": int(m_el.group(1)),
        "peak_rss_mib": round(rss_bytes / (1024.0 * 1024.0), 2),
    }
    for key in ("scalar_ms", "simd_ms", "write_ms", "read_ms", "gc_cycles"):
        mk = re.search(rf"\b{key}=(\d+)\b", out)
        if mk:
            rec[key] = int(mk.group(1))
    return rec


def _format_cell(bench: str, runs: list[dict[str, Any]] | None) -> str:
    if not runs:
        return "—"
    med_ms = int(round(statistics.median([r["elapsed_ms"] for r in runs])))
    med_rss = statistics.median([r["peak_rss_mib"] for r in runs])
    extra = ""
    if bench == "matmul" and all("scalar_ms" in r and "simd_ms" in r for r in runs):
        s_ms = int(round(statistics.median([r["scalar_ms"] for r in runs])))
        v_ms = int(round(statistics.median([r["simd_ms"] for r in runs])))
        extra = f" (s={s_ms}/v={v_ms})"
    elif bench == "file_io" and all("write_ms" in r and "read_ms" in r for r in runs):
        w_ms = int(round(statistics.median([r["write_ms"] for r in runs])))
        r_ms = int(round(statistics.median([r["read_ms"] for r in runs])))
        extra = f" (w={w_ms}/r={r_ms})"
    return f"{med_ms} ms{extra} / {med_rss:.1f} MiB"


def _render_markdown(
    active_langs: list[str],
    toolchains: dict[str, dict[str, Any]],
    benchmarks: list[str],
    results: dict[str, dict[str, list[dict[str, Any]]]],
    runs: int,
    warmup: int,
) -> str:
    lines: list[str] = []
    lines.append("### Environment & Toolchains")
    lines.append("")
    lines.append(
        f"- **Host**: `{platform.system()} {platform.release()} ({platform.machine()})`, "
        f"`runs={runs}`, `warmup={warmup}` (interleaved median)"
    )
    for lang in active_langs:
        tc = toolchains[lang]
        lines.append(f"- **{lang}**: `{tc['version']}` | flags: `{tc['flags']}`")
    lines.append("")
    lines.append("### Benchmark Results (Median `elapsed_ms` / `Peak RSS`)")
    lines.append("")
    header = "| Benchmark | " + " | ".join(active_langs) + " |"
    sep = "|---|" + "|".join(["---:" for _ in active_langs]) + "|"
    lines.append(header)
    lines.append(sep)
    for b in benchmarks:
        row = [b] + [_format_cell(b, results.get(b, {}).get(lang)) for lang in active_langs]
        lines.append("| " + " | ".join(row) + " |")
    return "\n".join(lines)


def parse_args(argv: list[str]) -> argparse.Namespace:
    p = argparse.ArgumentParser(description="Build, verify, and benchmark Lin / Cangjie / Go / Rust.")
    p.add_argument("--lin", default=None, help="Path to lin compiler executable (default: $LIN_BIN or PATH)")
    p.add_argument("--lin-cpu", default="native", help="Lin --cpu profile (default: native, auto-fallbacks on older lin)")
    p.add_argument("--cjc", default=None, help="Path to cjc compiler executable (default: $CANGJIE_HOME/bin/cjc or PATH)")
    p.add_argument("--go", default=None, help="Path to go executable (default: PATH)")
    p.add_argument("--rustc", default=None, help="Path to rustc executable (default: PATH)")
    p.add_argument(
        "--langs",
        default=None,
        help="Comma-separated subset of languages (lin,lin_nogc,cangjie,go,rust)",
    )
    p.add_argument(
        "--only",
        default=None,
        help="Comma-separated subset of benchmarks (e.g. fib,sieve,matmul)",
    )
    p.add_argument("--runs", type=int, default=5, help="Measured interleaved rounds per benchmark (default: 5)")
    p.add_argument("--warmup", type=int, default=1, help="Warmup runs per binary before timing (default: 1)")
    p.add_argument(
        "--include-nogc",
        action="store_true",
        help="Also run Lin @NoGc variants (fib_nogc, sieve_nogc, matmul_nogc, binary_trees_nogc)",
    )
    p.add_argument(
        "--json",
        default=str(REPO_ROOT / "out" / "results.json"),
        help="Path to write detailed JSON results (default: out/results.json; pass 'none' to skip)",
    )
    p.add_argument(
        "--keep-build",
        action="store_true",
        help="Keep compiled binaries in build/ after completion",
    )
    return p.parse_args(argv)


def main(argv: list[str]) -> int:
    args = parse_args(argv)
    if args.runs < 1:
        print("error: --runs must be >= 1", file=sys.stderr)
        return 2
    if args.warmup < 0:
        print("error: --warmup must be >= 0", file=sys.stderr)
        return 2

    if args.only:
        benchmarks = [x.strip() for x in args.only.split(",") if x.strip()]
        unknown = [b for b in benchmarks if b not in CORE_BENCHMARKS]
        if unknown:
            print(f"error: unknown benchmark(s): {', '.join(unknown)}", file=sys.stderr)
            return 2
    else:
        benchmarks = list(CORE_BENCHMARKS)

    if args.langs:
        requested_langs = [x.strip() for x in args.langs.split(",") if x.strip()]
        if "lin_nogc" in requested_langs:
            args.include_nogc = True
    else:
        requested_langs = [l for l in ALL_LANGS if l != "lin_nogc" or args.include_nogc]

    toolchains = _discover_toolchains(args)
    active_langs: list[str] = []
    skipped_langs: list[str] = []
    for lang in requested_langs:
        if lang in toolchains:
            active_langs.append(lang)
        else:
            skipped_langs.append(lang)

    if skipped_langs:
        print(f"[info] Skipping unavailable toolchain(s): {', '.join(skipped_langs)}", flush=True)
    if not active_langs:
        print("error: no supported toolchains found on PATH or via CLI flags", file=sys.stderr)
        return 1

    build_dir = REPO_ROOT / "build"
    results: dict[str, dict[str, list[dict[str, Any]]]] = {}

    try:
        for bench in benchmarks:
            compiled: dict[str, Path] = {}
            for lang in active_langs:
                src = _source_for(lang, bench)
                if src is None:
                    continue
                print(f"[build] {lang:8s} {bench} ...", flush=True)
                compiled[lang] = _build_binary(lang, bench, src, toolchains[lang], build_dir)

            results[bench] = {lang: [] for lang in compiled}

            for _ in range(args.warmup):
                for lang, exe in compiled.items():
                    _ = _run_once(bench, exe, toolchains[lang]["env"])

            for _ in range(args.runs):
                for lang, exe in compiled.items():
                    rec = _run_once(bench, exe, toolchains[lang]["env"])
                    results[bench][lang].append(rec)

        md = _render_markdown(active_langs, toolchains, benchmarks, results, args.runs, args.warmup)
        print()
        print(md, flush=True)

        if args.json and args.json.lower() != "none":
            json_path = Path(args.json)
            json_path.parent.mkdir(parents=True, exist_ok=True)
            payload = {
                "timestamp_utc": datetime.now(timezone.utc).isoformat(),
                "host": {
                    "system": platform.system(),
                    "release": platform.release(),
                    "machine": platform.machine(),
                    "python": platform.python_version(),
                },
                "runs": args.runs,
                "warmup": args.warmup,
                "toolchains": {
                    lang: {"version": toolchains[lang]["version"], "flags": toolchains[lang]["flags"]}
                    for lang in active_langs
                },
                "benchmarks": results,
            }
            json_path.write_text(json.dumps(payload, indent=2) + "\n", encoding="utf-8", newline="\n")
            print(f"\n[info] Wrote JSON report: {json_path}", flush=True)
    finally:
        if not args.keep_build and build_dir.exists():
            shutil.rmtree(build_dir, ignore_errors=True)

    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
